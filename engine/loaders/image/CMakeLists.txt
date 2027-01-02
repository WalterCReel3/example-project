# agnus::loaders_image — load_image(): a file to an ABGR8888 SDL_Surface.
#
# Separate from agnus::loaders because it needs SDL2 and SDL2_image and nothing
# from gfx, so a consumer that only loads images (coppers' glyph sheet) does not
# link the parsers or the data model they fill.

add_library(agnus_loaders_image STATIC image.cc)
add_library(agnus::loaders_image ALIAS agnus_loaders_image)

agnus_set_target_defaults(agnus_loaders_image)

target_include_directories(agnus_loaders_image PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")

# SDL2 is PUBLIC because load_image returns an SDL_Surface* the caller frees with
# SDL_FreeSurface. SDL2_image and util (image.cc logs) are implementation
# details.
target_link_libraries(agnus_loaders_image
    PUBLIC  ${AGNUS_SDL2_TARGET}
    PRIVATE ${AGNUS_SDL2_IMAGE_TARGET}
            agnus::util)

set_target_properties(agnus_loaders_image PROPERTIES
    OUTPUT_NAME agnus_loaders_image
    EXPORT_NAME loaders_image)

agnus_install_library(agnus_loaders_image)
