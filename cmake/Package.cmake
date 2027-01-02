# Install and export of the engine libraries as the CMake package `agnus`.
#
#     find_package(agnus CONFIG REQUIRED)
#     target_link_libraries(app PRIVATE agnus::gfx agnus::loaders)
#
# Everything here belongs to the `development` install component: the headers
# under include/agnus/<module>/, the static libraries, and the package files
# under lib/cmake/agnus/. The `runtime` component, which the handheld bundles
# stage from, is not touched.
#
# The dependencies' own install rules are switched on by cmake/Dependencies.cmake
# when AGNUS_INSTALL_PACKAGE is ON, and searched for by
# cmake/agnusConfig.cmake.in, because the exported targets link them. Their
# install rules use components of their own, listed in AGNUS_PACKAGE_COMPONENTS,
# so a prefix a consumer can use is each of those installed in turn:
#
#     for c in development Unspecified Development devel Devel DEVEL library; do
#         cmake --install <build> --prefix P --component $c
#     done
#
# (or plain `cmake --install <build> --prefix P`, which adds `runtime`).

include_guard(GLOBAL)

include(GNUInstallDirs)
include(CMakePackageConfigHelpers)

set(AGNUS_INSTALL_CMAKEDIR "${CMAKE_INSTALL_LIBDIR}/cmake/agnus"
    CACHE STRING "Where agnusConfig.cmake is installed, relative to the prefix")

# The install components that together make a prefix find_package(agnus) works
# against: this project's, and the ones SDL2, SDL2_image/ttf/mixer, glm,
# nlohmann_json and pugixml put their development files in.
set(AGNUS_PACKAGE_COMPONENTS
    development Unspecified Development devel Devel DEVEL library)

# The dependencies' install rules are on, so a whole-project install (which is
# what CPack's TGZ runs) would now carry them. It is pinned to the `runtime`
# component the bundles and the desktop tarball are made of. CPack reads this
# when devices/packaging/Packaging.cmake includes CPack, which is after
# this file.
if(AGNUS_INSTALL_PACKAGE)
    set(CPACK_INSTALL_CMAKE_PROJECTS
        "${CMAKE_BINARY_DIR};${PROJECT_NAME};runtime;/")
endif()

# Installs <target> and its public headers into the agnus export set. Called by
# each engine module after its target is defined; a no-op when the package is
# off. The headers are the module's include/ directory, whose layout is already
# agnus/<module>/..., so the installed tree mirrors the source tree.
function(agnus_install_library target)
    if(NOT AGNUS_INSTALL_PACKAGE)
        return()
    endif()

    install(TARGETS ${target}
            EXPORT agnusTargets
            ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}"
                    COMPONENT development)
    # The gles2 headers declare what only a AGNUS_ENABLE_GLES2 build defines, so
    # they are left out of a build without it.
    set(excluded)
    if(NOT AGNUS_ENABLE_GLES2)
        set(excluded PATTERN "gles2" EXCLUDE)
    endif()
    install(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/include/"
            DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}"
            COMPONENT development
            ${excluded})
endfunction()

# Writes and installs the export file and the package's config and version
# files. Called once, after every module has been added.
function(agnus_install_package)
    if(NOT AGNUS_INSTALL_PACKAGE)
        return()
    endif()

    # agnus::options is the one interface target the libraries link PUBLIC, and
    # it carries real requirements: C++17, stdc++fs on old GCC and
    # -static-libstdc++. It also carries the AGNUS_DEBUG / NDEBUG definitions,
    # which no header reads.
    install(TARGETS agnus_options
            EXPORT agnusTargets
            COMPONENT development)

    install(EXPORT agnusTargets
            NAMESPACE agnus::
            DESTINATION "${AGNUS_INSTALL_CMAKEDIR}"
            COMPONENT development)

    set(config_in  "${PROJECT_SOURCE_DIR}/cmake/agnusConfig.cmake.in")
    set(config_out "${PROJECT_BINARY_DIR}/agnusConfig.cmake")
    set(version_out "${PROJECT_BINARY_DIR}/agnusConfigVersion.cmake")

    # The oldest release each dependency may be found at: the one pinned in
    # cmake/Dependencies.cmake, without its tag prefix.
    foreach(dep IN ITEMS SDL2 SDL2_IMAGE SDL2_TTF SDL2_MIXER GLM JSON PUGIXML)
        string(REGEX REPLACE "^(release-|v)" "" AGNUS_PACKAGE_MIN_${dep}
               "${AGNUS_PIN_${dep}}")
    endforeach()

    configure_package_config_file("${config_in}" "${config_out}"
        INSTALL_DESTINATION "${AGNUS_INSTALL_CMAKEDIR}")

    write_basic_package_version_file("${version_out}"
        VERSION "${PROJECT_VERSION}"
        COMPATIBILITY SameMinorVersion)  # major is 0: a minor bump may break

    install(FILES "${config_out}" "${version_out}"
            DESTINATION "${AGNUS_INSTALL_CMAKEDIR}"
            COMPONENT development)
endfunction()
