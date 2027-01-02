# Project-wide options and the interface targets that carry them.
#
# Everything here is expressed as INTERFACE targets rather than global
# CMAKE_CXX_FLAGS mutation, so that vendored dependency sources (SDL2 et al.)
# never inherit our warning settings.

include_guard(GLOBAL)

# ---------------------------------------------------------------------------
# Options
# ---------------------------------------------------------------------------

# Renderers are capabilities, not alternatives.
#
# WREEL_GFX_BACKEND used to select one of two mutually exclusive implementations
# of one interface, which was the right model while both were ways to put pixels
# on the same screen. It is retired: gfx::renderer (SDL_Renderer) runs on every
# target and draws the game, gfx::gles2 runs where there is a GPU and draws what a
# shader can express, and a build wants both compiled with each executable
# choosing. See planning/2026-07-26-gfx-renderer-and-gles2/ decision 1.
#
# gfx::renderer has no option: there is nothing to gate, it works everywhere.
#
# WREEL_ENABLE_GLES2 follows device capability: empty means "whatever
# WREEL_TARGET_HAS_GPU says", resolved in the validation block below once the
# toolchain file has been read. Set it explicitly to override.
#
# A string with an empty default rather than an option(), because option() would
# create the cache entry immediately and there would be no way to tell "the user
# said OFF" from "nobody said anything".
# Keep this docstring SHORT. CMake wraps a long help string across two `//` lines
# when it writes the cache and then fails to parse its own file on the next
# configure, reporting an empty "Offending entry".
set(WREEL_ENABLE_GLES2 "" CACHE STRING "gfx::gles2: ON, OFF, or empty=auto")

option(WREEL_BUILD_TESTS  "Build the doctest suite"              ON)
option(WREEL_BUILD_DEMOS  "Build the demo applications"          ON)
option(WREEL_BUILD_PROBE  "Build the wreel-probe device tool"    ON)
# Installs the engine libraries, their headers and a CMake package
# (find_package(wreel CONFIG)) in the `development` install component, and turns
# on the install rules of the pinned dependencies the package's targets link, so
# that a prefix holds everything a consumer needs. Off on handhelds: nothing
# there consumes the engine as a library, and their SDL2 is a customised build
# whose install rules have never been exercised.
if(WREEL_TARGET_IS_HANDHELD)
    set(_wreel_install_package_default OFF)
else()
    set(_wreel_install_package_default ON)
endif()
option(WREEL_INSTALL_PACKAGE
       "Install the engine as a CMake package (development component)"
       ${_wreel_install_package_default})

option(WREEL_USE_SYSTEM_SDL2
       "Link the sysroot's SDL2 instead of building a pinned copy" OFF)

# The Miyoo Mini's SDL2, built from the pinned upstream with the SSD202D drivers
# grafted in. Defaulted ON by cmake/toolchains/miyoomini.cmake and meaningless
# elsewhere -- no other target has an MI SDK to compile against.
#
# It replaces WREEL_USE_SYSTEM_SDL2 on that target rather than joining it. The
# system path meant "a prefix somebody assembled by hand, holding headers of
# unrecorded provenance and a prebuilt we did not build"; this one is pinned,
# reproducible and emits its own headers. WREEL_USE_SYSTEM_SDL2 stays as the
# escape hatch for a device whose firmware SDL2 genuinely cannot be replaced.
option(WREEL_MINI_SDL2
       "Build SDL2 with the Miyoo Mini (SSD202D) drivers grafted in" OFF)

# How SDL2 itself is linked. STATIC on four targets and SHARED on miyoomini, and
# those are not the same kind of decision:
#
#   STATIC is a PREFERENCE. One binary is easier to put in a Steam depot or on an
#   SD card, and it keeps us off whatever library set a firmware happens to ship
#   while we hold a glibc floor. The 2016 tree took it for granted; today it is a
#   default we choose, and any target can be built the other way for an
#   experiment.
#
#   SHARED on miyoomini is an OBLIGATION. The SSD202D drivers grafted into that
#   build carry steward-fu's LGPL-2.1 header, and the licence requires that a
#   user can relink against a modified copy. Dynamic linking is how that is met
#   without shipping object files with every release. It does not relax because
#   packaging tooling improves.
#
# The SDL2 satellites are a separate axis and stay static everywhere: SDL2_image,
# SDL2_ttf and SDL2_mixer are all zlib-licensed and consume the SDL2 API rather
# than the display. See docs/TARGETS.md § Pinned dependencies.
set(WREEL_SDL2_LINKAGE "STATIC" CACHE STRING "How SDL2 is linked: STATIC or SHARED")
set_property(CACHE WREEL_SDL2_LINKAGE PROPERTY STRINGS STATIC SHARED)

