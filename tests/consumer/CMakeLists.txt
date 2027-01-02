# A consumer of the installed agnus package, configured by
# tests/consumer/run.cmake against a temporary prefix. It is not part of the
# project's own build.

cmake_minimum_required(VERSION 3.21)
project(agnus_consumer LANGUAGES CXX)

find_package(agnus CONFIG REQUIRED)

# The host's package search paths are left on, because the installed SDL2_image
# config looks for the system libjpeg. A dependency the install had dropped could
# then be satisfied by a host copy (libglm-dev puts one in /usr/share/cmake/glm),
# so each must have been found inside the prefix.
foreach(dep IN ITEMS SDL2 SDL2_image SDL2_ttf SDL2_mixer glm nlohmann_json
                     pugixml)
    file(RELATIVE_PATH relative "${CMAKE_PREFIX_PATH}" "${${dep}_DIR}")
    if(NOT ${dep}_FOUND OR relative MATCHES "^\\.\\.")
        message(FATAL_ERROR
            "${dep} was found at '${${dep}_DIR}', not in the prefix "
            "'${CMAKE_PREFIX_PATH}'")
    endif()
endforeach()

add_executable(consumer main.cc)
target_link_libraries(consumer PRIVATE agnus::gfx agnus::loaders agnus::audio
                      agnus::app)
