# metaballs — a full-screen fragment-shader demo on gfx::gles2, with a tracker
# module playing. Desktop only, for the reason skratch is: it needs gfx::gles2,
# so cmake/ProjectOptions.cmake leaves WREEL_BUILD_METABALLS off on a target
# with no GPU and the Miyoo Mini never configures this directory at all.
#
# The window, labels, music and command line are wreel::app_gles2's; main.cc is
# the ball paths and the frame.
#
# shaders.cc is a separate file so that tests/CMakeLists.txt can compile the
# same shader text into test_metaballs; the demo is an executable and its
# sources are not a library, the same arrangement test_bars has with coppers.
# That tests/ directory is this demo's own.
#
# No WREEL_BUNDLE_ASSETS: that property fills a *handheld* firmware bundle, and
# this is not built for any. The desktop install carries all of data/.

add_executable(metaballs
    main.cc
    shaders.cc)

wreel_set_target_defaults(metaballs)

target_link_libraries(metaballs PRIVATE
    wreel::app_gles2
    wreel::gfx
    wreel::util)

set_target_properties(metaballs PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${WREEL_RUNTIME_OUTPUT_DIRECTORY}")

install(TARGETS metaballs
        RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}"
        COMPONENT runtime)

if(WREEL_BUILD_TESTS)
    add_subdirectory(tests)
endif()
