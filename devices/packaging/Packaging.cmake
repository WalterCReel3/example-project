# Install layout and packaging.
#
# The original build installed to an in-source dist/ with binaries under bin/.
# That shape is kept — it is convenient for copying onto an SD card — but the
# hard-coded CMAKE_INSTALL_PREFIX override is gone, since it made installing
# anywhere else impossible.
#
# Two layouts are defined here. OnionOS, because that is the device in hand, and
# `portmaster`, the folder-plus-launch-script convention that muOS, Knulli,
# ROCKNIX and the stock-mod firmwares all read ports from, used for the Anbernic
# H700 handhelds. The portmaster layout was written from documentation and from
# the research recorded in planning/2026-12-29-h700-handheld/ and has not been
# put on a card: it is the less verified of the two, and says so in the README
# it generates.
#
# muOS, ArkOS and ROCKNIX have no layouts of their own for the reason this file
# has always given: confirming a layout needs a real SD card rather than
# documentation. `portmaster` reaches them only through PortMaster's convention.
#
# The Onion layout here was taken from real packages in OnionUI/Onion and
# OnionUI/Ports-Collection, not from a guide. Reasoning, and what remains
# unverified on hardware, in planning/2026-07-27-onion-bundle/.

include_guard(GLOBAL)
include(GNUInstallDirs)

# ---------------------------------------------------------------------------
# Assets
# ---------------------------------------------------------------------------
#
# data/ is installed next to the binary rather than under share/, because that
# is the layout rig::asset_path() resolves: $AGNUS_DATA_DIR, then data/ beside
# the executable, then the working directory. A firmware launcher that cd's
# elsewhere is the case the second rule exists for, so this rule is load-bearing
# and states why rather than being a workaround for a path bug.

install(DIRECTORY "${CMAKE_SOURCE_DIR}/data/"
        DESTINATION "${CMAKE_INSTALL_BINDIR}/data"
        COMPONENT runtime)

# ---------------------------------------------------------------------------
# Handheld bundles
# ---------------------------------------------------------------------------

# AGNUS_TARGET_FIRMWARE selects the bundle layout. It is separate from
# AGNUS_TARGET_ID because one target id can boot more than one firmware: a Miyoo
# Mini runs stock or OnionOS, and the Mini Flip may well run something else again
# on the same SSD202D. `none` produces the plain prefix tree and nothing else.
set(AGNUS_TARGET_FIRMWARE "" CACHE STRING
    "Handheld bundle layout: onion, portmaster, or none")
set_property(CACHE AGNUS_TARGET_FIRMWARE PROPERTY STRINGS none onion portmaster)

# Which assets a bundle carries is a property of the program, not of packaging:
# coppers opens five files out of the twenty in data/. Shipping the rest would
# put assets of unknown provenance on an SD card for no reason — see
# data/PROVENANCE.md. The list lives on the target, beside the code that opens
# them, and is read back here.
#
#   set_property(TARGET coppers PROPERTY AGNUS_BUNDLE_ASSETS glyphs-16x16.png ...)
define_property(TARGET PROPERTY AGNUS_BUNDLE_ASSETS
    BRIEF_DOCS "Files under data/ this target opens at run time"
    FULL_DOCS  "Asset filenames, relative to data/, copied into a firmware bundle")

# ---------------------------------------------------------------------------
# OnionOS — App/<Name>/, verified against OnionUI/Onion's own packages
# ---------------------------------------------------------------------------
#
# An App is a self-contained directory holding config.json and launch.sh, which
# is a better fit for coppers than the Ports layout: Ports scatter a payload, a
# shortcut script and cover art across three trees and are built around
# launch_retroarch.sh. An App directory is also exactly what rig::asset_path()
# resolves against without help.
#
# The layout is named for Onion because that is where it was read from, but it
# is stock MainUI's: the same staged directory, unmodified, was listed and
# launched by the stock firmware's Apps menu on 2026-07-30. So `onion` here is
# narrower than what this bundle actually runs on. Renaming the firmware value
# is deferred until a second firmware needs a genuinely different layout —
# see docs/MIYOO-MINI.md § 6.1.
#
# The bundle is a directory to copy onto an SD card, plus a tarball of it. Not
# CPack: its value is metadata and generators, and this firmware consumes
# neither — Onion's own distribution format is a .7z of precisely this tree.

# The vendored SDL2 declares libGLESv2.so as NEEDED and references not one
# symbol from it, so the loader maps 21.8 MB of SwiftShader before main() to
# satisfy a reference that does not exist. Dropping the entry is what
# `ld --as-needed` would have done at link time had the vendor passed the flag.
#
# ON by default because the bundle is otherwise three quarters GL that nothing
# on a device with no GPU can call. Turn it off to ship the runtime exactly as
# the vendor built it.
option(AGNUS_ONION_DROP_GLES
       "Drop the unused libGLESv2.so dependency from the bundled SDL2" ON)