# ON since 2026-07-26. It was off for as long as the 2016 fixed-function sources
# were in the tree: they carried 167 warnings, 30 of which survived to the end and
# every one of which was in a file the renderer rework deleted or rewrote. With
# gl_legacy gone the tree is clean, so the gate is on for everyone rather than
# maintained as a per-target allowlist.
#
# Turning this on is what makes the warning set worth having. -Wunused-parameter
# had been pointing at D14 -- posix::FileImpl::seek discarding its offset -- in
# build output nobody read.
option(WREEL_WERROR "Treat warnings as errors" ON)

option(WREEL_STATIC_CXX
       "Static-link libstdc++/libgcc (recommended for device builds)" OFF)

# ---------------------------------------------------------------------------
# Audio
# ---------------------------------------------------------------------------
#
# Audio is a base requirement: wreel::audio is always built and every target gets
# it. What varies is the codec set and the mixer profile, and it is worth being
# precise about which of those costs what:
#
#   WREEL_AUDIO_CODECS  affects BINARY SIZE. SDL2_mixer dispatches on file type
#                       at load time, so a decoder that never sees a matching
#                       file never runs. Compiling in FLAC costs bytes on disk,
#                       not cycles per frame.
#
#   The mixer profile    affects PER-FRAME CPU. Sample rate, channel count, voice
#                       count and buffer size determine how much mixing work
#                       happens in every audio callback, whatever is playing.
#
# So "support a FLAC-capable audio player without slowing the game down" is
# satisfied by codec tier 'full' plus a modest mixer profile — the two are
# independent.

set(WREEL_AUDIO_CODEC_VALUES minimal standard full)
set(WREEL_AUDIO_CODECS "" CACHE STRING
    "Audio codec tier: ${WREEL_AUDIO_CODEC_VALUES}")
set_property(CACHE WREEL_AUDIO_CODECS PROPERTY STRINGS ${WREEL_AUDIO_CODEC_VALUES})

# Handhelds default to 'standard' to keep binaries small; desktop and Steam get
# 'full'. Either can be overridden freely — 'full' adds no external dependency,
# so a handheld audio-player build is a one-flag change.
if(NOT WREEL_AUDIO_CODECS)
    if(WREEL_TARGET_IS_HANDHELD)
        set(WREEL_AUDIO_CODECS "standard" CACHE STRING "" FORCE)
    else()
        set(WREEL_AUDIO_CODECS "full" CACHE STRING "" FORCE)
    endif()
endif()

if(NOT WREEL_AUDIO_CODECS IN_LIST WREEL_AUDIO_CODEC_VALUES)
    message(FATAL_ERROR
        "WREEL_AUDIO_CODECS='${WREEL_AUDIO_CODECS}' is not one of: "
        "${WREEL_AUDIO_CODEC_VALUES}\n"
        "  minimal   WAV + tracker (MOD/XM/IT)\n"
        "  standard  + Ogg Vorbis\n"
        "  full      + MP3 + FLAC   (all header-only decoders, no extra deps)")
endif()

# Mixer profile — this is where per-frame cost lives.
#
# 22050 Hz halves mixing work versus 44100 and is ample for tracker music, which
# is why the handhelds default to it. A 2048-sample buffer is ~93 ms at 22050 Hz;
# smaller buffers underrun on two Cortex-A7 cores that are also software-
# rasterising. Desktop can afford 44100 with a 1024-sample buffer (~23 ms).
if(WREEL_TARGET_IS_HANDHELD)
    set(_wreel_rate 22050)
    set(_wreel_buffer 2048)
    set(_wreel_voices 8)
else()
    set(_wreel_rate 44100)
    set(_wreel_buffer 1024)
    set(_wreel_voices 16)
endif()

set(WREEL_AUDIO_RATE     "${_wreel_rate}"   CACHE STRING "Mixer sample rate (Hz)")
set(WREEL_AUDIO_BUFFER   "${_wreel_buffer}" CACHE STRING "Mixer buffer in samples")
set(WREEL_AUDIO_CHANNELS "2"                CACHE STRING "Output channels: 1 mono, 2 stereo")
set(WREEL_AUDIO_VOICES   "${_wreel_voices}" CACHE STRING "Simultaneous sound effect voices")

