# marchingcubes — a surface extracted on the CPU from moving metaballs, drawn
# through gfx::gles2 with a tracker module playing. Desktop only, for the reason
# skratch and metaballs are: it needs gfx::gles2, so cmake/ProjectOptions.cmake
# leaves AGNUS_BUILD_MARCHINGCUBES off on a target with no GPU and the Miyoo
# Mini never configures this directory at all.
#
# The window, labels, music and command line are agnus::app_gles2's; main.cc is
# the camera, the extraction and the frame.
#
# mc.cc and shaders.cc are separate files so that tests/CMakeLists.txt can
# compile the same extraction code and shader text into test_marchingcubes; the
# demo is an executable and its sources are not a library, the same arrangement
# test_bars has with coppers (demos/visuals/coppers/tests/). That tests/
# directory is this demo's own.
#
# No AGNUS_BUNDLE_ASSETS: that property fills a *handheld* firmware bundle, and
# this is not built for any. The desktop install carries all of data/.

add_executable(marchingcubes
    main.cc
    mc.cc
    shaders.cc)

agnus_set_target_defaults(marchingcubes)

target_link_libraries(marchingcubes PRIVATE
    agnus::app_gles2
    agnus::gfx
    agnus::util)

set_target_properties(marchingcubes PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${AGNUS_RUNTIME_OUTPUT_DIRECTORY}")

install(TARGETS marchingcubes
        RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}"
        COMPONENT runtime)

if(AGNUS_BUILD_TESTS)
    add_subdirectory(tests)
endif()