# Appends the strip step to a bundle, and takes the library out of the list of
# files to stage. Both halves are conditional on the same thing, so they cannot
# disagree: a bundle either carries libGLESv2.so and depends on it, or carries
# neither.
#
# The removal is guarded by the symbol comparison that justifies it, evaluated
# at build time against the library actually being shipped — see
# scripts/drop-unused-needed.sh and planning/2026-07-29-gles-free-runtime/.
function(_agnus_onion_drop_gles app_dir libs_var out_command)
    set(${out_command} "" PARENT_SCOPE)

    if(NOT AGNUS_ONION_DROP_GLES)
        return()
    endif()

    # Absolute, because the strip step runs from the build directory rather than
    # from wherever AGNUS_ONION_SDL2_RUNTIME was written relative to.
    get_filename_component(runtime_dir "${AGNUS_ONION_SDL2_RUNTIME}" ABSOLUTE)
    set(provider "${runtime_dir}/libGLESv2.so")
    if(NOT EXISTS "${provider}")
        # A runtime that never carried it. Nothing to do, and not a problem.
        return()
    endif()

    # Optional tools rather than requirements: a host without them ships the
    # larger bundle, which is correct, just bigger. readelf is as load-bearing
    # as patchelf here — without it the check cannot run, and the removal stays
    # conditional on the check rather than on the tool that performs it.
    find_program(AGNUS_READELF NAMES readelf)
    find_program(AGNUS_PATCHELF NAMES patchelf)
    if(NOT AGNUS_READELF OR NOT AGNUS_PATCHELF)
        message(STATUS
            "  keeping libGLESv2.so (21.8 MB) — needs readelf and patchelf, and "
            "one of them is missing. The toolchain image carries both; rebuild "
            "it if it predates devices/docker/miyoomini.Dockerfile's patchelf "
            "layer.")
        return()
    endif()

    # By name rather than by path: the glob and the normalisation above need not
    # produce the same spelling of the same file.
    list(FILTER ${libs_var} EXCLUDE REGEX "/libGLESv2\\.so$")
    set(${libs_var} "${${libs_var}}" PARENT_SCOPE)

    set(${out_command}
        COMMAND "${CMAKE_COMMAND}" -E env
                "READELF=${AGNUS_READELF}" "PATCHELF=${AGNUS_PATCHELF}"
                "${CMAKE_SOURCE_DIR}/scripts/drop-unused-needed.sh"
                "${app_dir}/lib/libSDL2-2.0.so.0" "libGLESv2.so"
                "${provider}" "${app_dir}/lib/libGLESv2.so"
        PARENT_SCOPE)

    message(STATUS "  dropping the unused libGLESv2.so dependency (21.8 MB)")
endfunction()

# Stages one App/<Dir>/ and returns the commands that populate it.
#
# Split out because the bundle carries several of them. MainUI builds its Apps menu
# from App/<Dir>/config.json, one entry per directory, so two menu entries means
# two directories — there is no way to put a second launchable thing behind one
# config.json, and a variable in local.env would have meant editing a text file
# on the SD card to switch between them.
#
# Each directory is self-contained, including its own copy of libSDL2. Sharing
# one lib/ between them by relative path would save 1.5 MB and make either
# directory unusable if the other were deleted, which is not how anyone treats a
# folder in an Apps menu.
function(_agnus_onion_app out_commands)
    cmake_parse_arguments(APP "" "DIR;TARGET;LABEL;DESCRIPTION;ARGS;REPORT" "" ${ARGN})

    set(app_dir "${AGNUS_ONION_BUNDLE_ROOT}/App/${APP_DIR}")

    # Consumed by both templates through configure_file below.
    set(AGNUS_BUNDLE_DIR         "${APP_DIR}")
    set(AGNUS_BUNDLE_BINARY      "${APP_TARGET}")
    set(AGNUS_BUNDLE_LABEL       "${APP_LABEL}")
    set(AGNUS_BUNDLE_DESCRIPTION "${APP_DESCRIPTION}")
    set(AGNUS_BUNDLE_ARGS        "${APP_ARGS}")
    set(AGNUS_BUNDLE_REPORT      "${APP_REPORT}")

    # The theme-relative convention every Onion app uses. Nothing installs this
    # file — an icon has not been drawn, and writing into the user's theme
    # directory to add one would be overreach. A missing icon is cosmetic.
    set(AGNUS_BUNDLE_ICON "../../Icons/Default/app/${APP_TARGET}.png")

    configure_file("${CMAKE_SOURCE_DIR}/devices/packaging/templates/onion/config.json.in"
                   "${app_dir}/config.json" @ONLY)
    configure_file("${CMAKE_SOURCE_DIR}/devices/packaging/templates/onion/launch.sh.in"
                   "${app_dir}/launch.sh" @ONLY)
    file(CHMOD "${app_dir}/launch.sh"
         PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE
                     GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)

    set(commands
        COMMAND "${CMAKE_COMMAND}" -E make_directory "${app_dir}/lib"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different
                "$<TARGET_FILE:${APP_TARGET}>" "${app_dir}/${APP_TARGET}")

    # Strip the staged copy, never the one in build/.
    #
    # A Release build here still carries debug info — not from our flags, which
    # are -Os -DNDEBUG with no -g, but from the toolchain's static libstdc++ and
    # libgcc, which -static-libstdc++ links in along with their debug sections.
    # It is proportional to how much of that gets instantiated, so it hits the
    # binaries that use the most templates hardest: sprites was 8.79 MB against
    # coppers' 2.98 MB for 1.67 MB and 1.60 MB of actual code.
    #
    # None of it is usable on the device — there is no debugger there and the
    # binary that would be symbolised is this stripped copy — so it is pure SD
    # card. sprites goes 8.79 MB -> 1.71 MB. The unstripped binary stays in
    # build/ for anything that wants to symbolise a backtrace off-device.
    if(CMAKE_STRIP)
        list(APPEND commands
            COMMAND "${CMAKE_STRIP}" "${app_dir}/${APP_TARGET}")
    else()
        message(WARNING
            "No CMAKE_STRIP for this toolchain, so ${APP_TARGET} ships with its "
            "debug sections. Harmless, but several times larger than it needs "
            "to be on the card.")
    endif()

    # Assets, from the property the target carries. Optional: agnus-diag draws
    # everything it needs and opens no files, so it has no such property and
    # gets no data/ directory rather than an empty one.
    get_target_property(assets ${APP_TARGET} AGNUS_BUNDLE_ASSETS)
    if(assets)
        list(APPEND commands
            COMMAND "${CMAKE_COMMAND}" -E make_directory "${app_dir}/data")
        foreach(asset IN LISTS assets)
            if(NOT EXISTS "${CMAKE_SOURCE_DIR}/data/${asset}")
                message(FATAL_ERROR
                    "Target '${APP_TARGET}' lists bundle asset 'data/${asset}', "
                    "which does not exist.")
            endif()
            list(APPEND commands
                COMMAND "${CMAKE_COMMAND}" -E copy_if_different
                        "${CMAKE_SOURCE_DIR}/data/${asset}"
                        "${app_dir}/data/${asset}")
        endforeach()
    endif()

    # The SDL2 runtime.
    #
    # Two sources, and the first is now the normal one:
    #
    #   AGNUS_MINI_SDL2       we built it — pinned upstream 2.32.10 with the
    #                         SSD202D drivers grafted in. One file, no EGL, no
    #                         GLESv2, no json-c.
    #   AGNUS_ONION_SDL2_RUNTIME  a directory of prebuilt .so files somebody
    #                         else built. The route until 2026-08-01, kept as
    #                         the escape hatch and for comparing against.
    #
    # Copied under its SONAME rather than its versioned filename, and NOT as a
    # symlink: an SD card is FAT32 and symlinks do not survive the copy. The
    # loader asks for libSDL2-2.0.so.0, so that is what the file is called.
    if(AGNUS_MINI_SDL2)
        list(APPEND commands
            COMMAND "${CMAKE_COMMAND}" -E copy_if_different
                    "$<TARGET_FILE:SDL2>" "${app_dir}/lib/libSDL2-2.0.so.0")
    elseif(AGNUS_ONION_SDL2_RUNTIME)
        file(GLOB runtime_libs "${AGNUS_ONION_SDL2_RUNTIME}/*.so*")
        _agnus_onion_drop_gles("${app_dir}" runtime_libs gles_command)
        list(APPEND commands
            COMMAND "${CMAKE_COMMAND}" -E copy_if_different
                    ${runtime_libs} "${app_dir}/lib/"
            ${gles_command})
    endif()

    set(${out_commands} "${commands}" PARENT_SCOPE)
    message(STATUS "  App/${APP_DIR}/  -> ${APP_LABEL}")
