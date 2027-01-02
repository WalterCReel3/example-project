# Shared base for the aarch64 handhelds (RK3326, H700).
#
# Not used directly — rk3326.cmake and h700.cmake set AGNUS_SOC_* and include
# this. Both run real Linux distributions (ArkOS, ROCKNIX, muOS, Batocera) with
# Mali GPUs, so they differ from the Miyoo Mini only in CPU tuning and sysroot.
#
# TWO MODES:
#
#   Debian cross-GCC (default) — COMPILE-CHECK ONLY.
#       Debian 12's aarch64-linux-gnu-g++ links against glibc 2.36. The
#       resulting binary will NOT load on any handheld:
#           ./game: /lib/libc.so.6: version `GLIBC_2.36' not found
#       Use it to catch -Werror and ABI breakage in seconds, never to ship.
#
#   Device sysroot — SHIPPABLE.
#       Point -DAGNUS_SYSROOT=/path/to/device/rootfs at a copy pulled off a
#       device image. Add -DAGNUS_USE_SYSTEM_SDL2=ON to link the firmware's SDL2.
#       -DAGNUS_SYSROOT=/ is the Debian multiarch layout, for a machine on which
#       the arm64 -dev packages are installed beside the host's own (the h700
#       Docker image, devices/docker/h700.Dockerfile): the arm64 files are told
#       apart from the host's by the aarch64-linux-gnu directory, not by a
#       prefix.
#
# See docs/TARGETS.md § 2 for how to check a device's actual glibc version.

set(CMAKE_SYSTEM_NAME      Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)

set(AGNUS_TARGET_IS_HANDHELD ON)

# Device capability, which is what this flag means and all it means. Both SoCs
# carry a Mali GPU exposing GLES 2.0 and above.
#
# cmake/Dependencies.cmake consumes this to decide whether SDL2 is built with
# GL/GLES/EGL at all, so it must not be used to say which of our renderers is
# ready — that is AGNUS_ENABLE_GLES2. Setting it from readiness is what left both
# Mali devices compiled as though they had no GPU, with SDL's GLES2 render driver
# compiled out and no diagnostic (D18).
set(AGNUS_TARGET_HAS_GPU ON)

if(NOT AGNUS_SOC_TUNE)
    message(FATAL_ERROR "AGNUS_SOC_TUNE must be set before including this file")
endif()

# ---------------------------------------------------------------------------
# Compiler selection
# ---------------------------------------------------------------------------

set(_agnus_triple "aarch64-linux-gnu")

if(AGNUS_TOOLCHAIN_PREFIX)
    set(_agnus_cc  "${AGNUS_TOOLCHAIN_PREFIX}gcc")
    set(_agnus_cxx "${AGNUS_TOOLCHAIN_PREFIX}g++")
else()
    set(_agnus_cc  "${_agnus_triple}-gcc")
    set(_agnus_cxx "${_agnus_triple}-g++")
endif()

find_program(_agnus_cc_path  "${_agnus_cc}")
find_program(_agnus_cxx_path "${_agnus_cxx}")

if(NOT _agnus_cc_path OR NOT _agnus_cxx_path)
    message(FATAL_ERROR
        "aarch64 cross compiler not found ('${_agnus_cc}').\n"
        "  Install it:  sudo apt install crossbuild-essential-arm64\n"
        "  or point at another toolchain with\n"
        "  -DAGNUS_TOOLCHAIN_PREFIX=/path/to/aarch64-linux-gnu-")
endif()

set(CMAKE_C_COMPILER   "${_agnus_cc_path}")
set(CMAKE_CXX_COMPILER "${_agnus_cxx_path}")

# ---------------------------------------------------------------------------
# Sysroot
# ---------------------------------------------------------------------------

