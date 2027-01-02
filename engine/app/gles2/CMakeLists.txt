# wreel::app_gles2 — what the GLES2 shader demos share. Split from wreel::app
# because it needs wreel::audio and gfx::gles2; only configured under
# WREEL_ENABLE_GLES2.

add_library(wreel_app_gles2 STATIC
    options.cc
    shader_demo.cc)
add_library(wreel::app_gles2 ALIAS wreel_app_gles2)

wreel_set_target_defaults(wreel_app_gles2)

target_include_directories(wreel_app_gles2 PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")

# PUBLIC: the headers name gfx::gles2, audio::Music and rig::Pad members.
target_link_libraries(wreel_app_gles2
    PUBLIC  wreel::app
            wreel::gfx
            wreel::audio)

set_target_properties(wreel_app_gles2 PROPERTIES
    OUTPUT_NAME wreel_app_gles2
    EXPORT_NAME app_gles2)

wreel_install_library(wreel_app_gles2)
