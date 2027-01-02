# wreel — SDL2 toy game and live-graphics scaffold.
#
# Targets Linux handhelds (Miyoo Mini, Anbernic) and Steam on Linux from one
# tree. See docs/TARGETS.md for the constraints that shape this build, and
# docs/DEVELOPMENT.md for how to drive it.
#
# 3.21 is required for CMakePresets.json schema v3. Note that the Miyoo Mini
# toolchain container ships CMake 3.13 — docker/miyoomini.Dockerfile layers a
# current CMake on top for exactly this reason.

cmake_minimum_required(VERSION 3.21)

project(wreel
    VERSION     0.2.0
    DESCRIPTION "SDL2 toy game and live-graphics scaffold for Linux handhelds and Steam"
    HOMEPAGE_URL "https://github.com/WalterCReel3/example-project"
    LANGUAGES   CXX C)

# ---------------------------------------------------------------------------
# Guards and defaults
# ---------------------------------------------------------------------------

if(CMAKE_SOURCE_DIR STREQUAL CMAKE_BINARY_DIR)
    message(FATAL_ERROR
        "In-source builds are not supported. Use a preset:\n"
        "  cmake --preset desktop-debug")
endif()

list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/devices/packaging")

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE STRING "" FORCE)
    message(STATUS "No build type selected, defaulting to Debug")
endif()

# Identifies the target in binary names, package names and probe output. Set by
# the toolchain files; "desktop" when building natively without one.
if(NOT DEFINED WREEL_TARGET_ID)
    set(WREEL_TARGET_ID "desktop")
endif()

set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# Keep the original bin/ + lib/ output shape.
set(WREEL_RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${WREEL_RUNTIME_OUTPUT_DIRECTORY}")
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/lib")
set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/lib")

# Tests resolve fixtures relative to the repo root, as they always have.
set(WREEL_TEST_WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}")

# Speed up rebuilds across five build trees when ccache is present.
find_program(CCACHE_PROGRAM ccache)
if(CCACHE_PROGRAM)
    set(CMAKE_CXX_COMPILER_LAUNCHER "${CCACHE_PROGRAM}")
    set(CMAKE_C_COMPILER_LAUNCHER   "${CCACHE_PROGRAM}")
endif()

# Handy for clangd / clang-tidy.
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

include(ProjectOptions)
include(Dependencies)
include(Package)

# Before any add_subdirectory below: a demo registers its own tests from a
# tests/ directory of its own, and wreel_add_test() has to exist by then.
if(WREEL_BUILD_TESTS)
    enable_testing()
    include(Testing)
endif()

# ---------------------------------------------------------------------------
# Components
#
# One static library per engine module in engine/<module>/, each exporting only
# its own headers from engine/<module>/include/wreel/<module>/, so a target sees
# the headers of what it links and no more. demos/ holds the programs built on
# the engine and devices/ the per-device probes, toolchains and packaging.
# Dependencies run one way:
#     posix <- util <- rig
#                   <- audio
#                   <- gfx <- loaders
#                          <- game
#     app  <- rig, gfx
#     demos link any of the above
# ---------------------------------------------------------------------------

add_subdirectory(engine/posix)
add_subdirectory(engine/util)
add_subdirectory(engine/rig)
add_subdirectory(engine/audio)
add_subdirectory(engine/gfx)
add_subdirectory(engine/loaders)
add_subdirectory(engine/game)
add_subdirectory(engine/app)

if(WREEL_BUILD_PROBE)
    add_subdirectory(devices/probe)
    # Same switch as the probe: they are the two device tools and there is no
    # case for having one without the other.
    add_subdirectory(devices/diag)
endif()

# One condition per demo rather than one for all of them: skratch, metaballs and
# marchingcubes need gfx::gles2, coppers needs nothing beyond gfx::renderer. See
# WREEL_BUILD_SKRATCH in cmake/ProjectOptions.cmake.
if(WREEL_BUILD_SKRATCH)
    add_subdirectory(demos/visuals/skratch)
endif()

if(WREEL_BUILD_METABALLS)
    add_subdirectory(demos/visuals/metaballs)
endif()

if(WREEL_BUILD_MARCHINGCUBES)
    add_subdirectory(demos/visuals/marchingcubes)
endif()

if(WREEL_BUILD_DEMOS)
    add_subdirectory(demos/visuals/coppers)
    add_subdirectory(demos/games/sprites)
    add_subdirectory(demos/games/orchard)
endif()

if(WREEL_BUILD_TESTS)
    add_subdirectory(tests)
endif()

include(Packaging)
wreel_add_handheld_bundle()

wreel_install_package()

wreel_print_summary()