# The compile-check-only warning is raised once from ProjectOptions.cmake rather
# than here: toolchain files are re-included for every try_compile, so warning
# here prints it four or more times per configure.
if(AGNUS_SYSROOT)
    get_filename_component(AGNUS_SYSROOT "${AGNUS_SYSROOT}" ABSOLUTE)

    # A path that does not hold C headers fails here, in words, rather than as
    # "compiler is broken" from the first try_compile. Debian's own cross root
    # (/usr/aarch64-linux-gnu) keeps its headers in include/ and is not a
    # --sysroot the compiler can use; it is the compile-check mode's job.
    if(NOT EXISTS "${AGNUS_SYSROOT}/usr/include/stdio.h")
        message(FATAL_ERROR
            "AGNUS_SYSROOT='${AGNUS_SYSROOT}' is not a sysroot: it has no "
            "usr/include/stdio.h.\n${AGNUS_SYSROOT_HELP}")
    endif()

    set(CMAKE_SYSROOT        "${AGNUS_SYSROOT}")
    set(CMAKE_FIND_ROOT_PATH "${AGNUS_SYSROOT}")
    set(AGNUS_BUILD_IS_SHIPPABLE ON)

    # What goes in front of /usr/... to name a file in the sysroot. Empty for
    # the root directory, so that "/" does not become "//usr/...", and so that
    # pkg-config below is not asked to prefix every path with a slash.
    if(AGNUS_SYSROOT STREQUAL "/")
        set(_agnus_sysroot_prefix "")
    else()
        set(_agnus_sysroot_prefix "${AGNUS_SYSROOT}")
    endif()

    # This file is read again for every try_compile, without the cache, so
    # these are not set there unless carried over: AGNUS_SYSROOT would be empty
    # and the re-read would take the compile-check branch below, and an empty
    # AGNUS_TOOLCHAIN_PREFIX would make it look for Debian's GCC 12 on PATH and
    # fail where that is not installed. (CMake itself carries CMAKE_SYSROOT.)
    list(APPEND CMAKE_TRY_COMPILE_PLATFORM_VARIABLES
        AGNUS_SYSROOT AGNUS_TOOLCHAIN_PREFIX)

    # pkg-config must see the sysroot and nothing else. Left alone it reads the
    # HOST's .pc files and the host's -I/-L, which put x86 headers into an
    # aarch64 configure (SDL's KMSDRM came out ON from host headers while ALSA
    # and libudev came out OFF for want of arm64 libraries). LIBDIR, not PATH:
    # PATH is searched in addition to the built-in directories, LIBDIR replaces
    # them. SYSROOT_DIR prefixes every -I and -L the .pc files print.
    #
    # Set in the environment because that is the only channel pkg-config has,
    # and it holds for SDL2's own configure: FindPkgConfig runs pkg-config from
    # the configuring process, and SDL2 is built in-tree by add_subdirectory
    # through FetchContent, so it inherits this process's environment.
    #
    # With AGNUS_SYSROOT=/ there is no prefix to add, and PKG_CONFIG_SYSROOT_DIR
    # is left unset: pkg-config prints "-I/usr/include/libdrm" either way. What
    # keeps the host's x86 files out is then the multiarch directory alone, and
    # LIBDIR holds the aarch64 one: the amd64 .pc files live in
    # /usr/lib/x86_64-linux-gnu/pkgconfig and are never named here.
    set(ENV{PKG_CONFIG_LIBDIR}
        "${_agnus_sysroot_prefix}/usr/lib/aarch64-linux-gnu/pkgconfig:${_agnus_sysroot_prefix}/usr/lib/pkgconfig:${_agnus_sysroot_prefix}/usr/lib64/pkgconfig:${_agnus_sysroot_prefix}/usr/share/pkgconfig")
    if(_agnus_sysroot_prefix)
        set(ENV{PKG_CONFIG_SYSROOT_DIR} "${_agnus_sysroot_prefix}")
    else()
        unset(ENV{PKG_CONFIG_SYSROOT_DIR})
    endif()
    unset(ENV{PKG_CONFIG_PATH})

    # Everything found comes from the sysroot or is not found. BOTH, as
    # compile-check mode has it, falls back to the host's /usr, which is the
    # same leak by another route. (With AGNUS_SYSROOT=/ the root is the host's
    # own /usr, so ONLY confines nothing by path; what is searched is
    # <root>/usr/lib/<CMAKE_LIBRARY_ARCHITECTURE>, which is the aarch64 one
    # because the compiler is the aarch64 cross compiler.)
    set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
    set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
    set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
else()
    # Debian multiarch layout; no explicit sysroot needed to compile.
    set(AGNUS_BUILD_IS_SHIPPABLE OFF)

    set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY BOTH)
    set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE BOTH)
    set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)
endif()

# Programs run on the host whatever the sysroot is: wayland-scanner, pkg-config,
# the compiler itself.
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)

# ---------------------------------------------------------------------------
# Codegen
# ---------------------------------------------------------------------------

set(CMAKE_C_FLAGS_INIT   "-mcpu=${AGNUS_SOC_TUNE}")
set(CMAKE_CXX_FLAGS_INIT "-mcpu=${AGNUS_SOC_TUNE}")

# Handhelds are RAM- and storage-constrained; -Os over -O3.
set(CMAKE_C_FLAGS_RELEASE_INIT   "-Os -DNDEBUG")
set(CMAKE_CXX_FLAGS_RELEASE_INIT "-Os -DNDEBUG")

set(AGNUS_STATIC_CXX ON CACHE BOOL "" FORCE)

# ---------------------------------------------------------------------------
# Running cross-built tests
# ---------------------------------------------------------------------------

# qemu needs to be told where the *target's* dynamic loader lives. Without it,
# running a cross-built binary on an x86_64 host fails with:
#
#   qemu-aarch64-static: Could not open '/lib/ld-linux-aarch64.so.1'
#
# because that path only exists on the target. Debian's cross toolchain ships a
# sysroot at /usr/aarch64-linux-gnu containing the loader; a device sysroot has
# its own, and so does a multiarch root: libc6:arm64 puts it at
# /lib/ld-linux-aarch64.so.1, which is what -L / finds. Passed as -L rather than
# QEMU_LD_PREFIX so it travels with the emulator command instead of depending on
# the environment ctest happens to run in.
find_program(_agnus_qemu_aarch64 qemu-aarch64-static qemu-aarch64)
if(_agnus_qemu_aarch64)
    set(AGNUS_TEST_EMULATOR "${_agnus_qemu_aarch64}")
    if(CMAKE_SYSROOT)
        list(APPEND AGNUS_TEST_EMULATOR -L "${CMAKE_SYSROOT}")
    elseif(EXISTS "/usr/${_agnus_triple}/lib")
        list(APPEND AGNUS_TEST_EMULATOR -L "/usr/${_agnus_triple}")
    endif()
endif()
