# agnus::posix — errno translated into typed C++ exceptions.
#
# No dependencies beyond libc. This is the bottom of the stack.

add_library(agnus_posix STATIC
    errors.cc)
add_library(agnus::posix ALIAS agnus_posix)

agnus_set_target_defaults(agnus_posix)

target_include_directories(agnus_posix PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")

set_target_properties(agnus_posix PROPERTIES
    OUTPUT_NAME agnus_posix
    EXPORT_NAME posix)

agnus_install_library(agnus_posix)
