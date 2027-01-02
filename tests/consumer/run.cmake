# Installs the build tree into a scratch prefix, then configures, builds and runs
# tests/consumer against it. Run by ctest as `find_package_consumer`:
#
#   cmake -DBUILD_DIR=<build> -DSOURCE_DIR=tests/consumer -DWORK_DIR=<scratch>
#         -DGENERATOR=<gen> -DBUILD_TYPE=<type> -DCXX_COMPILER=<c++>
#         -DCOMPONENTS=<a;b;...> -P run.cmake
#
# COMPONENTS is AGNUS_PACKAGE_COMPONENTS (cmake/Package.cmake): `development` and
# the components the pinned dependencies' install rules use. The `runtime`
# component, which is the executables and data/, is not installed, so the test
# needs the libraries built and nothing else.

foreach(_var BUILD_DIR SOURCE_DIR WORK_DIR GENERATOR BUILD_TYPE CXX_COMPILER
             COMPONENTS)
    if(NOT DEFINED ${_var})
        message(FATAL_ERROR "run.cmake: -D${_var}= is required")
    endif()
endforeach()

file(REMOVE_RECURSE "${WORK_DIR}")
set(prefix "${WORK_DIR}/prefix")
set(consumer_build "${WORK_DIR}/build")

function(_run description)
    execute_process(COMMAND ${ARGN}
        RESULT_VARIABLE result
        OUTPUT_VARIABLE output
        ERROR_VARIABLE  output)
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "${description} failed (${result}):\n${output}")
    endif()
    message(STATUS "${description}: ok")
endfunction()

foreach(_component IN LISTS COMPONENTS)
    _run("install ${_component}" "${CMAKE_COMMAND}" --install "${BUILD_DIR}"
        --prefix "${prefix}" --component "${_component}")
endforeach()

_run("configure consumer" "${CMAKE_COMMAND}"
    -S "${SOURCE_DIR}" -B "${consumer_build}" -G "${GENERATOR}"
    "-DCMAKE_BUILD_TYPE=${BUILD_TYPE}"
    "-DCMAKE_CXX_COMPILER=${CXX_COMPILER}"
    "-DCMAKE_PREFIX_PATH=${prefix}")

_run("build consumer" "${CMAKE_COMMAND}" --build "${consumer_build}")

_run("run consumer" "${consumer_build}/consumer")
