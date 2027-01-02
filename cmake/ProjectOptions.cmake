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
# AGNUS_GFX_BACKEND used to select one of two mutually exclusive implementations
# of one interface, which was the right model while both were ways to put pixels
# on the same screen. It is retired: gfx::renderer (SDL_Renderer) runs on every
# target and draws the game, gfx::gles2 runs where there is a GPU and draws what a
# shader can express, and a build wants both compiled with each executable
# choosing. See planning/2026-07-26-gfx-renderer-and-gles2/ decision 1.
#
# gfx::renderer has no option: there is nothing to gate, it works everywhere.
#
# AGNUS_ENABLE_GLES2 follows device capability: empty means "whatever
# AGNUS_TARGET_HAS_GPU says", resolved in the validation block below once the
# toolchain file has been read. Set it explicitly to override.
#
# A string with an empty default rather than an option(), because option() would
# create the cache entry immediately and there would be no way to tell "the user
# said OFF" from "nobody said anything".
# Keep this docstring SHORT. CMake wraps a long help string across two `//` lines
# when it writes the cache and then fails to parse its own file on the next
# configure, reporting an empty "Offending entry".
set(AGNUS_ENABLE_GLES2 "" CACHE STRING "gfx::gles2: ON, OFF, or empty=auto")

option(AGNUS_BUILD_TESTS  "Build the doctest suite"              ON)
option(AGNUS_BUILD_DEMOS  "Build the demo applications"          ON)
option(AGNUS_BUILD_PROBE  "Build the agnus-probe device tool"    ON)
# Installs the engine libraries, their headers and a CMake package
# (find_package(agnus CONFIG)) in the `development` install component, and turns
# on the install rules of the pinned dependencies the package's targets link, so
# that a prefix holds everything a consumer needs. Off by default on every
# target: a plain install stays the runtime tree, and the consumer test in
# tests/consumer registers only when this is ON. Not available with
# AGNUS_MINI_SDL2.
option(AGNUS_INSTALL_PACKAGE "Install the engine as a CMake package" OFF)

option(AGNUS_USE_SYSTEM_SDL2
       "Link the sysroot's SDL2 instead of building a pinned copy" OFF)

