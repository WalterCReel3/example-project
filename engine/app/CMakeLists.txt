# libapp — the scaffolding a demo's main() repeats.
#
# Every demo parses a handful of options the same way, opens a log under its
# preference directory, runs its body inside a try block that turns an exception
# into exit status 1, and reports frame figures in the same words. Those pieces
# collect here so each demo's main() carries only what is particular to it.
#
# THE CHARTER. Belongs here: command-line value parsing, the log session, the
# exception guard, frame and tile figures, the event-pump shape, and the
# renderer-driver and render-to-file helpers for programs built on
# wreel::gfx's SDL_Renderer context. Does NOT: a demo's usage text, which is
# per-demo, and anything that needs gfx::gles2 or wreel::audio. This module
# links neither, so it builds on every target including miyoomini; a harness
# for the GLES2 demos is a separate library that links this one.
#
# Dependencies run one way, as everywhere else: app -> gfx, rig -> util -> posix.

add_library(wreel_app STATIC
    cli.cc
    frame_stats.cc
    guard.cc
    log.cc)
add_library(wreel::app ALIAS wreel_app)

wreel_set_target_defaults(wreel_app)

target_include_directories(wreel_app PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")

# PUBLIC throughout: the headers name rig::FrameClock, rig::Pad and
# gfx::renderer::Driver in their signatures.
target_link_libraries(wreel_app
    PUBLIC  wreel::rig
            wreel::gfx
            wreel::util)

set_target_properties(wreel_app PROPERTIES
    OUTPUT_NAME app
    EXPORT_NAME app)

if(WREEL_ENABLE_GLES2)
    add_subdirectory(gles2)
endif()