endfunction()

function(_agnus_add_onion_bundle target)
    set(AGNUS_ONION_BUNDLE_ROOT "${CMAKE_BINARY_DIR}/bundle/onion")

    if(NOT AGNUS_MINI_SDL2 AND NOT AGNUS_ONION_SDL2_RUNTIME)
        message(WARNING
            "The bundle will carry no libSDL2-2.0.so.0 and launch.sh will refuse "
            "to start. Either build one — AGNUS_MINI_SDL2=ON, which is the "
            "default on this target — or point AGNUS_ONION_SDL2_RUNTIME at a "
            "directory holding a prebuilt SDL2 for this panel.")
    elseif(AGNUS_ONION_SDL2_RUNTIME AND NOT AGNUS_MINI_SDL2 AND
           NOT EXISTS "${AGNUS_ONION_SDL2_RUNTIME}/libSDL2-2.0.so.0")
        message(FATAL_ERROR
            "AGNUS_ONION_SDL2_RUNTIME='${AGNUS_ONION_SDL2_RUNTIME}' holds no "
            "libSDL2-2.0.so.0.")
    endif()

    get_target_property(assets ${target} AGNUS_BUNDLE_ASSETS)
    if(NOT assets)
        message(FATAL_ERROR
            "Target '${target}' has no AGNUS_BUNDLE_ASSETS property, so a bundle "
            "cannot know which files under data/ to carry. Set it in "
            "${target}/CMakeLists.txt.")
    endif()

    message(STATUS "Onion bundle: `cmake --build . --target bundle-onion`")

    _agnus_onion_app(demo_commands
        DIR         "Coppers"
        TARGET      "${target}"
        LABEL       "Coppers"
        DESCRIPTION "Copper bars, and a fill-rate measurement"
        ARGS        "$COPPERS_ARGS")

    # The diagnostics tool gets its own entry rather than a flag on the demo's.
    # It is the thing to reach for when the demo does something unexplained, and
    # needing to edit a file on the SD card to get at it — with the device in
    # hand and the demo misbehaving — is exactly the wrong moment for that.
    set(bundle_depends)

    # The sprites demo is the 2D game path — atlas, animation, tilemap — where
    # coppers is the raster one. It gets its own entry for the same reason
    # agnus-diag does: reaching it should not mean editing a file on the card
    # with the device in hand.
    if(TARGET sprites)
        _agnus_onion_app(sprites_commands
            DIR         "Sprites"
            TARGET      "sprites"
            LABEL       "Sprites"
            DESCRIPTION "Atlas, animation and tilemap, with a fill-rate report"
            ARGS        "$SPRITES_ARGS"
            REPORT      ".local/share/agnus/sprites/sprites.log")
        list(APPEND bundle_depends sprites)
    endif()

    # The game. REPORT is its own log: util::log_* writes to that file and not
    # to stderr once it is open, so without folding it back the launcher's
    # stdout.log would carry one printf line and an exit status.
    #
    # The default arguments are --software --verbose, and only the default. The
    # `Miyoo Mini` render driver ignores SDL_RenderClear, and orchard's sky is a
    # clear with no backdrop layer over it, so on that driver nothing paints
    # three quarters of the frame. --verbose logs each key as it arrives: Jump
    # is on a binding no device run has confirmed, and the keysym that did
    # arrive is what a second trip to the device would otherwise be for.
    #
    # `${VAR-word}` substitutes only when the variable is unset: ORCHARD_ARGS in
    # local.env, even set to nothing, replaces the default WHOLE — including
    # --software — and is how the other driver gets measured.
    if(TARGET orchard)
        _agnus_onion_app(orchard_commands
            DIR         "Orchard"
            TARGET      "orchard"
            LABEL       "Orchard"
            DESCRIPTION "The game layer: a level, a player, rules and cues"
            ARGS        "\${ORCHARD_ARGS---software --verbose}"
            REPORT      ".local/share/agnus/orchard/orchard.log")
        list(APPEND bundle_depends orchard)
    endif()

    if(TARGET agnus-diag)
        _agnus_onion_app(diag_commands
            DIR         "AgnusDiag"
            TARGET      "agnus-diag"
            LABEL       "Agnus Diagnostics"
            DESCRIPTION "What this device's SDL2 actually does"
            ARGS        "--out diag.txt"
            REPORT      "diag.txt")
        list(APPEND bundle_depends agnus-diag)
    endif()

    if(AGNUS_MINI_SDL2)
        list(APPEND bundle_depends SDL2)
    endif()

    # The tarball is built from the parent of App/ so it unpacks straight over
    # the root of an SD card, and carries every entry staged above.
    #
    # Named for the project rather than for coppers: it stopped being one demo's
    # bundle when agnus-diag was added, and carries four entries now.
    set(tarball "${CMAKE_SOURCE_DIR}/pkg/agnus-${PROJECT_VERSION}-onion.tar.gz")

    add_custom_target(bundle-onion
        ${demo_commands}
        ${sprites_commands}
        ${orchard_commands}
        ${diag_commands}
        COMMAND "${CMAKE_COMMAND}" -E make_directory "${CMAKE_SOURCE_DIR}/pkg"
        COMMAND "${CMAKE_COMMAND}" -E chdir "${AGNUS_ONION_BUNDLE_ROOT}"
                "${CMAKE_COMMAND}" -E tar czf "${tarball}" App
        DEPENDS ${target} ${bundle_depends}
        COMMENT "Staging ${AGNUS_ONION_BUNDLE_ROOT}/App and writing ${tarball}"
        VERBATIM)

    # Said plainly because it is the one thing about this bundle that is not
    # like the others: SDL2 is a shared object beside the binary rather than
    # linked into it, so the bundle is not self-contained the way every other
    # preset's output is. Since 2026-08-01 we build that object ourselves, which
    # changes where it comes from and not the fact of it.
    if(NOT AGNUS_MINI_SDL2 AND NOT AGNUS_USE_SYSTEM_SDL2)
        message(WARNING
            "Onion bundle built against the pinned upstream SDL2 with no Miyoo "
            "drivers. That build has no video driver for the SSD202D — dummy, "
            "offscreen and wayland only — so it will run headless and draw "
            "nothing on the device. Configure with -DAGNUS_MINI_SDL2=ON, which "
            "is the default on this target. See "
            "planning/2026-07-31-miyoo-sdl2-fork/.")
    endif()
