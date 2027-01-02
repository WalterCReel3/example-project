# Install and export of the engine libraries as the CMake package `wreel`.
#
#     find_package(wreel CONFIG REQUIRED)
#     target_link_libraries(app PRIVATE wreel::gfx wreel::loaders)
#
# Everything here belongs to the `development` install component: the headers
# under include/wreel/<module>/, the static libraries, and the package files
# under lib/cmake/wreel/. The `runtime` component, which the handheld bundles
# stage from, is not touched.
#
# The dependencies' own install rules are switched on by cmake/Dependencies.cmake
# when WREEL_INSTALL_PACKAGE is ON, and searched for by
# cmake/wreelConfig.cmake.in, because the exported targets link them. Their
# install rules use components of their own, listed in WREEL_PACKAGE_COMPONENTS,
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

set(WREEL_INSTALL_CMAKEDIR "${CMAKE_INSTALL_LIBDIR}/cmake/wreel"
    CACHE STRING "Where wreelConfig.cmake is installed, relative to the prefix")

# The install components that together make a prefix find_package(wreel) works
# against: this project's, and the ones SDL2, SDL2_image/ttf/mixer, glm,
# nlohmann_json and pugixml put their development files in.
set(WREEL_PACKAGE_COMPONENTS
    development Unspecified Development devel Devel DEVEL library)

# The dependencies' install rules are on, so a whole-project install (which is
# what CPack's TGZ runs) would now carry them. It is pinned to the `runtime`
# component the bundles and the desktop tarball are made of. CPack reads this
# when devices/packaging/Packaging.cmake includes CPack, which is after
# this file.
if(WREEL_INSTALL_PACKAGE)
    set(CPACK_INSTALL_CMAKE_PROJECTS
        "${CMAKE_BINARY_DIR};${PROJECT_NAME};runtime;/")
endif()

# Installs <target> and its public headers into the wreel export set. Called by
# each engine module after its target is defined; a no-op when the package is
# off. The headers are the module's include/ directory, whose layout is already
# wreel/<module>/..., so the installed tree mirrors the source tree.
function(wreel_install_library target)
    if(NOT WREEL_INSTALL_PACKAGE)
        return()
    endif()

    install(TARGETS ${target}
            EXPORT wreelTargets
            ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}"
                    COMPONENT development)
    # The gles2 headers declare what only a WREEL_ENABLE_GLES2 build defines, so
    # they are left out of a build without it.
    set(excluded)
    if(NOT WREEL_ENABLE_GLES2)
        set(excluded PATTERN "gles2" EXCLUDE)
    endif()
    install(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/include/"
            DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}"
            COMPONENT development
            ${excluded})
endfunction()

# Writes and installs the export file and the package's config and version
# files. Called once, after every module has been added.
function(wreel_install_package)
    if(NOT WREEL_INSTALL_PACKAGE)
        return()
    endif()

    # wreel::options is the one interface target the libraries link PUBLIC, and
    # it carries real requirements: C++17, stdc++fs on old GCC and
    # -static-libstdc++. It also carries the WREEL_DEBUG / NDEBUG definitions,
    # which no header reads.
    install(TARGETS wreel_options
            EXPORT wreelTargets
            COMPONENT development)

    install(EXPORT wreelTargets
            NAMESPACE wreel::
            DESTINATION "${WREEL_INSTALL_CMAKEDIR}"
            COMPONENT development)

    set(config_in  "${PROJECT_SOURCE_DIR}/cmake/wreelConfig.cmake.in")
    set(config_out "${PROJECT_BINARY_DIR}/wreelConfig.cmake")
    set(version_out "${PROJECT_BINARY_DIR}/wreelConfigVersion.cmake")

    # The oldest release each dependency may be found at: the one pinned in
    # cmake/Dependencies.cmake, without its tag prefix.
    foreach(dep IN ITEMS SDL2 SDL2_IMAGE SDL2_TTF SDL2_MIXER GLM JSON PUGIXML)
        string(REGEX REPLACE "^(release-|v)" "" WREEL_PACKAGE_MIN_${dep}
               "${WREEL_PIN_${dep}}")
    endforeach()

    configure_package_config_file("${config_in}" "${config_out}"
        INSTALL_DESTINATION "${WREEL_INSTALL_CMAKEDIR}")

    write_basic_package_version_file("${version_out}"
        VERSION "${PROJECT_VERSION}"
        COMPATIBILITY SameMinorVersion)  # major is 0: a minor bump may break

    install(FILES "${config_out}" "${version_out}"
            DESTINATION "${WREEL_INSTALL_CMAKEDIR}"
            COMPONENT development)
endfunction()