# ---------------------------------------------------------------------------
# Backend defaulting and validation
# ---------------------------------------------------------------------------
#
# WREEL_TARGET_HAS_GPU is set by the toolchain files and means one thing: whether
# the *device* has a GPU. It is not a statement about which renderer is built —
# using it for that is what left both Mali handhelds compiled as though they had
# no GPU (D18), because cmake/Dependencies.cmake consumes it to decide whether
# SDL2 gets GL/GLES/EGL at all.
#
# The Miyoo Mini (SigmaStar SSD202D) has no GPU whatsoever, so gles2 can never be
# built there and gfx::renderer's software driver is the only thing that runs.

if(NOT DEFINED WREEL_TARGET_HAS_GPU)
    set(WREEL_TARGET_HAS_GPU ON)
endif()

if(WREEL_ENABLE_GLES2 STREQUAL "")
    # Same short docstring, for the same reason as above.
    set(WREEL_ENABLE_GLES2 ${WREEL_TARGET_HAS_GPU} CACHE STRING
        "gfx::gles2: ON, OFF, or empty=auto" FORCE)
    message(STATUS
        "WREEL_ENABLE_GLES2 not set; following device capability -> "
        "${WREEL_ENABLE_GLES2}")
endif()

# Requesting a renderer the device cannot run is an error rather than a silent
# downgrade: the only way to set either of these is to type it, so a mismatch is a
# mistake worth reporting rather than papering over.
if(WREEL_ENABLE_GLES2 AND NOT WREEL_TARGET_HAS_GPU)
    message(FATAL_ERROR
        "WREEL_ENABLE_GLES2=ON was requested, but this target has no GPU.\n"
        "  The SSD202D has no 3D block at all — no GL, no GLES, no EGL. The\n"
        "  gfx::renderer path with its software driver is the only option there,\n"
        "  and it is built unconditionally. See docs/TARGETS.md § 3.")
endif()

# Two ways of getting an SDL2 that can drive the panel, and asking for both is
# a mistake rather than a preference — they disagree about which library the
# link lands on, and the failure would appear as a missing video driver on the
# device rather than at configure time.
if(WREEL_MINI_SDL2 AND WREEL_USE_SYSTEM_SDL2)
    message(FATAL_ERROR
        "WREEL_MINI_SDL2 and WREEL_USE_SYSTEM_SDL2 are both ON, and they are\n"
        "  alternatives: the first builds a pinned SDL2 with the SSD202D drivers\n"
        "  grafted in, the second links a copy somebody else built. Turn one off.\n"
        "  See planning/2026-07-31-miyoo-sdl2-fork/.")
endif()

if(WREEL_MINI_SDL2 AND WREEL_INSTALL_PACKAGE)
    message(FATAL_ERROR
        "WREEL_INSTALL_PACKAGE=ON cannot be combined with WREEL_MINI_SDL2: that\n"
        "  SDL2 is built with its install rules off, and the SDL2 satellites the\n"
        "  package exports cannot be installed against it.")
endif()

if(WREEL_MINI_SDL2 AND NOT EXISTS "${CMAKE_SOURCE_DIR}/devices/platform/miyoomini/sdl2/graft.cmake")
    message(FATAL_ERROR
        "WREEL_MINI_SDL2=ON but devices/platform/miyoomini/sdl2/ is not in the tree.")
endif()

# ---------------------------------------------------------------------------
# SDL2 linkage
# ---------------------------------------------------------------------------

string(TOUPPER "${WREEL_SDL2_LINKAGE}" _wreel_linkage)
if(NOT _wreel_linkage MATCHES "^(STATIC|SHARED)$")
    message(FATAL_ERROR
        "WREEL_SDL2_LINKAGE must be STATIC or SHARED, not '${WREEL_SDL2_LINKAGE}'.")
endif()

# Forced rather than defaulted, and it refuses to be overridden. A STATIC SDL2
# containing the grafted LGPL-2.1 drivers would put a source-plus-objects
# obligation on every release for no benefit — see the option's own note. If
# there is ever a reason to do it anyway, the argument belongs in
# docs/TARGETS.md before the flag comes off.
if(WREEL_MINI_SDL2)
    if(_wreel_linkage STREQUAL "STATIC")
        message(STATUS
            "SDL2 linkage: SHARED, forced — the Miyoo Mini drivers are LGPL-2.1 "
            "and must stay relinkable")
    endif()
    set(_wreel_linkage "SHARED")
