# wreel::app — the scaffolding a demo's main() repeats: command-line values, the log
# session, the exception guard, frame and tile figures, the event pump, and the
# renderer-driver, render-to-file and sheet-upload helpers for programs built on
# wreel::gfx's SDL_Renderer context.
#
# Does NOT: a demo's usage text, which is per-demo, or anything that needs
# gfx::gles2 or wreel::audio. This module links neither, so it builds on every
# target including miyoomini; the harness for the GLES2 demos is a separate
# library that links this one.

add_library(wreel_app STATIC
    cli.cc
    frame_stats.cc
    log.cc
    sheet.cc)
add_library(wreel::app ALIAS wreel_app)

wreel_set_target_defaults(wreel_app)

target_include_directories(wreel_app PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")

# PUBLIC: the headers name rig::FrameClock, rig::Pad, gfx::renderer::Driver and
# gfx::renderer::Texture in their signatures. loaders_image is sheet.cc's alone.
target_link_libraries(wreel_app
    PUBLIC  wreel::rig
            wreel::gfx
            wreel::util
    PRIVATE wreel::loaders_image)

set_target_properties(wreel_app PROPERTIES
    OUTPUT_NAME wreel_app
    EXPORT_NAME app)

wreel_install_library(wreel_app)

if(WREEL_ENABLE_GLES2)
    add_subdirectory(gles2)
endif()
