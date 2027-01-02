# Test registration.
#
# This is the modern form of the original tests/CMakeLists.txt `test_module`
# macro. Two properties of that macro are deliberately preserved:
#
#   1. Each test is a separate executable registered individually with CTest.
#   2. Tests run with the *repository root* as their working directory, so
#      fixture paths like "data/test.json" resolve exactly as they did in 2016.
#
# What's new: doctest instead of bare main(), and cross-built binaries are run
# through an emulator when one is configured.

include_guard(GLOBAL)

# Cross-built test binaries can execute on the dev box via qemu-user-static.
# Toolchain files set AGNUS_TEST_EMULATOR; CMake also honours
# CMAKE_CROSSCOMPILING_EMULATOR, which ctest applies automatically.
if(CMAKE_CROSSCOMPILING AND AGNUS_TEST_EMULATOR)
    set(CMAKE_CROSSCOMPILING_EMULATOR "${AGNUS_TEST_EMULATOR}"
        CACHE STRING "" FORCE)
    message(STATUS "Tests will run under emulator: ${AGNUS_TEST_EMULATOR}")
endif()

# Every test sees the shared fixtures in tests/support/ (audio_driver.hpp,
# gles2_fixture.hpp, temp_path.hpp) as `#include "audio_driver.hpp"`, wherever
# the test lives.
add_library(agnus_test_support INTERFACE)
target_include_directories(agnus_test_support INTERFACE
    "${CMAKE_SOURCE_DIR}/tests/support")

# agnus_add_test(<name> [SOURCES ...] [LIBS ...])
#
# Defaults to a single source file <name>.cc, matching the original macro's
# one-file-per-test convention. Relative SOURCES resolve against the calling
# directory, so a demo's tests/ directory registers its own tests. The
# executable is marked AGNUS_IS_TEST, which keeps it out of the glibc-floor
# check below.
function(agnus_add_test name)
    cmake_parse_arguments(ARG "" "" "SOURCES;LIBS" ${ARGN})

    if(NOT ARG_SOURCES)
        set(ARG_SOURCES "${name}.cc")
    endif()

    add_executable(${name} ${ARG_SOURCES})
    agnus_set_target_defaults(${name})

    target_link_libraries(${name} PRIVATE
        doctest::doctest
        agnus_test_support
        ${ARG_LIBS})

    # doctest supplies main() via DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN in each
    # test file; this keeps its assertion macros available in release builds.
    target_compile_definitions(${name} PRIVATE DOCTEST_CONFIG_SUPER_FAST_ASSERTS)

    set_target_properties(${name} PROPERTIES
        AGNUS_IS_TEST ON
        RUNTIME_OUTPUT_DIRECTORY "${AGNUS_RUNTIME_OUTPUT_DIRECTORY}")

    add_test(NAME ${name}
             COMMAND ${name}
             WORKING_DIRECTORY "${AGNUS_TEST_WORKING_DIRECTORY}")

    # Tests must be headless-safe: they run in CI, under qemu, and over SSH where
    # there is no display and no audio hardware. The dummy drivers make SDL
    # succeed deterministically instead of depending on the machine. The
    # miyoomini SDL2 has no dummy *audio* driver (SDL_DUMMYAUDIO is off there),
    # so on that target SDL_AUDIODRIVER=dummy names nothing and no device opens;
    # test_audio and test_playlist assert silence there rather than playback
    # (tests/support/audio_driver.hpp).
    set(test_environment
        "AGNUS_DATA_DIR=${AGNUS_TEST_WORKING_DIRECTORY}/data"
        "SDL_VIDEODRIVER=dummy"
        "SDL_AUDIODRIVER=dummy")

    # Under an emulator, force SDL's software render driver. The miyoomini SDL2
    # lists its own "Miyoo Mini" render driver first and picks it under the dummy
    # video driver, where test_entities then segfaults (D33); software passes.
    # Not set for a native run, which has no such driver and where software is
    # already what the dummy video driver gets. test_renderer clears it for
    # itself, because it is the suite that tests the selection.
    if(CMAKE_CROSSCOMPILING_EMULATOR)
        list(APPEND test_environment "SDL_RENDER_DRIVER=software")
    endif()

    # No RPATH is built in when SDL2 is shared and dlopen()s its backends
    # (cmake/ProjectOptions.cmake), so the loader has to be told where this
    # build tree's libSDL2 is, as the launch script tells it where the
    # bundle's is.
    if(AGNUS_SDL2_DLOPEN_BACKENDS)
        list(APPEND test_environment
            "LD_LIBRARY_PATH=${CMAKE_LIBRARY_OUTPUT_DIRECTORY}")
    endif()

    set_tests_properties(${name} PROPERTIES ENVIRONMENT "${test_environment}")
