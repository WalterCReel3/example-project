# libapp_gles2 — the scaffolding the GLES2 shader demos share.
#
# metaballs and marchingcubes are one program twice: the same window, shader
# table, label text, tracker module and command line around a different frame.
# ShaderDemo<> owns all of that and leaves the frame to the demo.
#
# Split from libapp because it needs wreel::audio and gfx::gles2, which the
# 2D harness never links. Only configured when WREEL_ENABLE_GLES2 is on (see
# engine/app/CMakeLists.txt), so a renderer-only target never compiles it.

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
    OUTPUT_NAME app_gles2
    EXPORT_NAME app_gles2)