endif()

# The shippable h700 build links SDL2 shared too, for a different reason: one
# binary has to serve firmwares whose own libSDL2 reaches the panel (patched
# fbdev drivers) and firmwares where only the bundled one can, and a static SDL2
# makes that choice at build time. The toolchain sets this variable only for a
# sysroot build. See planning/2026-12-29-h700-handheld/ decision 2.
# Asking for the sysroot's own SDL2 is asking for none of this: that library was
# built by somebody else, with their backends.
if(WREEL_SDL2_DLOPEN_BACKENDS AND WREEL_USE_SYSTEM_SDL2)
    message(STATUS "SDL2: WREEL_USE_SYSTEM_SDL2 is ON, so the sysroot's copy "
                   "is linked and its backends are not configured here")
    set(WREEL_SDL2_DLOPEN_BACKENDS OFF)
endif()

if(WREEL_SDL2_DLOPEN_BACKENDS)
    if(_wreel_linkage STREQUAL "STATIC")
        message(STATUS
            "SDL2 linkage: SHARED, forced — the sysroot build loads the "
            "firmware's or the bundled libSDL2 at run time")
    endif()
    set(_wreel_linkage "SHARED")

    # No RPATH or RUNPATH anywhere: the default one points into this build
    # tree, and a binary that carries it finds libSDL2 here and nowhere that
    # ships. The bundle's libs.aarch64/ is reached through LD_LIBRARY_PATH,
    # which the launch script sets and cmake/Testing.cmake sets for ctest.
    set(CMAKE_SKIP_RPATH ON)
endif()

# Written to BOTH the cache and this scope, deliberately. A normal variable of
# the same name shadows the cache entry for the rest of the configure, so
# updating only the cache leaves every later reader — Dependencies.cmake, the
# summary — seeing the pre-forcing value while `cmake -L` reports the new one.
# The toolchain file's WREEL_SDL2_ROOT note is the same hazard from the other
# side.
set(WREEL_SDL2_LINKAGE "${_wreel_linkage}" CACHE STRING
    "How SDL2 is linked: STATIC or SHARED" FORCE)
set(WREEL_SDL2_LINKAGE "${_wreel_linkage}")

# A shared SDL2 has to end up beside the executable, and only the handheld
# bundle knows how to put it there. Failing here beats a binary that links
# cleanly and then cannot find its library on the device.
if(WREEL_SDL2_LINKAGE STREQUAL "SHARED" AND NOT WREEL_MINI_SDL2
        AND NOT WREEL_SDL2_DLOPEN_BACKENDS)
    message(WARNING
        "WREEL_SDL2_LINKAGE=SHARED on target '${WREEL_TARGET_ID}'. Nothing stages "
        "libSDL2 for this target, so the build tree will run and an installed or "
        "packaged copy will not. Fine for an experiment; wire up Packaging before "
        "shipping it.")
endif()

# Demos are gated per demo, because they do not all need the same renderer.
#
# WREEL_BUILD_DEMOS is the umbrella switch. It used to *disable itself* whenever
# WREEL_ENABLE_GLES2 was off, which was correct while skratch was the only demo
# and wrong as soon as a second one existed: it turned demos off entirely on the
# GPU-less targets, which is where a gfx::renderer demo is most wanted. So the
# renderer requirement moves onto the demo that actually has one.
#
# skratch (and metaballs and marchingcubes, below) renders through gfx::gles2
# and has nothing to draw with on a target without a GPU. Skipping them is
# better than failing a configure nobody asked to fail. A gfx::renderer demo has no such requirement —
# that renderer is built unconditionally on every target.
if(WREEL_BUILD_DEMOS AND NOT WREEL_ENABLE_GLES2)
    message(STATUS
        "skratch, metaballs and marchingcubes need gfx::gles2, which is off for "
        "this target; skipping them. Demos that use gfx::renderer are "
        "unaffected.")
endif()

if(WREEL_BUILD_DEMOS AND WREEL_ENABLE_GLES2)
    set(WREEL_BUILD_SKRATCH ON)
else()
    set(WREEL_BUILD_SKRATCH OFF)
endif()

# metaballs is a fragment-shader demo on gfx::gles2, so it has the same
# requirement as skratch and the same condition. A separate variable rather than
# reusing WREEL_BUILD_SKRATCH, so that either can be given a stricter condition
# later (a minimum GLES version, say) without the other following it.
if(WREEL_BUILD_DEMOS AND WREEL_ENABLE_GLES2)
    set(WREEL_BUILD_METABALLS ON)
