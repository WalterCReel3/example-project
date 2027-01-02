# Anbernic RG35XX Plus/H/SP/2024, RG40XX, RG28XX — Allwinner H700
#
#   CPU  4x ARM Cortex-A53 @ 1.5GHz, aarch64
#   GPU  Mali-G31 MP2 (GLES 2.0 / 3.2)
#   OS   Knulli, muOS, ROCKNIX, Batocera, stock Anbernic firmware
#
# NOTE: the *original* RG35XX (2022/23) is a completely different machine —
# Anbernic lists it as a quad-core Cortex-A9 (armv7) with a PowerVR SGX544MP,
# and Knulli as an "Actions Semi 7039" on an Actions BSP 4.9 kernel — and is out
# of scope: a different SoC and userland, so this preset does not apply. This
# file is only for the H700 generation.
#
# See aarch64-handheld.cmake for the compile-check vs shippable distinction.
#
# The shippable build is the `h700-sysroot` preset: bullseye's own GCC 10 cross
# compiler against a Debian 11 arm64 sysroot (glibc 2.31), both of which
# devices/docker/h700.Dockerfile provides and scripts/h700-docker.sh runs.
# Debian 12's GCC 12 would drag glibc 2.35/2.36 references in with its static
# runtime. The preset sets AGNUS_SYSROOT_REQUIRED, which makes a missing sysroot
# or compiler an error instead of a quiet fall back to compile-check, and takes
# them from $AGNUS_H700_SYSROOT and $AGNUS_H700_TOOLCHAIN, which the image sets;
# there is no default outside it. The compile-check configuration keeps the
# host's GCC 12.
# See planning/2026-12-29-h700-handheld/ decisions 1 and 2.

set(AGNUS_TARGET_ID "h700")
set(AGNUS_SOC_TUNE  "cortex-a53")

string(CONCAT AGNUS_SYSROOT_HELP
    "The shippable build needs bullseye's GCC 10 and a Debian 11 arm64 sysroot, which devices/docker/h700.Dockerfile provides. From the worktree root:\n"
    "    scripts/h700-docker.sh\n"
    "builds that image and runs the h700-sysroot preset inside it, where AGNUS_H700_SYSROOT is / and AGNUS_H700_TOOLCHAIN is /usr/bin/aarch64-linux-gnu-.\n"
    "  To use a sysroot and compiler of your own, set AGNUS_H700_SYSROOT to the sysroot and AGNUS_H700_TOOLCHAIN to an absolute compiler prefix ending in 'aarch64-linux-gnu-'. With the h700 preset and -DAGNUS_SYSROOT=..., pass -DAGNUS_TOOLCHAIN_PREFIX=<that prefix> as well; the h700-sysroot preset does both.")

# No default for either, outside the image: a preset can read an environment
# variable but cannot say "or else this", and a path guessed here would be a
# sysroot nobody had checked.
if(AGNUS_SYSROOT_REQUIRED AND NOT AGNUS_SYSROOT)
    message(FATAL_ERROR
        "The h700-sysroot preset needs AGNUS_H700_SYSROOT, and it is not set.\n"
        "${AGNUS_SYSROOT_HELP}")
endif()

# Whenever a sysroot is in use, not only under AGNUS_SYSROOT_REQUIRED: a build
# given -DAGNUS_SYSROOT=... by hand is shippable too, and Debian 12's GCC 12 on
# PATH would build it into a bundle that does not load on glibc 2.31. The
# compiler is also checked after project(), in cmake/ProjectOptions.cmake.
if(AGNUS_SYSROOT)
    # Checked here, in words. Left to aarch64-handheld.cmake a missing compiler
    # is "cross compiler not found" with a hint to install Debian 12's GCC 12,
    # which is exactly the compiler this build must not use; and a relative
    # prefix such as 'aarch64-linux-gnu-' is looked up on PATH, where that GCC 12
    # is what it finds.
    if(NOT AGNUS_TOOLCHAIN_PREFIX)
        message(FATAL_ERROR
            "A shippable h700 build was asked for (AGNUS_SYSROOT='${AGNUS_SYSROOT}') "
            "but no compiler: AGNUS_TOOLCHAIN_PREFIX is empty, so it would fall "
            "back to the GCC 12 on PATH.\n${AGNUS_SYSROOT_HELP}")
    endif()
    if(NOT IS_ABSOLUTE "${AGNUS_TOOLCHAIN_PREFIX}")
        message(FATAL_ERROR
            "AGNUS_TOOLCHAIN_PREFIX='${AGNUS_TOOLCHAIN_PREFIX}' is not an "
            "absolute path: a shippable build looks for its compiler there and "
            "not on PATH, where Debian 12's GCC 12 would be found.\n"
            "${AGNUS_SYSROOT_HELP}")
    endif()
    if(NOT EXISTS "${AGNUS_TOOLCHAIN_PREFIX}gcc")
        message(FATAL_ERROR
            "AGNUS_TOOLCHAIN_PREFIX='${AGNUS_TOOLCHAIN_PREFIX}' has no "
            "'${AGNUS_TOOLCHAIN_PREFIX}gcc': the shippable build needs "
            "bullseye's GCC 10.\n${AGNUS_SYSROOT_HELP}")
    endif()
endif()

include("${CMAKE_CURRENT_LIST_DIR}/aarch64-handheld.cmake")

if(AGNUS_SYSROOT)
    # SDL2 built shared, with every video and audio backend dlopen()ed from the
    # firmware. See cmake/Dependencies.cmake. Only a sysroot build has headers
    # for the backends, so only it gets the full set; compile-check keeps
    # autodetecting against whatever the host happens to have.
    set(AGNUS_SDL2_DLOPEN_BACKENDS ON)
endif()
