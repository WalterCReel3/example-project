# agnus::app — the scaffolding a demo's main() repeats: command-line values, the log
# session, the exception guard, frame and tile figures, the event pump, and the
# renderer-driver, render-to-file and sheet-upload helpers for programs built on
# agnus::gfx's SDL_Renderer context.
#
# Does NOT: a demo's usage text, which is per-demo, or anything that needs
# gfx::gles2 or agnus::audio. This module links neither, so it builds on every
# target including miyoomini; the harness for the GLES2 demos is a separate
# library that links this one.

add_library(agnus_app STATIC
    cli.cc
    frame_stats.cc
    log.cc
    sheet.cc)
add_library(agnus::app ALIAS agnus_app)

agnus_set_target_defaults(agnus_app)

target_include_directories(agnus_app PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")

# PUBLIC: the headers name rig::FrameClock, rig::Pad, gfx::renderer::Driver and
# gfx::renderer::Texture in their signatures. loaders_image is sheet.cc's alone.
target_link_libraries(agnus_app
    PUBLIC  agnus::rig
            agnus::gfx
            agnus::util
    PRIVATE agnus::loaders_image)

set_target_properties(agnus_app PROPERTIES
    OUTPUT_NAME agnus_app
    EXPORT_NAME app)

agnus_install_library(agnus_app)

if(AGNUS_ENABLE_GLES2)
    add_subdirectory(gles2)
endif()