endfunction()

# Every shipped executable, and libSDL2, must load on a glibc no newer than the
# floor. A sysroot build links glibc 2.31 headers and libraries, but the GCC 12
# runtime it also links was built against 2.36, so a symbol newer than the
# sysroot can say is possible and only the finished ELF shows it.
#
# Registered at the end of the top-level directory, because the demos and tools
# are defined after this file is included. Test executables (AGNUS_IS_TEST, set
# by agnus_add_test) are not shipped and are not checked.
set(AGNUS_GLIBC_FLOOR "2.31" CACHE STRING
    "Highest GLIBC_x.y a shipped binary may need (sysroot builds)")

function(_agnus_collect_executables dir out)
    set(found "")
    get_property(targets DIRECTORY "${dir}" PROPERTY BUILDSYSTEM_TARGETS)
    foreach(target IN LISTS targets)
        get_target_property(type ${target} TYPE)
        get_target_property(source_dir ${target} SOURCE_DIR)
        get_target_property(is_test ${target} AGNUS_IS_TEST)
        cmake_path(IS_PREFIX CMAKE_SOURCE_DIR "${source_dir}" NORMALIZE in_source)
        cmake_path(IS_PREFIX CMAKE_BINARY_DIR "${source_dir}" NORMALIZE in_build)
        if(type STREQUAL "EXECUTABLE" AND in_source AND NOT in_build
                AND NOT is_test)
            list(APPEND found ${target})
        endif()
    endforeach()
    get_property(subdirs DIRECTORY "${dir}" PROPERTY SUBDIRECTORIES)
    foreach(subdir IN LISTS subdirs)
        _agnus_collect_executables("${subdir}" below)
        list(APPEND found ${below})
    endforeach()
    set(${out} ${found} PARENT_SCOPE)
endfunction()

function(_agnus_add_glibc_floor_test)
    _agnus_collect_executables("${CMAKE_SOURCE_DIR}" executables)
    set(files "")
    foreach(target IN LISTS executables)
        list(APPEND files "$<TARGET_FILE:${target}>")
    endforeach()
    # SDL2 is shared in this mode and ships beside the binaries.
    if(AGNUS_SDL2_TARGET AND TARGET ${AGNUS_SDL2_TARGET})
        list(APPEND files "$<TARGET_SONAME_FILE:${AGNUS_SDL2_TARGET}>")
    endif()
    if(NOT files)
        message(FATAL_ERROR "glibc_floor found nothing to check.")
    endif()

    add_test(NAME glibc_floor
        COMMAND "${CMAKE_SOURCE_DIR}/scripts/check-glibc-floor.sh"
                --max "${AGNUS_GLIBC_FLOOR}" ${files})
    # The script runs on the host, not under the emulator.
    set_tests_properties(glibc_floor PROPERTIES
        LABELS "shippable"
        ENVIRONMENT "AGNUS_TOOLCHAIN_PREFIX=${AGNUS_TOOLCHAIN_PREFIX}")

    # The checker's own tests: a stand-in readelf, so they need no target files
    # and run on the host like the check itself.
    add_test(NAME glibc_floor_script
        COMMAND "${CMAKE_SOURCE_DIR}/scripts/test-check-glibc-floor.sh")
    set_tests_properties(glibc_floor_script PROPERTIES LABELS "shippable")
    message(STATUS "glibc floor ${AGNUS_GLIBC_FLOOR}: checking ${executables} "
                   "and ${AGNUS_SDL2_TARGET}")
endfunction()

if(AGNUS_BUILD_IS_SHIPPABLE AND AGNUS_SDL2_DLOPEN_BACKENDS)
    cmake_language(DEFER DIRECTORY "${CMAKE_SOURCE_DIR}"
        CALL _agnus_add_glibc_floor_test)
endif()
