# agnus::util — file I/O, logging, string tokenizing, JSON.
#
# The platform backend is selected at *compile time* rather than through virtual
# dispatch: util::File holds a FileImpl by value, and which FileImpl that is
# depends on which source file gets compiled. Zero overhead, no vtable.
# engine/util/include/agnus/util/file.hpp selects the matching header with the
# same condition.
#
# The original build globbed posix/*.cc and mswin/*.cc; listing sources
# explicitly means adding a file is a visible change rather than a silent one.

set(AGNUS_UTIL_SOURCES
    file.cc
    io.cc
    logging.cc
    xml.cc)

if(WIN32)
    list(APPEND AGNUS_UTIL_SOURCES mswin/fileimpl.cc)
else()
    list(APPEND AGNUS_UTIL_SOURCES posix/fileimpl.cc)
endif()

add_library(agnus_util STATIC ${AGNUS_UTIL_SOURCES})
add_library(agnus::util ALIAS agnus_util)

agnus_set_target_defaults(agnus_util)

target_include_directories(agnus_util PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")

# nlohmann/json is PUBLIC only until the util::json facade exists; once JSON
# access lives behind that facade this becomes PRIVATE and the vendor type stops
# appearing in module signatures. See docs/TARGETS.md § "Wrap it, don't spread it".
#
# pugixml is PRIVATE from the outset, which is what that comment is describing:
# engine/util/include/agnus/util/xml.hpp names no pugi:: type, so no consumer of
# agnus::util needs pugixml's headers or its include path.
target_link_libraries(agnus_util
    PUBLIC  agnus::posix
            nlohmann_json::nlohmann_json
    PRIVATE pugixml::pugixml)

set_target_properties(agnus_util PROPERTIES
    OUTPUT_NAME agnus_util
    EXPORT_NAME util)

agnus_install_library(agnus_util)