# The Miyoo Mini's SDL2, built from the pinned upstream with the SSD202D drivers
# grafted in. Defaulted ON by devices/toolchains/miyoomini.cmake and meaningless
# elsewhere -- no other target has an MI SDK to compile against.
#
# It replaces AGNUS_USE_SYSTEM_SDL2 on that target rather than joining it. The
# system path meant "a prefix somebody assembled by hand, holding headers of
# unrecorded provenance and a prebuilt we did not build"; this one is pinned,
# reproducible and emits its own headers. AGNUS_USE_SYSTEM_SDL2 stays as the
# escape hatch for a device whose firmware SDL2 genuinely cannot be replaced.
option(AGNUS_MINI_SDL2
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
set(AGNUS_SDL2_LINKAGE "STATIC" CACHE STRING "How SDL2 is linked: STATIC or SHARED")
set_property(CACHE AGNUS_SDL2_LINKAGE PROPERTY STRINGS STATIC SHARED)

# ON since 2026-07-26. It was off for as long as the 2016 fixed-function sources
# were in the tree: they carried 167 warnings, 30 of which survived to the end and
# every one of which was in a file the renderer rework deleted or rewrote. With
# gl_legacy gone the tree is clean, so the gate is on for everyone rather than
# maintained as a per-target allowlist.
#
# Turning this on is what makes the warning set worth having. -Wunused-parameter
# had been pointing at D14 -- posix::FileImpl::seek discarding its offset -- in
# build output nobody read.
option(AGNUS_WERROR "Treat warnings as errors" ON)

option(AGNUS_STATIC_CXX
       "Static-link libstdc++/libgcc (recommended for device builds)" OFF)

# ---------------------------------------------------------------------------
# Audio
# ---------------------------------------------------------------------------
#
# Audio is a base requirement: agnus::audio is always built and every target gets
# it. What varies is the codec set and the mixer profile, and it is worth being
# precise about which of those costs what:
#
#   AGNUS_AUDIO_CODECS  affects BINARY SIZE. SDL2_mixer dispatches on file type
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

set(AGNUS_AUDIO_CODEC_VALUES minimal standard full)
set(AGNUS_AUDIO_CODECS "" CACHE STRING
    "Audio codec tier: ${AGNUS_AUDIO_CODEC_VALUES}")
set_property(CACHE AGNUS_AUDIO_CODECS PROPERTY STRINGS ${AGNUS_AUDIO_CODEC_VALUES})

# Handhelds default to 'standard' to keep binaries small; desktop and Steam get
# 'full'. Either can be overridden freely — 'full' adds no external dependency,
# so a handheld audio-player build is a one-flag change.
if(NOT AGNUS_AUDIO_CODECS)
    if(AGNUS_TARGET_IS_HANDHELD)
        set(AGNUS_AUDIO_CODECS "standard" CACHE STRING "" FORCE)
    else()
        set(AGNUS_AUDIO_CODECS "full" CACHE STRING "" FORCE)
    endif()
endif()

if(NOT AGNUS_AUDIO_CODECS IN_LIST AGNUS_AUDIO_CODEC_VALUES)
    message(FATAL_ERROR
        "AGNUS_AUDIO_CODECS='${AGNUS_AUDIO_CODECS}' is not one of: "
        "${AGNUS_AUDIO_CODEC_VALUES}\n"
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
if(AGNUS_TARGET_IS_HANDHELD)
    set(_agnus_rate 22050)
    set(_agnus_buffer 2048)
    set(_agnus_voices 8)
else()
    set(_agnus_rate 44100)
    set(_agnus_buffer 1024)
    set(_agnus_voices 16)
endif()

set(AGNUS_AUDIO_RATE     "${_agnus_rate}"   CACHE STRING "Mixer sample rate (Hz)")
set(AGNUS_AUDIO_BUFFER   "${_agnus_buffer}" CACHE STRING "Mixer buffer in samples")
set(AGNUS_AUDIO_CHANNELS "2"                CACHE STRING "Output channels: 1 mono, 2 stereo")
set(AGNUS_AUDIO_VOICES   "${_agnus_voices}" CACHE STRING "Simultaneous sound effect voices")

# ---------------------------------------------------------------------------
# Backend defaulting and validation
# ---------------------------------------------------------------------------
#
# AGNUS_TARGET_HAS_GPU is set by the toolchain files and means one thing: whether
# the *device* has a GPU. It is not a statement about which renderer is built —
# using it for that is what left both Mali handhelds compiled as though they had
# no GPU (D18), because cmake/Dependencies.cmake consumes it to decide whether
# SDL2 gets GL/GLES/EGL at all.
#
# The Miyoo Mini (SigmaStar SSD202D) has no GPU whatsoever, so gles2 can never be
# built there and gfx::renderer's software driver is the only thing that runs.

if(NOT DEFINED AGNUS_TARGET_HAS_GPU)
    set(AGNUS_TARGET_HAS_GPU ON)
endif()

if(AGNUS_ENABLE_GLES2 STREQUAL "")
    # Same short docstring, for the same reason as above.
    set(AGNUS_ENABLE_GLES2 ${AGNUS_TARGET_HAS_GPU} CACHE STRING
        "gfx::gles2: ON, OFF, or empty=auto" FORCE)
    message(STATUS
        "AGNUS_ENABLE_GLES2 not set; following device capability -> "
        "${AGNUS_ENABLE_GLES2}")
endif()

# Requesting a renderer the device cannot run is an error rather than a silent
# downgrade: the only way to set either of these is to type it, so a mismatch is a
# mistake worth reporting rather than papering over.
if(AGNUS_ENABLE_GLES2 AND NOT AGNUS_TARGET_HAS_GPU)
    message(FATAL_ERROR
        "AGNUS_ENABLE_GLES2=ON was requested, but this target has no GPU.\n"
        "  The SSD202D has no 3D block at all — no GL, no GLES, no EGL. The\n"
        "  gfx::renderer path with its software driver is the only option there,\n"
        "  and it is built unconditionally. See docs/TARGETS.md § 3.")
endif()

# Two ways of getting an SDL2 that can drive the panel, and asking for both is
# a mistake rather than a preference — they disagree about which library the
# link lands on, and the failure would appear as a missing video driver on the
# device rather than at configure time.
if(AGNUS_MINI_SDL2 AND AGNUS_USE_SYSTEM_SDL2)
    message(FATAL_ERROR
        "AGNUS_MINI_SDL2 and AGNUS_USE_SYSTEM_SDL2 are both ON, and they are\n"
        "  alternatives: the first builds a pinned SDL2 with the SSD202D drivers\n"
        "  grafted in, the second links a copy somebody else built. Turn one off.\n"
        "  See planning/2026-07-31-miyoo-sdl2-fork/.")
endif()

if(AGNUS_MINI_SDL2 AND AGNUS_INSTALL_PACKAGE)
    message(FATAL_ERROR
        "AGNUS_INSTALL_PACKAGE=ON cannot be combined with AGNUS_MINI_SDL2: that\n"
        "  SDL2 is built with its install rules off, and the SDL2 satellites the\n"
        "  package exports cannot be installed against it.")
endif()

if(AGNUS_MINI_SDL2 AND NOT EXISTS "${CMAKE_SOURCE_DIR}/devices/platform/miyoomini/sdl2/graft.cmake")
    message(FATAL_ERROR
        "AGNUS_MINI_SDL2=ON but devices/platform/miyoomini/sdl2/ is not in the tree.")
endif()

# ---------------------------------------------------------------------------
# SDL2 linkage
# ---------------------------------------------------------------------------

string(TOUPPER "${AGNUS_SDL2_LINKAGE}" _agnus_linkage)
if(NOT _agnus_linkage MATCHES "^(STATIC|SHARED)$")
    message(FATAL_ERROR
        "AGNUS_SDL2_LINKAGE must be STATIC or SHARED, not '${AGNUS_SDL2_LINKAGE}'.")
endif()

# Forced rather than defaulted, and it refuses to be overridden. A STATIC SDL2
# containing the grafted LGPL-2.1 drivers would put a source-plus-objects
# obligation on every release for no benefit — see the option's own note. If
# there is ever a reason to do it anyway, the argument belongs in
# docs/TARGETS.md before the flag comes off.
if(AGNUS_MINI_SDL2)
    if(_agnus_linkage STREQUAL "STATIC")
        message(STATUS
            "SDL2 linkage: SHARED, forced — the Miyoo Mini drivers are LGPL-2.1 "
            "and must stay relinkable")
    endif()
    set(_agnus_linkage "SHARED")
endif()

# The shippable h700 build links SDL2 shared too, for a different reason: one
# binary has to serve firmwares whose own libSDL2 reaches the panel (patched
# fbdev drivers) and firmwares where only the bundled one can, and a static SDL2
# makes that choice at build time. The toolchain sets this variable only for a
# sysroot build. See planning/2026-12-29-h700-handheld/ decision 2.
# Asking for the sysroot's own SDL2 is asking for none of this: that library was
# built by somebody else, with their backends.
if(AGNUS_SDL2_DLOPEN_BACKENDS AND AGNUS_USE_SYSTEM_SDL2)
    message(STATUS "SDL2: AGNUS_USE_SYSTEM_SDL2 is ON, so the sysroot's copy "
                   "is linked and its backends are not configured here")
    set(AGNUS_SDL2_DLOPEN_BACKENDS OFF)
endif()

if(AGNUS_SDL2_DLOPEN_BACKENDS)
    if(_agnus_linkage STREQUAL "STATIC")
        message(STATUS
            "SDL2 linkage: SHARED, forced — the sysroot build loads the "
            "firmware's or the bundled libSDL2 at run time")
    endif()
    set(_agnus_linkage "SHARED")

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
# The toolchain file's AGNUS_SDL2_ROOT note is the same hazard from the other
# side.
set(AGNUS_SDL2_LINKAGE "${_agnus_linkage}" CACHE STRING
    "How SDL2 is linked: STATIC or SHARED" FORCE)
set(AGNUS_SDL2_LINKAGE "${_agnus_linkage}")

# A shared SDL2 has to end up beside the executable, and only the handheld
# bundle knows how to put it there. Failing here beats a binary that links
# cleanly and then cannot find its library on the device.
if(AGNUS_SDL2_LINKAGE STREQUAL "SHARED" AND NOT AGNUS_MINI_SDL2
        AND NOT AGNUS_SDL2_DLOPEN_BACKENDS)
    message(WARNING
        "AGNUS_SDL2_LINKAGE=SHARED on target '${AGNUS_TARGET_ID}'. Nothing stages "
        "libSDL2 for this target, so the build tree will run and an installed or "
        "packaged copy will not. Fine for an experiment; wire up Packaging before "
        "shipping it.")
endif()

# Demos are gated per demo, because they do not all need the same renderer.
#
# AGNUS_BUILD_DEMOS is the umbrella switch. It used to *disable itself* whenever
# AGNUS_ENABLE_GLES2 was off, which was correct while skratch was the only demo
# and wrong as soon as a second one existed: it turned demos off entirely on the
# GPU-less targets, which is where a gfx::renderer demo is most wanted. So the
# renderer requirement moves onto the demo that actually has one.
#
# skratch (and metaballs and marchingcubes, below) renders through gfx::gles2
# and has nothing to draw with on a target without a GPU. Skipping them is
# better than failing a configure nobody asked to fail. A gfx::renderer demo has no such requirement —
# that renderer is built unconditionally on every target.
if(AGNUS_BUILD_DEMOS AND NOT AGNUS_ENABLE_GLES2)
    message(STATUS
        "skratch, metaballs and marchingcubes need gfx::gles2, which is off for "
        "this target; skipping them. Demos that use gfx::renderer are "
        "unaffected.")
endif()

if(AGNUS_BUILD_DEMOS AND AGNUS_ENABLE_GLES2)
    set(AGNUS_BUILD_SKRATCH ON)
else()
    set(AGNUS_BUILD_SKRATCH OFF)
endif()

# metaballs is a fragment-shader demo on gfx::gles2, so it has the same
# requirement as skratch and the same condition. A separate variable rather than
# reusing AGNUS_BUILD_SKRATCH, so that either can be given a stricter condition
# later (a minimum GLES version, say) without the other following it.
if(AGNUS_BUILD_DEMOS AND AGNUS_ENABLE_GLES2)
    set(AGNUS_BUILD_METABALLS ON)
else()
    set(AGNUS_BUILD_METABALLS OFF)
endif()

# marchingcubes extracts a surface on the CPU and draws the triangles through
# gfx::gles2, so again the same requirement and the same condition, and again
# its own variable.
if(AGNUS_BUILD_DEMOS AND AGNUS_ENABLE_GLES2)
    set(AGNUS_BUILD_MARCHINGCUBES ON)
else()
    set(AGNUS_BUILD_MARCHINGCUBES OFF)
endif()

# ---------------------------------------------------------------------------
# agnus_options — language level and per-config codegen
# ---------------------------------------------------------------------------

# Raised here rather than in the toolchain file, which is re-included for every
# try_compile and so would print this four or more times per configure.
if(CMAKE_CROSSCOMPILING AND DEFINED AGNUS_BUILD_IS_SHIPPABLE
        AND NOT AGNUS_BUILD_IS_SHIPPABLE)
    if(AGNUS_TARGET_ID STREQUAL "h700")
        set(_agnus_shippable_hint
            "  Use the h700-sysroot preset for a shippable build: it needs bullseye's\n"
            "  GCC 10 and an arm64 sysroot, which scripts/h700-docker.sh runs it in.\n")
    else()
        set(_agnus_shippable_hint
            "  Pass -DAGNUS_SYSROOT=/path/to/device/rootfs for a shippable build.\n")
    endif()
    message(WARNING
        "No AGNUS_SYSROOT set — using the host cross-GCC.\n"
        "  This build is COMPILE-CHECK ONLY. Its glibc requirements are newer\n"
        "  than any handheld's, so it will not run on device.\n"
        ${_agnus_shippable_hint}
        "  See docs/TARGETS.md § 2.")
endif()

# A shippable h700 build is bullseye's GCC 10: Debian 12's GCC 12 links a static
# libstdc++ and libgcc_eh that reference GLIBC_2.32, 2.35 and 2.36, so the
# bundle would not load on a glibc 2.31 firmware. The toolchain file selects the
# compiler; this is the check that what it found is not that one.
if(AGNUS_TARGET_ID STREQUAL "h700" AND AGNUS_BUILD_IS_SHIPPABLE)
    foreach(_agnus_lang C CXX)
        if(CMAKE_${_agnus_lang}_COMPILER_VERSION VERSION_GREATER_EQUAL 11)
            message(FATAL_ERROR
                "A shippable h700 build needs GCC 10, but the ${_agnus_lang} "
                "compiler ${CMAKE_${_agnus_lang}_COMPILER} is "
                "${CMAKE_${_agnus_lang}_COMPILER_ID} "
                "${CMAKE_${_agnus_lang}_COMPILER_VERSION}: its static runtime "
                "needs glibc newer than 2.31. Use the h700-sysroot preset, or "
                "point AGNUS_TOOLCHAIN_PREFIX at bullseye's "
                "aarch64-linux-gnu-.")
        endif()
    endforeach()
endif()

add_library(agnus_options INTERFACE)
add_library(agnus::options ALIAS agnus_options)

# C++17 is the ceiling, not a preference: the Miyoo Mini toolchain is GCC 8.3.
# See docs/TARGETS.md § "C++17 is the ceiling".
target_compile_features(agnus_options INTERFACE cxx_std_17)

set_target_properties(agnus_options PROPERTIES
    INTERFACE_CXX_EXTENSIONS OFF
    EXPORT_NAME options)

target_compile_definitions(agnus_options INTERFACE
    $<$<CONFIG:Debug>:AGNUS_DEBUG=1>
    $<$<NOT:$<CONFIG:Debug>>:NDEBUG>)

# GCC 8 and 9 need std::filesystem pulled in explicitly.
if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND CMAKE_CXX_COMPILER_VERSION VERSION_LESS 10)
    target_link_libraries(agnus_options INTERFACE stdc++fs)
endif()

if(AGNUS_STATIC_CXX)
    target_link_options(agnus_options INTERFACE
        -static-libstdc++ -static-libgcc)
endif()

# ---------------------------------------------------------------------------
# agnus_warnings — diagnostics, kept off dependency sources
# ---------------------------------------------------------------------------

add_library(agnus_warnings INTERFACE)
add_library(agnus::warnings ALIAS agnus_warnings)

if(CMAKE_CXX_COMPILER_ID MATCHES "GNU|Clang")
    target_compile_options(agnus_warnings INTERFACE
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
    if(AGNUS_WERROR)
        target_compile_options(agnus_warnings INTERFACE -Werror)
    endif()
endif()

# ---------------------------------------------------------------------------
# Convenience: apply both to a target
# ---------------------------------------------------------------------------

#
# agnus::options is exported with the libraries and reaches their consumers.
# agnus::warnings is BUILD_INTERFACE only: a static library's PRIVATE link items
# are exported as $<LINK_ONLY:...>, which would otherwise name a target the
# package does not carry, and a consumer has no use for this project's warning
# set or its -Werror.
function(agnus_set_target_defaults target)
    target_link_libraries(${target} PUBLIC agnus::options)
    target_link_libraries(${target} PRIVATE "$<BUILD_INTERFACE:agnus::warnings>")
endfunction()

# ---------------------------------------------------------------------------
# Configuration summary
# ---------------------------------------------------------------------------

function(agnus_print_summary)
    message(STATUS "")
    message(STATUS "=== ${PROJECT_NAME} ${PROJECT_VERSION} ===")
    message(STATUS "  target id .......... ${AGNUS_TARGET_ID}")
    message(STATUS "  system ............. ${CMAKE_SYSTEM_NAME} / ${CMAKE_SYSTEM_PROCESSOR}")
    message(STATUS "  build type ......... ${CMAKE_BUILD_TYPE}")
    message(STATUS "  compiler ........... ${CMAKE_CXX_COMPILER_ID} ${CMAKE_CXX_COMPILER_VERSION}")
    message(STATUS "  C++ standard ....... 17")
    message(STATUS "  gfx renderer ....... gfx::renderer (always)")
    message(STATUS "  gfx gles2 .......... ${AGNUS_ENABLE_GLES2}")
    message(STATUS "  target has GPU ..... ${AGNUS_TARGET_HAS_GPU}")
    message(STATUS "  audio codecs ....... ${AGNUS_AUDIO_CODECS}")
    message(STATUS "  audio mixer ........ ${AGNUS_AUDIO_RATE} Hz, "
                   "${AGNUS_AUDIO_CHANNELS} ch, ${AGNUS_AUDIO_BUFFER} buf, "
                   "${AGNUS_AUDIO_VOICES} voices")
    message(STATUS "  system SDL2 ........ ${AGNUS_USE_SYSTEM_SDL2}")
    message(STATUS "  Miyoo Mini SDL2 .... ${AGNUS_MINI_SDL2}")
    message(STATUS "  SDL2 linkage ....... ${AGNUS_SDL2_LINKAGE}")
    if(AGNUS_SDL2_DLOPEN_BACKENDS)
        message(STATUS "  SDL2 backends ...... dlopen()ed: KMSDRM, EGL/GLES2, "
                       "ALSA, PulseAudio, udev, evdev, Wayland")
        message(STATUS "  sysroot ............ ${AGNUS_SYSROOT}")
    endif()
    message(STATUS "  warnings as errors . ${AGNUS_WERROR}")
    message(STATUS "  static libstdc++ ... ${AGNUS_STATIC_CXX}")
    message(STATUS "  tests .............. ${AGNUS_BUILD_TESTS}")
    message(STATUS "  demos .............. ${AGNUS_BUILD_DEMOS}")
    message(STATUS "    coppers (2D) ..... ${AGNUS_BUILD_DEMOS}")
    message(STATUS "    skratch (gles2) .. ${AGNUS_BUILD_SKRATCH}")
    message(STATUS "    metaballs (gles2)  ${AGNUS_BUILD_METABALLS}")
    message(STATUS "    marchingcubes (gles2) ${AGNUS_BUILD_MARCHINGCUBES}")
    message(STATUS "  agnus-probe ........ ${AGNUS_BUILD_PROBE}")
    message(STATUS "  install package .... ${AGNUS_INSTALL_PACKAGE}")
    message(STATUS "  install prefix ..... ${CMAKE_INSTALL_PREFIX}")
    message(STATUS "")
endfunction()