endfunction()

# ---------------------------------------------------------------------------
# PortMaster layout — ports/<Name>.sh + ports/<name>/, for the aarch64 handhelds
# ---------------------------------------------------------------------------
#
# What muOS (through PortMaster), Knulli, ROCKNIX and the stock-mod firmwares
# have in common is the PortMaster port: a launch script at the root of the
# ports folder and a self-contained directory beside it. That is a better target
# than any one firmware's native app format, and it is what keeps the build
# firmware-neutral (planning/2026-12-29-h700-handheld/, decisions 1 and 2).
#
#   ports/
#     Coppers.sh              launcher, one per program
#     0-AGNUS-Survey.sh       the survey: runs the programs, writes agnus-survey/
#     coppers/
#       coppers.aarch64       stripped binary
#       libs.aarch64/         libSDL2-2.0.so.0, only when SDL2 is built shared
#       data/                 this program's AGNUS_BUNDLE_ASSETS
#       licenses/             licence texts, README.txt, CREDITS.txt
#
# Unlike the Onion bundle each launcher chooses between the firmware's SDL2 and
# the bundled one at run time, so the same files serve firmwares that differ in
# which SDL2 can reach the panel. The launcher is
# devices/packaging/templates/portmaster/launch.sh.in.
#
# The zip is named for what it is: a bundle built without a device sysroot links
# glibc 2.36 and will not load on firmware with an older glibc, so
# `-compile-check` is in its name unless AGNUS_BUILD_IS_SHIPPABLE is ON. It is
# useful for checking the layout and for running under qemu, not as the bundle
# to ship.

include("${CMAKE_CURRENT_LIST_DIR}/PortMasterLicenses.cmake")

# The suffix every staged binary carries, as PortMaster ports name theirs.
set(_AGNUS_PM_ARCH "aarch64")

