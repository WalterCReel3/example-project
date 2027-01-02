# agnus::gfx — windowing and rendering.
#
# The renderers are additive, not alternatives:
#
#   renderer/   SDL_Renderer. Built ALWAYS, on every target. Draws the game.
#               Its driver is software on the Miyoo Mini and opengles2 on Mali,
#               which is why it is not named after either.
#   gles2/      our own GL context, for shaders and 3D. AGNUS_ENABLE_GLES2,
#               defaulted from device capability. Never on the Miyoo Mini.
# A window is driven by one renderer or the other; both being compiled is what
# lets one build contain a 2D game executable and a shader demo.
#
# The 2016 fixed-function backend used to be a third option here. It is gone:
# skratch, its only consumer, now renders through gles2, and GLEW and GLU went
# with it.
#
# See planning/2026-07-26-gfx-renderer-and-gles2/ and
# docs/TARGETS.md § "Graphics renderers".

set(AGNUS_GFX_SOURCES
    animation.cc
    atlas.cc
    tilemap.cc
    system.cc
    renderer/context.cc
    renderer/layer.cc
    renderer/texture.cc)

if(AGNUS_ENABLE_GLES2)
    list(APPEND AGNUS_GFX_SOURCES
        gles2/api.cc
        gles2/context.cc
        gles2/program.cc
        gles2/mesh_buffer.cc
        gles2/sprite_renderer.cc
        gles2/texture.cc
        gles2/triangle_stream.cc)
endif()

add_library(agnus_gfx STATIC ${AGNUS_GFX_SOURCES})
add_library(agnus::gfx ALIAS agnus_gfx)

agnus_set_target_defaults(agnus_gfx)

target_include_directories(agnus_gfx PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")

# glm is PUBLIC, unlike pugixml under agnus_util:
# engine/gfx/include/agnus/gfx/types.hpp names glm::vec3 in gfx::Mesh, so every
# consumer of a Mesh needs the headers. That is the deliberate exception to
# "wrap it, don't spread it" recorded in docs/TARGETS.md — a maths vector is a
# value type, not a subsystem.
target_link_libraries(agnus_gfx
    PUBLIC  agnus::util
            glm::glm
            ${AGNUS_SDL2_TARGET}
            ${AGNUS_SDL2_TTF_TARGET}
            ${AGNUS_SDL2_IMAGE_TARGET})

# Let headers, sources and agnus-probe report which renderers are present. These
# say "compiled in", not "in use" — the choice is per-window now, not per-build.
target_compile_definitions(agnus_gfx PUBLIC
    AGNUS_GFX_RENDERER=1)

# No GL library is linked, deliberately. gfx/gles2/api.cc resolves every entry
# point with SDL_GL_GetProcAddress, so nothing here gains a libGLESv2 soname
# dependency. Three reasons, in engine/gfx/include/agnus/gfx/gles2/api.hpp: a
# DT_NEEDED on GLESv2 would stop a 2D-only binary starting on a device with no
# GLES blob, since both renderers live in this one library; handheld firmwares
# put their vendor blobs where only SDL_GL_LoadLibrary knows to look; and
# Debian's aarch64 sysroot has no libGLESv2.so at all, so linking would break
# the cross compile-check that is the only verification available before
# hardware.
if(AGNUS_ENABLE_GLES2)
    target_compile_definitions(agnus_gfx PUBLIC AGNUS_GFX_GLES2=1)
endif()

set_target_properties(agnus_gfx PROPERTIES
    OUTPUT_NAME agnus_gfx
    EXPORT_NAME gfx)

agnus_install_library(agnus_gfx)
