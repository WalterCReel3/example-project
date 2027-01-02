# wreel::loaders — the asset parsers: animations, obj, sparrow and tmx.
#
# They are not util-only. Each one fills a gfx type (gfx::Mesh, gfx::Atlas,
# gfx::TileLayer, gfx::AnimationSet) that its header names, so wreel::loaders
# links wreel::gfx. Loading an image needs none of that — only SDL2 and
# SDL2_image — and lives in image/ as wreel::loaders_image.
#
# Every source builds on every target. obj.cc produces gfx::Mesh — plain data —
# and GPU residency is the renderer's job, which is why there is no GL gate and
# tests/test_obj.cc runs on the GPU-less targets.

set(WREEL_LOADERS_SOURCES
    animations.cc
    obj.cc
    sparrow.cc
    tmx.cc)

add_library(wreel_loaders STATIC ${WREEL_LOADERS_SOURCES})
add_library(wreel::loaders ALIAS wreel_loaders)

wreel_set_target_defaults(wreel_loaders)

target_include_directories(wreel_loaders PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")

# No parser header includes a util or posix header, and gfx exports util.
target_link_libraries(wreel_loaders PUBLIC wreel::gfx)

set_target_properties(wreel_loaders PROPERTIES
    OUTPUT_NAME wreel_loaders
    EXPORT_NAME loaders)

wreel_install_library(wreel_loaders)

add_subdirectory(image)