# Stages one program and returns the commands that populate it. Everything it
# generates is written under ${AGNUS_PM_GEN_ROOT} at configure time and copied at
# build time, because the staging tree is emptied on every build.
function(_agnus_portmaster_app out_commands)
    cmake_parse_arguments(APP "" "DIR;SCRIPT;TARGET;LABEL;DESCRIPTION;ARGS;ARGS_HELP;ENVNAME;LOGS;EXTRA" "" ${ARGN})

    set(app_dir "${AGNUS_PM_ROOT}/ports/${APP_DIR}")
    set(gen_dir "${AGNUS_PM_GEN_ROOT}/${APP_DIR}")

    # Consumed by the three templates through configure_file below.
    set(AGNUS_BUNDLE_FOLDER      "${APP_DIR}")
    set(AGNUS_BUNDLE_SCRIPT      "${APP_SCRIPT}")
    set(AGNUS_BUNDLE_BINARY      "${APP_DIR}.${_AGNUS_PM_ARCH}")
    set(AGNUS_BUNDLE_LABEL       "${APP_LABEL}")
    set(AGNUS_BUNDLE_DESCRIPTION "${APP_DESCRIPTION}")
    set(AGNUS_BUNDLE_ARGS        "${APP_ARGS}")
    set(AGNUS_BUNDLE_ARGS_HELP   "${APP_ARGS_HELP}")
    set(AGNUS_BUNDLE_ENVNAME     "${APP_ENVNAME}")
    set(AGNUS_BUNDLE_LOGS        "${APP_LOGS}")
    set(AGNUS_BUNDLE_EXTRA       "${APP_EXTRA}")
    set(AGNUS_BUNDLE_STATUS      "${AGNUS_PM_STATUS}")

    configure_file("${CMAKE_SOURCE_DIR}/devices/packaging/templates/portmaster/launch.sh.in"
                   "${gen_dir}/${APP_SCRIPT}" @ONLY)
    file(CHMOD "${gen_dir}/${APP_SCRIPT}"
         PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE
                     GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)
    configure_file("${CMAKE_SOURCE_DIR}/devices/packaging/templates/portmaster/README.txt.in"
                   "${gen_dir}/README.txt" @ONLY)

    # The credits are written by hand, per program, and checked against the
    # program's asset list: a file added to AGNUS_BUNDLE_ASSETS without a credit
    # stops the configure instead of shipping uncredited.
    set(credits "${CMAKE_SOURCE_DIR}/devices/packaging/templates/portmaster/credits/${APP_TARGET}.txt")
    if(NOT EXISTS "${credits}")
        message(FATAL_ERROR "No credits file for '${APP_TARGET}': ${credits}")
    endif()
    file(READ "${credits}" credits_text)
    get_target_property(assets ${APP_TARGET} AGNUS_BUNDLE_ASSETS)
    if(NOT assets)
        set(assets)
    endif()
    foreach(asset IN LISTS assets)
        string(FIND "${credits_text}" "${asset}" at)
        if(at EQUAL -1)
            message(FATAL_ERROR
                "data/${asset} is bundled with '${APP_TARGET}' but "
                "${credits} does not name it. Add its origin and licence from "
                "data/PROVENANCE.md.")
        endif()
    endforeach()
    configure_file("${credits}" "${gen_dir}/CREDITS.txt" COPYONLY)

    set(commands
        COMMAND "${CMAKE_COMMAND}" -E make_directory "${app_dir}"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different
                "${gen_dir}/${APP_SCRIPT}" "${AGNUS_PM_ROOT}/ports/${APP_SCRIPT}"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different
                "${gen_dir}/README.txt" "${app_dir}/README.txt"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different
                "${gen_dir}/CREDITS.txt" "${app_dir}/CREDITS.txt"
        COMMAND "${CMAKE_COMMAND}" -E copy_directory
                "${AGNUS_PM_LICENSES}" "${app_dir}/licenses"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different
                "$<TARGET_FILE:${APP_TARGET}>" "${app_dir}/${AGNUS_BUNDLE_BINARY}")

    # A binary linked against a shared SDL2 carries the build tree's lib/ as its
    # RUNPATH. That path does not exist on a device, so it is harmless to the
    # loader, but it is a build-machine path inside a shipped file, and a library
    # of the same name that happened to sit there would be found ahead of the
    # firmware's. patchelf is optional, as it is for the Onion bundle: without
    # it the bundle is larger by nothing and the path stays.
    if(AGNUS_PM_SDL2_SHARED AND AGNUS_PM_PATCHELF)
        list(APPEND commands
            COMMAND "${AGNUS_PM_PATCHELF}" --remove-rpath
                    "${app_dir}/${AGNUS_BUNDLE_BINARY}")
    endif()

    # The staged copy is stripped, never the one in the build tree; see the
    # Onion function above for the size reasoning.
    if(CMAKE_STRIP)
        list(APPEND commands
            COMMAND "${CMAKE_STRIP}" "${app_dir}/${AGNUS_BUNDLE_BINARY}")
    else()
        message(WARNING
            "No CMAKE_STRIP for this toolchain, so ${APP_TARGET} ships with its "
            "debug sections. Harmless, but several times larger than it needs "
            "to be on the card.")
    endif()

    # Assets, from the property the target carries. data/ is created whether or
    # not there are any: rig::asset_path() logs a warning when no data/ sits
    # beside the executable, and agnus-probe, which has no assets, still reads
    # an optional data/gamecontrollerdb.txt (--input) that the operator puts there.
    list(APPEND commands
        COMMAND "${CMAKE_COMMAND}" -E make_directory "${app_dir}/data")
    if(assets)
        foreach(asset IN LISTS assets)
            if(NOT EXISTS "${CMAKE_SOURCE_DIR}/data/${asset}")
                message(FATAL_ERROR
                    "Target '${APP_TARGET}' lists bundle asset 'data/${asset}', "
                    "which does not exist.")
            endif()
            get_filename_component(asset_subdir "${asset}" DIRECTORY)
            list(APPEND commands
                COMMAND "${CMAKE_COMMAND}" -E make_directory
                        "${app_dir}/data/${asset_subdir}"
                COMMAND "${CMAKE_COMMAND}" -E copy_if_different
                        "${CMAKE_SOURCE_DIR}/data/${asset}"
                        "${app_dir}/data/${asset}")
        endforeach()
    endif()

    # SDL2, when it is a shared library: the loader asks for libSDL2-2.0.so.0, so
    # that is the file's name, and it is a copy rather than a symlink because the
    # SD card is FAT32 or exFAT. When SDL2 is linked statically — which every
    # compile-check build is — the program has no such dependency and there is
    # nothing to ship; the launcher notices and says so.
    if(AGNUS_PM_SDL2_SHARED)
        list(APPEND commands
            COMMAND "${CMAKE_COMMAND}" -E make_directory
                    "${app_dir}/libs.${_AGNUS_PM_ARCH}"
            COMMAND "${CMAKE_COMMAND}" -E copy_if_different
                    "$<TARGET_SONAME_FILE:${AGNUS_SDL2_TARGET}>"
                    "${app_dir}/libs.${_AGNUS_PM_ARCH}/libSDL2-2.0.so.0")
        if(CMAKE_STRIP)
            list(APPEND commands
                COMMAND "${CMAKE_STRIP}" --strip-unneeded
                        "${app_dir}/libs.${_AGNUS_PM_ARCH}/libSDL2-2.0.so.0")
        endif()
    endif()

    set(${out_commands} "${commands}" PARENT_SCOPE)
    message(STATUS "  ports/${APP_SCRIPT}  -> ${APP_LABEL}")