else()
    set(WREEL_BUILD_METABALLS OFF)
endif()

# marchingcubes extracts a surface on the CPU and draws the triangles through
# gfx::gles2, so again the same requirement and the same condition, and again
# its own variable.
if(WREEL_BUILD_DEMOS AND WREEL_ENABLE_GLES2)
    set(WREEL_BUILD_MARCHINGCUBES ON)
else()
    set(WREEL_BUILD_MARCHINGCUBES OFF)
endif()

# ---------------------------------------------------------------------------
# wreel_options — language level and per-config codegen
# ---------------------------------------------------------------------------

# Raised here rather than in the toolchain file, which is re-included for every
# try_compile and so would print this four or more times per configure.
if(CMAKE_CROSSCOMPILING AND DEFINED WREEL_BUILD_IS_SHIPPABLE
        AND NOT WREEL_BUILD_IS_SHIPPABLE)
    if(WREEL_TARGET_ID STREQUAL "h700")
        set(_wreel_shippable_hint
            "  Use the h700-sysroot preset for a shippable build: it needs bullseye's\n"
            "  GCC 10 and an arm64 sysroot, which scripts/h700-docker.sh runs it in.\n")
    else()
        set(_wreel_shippable_hint
            "  Pass -DWREEL_SYSROOT=/path/to/device/rootfs for a shippable build.\n")
    endif()
    message(WARNING
        "No WREEL_SYSROOT set — using the host cross-GCC.\n"
        "  This build is COMPILE-CHECK ONLY. Its glibc requirements are newer\n"
        "  than any handheld's, so it will not run on device.\n"
        ${_wreel_shippable_hint}
        "  See docs/TARGETS.md § 2.")
endif()

# A shippable h700 build is bullseye's GCC 10: Debian 12's GCC 12 links a static
# libstdc++ and libgcc_eh that reference GLIBC_2.32, 2.35 and 2.36, so the
# bundle would not load on a glibc 2.31 firmware. The toolchain file selects the
# compiler; this is the check that what it found is not that one.
if(WREEL_TARGET_ID STREQUAL "h700" AND WREEL_BUILD_IS_SHIPPABLE)
    foreach(_wreel_lang C CXX)
        if(CMAKE_${_wreel_lang}_COMPILER_VERSION VERSION_GREATER_EQUAL 11)
            message(FATAL_ERROR
                "A shippable h700 build needs GCC 10, but the ${_wreel_lang} "
                "compiler ${CMAKE_${_wreel_lang}_COMPILER} is "
                "${CMAKE_${_wreel_lang}_COMPILER_ID} "
                "${CMAKE_${_wreel_lang}_COMPILER_VERSION}: its static runtime "
                "needs glibc newer than 2.31. Use the h700-sysroot preset, or "
                "point WREEL_TOOLCHAIN_PREFIX at bullseye's "
                "aarch64-linux-gnu-.")
        endif()
    endforeach()
endif()

add_library(wreel_options INTERFACE)
add_library(wreel::options ALIAS wreel_options)

# C++17 is the ceiling, not a preference: the Miyoo Mini toolchain is GCC 8.3.
# See docs/TARGETS.md § "C++17 is the ceiling".
target_compile_features(wreel_options INTERFACE cxx_std_17)

set_target_properties(wreel_options PROPERTIES
    INTERFACE_CXX_EXTENSIONS OFF
    EXPORT_NAME options)

target_compile_definitions(wreel_options INTERFACE
    $<$<CONFIG:Debug>:WREEL_DEBUG=1>
    $<$<NOT:$<CONFIG:Debug>>:NDEBUG>)

# GCC 8 and 9 need std::filesystem pulled in explicitly.
if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND CMAKE_CXX_COMPILER_VERSION VERSION_LESS 10)
    target_link_libraries(wreel_options INTERFACE stdc++fs)
endif()

if(WREEL_STATIC_CXX)
    target_link_options(wreel_options INTERFACE
        -static-libstdc++ -static-libgcc)
endif()

# ---------------------------------------------------------------------------
# wreel_warnings — diagnostics, kept off dependency sources
# ---------------------------------------------------------------------------

add_library(wreel_warnings INTERFACE)
add_library(wreel::warnings ALIAS wreel_warnings)

