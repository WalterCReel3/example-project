# agnus::loaders — the asset parsers: animations, obj, sparrow and tmx.
#
# They are not util-only. Each one fills a gfx type (gfx::Mesh, gfx::Atlas,
# gfx::TileLayer, gfx::AnimationSet) that its header names, so agnus::loaders
# links agnus::gfx. Loading an image needs none of that — only SDL2 and
# SDL2_image — and lives in image/ as agnus::loaders_image.
#
# Every source builds on every target. obj.cc produces gfx::Mesh — plain data —
# and GPU residency is the renderer's job, which is why there is no GL gate and
# tests/test_obj.cc runs on the GPU-less targets.

set(AGNUS_LOADERS_SOURCES
    animations.cc
    obj.cc
    sparrow.cc
    tmx.cc)

add_library(agnus_loaders STATIC ${AGNUS_LOADERS_SOURCES})
add_library(agnus::loaders ALIAS agnus_loaders)

agnus_set_target_defaults(agnus_loaders)

target_include_directories(agnus_loaders PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")

# No parser header includes a util or posix header, and gfx exports util.
target_link_libraries(agnus_loaders PUBLIC agnus::gfx)

set_target_properties(agnus_loaders PROPERTIES
    OUTPUT_NAME agnus_loaders
    EXPORT_NAME loaders)

agnus_install_library(agnus_loaders)

add_subdirectory(image)