endfunction()

function(_agnus_add_portmaster_bundle)
    if(NOT TARGET coppers)
        message(FATAL_ERROR
            "AGNUS_TARGET_FIRMWARE=portmaster needs the coppers target, which "
            "is not being built. Check AGNUS_BUILD_DEMOS.")
    endif()

    set(AGNUS_PM_ROOT     "${CMAKE_BINARY_DIR}/bundle/portmaster")
    set(AGNUS_PM_GEN_ROOT "${CMAKE_BINARY_DIR}/portmaster-gen")
    set(AGNUS_PM_LICENSES "${CMAKE_BINARY_DIR}/portmaster-licenses")

    # Whether this configuration produces a libSDL2 to ship. The target is
    # resolved to the real one first: add_dependencies does not take an alias.
    set(AGNUS_PM_SDL2_SHARED OFF)
    set(sdl_dependency)
    if(AGNUS_SDL2_TARGET AND TARGET ${AGNUS_SDL2_TARGET})
        get_target_property(sdl_type ${AGNUS_SDL2_TARGET} TYPE)
        if(sdl_type STREQUAL "SHARED_LIBRARY")
            set(AGNUS_PM_SDL2_SHARED ON)
            get_target_property(sdl_real ${AGNUS_SDL2_TARGET} ALIASED_TARGET)
            if(sdl_real)
                set(sdl_dependency ${sdl_real})
            else()
                set(sdl_dependency ${AGNUS_SDL2_TARGET})
            endif()
        endif()
    endif()

    find_program(AGNUS_PM_PATCHELF NAMES patchelf)
    if(AGNUS_PM_SDL2_SHARED AND NOT AGNUS_PM_PATCHELF)
        message(STATUS
            "  patchelf not found: staged binaries keep the build tree's RUNPATH")
    endif()

    if(AGNUS_BUILD_IS_SHIPPABLE)
        set(name_suffix "")
        if(AGNUS_TARGET_ID STREQUAL "h700")
            # The image sets AGNUS_H700_IMAGE (devices/docker/h700.Dockerfile),
            # and its sysroot is the one its last step checks; any other sysroot
            # is the caller's, and nothing here knows its glibc.
            if(DEFINED ENV{AGNUS_H700_IMAGE})
                set(_agnus_pm_built "Built with GCC ${CMAKE_CXX_COMPILER_VERSION} against a Debian 11 sysroot (glibc 2.31; scripts/h700-docker.sh).")
            else()
                set(_agnus_pm_built "Built with GCC ${CMAKE_CXX_COMPILER_VERSION} against a sysroot outside scripts/h700-docker.sh (its glibc is that sysroot's).")
            endif()
        else()
            set(_agnus_pm_built "Cross-compiled against a sysroot.")
        endif()
        set(AGNUS_PM_STATUS
            "${_agnus_pm_built} Nothing in this bundle has been run on\nreal hardware.")
    else()
        set(name_suffix "-compile-check")
        set(AGNUS_PM_STATUS
            "COMPILE-CHECK BUILD. Built with the host's cross compiler and no device\nsysroot, so it needs glibc 2.36: it will not load on firmware with an older\nglibc, and it is a compile-check build, not the shippable one. It exists to\ncheck the layout and to run under qemu. Rebuild with the h700-sysroot preset\n(GCC 10 against a bullseye sysroot; scripts/h700-docker.sh, docs/H700.md) for\na bundle meant for a device. Nothing in this bundle has been run on real hardware.")
    endif()

    agnus_stage_portmaster_licenses("${AGNUS_PM_LICENSES}")
    message(STATUS "PortMaster bundle: `cmake --build . --target bundle-portmaster`")

    set(commands)
    set(bundle_depends)
    # One line per program for the survey launcher: folder|launcher|env name|
    # kind|program log|arguments. `probe` runs bare, `demo` takes --screenshot and
    # --seconds. The program log is the file the launcher folds into log.txt (the
    # same path as LOGS below), relative to the program's folder, and empty for a
    # program with none; the survey copies it after each run.
    set(survey_lines)

    _agnus_portmaster_app(app_commands
        DIR         "coppers"
        SCRIPT      "Coppers.sh"
        TARGET      "coppers"
        LABEL       "Coppers"
        DESCRIPTION "Copper bars, and a fill-rate measurement"
        ARGS        "\${COPPERS_ARGS-}"
        ARGS_HELP   "--cpu-scroller --no-hud"
        ENVNAME     "COPPERS"
        LOGS        "\".local/share/agnus/coppers/coppers.log\""
        EXTRA       "")
    list(APPEND commands ${app_commands})
    list(APPEND bundle_depends coppers)
    list(APPEND survey_lines "coppers|Coppers.sh|COPPERS|demo|.local/share/agnus/coppers/coppers.log|")

    if(TARGET orchard)
        # --software is NOT a default here, unlike the Onion bundle. It was put
        # there for the Miyoo Mini's render driver, which ignores SDL_RenderClear;
        # on the H700's Mali the accelerated renderer is the point of the
        # hardware. If the picture is wrong, ORCHARD_ARGS="--software --verbose"
        # is the first thing to try, and the README says so.
        _agnus_portmaster_app(app_commands
            DIR         "orchard"
            SCRIPT      "Orchard.sh"
            TARGET      "orchard"
            LABEL       "Orchard"
            DESCRIPTION "The game layer: a level, a player, rules and cues"
            ARGS        "\${ORCHARD_ARGS---verbose}"
            ARGS_HELP   "--software --verbose"
            ENVNAME     "ORCHARD"
            LOGS        "\".local/share/agnus/orchard/orchard.log\""
            EXTRA       "The default is --verbose (it logs each key as it arrives, which is what\nconfirms the button mapping). --software forces SDL's software renderer and is\nleft off, because on this GPU the accelerated renderer is the point. If the\npicture is wrong, set ORCHARD_ARGS=\"--software --verbose\" in local.env and\ncompare.\n")
        list(APPEND commands ${app_commands})
        list(APPEND bundle_depends orchard)
        # --verbose is the launcher's own default, which a set ORCHARD_ARGS
        # replaces, so the survey passes it on.
        list(APPEND survey_lines "orchard|Orchard.sh|ORCHARD|demo|.local/share/agnus/orchard/orchard.log|--verbose")
    endif()

    if(TARGET sprites)
        _agnus_portmaster_app(app_commands
            DIR         "sprites"
            SCRIPT      "Sprites.sh"
            TARGET      "sprites"
            LABEL       "Sprites"
            DESCRIPTION "Atlas, animation and tilemap, with a fill-rate report"
            ARGS        "\${SPRITES_ARGS-}"
            ARGS_HELP   "--tilemap"
            ENVNAME     "SPRITES"
            LOGS        "\".local/share/agnus/sprites/sprites.log\""
            EXTRA       "")
        list(APPEND commands ${app_commands})
        list(APPEND bundle_depends sprites)
        list(APPEND survey_lines "sprites|Sprites.sh|SPRITES|demo|.local/share/agnus/sprites/sprites.log|")
    endif()

    if(TARGET agnus-probe)
        _agnus_portmaster_app(app_commands
            DIR         "agnus-probe"
            SCRIPT      "Agnus-Probe.sh"
            TARGET      "agnus-probe"
            LABEL       "Agnus Probe"
            DESCRIPTION "What this device's SDL2 and display actually offer"
            ARGS        "\${PROBE_ARGS-}"
            ARGS_HELP   ""
            ENVNAME     "PROBE"
            LOGS        "\"\""
            EXTRA       "agnus-probe prints the SDL2 version it compiled against and the one that\nloaded, the video drivers and displays, GL/GLES capabilities, audio devices\nand joysticks with their GUIDs. Its whole output is log.txt. Run it first on a\nnew device.\n\nPROBE_ARGS=\"--input 30\" in local.env makes it also wait 30 seconds for\nbutton presses and report what SDL makes of the device. It then reads\ndata/gamecontrollerdb.txt, if you have put one there, as the programs do.\nWith no PROBE_ARGS it opens no files of its own.\n")
        list(APPEND commands ${app_commands})
        list(APPEND bundle_depends agnus-probe)
        list(APPEND survey_lines "agnus-probe|Agnus-Probe.sh|PROBE|probe||")
    endif()

    # The survey launcher: first in a menu that sorts by name, and without spaces
    # in it because nothing known says how a firmware menu quotes a path.
    set(survey_script "0-AGNUS-Survey.sh")
    set(AGNUS_SURVEY_FOLDER "agnus-survey")
    string(JOIN "\n" AGNUS_SURVEY_TABLE ${survey_lines})
    if(AGNUS_BUILD_IS_SHIPPABLE)
        if(AGNUS_TARGET_ID STREQUAL "h700")
            if(DEFINED ENV{AGNUS_H700_IMAGE})
                set(AGNUS_SURVEY_BUILD "built with GCC ${CMAKE_CXX_COMPILER_VERSION} against a Debian 11 sysroot (glibc 2.31)")
            else()
                set(AGNUS_SURVEY_BUILD "built with GCC ${CMAKE_CXX_COMPILER_VERSION} against a sysroot outside scripts/h700-docker.sh")
            endif()
        else()
            set(AGNUS_SURVEY_BUILD "cross-compiled against a sysroot")
        endif()
    else()
        set(AGNUS_SURVEY_BUILD "COMPILE-CHECK build, which needs glibc 2.36 and is not the shippable one")
    endif()
    configure_file("${CMAKE_SOURCE_DIR}/devices/packaging/templates/portmaster/survey.sh.in"
                   "${AGNUS_PM_GEN_ROOT}/survey/${survey_script}" @ONLY)
    file(CHMOD "${AGNUS_PM_GEN_ROOT}/survey/${survey_script}"
         PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE
                     GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)
    list(APPEND commands
        COMMAND "${CMAKE_COMMAND}" -E make_directory "${AGNUS_PM_ROOT}/ports"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different
                "${AGNUS_PM_GEN_ROOT}/survey/${survey_script}"
                "${AGNUS_PM_ROOT}/ports/${survey_script}")
    message(STATUS "  ports/${survey_script}  -> AGNUS Survey")

    if(sdl_dependency)
        list(APPEND bundle_depends ${sdl_dependency})
    endif()

    set(archive "${CMAKE_SOURCE_DIR}/pkg/agnus-${PROJECT_VERSION}-${AGNUS_TARGET_ID}-portmaster${name_suffix}.zip")

    # The archive is built from the parent of ports/ so it unpacks straight over
    # the root of the ports folder's parent, and carries every program staged
    # above. Emptied first, so a program or file that has gone from the build
    # does not linger in the next bundle. The archive is replaced rather than
    # updated, for the same reason.
    add_custom_target(bundle-portmaster
        COMMAND "${CMAKE_COMMAND}" -E remove_directory "${AGNUS_PM_ROOT}"
        ${commands}
        COMMAND "${CMAKE_COMMAND}" -E make_directory "${CMAKE_SOURCE_DIR}/pkg"
        COMMAND "${CMAKE_COMMAND}" -E remove -f "${archive}"
        COMMAND "${CMAKE_COMMAND}" -E chdir "${AGNUS_PM_ROOT}"
                "${CMAKE_COMMAND}" -E tar cf "${archive}" --format=zip ports
        DEPENDS ${bundle_depends}
        COMMENT "Staging ${AGNUS_PM_ROOT}/ports and writing ${archive}"
        VERBATIM)

    if(NOT AGNUS_PM_SDL2_SHARED)
        message(STATUS
            "  SDL2 is linked statically: no libs.aarch64/. The shippable "
            "build builds it shared (task h700-shippable-cmake).")
    endif()
