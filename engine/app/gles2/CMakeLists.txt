# agnus::app_gles2 — what the GLES2 shader demos share. Split from agnus::app
# because it needs agnus::audio and gfx::gles2; only configured under
# AGNUS_ENABLE_GLES2.

add_library(agnus_app_gles2 STATIC
    options.cc
    shader_demo.cc)
add_library(agnus::app_gles2 ALIAS agnus_app_gles2)

agnus_set_target_defaults(agnus_app_gles2)

target_include_directories(agnus_app_gles2 PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")

# PUBLIC: the headers name gfx::gles2, audio::Music and rig::Pad members.
target_link_libraries(agnus_app_gles2
    PUBLIC  agnus::app
            agnus::gfx
            agnus::audio)

set_target_properties(agnus_app_gles2 PROPERTIES
    OUTPUT_NAME agnus_app_gles2
    EXPORT_NAME app_gles2)

agnus_install_library(agnus_app_gles2)