if(CMAKE_CXX_COMPILER_ID MATCHES "GNU|Clang")
    target_compile_options(wreel_warnings INTERFACE
        -Wall
        -Wextra
        -Wpedantic
        -Wshadow
        -Wnon-virtual-dtor
        -Wold-style-cast
        -Wcast-align
        -Wunused
        -Woverloaded-virtual
        -Wdouble-promotion
        -Wformat=2)

    # The original CMakeLists tested `if(GCC)` — an undefined variable — so
    # -Wall -Werror was silently never applied for nine years.
    if(WREEL_WERROR)
        target_compile_options(wreel_warnings INTERFACE -Werror)
    endif()
endif()

# ---------------------------------------------------------------------------
# Convenience: apply both to a target
# ---------------------------------------------------------------------------

#
# wreel::options is exported with the libraries and reaches their consumers.
# wreel::warnings is BUILD_INTERFACE only: a static library's PRIVATE link items
# are exported as $<LINK_ONLY:...>, which would otherwise name a target the
# package does not carry, and a consumer has no use for this project's warning
# set or its -Werror.
function(wreel_set_target_defaults target)
    target_link_libraries(${target} PUBLIC wreel::options)
    target_link_libraries(${target} PRIVATE "$<BUILD_INTERFACE:wreel::warnings>")
endfunction()

# ---------------------------------------------------------------------------
# Configuration summary
# ---------------------------------------------------------------------------

function(wreel_print_summary)
    message(STATUS "")
    message(STATUS "=== ${PROJECT_NAME} ${PROJECT_VERSION} ===")
    message(STATUS "  target id .......... ${WREEL_TARGET_ID}")
    message(STATUS "  system ............. ${CMAKE_SYSTEM_NAME} / ${CMAKE_SYSTEM_PROCESSOR}")
    message(STATUS "  build type ......... ${CMAKE_BUILD_TYPE}")
    message(STATUS "  compiler ........... ${CMAKE_CXX_COMPILER_ID} ${CMAKE_CXX_COMPILER_VERSION}")
    message(STATUS "  C++ standard ....... 17")
    message(STATUS "  gfx renderer ....... gfx::renderer (always)")
    message(STATUS "  gfx gles2 .......... ${WREEL_ENABLE_GLES2}")
    message(STATUS "  target has GPU ..... ${WREEL_TARGET_HAS_GPU}")
    message(STATUS "  audio codecs ....... ${WREEL_AUDIO_CODECS}")
    message(STATUS "  audio mixer ........ ${WREEL_AUDIO_RATE} Hz, "
                   "${WREEL_AUDIO_CHANNELS} ch, ${WREEL_AUDIO_BUFFER} buf, "
                   "${WREEL_AUDIO_VOICES} voices")
    message(STATUS "  system SDL2 ........ ${WREEL_USE_SYSTEM_SDL2}")
    message(STATUS "  Miyoo Mini SDL2 .... ${WREEL_MINI_SDL2}")
    message(STATUS "  SDL2 linkage ....... ${WREEL_SDL2_LINKAGE}")
    if(WREEL_SDL2_DLOPEN_BACKENDS)
        message(STATUS "  SDL2 backends ...... dlopen()ed: KMSDRM, EGL/GLES2, "
                       "ALSA, PulseAudio, udev, evdev, Wayland")
        message(STATUS "  sysroot ............ ${WREEL_SYSROOT}")
    endif()
    message(STATUS "  warnings as errors . ${WREEL_WERROR}")
    message(STATUS "  static libstdc++ ... ${WREEL_STATIC_CXX}")
    message(STATUS "  tests .............. ${WREEL_BUILD_TESTS}")
    message(STATUS "  demos .............. ${WREEL_BUILD_DEMOS}")
    message(STATUS "    coppers (2D) ..... ${WREEL_BUILD_DEMOS}")
    message(STATUS "    skratch (gles2) .. ${WREEL_BUILD_SKRATCH}")
    message(STATUS "    metaballs (gles2)  ${WREEL_BUILD_METABALLS}")
    message(STATUS "    marchingcubes (gles2) ${WREEL_BUILD_MARCHINGCUBES}")
    message(STATUS "  wreel-probe ........ ${WREEL_BUILD_PROBE}")
    message(STATUS "  install package .... ${WREEL_INSTALL_PACKAGE}")
    message(STATUS "  install prefix ..... ${CMAKE_INSTALL_PREFIX}")
    message(STATUS "")
endfunction()