endfunction()

function(agnus_add_handheld_bundle)
    if(NOT AGNUS_TARGET_IS_HANDHELD)
        return()
    endif()

    if(AGNUS_TARGET_FIRMWARE STREQUAL "onion")
        if(NOT TARGET coppers)
            message(FATAL_ERROR
                "AGNUS_TARGET_FIRMWARE=onion needs the coppers target, which is "
                "not being built. Check AGNUS_BUILD_DEMOS.")
        endif()
        _agnus_add_onion_bundle(coppers)
        return()
    endif()

    if(AGNUS_TARGET_FIRMWARE STREQUAL "portmaster")
        if(AGNUS_TARGET_ID STREQUAL "miyoomini")
            message(FATAL_ERROR
                "AGNUS_TARGET_FIRMWARE=portmaster is for the aarch64 handhelds. "
                "The Miyoo Mini is armv7: use onion.")
        endif()
        _agnus_add_portmaster_bundle()
        return()
    endif()

    if(NOT AGNUS_TARGET_FIRMWARE STREQUAL "" AND
       NOT AGNUS_TARGET_FIRMWARE STREQUAL "none")
        message(FATAL_ERROR
            "Unknown AGNUS_TARGET_FIRMWARE '${AGNUS_TARGET_FIRMWARE}'. "
            "Implemented: onion, portmaster. Native muOS, ArkOS and ROCKNIX "
            "layouts are unconfirmed — see "
            "planning/2026-07-25-packaging-distribution/.")
    endif()

    # Reported rather than silently skipped, so it is obvious that `install`
    # produces a prefix tree and not a firmware-ready bundle.
    message(STATUS
        "Handheld target '${AGNUS_TARGET_ID}': `install` gives a plain "
        "bin/ + bin/data/ tree.")

    # Onion is a Miyoo firmware, so suggesting it on an Anbernic would be
    # pointing at the wrong SD card.
    if(AGNUS_TARGET_ID STREQUAL "miyoomini")
        message(STATUS
            "  No firmware bundle — pass -DAGNUS_TARGET_FIRMWARE=onion for the "
            "OnionOS layout.")
    else()
        message(STATUS
            "  No firmware bundle — pass -DAGNUS_TARGET_FIRMWARE=portmaster for "
            "the PortMaster layout. Native muOS, ArkOS and ROCKNIX layouts are "
            "unconfirmed. See planning/2026-07-25-packaging-distribution/")
    endif()
endfunction()

# ---------------------------------------------------------------------------
# CPack
# ---------------------------------------------------------------------------
#
# TGZ only. A tarball of the install tree is genuinely useful for getting a build
# onto a device; DEB/RPM are not, since no handheld firmware uses a package
# manager and Steam takes a depot directory.

set(CPACK_PACKAGE_NAME "agnus-${AGNUS_TARGET_ID}")
set(CPACK_PACKAGE_VERSION "${PROJECT_VERSION}")
set(CPACK_PACKAGE_DESCRIPTION_SUMMARY "${PROJECT_DESCRIPTION}")
set(CPACK_PACKAGE_FILE_NAME "agnus-${PROJECT_VERSION}-${AGNUS_TARGET_ID}")
set(CPACK_PACKAGE_DIRECTORY "${CMAKE_SOURCE_DIR}/pkg")
set(CPACK_GENERATOR "TGZ")
set(CPACK_SOURCE_GENERATOR "TGZ")
set(CPACK_VERBATIM_VARIABLES ON)

include(CPack)
