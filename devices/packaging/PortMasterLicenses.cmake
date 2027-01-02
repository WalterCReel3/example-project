# Licence texts for a PortMaster-layout bundle.
#
# Every bundle carries licenses/ with the text of every third-party licence that
# attaches to what is compiled into its programs or shipped beside them. The
# texts are read from the pinned source trees FetchContent already holds, so
# they are the pinned versions' own words and move with the pins; nothing here is
# a paraphrase.
#
# Two kinds of source:
#
#   whole files   a LICENSE or COPYING in the upstream tree, copied verbatim.
#   excerpts      single-header libraries carry their licence inside the header.
#                 The block between two literal markers is copied verbatim. A
#                 marker that is not found is a FATAL_ERROR, so a pin bump that
#                 moves or rewords a notice stops the configure rather than
#                 shipping an empty file.
#
# Every bundle gets the full set, whichever codecs or image formats a given
# configuration compiles in: a superset is correct, and a per-configuration list
# would be a second thing to keep in step with cmake/Dependencies.cmake.
#
# What is not here: the programs' own licence (the repository has none), and
# libstdc++/libgcc, which are linked statically under the GCC Runtime Library
# Exception. See licenses/NOTICES.txt, which is
# devices/packaging/templates/portmaster/NOTICES.txt and states both.

include_guard(GLOBAL)

# Copies one file whole. `dest` is a name inside the licences directory.
function(_agnus_licence_file out_dir dest src)
    if(NOT EXISTS "${src}")
        message(FATAL_ERROR
            "Licence file '${src}' (for licenses/${dest}) does not exist. A "
            "dependency pin changed shape; update devices/packaging/PortMasterLicenses.cmake.")
    endif()
    file(COPY_FILE "${src}" "${out_dir}/${dest}")
    set_property(GLOBAL APPEND PROPERTY AGNUS_PM_STAGED_LICENCE_SOURCES "${src}")
endfunction()

# Copies the text from the first `begin` through the first `end` after it, or
# through the last `end` in the file when LAST is given (the licence at the foot
# of a header that repeats a marker inside it).
function(_agnus_licence_excerpt out_dir dest src label begin end)
    cmake_parse_arguments(X "LAST" "" "" ${ARGN})
    if(NOT EXISTS "${src}")
        message(FATAL_ERROR
            "Licence source '${src}' (for licenses/${dest}) does not exist.")
    endif()
    file(READ "${src}" text)
    string(FIND "${text}" "${begin}" first)
    if(first EQUAL -1)
        message(FATAL_ERROR
            "licenses/${dest}: marker '${begin}' not found in ${src}.")
    endif()
    # From the start of the line the marker is on, so a block comment's own
    # leading characters are kept and the text reads as it does in the source.
    string(SUBSTRING "${text}" 0 ${first} before)
    string(FIND "${before}" "\n" newline REVERSE)
    if(newline EQUAL -1)
        set(line_start 0)
    else()
        math(EXPR line_start "${newline} + 1")
    endif()
    string(SUBSTRING "${text}" ${line_start} -1 tail)
    if(X_LAST)
        string(FIND "${tail}" "${end}" last REVERSE)
    else()
        string(FIND "${tail}" "${end}" last)
    endif()
    if(last EQUAL -1)
        message(FATAL_ERROR
            "licenses/${dest}: marker '${end}' not found after '${begin}' in "
            "${src}.")
    endif()
    string(LENGTH "${end}" end_length)
    math(EXPR length "${last} + ${end_length}")
    string(SUBSTRING "${tail}" 0 ${length} block)
    set_property(GLOBAL APPEND PROPERTY AGNUS_PM_STAGED_LICENCE_SOURCES "${src}")
    file(WRITE "${out_dir}/${dest}"
         "${label}\n"
         "Copied verbatim from the licence notice in the source file named above.\n"
         "----------------------------------------------------------------------\n"
         "${block}\n")
endfunction()

# Records that a source file's notice is carried by a licence text staged
# some other way, so _agnus_notice_sweep does not report it.
function(_agnus_licence_covers)
    foreach(src IN LISTS ARGN)
        if(NOT EXISTS "${src}")
            message(FATAL_ERROR "Source file '${src}' does not exist.")
        endif()
        set_property(GLOBAL APPEND PROPERTY AGNUS_PM_STAGED_LICENCE_SOURCES
                     "${src}")
    endforeach()
endfunction()

# Paths below `root` that no sweep looks into: platform project directories
# (Visual C++, Xcode, Android), build scripts, test trees and version control.
# The regex is applied to the path relative to the root, so a directory named
# test or tests above the root cannot filter the whole tree away.
function(_agnus_sweep_skipped out)
    set(${out}
        "(^|/)(\\.git|\\.github|VisualC|Xcode|Xcode-iOS|android-project|android-project-ant|build-scripts|test|tests|visualtest)/"
        PARENT_SCOPE)
endfunction()

# Fails the configure if a licence-like file (LICENSE*, LICENCE*, COPYING*, any
# case) under `root` was neither staged by _agnus_licence_file nor named in the
# exempt list. Staging by hand is how SDL's yuv2rgb BSD notice was missed; this
# turns the next one into an error at the pin bump that introduces it.
#
# Everything outside the skipped directories counts, compiled or not, so an
# exemption is a decision written down with its reason rather than a directory
# nobody looked in. A sweep that finds no licence file at all has looked at
# nothing, and fails.
#
#   _agnus_licence_sweep(<name> <root> [EXEMPT <absolute path>...])
function(_agnus_licence_sweep name root)
    cmake_parse_arguments(X "" "" "EXEMPT" ${ARGN})
    file(GLOB_RECURSE found RELATIVE "${root}" "${root}/*")
    _agnus_sweep_skipped(skipped)
    list(FILTER found EXCLUDE REGEX "${skipped}")
    list(FILTER found INCLUDE REGEX
         "(^|/)([Ll][Ii][Cc][Ee][Nn][SsCc][Ee]|[Cc][Oo][Pp][Yy][Ii][Nn][Gg])[^/]*$")
    if(NOT found)
        message(FATAL_ERROR
            "${name}: the licence sweep of ${root} found no licence file at "
            "all, so it checked nothing. Is the source tree there?")
    endif()
    get_property(staged GLOBAL PROPERTY AGNUS_PM_STAGED_LICENCE_SOURCES)
    set(missing)
    foreach(rel IN LISTS found)
        set(file "${root}/${rel}")
        if(file IN_LIST staged OR file IN_LIST X_EXEMPT)
            continue()
        endif()
        list(APPEND missing "${file}")
    endforeach()
    if(missing)
        string(REPLACE ";" "\n  " listing "${missing}")
        message(FATAL_ERROR
            "${name}: licence files found in the source tree that no bundle "
            "carries:\n  ${listing}\n"
            "Stage each with _agnus_licence_file in devices/packaging/PortMasterLicenses.cmake "
            "and name it in devices/packaging/templates/portmaster/NOTICES.txt, or, if the "
            "code it covers is not compiled for a handheld, add it to this "
            "sweep's EXEMPT list with the reason.")
    endif()
endfunction()

# The second class: a licence that lives inside a source file rather than in a
# file named LICENSE. Fails the configure if a source file under `root` carries
# one of the notice phrases below and is none of:
#
#   * staged: its text was copied by _agnus_licence_file or
#     _agnus_licence_excerpt, or named by _agnus_licence_covers;
#   * HOLDER: it contains one of the given strings, which names the project's
#     own copyright holder, whose licence file is staged (every libxmp source
#     file repeats libxmp's own notice, and the one that differs is found
#     because it lacks the holder);
#   * EXEMPT: its path relative to `root` matches one of the regexes, each with
#     the reason it is not compiled or carries no obligation written beside it.
#
# Phrases are matched case-insensitively with runs of whitespace and comment
# decoration collapsed, so a notice wrapped across lines is still found. Only
# C, C++, assembler and XML sources are read. A sweep that read no file has
# checked nothing, and fails.
#
#   _agnus_notice_sweep(<name> <root> [HOLDER <string>...] [EXEMPT <regex>...])
function(_agnus_notice_sweep name root)
    cmake_parse_arguments(X "" "" "HOLDER;EXEMPT" ${ARGN})
    file(GLOB_RECURSE found RELATIVE "${root}" "${root}/*")
    _agnus_sweep_skipped(skipped)
    list(FILTER found EXCLUDE REGEX "${skipped}")
    list(FILTER found INCLUDE REGEX "\\.([ch]|cc|cpp|hpp|hh|inl|[sS]|xml)$")
    set(phrases
        "permission is hereby granted"
        "redistribution and use in source"
        "permission to use, copy, modify"
        "is freely granted"
        "free and unencumbered software"
        "hereby granted"
        "hereby placed in the public domain")
    get_property(staged GLOBAL PROPERTY AGNUS_PM_STAGED_LICENCE_SOURCES)
    set(checked 0)
    set(missing)
    foreach(rel IN LISTS found)
        set(file "${root}/${rel}")
        set(skip OFF)
        foreach(pattern IN LISTS X_EXEMPT)
            if(rel MATCHES "${pattern}")
                set(skip ON)
                break()
            endif()
        endforeach()
        if(skip OR file IN_LIST staged)
            continue()
        endif()
        file(READ "${file}" text)
        math(EXPR checked "${checked} + 1")
        string(TOLOWER "${text}" lowered)
        string(REGEX REPLACE "[ \t\r\n*/#]+" " " flat "${lowered}")
        set(hit OFF)
        foreach(phrase IN LISTS phrases)
            string(FIND "${flat}" "${phrase}" at)
            if(NOT at EQUAL -1)
                set(hit ON)
                break()
            endif()
        endforeach()
        if(NOT hit)
            continue()
        endif()
        set(held OFF)
        foreach(holder IN LISTS X_HOLDER)
            string(FIND "${text}" "${holder}" at)
            if(NOT at EQUAL -1)
                set(held ON)
                break()
            endif()
        endforeach()
        if(NOT held)
            list(APPEND missing "${file}")
        endif()
    endforeach()
    if(checked EQUAL 0)
        message(FATAL_ERROR
            "${name}: the notice sweep of ${root} read no source file, so it "
            "checked nothing. Is the source tree there?")
    endif()
    if(missing)
        string(REPLACE ";" "\n  " listing "${missing}")
        message(FATAL_ERROR
            "${name}: source files carry a licence notice that no bundle "
            "carries:\n  ${listing}\n"
            "Copy each notice with _agnus_licence_excerpt (or stage the file "
            "that holds it) in devices/packaging/PortMasterLicenses.cmake and name it in "
            "devices/packaging/templates/portmaster/NOTICES.txt, or, if the file is not "
            "compiled for a handheld, add its path to this sweep's EXEMPT list "
            "with the reason.")
    endif()
endfunction()

# Wayland protocol descriptions. SDL generates C interface tables from them with
# wayland-scanner, so the shippable libSDL2 contains output derived from files
# whose notices ask to be kept in all copies or substantial portions. Whether
# generated tables are that is a question for the operator; carrying the notices
# costs a few kilobytes. One file, each protocol's own <copyright> block.
function(_agnus_wayland_notices out_dir dest sdl)
    file(GLOB protocols "${sdl}/wayland-protocols/*.xml")
    list(SORT protocols)
    if(NOT protocols)
        message(FATAL_ERROR
            "No wayland-protocols/*.xml under ${sdl}. A dependency pin changed "
            "shape; update devices/packaging/PortMasterLicenses.cmake.")
    endif()
    file(WRITE "${out_dir}/${dest}"
         "Wayland protocol descriptions in SDL2 (wayland-protocols/*.xml)\n"
         "Each <copyright> block below is copied verbatim from the file named above it.\n"
         "----------------------------------------------------------------------\n")
    foreach(xml IN LISTS protocols)
        get_filename_component(xml_name "${xml}" NAME)
        file(READ "${xml}" text)
        string(REGEX MATCH "<copyright>.*</copyright>" block "${text}")
        if(NOT block)
            message(FATAL_ERROR "${dest}: no <copyright> block in ${xml}.")
        endif()
        file(APPEND "${out_dir}/${dest}" "\n${xml_name}\n${block}\n")
        _agnus_licence_covers("${xml}")
    endforeach()
endfunction()

function(agnus_stage_portmaster_licenses out_dir)
    foreach(var sdl2 sdl2_image sdl2_ttf sdl2_mixer nlohmann_json pugixml glm)
        if(NOT IS_DIRECTORY "${${var}_SOURCE_DIR}")
            message(FATAL_ERROR
                "No source tree for '${var}' (${var}_SOURCE_DIR is unset), so "
                "its licence text cannot be staged. A PortMaster bundle needs "
                "every dependency fetched by FetchContent; it cannot be built "
                "with AGNUS_USE_SYSTEM_SDL2.")
        endif()
    endforeach()

    set(sdl "${sdl2_SOURCE_DIR}")
    set(img "${sdl2_image_SOURCE_DIR}")
    set(ttf "${sdl2_ttf_SOURCE_DIR}")
    set(mix "${sdl2_mixer_SOURCE_DIR}")
    set(ft  "${sdl2_ttf_SOURCE_DIR}/external/freetype")
    set(xmp "${sdl2_mixer_SOURCE_DIR}/external/libxmp")

    file(REMOVE_RECURSE "${out_dir}")
    file(MAKE_DIRECTORY "${out_dir}")
    set_property(GLOBAL PROPERTY AGNUS_PM_STAGED_LICENCE_SOURCES "")

    # --- SDL2 (zlib) -------------------------------------------------------
    _agnus_licence_file("${out_dir}" SDL2-LICENSE.txt "${sdl}/LICENSE.txt")
    _agnus_licence_file("${out_dir}" SDL2-CREDITS.txt "${sdl}/CREDITS.txt")
    # HIDAPI: SDL ships it under a choice of three (LICENSE.txt lists them; no
    # file says which is taken). The BSD one is what applies to a build that is
    # not itself GPLv3, and licenses/NOTICES.txt says that is the one taken.
    _agnus_licence_file("${out_dir}" SDL2-hidapi-LICENSE.txt
                        "${sdl}/src/hidapi/LICENSE.txt")
    _agnus_licence_file("${out_dir}" SDL2-hidapi-LICENSE-bsd.txt
                        "${sdl}/src/hidapi/LICENSE-bsd.txt")
    # yuv2rgb: compiled whenever SDL_LEAN_AND_MEAN is not set, which is always
    # here. BSD-3-Clause, and clause 2 asks for the notice in binary form.
    _agnus_licence_file("${out_dir}" SDL2-yuv2rgb-LICENSE.txt
                        "${sdl}/src/video/yuv2rgb/LICENSE")
    _agnus_wayland_notices("${out_dir}" SDL2-wayland-protocols-notices.txt
                           "${sdl}")
    # The X11 keysym table, compiled with the Wayland driver (SDL_waylandevents.c
    # calls SDL_KeySymToUcs4). The header repeats the same notice.
    _agnus_licence_excerpt("${out_dir}" SDL2-imKStoUCS-notice.txt
        "${sdl}/src/events/imKStoUCS.c"
        "SDL2 src/events/imKStoUCS.c (Jamey Sharp, Josh Triplett, Red Hat, Oracle)"
        "Copyright (C) 2003-2006,2008 Jamey Sharp" "DEALINGS IN THE SOFTWARE.")
    _agnus_licence_covers("${sdl}/src/events/imKStoUCS.h")
    _agnus_licence_excerpt("${out_dir}" SDL2-libm-notice.txt
        "${sdl}/src/libm/e_atan2.c"
        "SDL2 src/libm/*.c (Sun Microsystems; every file there carries this notice)"
        "Copyright (C) 1993 by Sun Microsystems" "is preserved.")
    _agnus_licence_excerpt("${out_dir}" SDL2-malloc-notice.txt
        "${sdl}/src/stdlib/SDL_malloc.c"
        "SDL2 src/stdlib/SDL_malloc.c (dlmalloc)"
        "This is a version (aka dlmalloc)" "dl@cs.oswego.edu")
    _agnus_licence_excerpt("${out_dir}" SDL2-qsort-notice.txt
        "${sdl}/src/stdlib/SDL_qsort.c"
        "SDL2 src/stdlib/SDL_qsort.c (PDCLib)"
        "SDL's replacement:  Taken from the Public Domain C Library"
        "redistribute at will.")

    # --- SDL2_image (zlib) and the single-header libraries it compiles in --
    _agnus_licence_file("${out_dir}" SDL2_image-LICENSE.txt
                        "${img}/LICENSE.txt")
    _agnus_licence_excerpt("${out_dir}" stb_image-LICENSE.txt
        "${img}/src/stb_image.h" "stb_image (SDL2_image src/stb_image.h)"
        "This software is available under 2 licenses" "*/" LAST)
    # GIF loading is compiled (SDL2IMAGE_GIF defaults on, and no demo needs it
    # off); IMG_gif.c is adapted from XPaint, whose notice must appear in all
    # copies and in supporting documentation.
    _agnus_licence_excerpt("${out_dir}" XPaint-gif-notice.txt
        "${img}/src/IMG_gif.c" "XPaint GIF loader (SDL2_image src/IMG_gif.c)"
        "Code from here to end of file has been adapted from XPaint"
        "implied warranty.           | */")
    _agnus_licence_excerpt("${out_dir}" miniz-LICENSE.txt
        "${img}/src/miniz.h" "miniz (SDL2_image src/miniz.h)"
        "This is free and unencumbered software" "<http://unlicense.org/>")
    _agnus_licence_excerpt("${out_dir}" nanosvg-LICENSE.txt
        "${img}/src/nanosvg.h" "nanosvg (SDL2_image src/nanosvg.h)"
        "Copyright (c) 2013-14 Mikko Mononen"
        "how-to-calculate-bezier-curves-bounding.html")
    _agnus_licence_excerpt("${out_dir}" nanosvgrast-LICENSE.txt
        "${img}/src/nanosvgrast.h" "nanosvg rasteriser (SDL2_image src/nanosvgrast.h)"
        "Copyright (c) 2013-14 Mikko Mononen"
        "This notice may not be removed or altered from any source distribution.")
    _agnus_licence_excerpt("${out_dir}" qoi-LICENSE.txt
        "${img}/src/qoi.h" "QOI (SDL2_image src/qoi.h)"
        "-- LICENSE: The MIT License" "SOFTWARE.")
    _agnus_licence_excerpt("${out_dir}" tiny_jpeg-LICENSE.txt
        "${img}/src/tiny_jpeg.h" "Tiny JPEG (SDL2_image src/tiny_jpeg.h)"
        "==== License ====" "modify this file as you see fit.")

    # --- SDL2_ttf (zlib) and FreeType --------------------------------------
    # FreeType is dual-licensed (FTL or GPLv2) and this project takes it under
    # the FTL. The FTL's advertising clause is acted on in NOTICES.txt.
    _agnus_licence_file("${out_dir}" SDL2_ttf-LICENSE.txt "${ttf}/LICENSE.txt")
    _agnus_licence_file("${out_dir}" FreeType-LICENSE.txt "${ft}/LICENSE.TXT")
    _agnus_licence_file("${out_dir}" FreeType-FTL.txt "${ft}/docs/FTL.TXT")
    _agnus_licence_file("${out_dir}" FreeType-GPLv2.txt "${ft}/docs/GPLv2.TXT")
    # fthash.c is compiled into ftbase.c (the hash table the BDF and PCF drivers
    # and the base module use) under its own MIT notice.
    _agnus_licence_excerpt("${out_dir}" FreeType-fthash-notice.txt
        "${ft}/src/base/fthash.c" "FreeType src/base/fthash.c (hash table)"
        "Copyright 2000 Computing Research Labs"
        "THE USE OR OTHER DEALINGS IN THE SOFTWARE.")
    _agnus_licence_file("${out_dir}" FreeType-bdf-README.txt "${ft}/src/bdf/README")
    _agnus_licence_file("${out_dir}" FreeType-pcf-README.txt "${ft}/src/pcf/README")
    _agnus_licence_excerpt("${out_dir}" FreeType-zlib-notice.txt
        "${ft}/src/gzip/zlib.h" "zlib as carried by FreeType (src/gzip/zlib.h)"
        "Copyright (C) 1995-" "madler@alumni.caltech.edu")

    # --- SDL2_mixer (zlib) and its codecs ----------------------------------
    _agnus_licence_file("${out_dir}" SDL2_mixer-LICENSE.txt "${mix}/LICENSE.txt")
    _agnus_licence_file("${out_dir}" libxmp-COPYING.txt "${xmp}/docs/COPYING")
    # libxmp's index of the licences of code it embeds. It carries the text of
    # src/miniz_tinfl.c (RAD Game Tools, Valve, Rich Geldreich, Tenacious
    # Software), which is in libxmp's base source list and called by the MUSE
    # loader, so it is linked wherever XM/MOD music is.
    _agnus_licence_file("${out_dir}" libxmp-CREDITS.txt "${xmp}/docs/CREDITS")
    # Also in the index, and compiled from libxmp's base source list: its copy of
    # stb_vorbis (public domain) and the BSD-3 mkstemp.
    _agnus_licence_covers("${xmp}/src/miniz_tinfl.c" "${xmp}/src/loaders/vorbis.c"
                          "${xmp}/src/mkstemp.c")
    # Two loaders by a contributor named in the index, each under libxmp's MIT
    # text with its own copyright line.
    _agnus_licence_excerpt("${out_dir}" libxmp-lzw-notice.txt
        "${xmp}/src/loaders/lzw.c" "libxmp src/loaders/lzw.c (Alice Rowan)"
        "Copyright (C) 2021-2023 Alice Rowan" "THE SOFTWARE.")
    _agnus_licence_excerpt("${out_dir}" libxmp-xmf-notice.txt
        "${xmp}/src/loaders/xmf_load.c" "libxmp src/loaders/xmf_load.c (Alice Rowan)"
        "Copyright (C) 2023-2025 Alice Rowan" "THE SOFTWARE.")
    # ProWizard loaders: SDL_mixer builds libxmp without them, but the notice is
    # a kilobyte and the superset rule above applies.
    _agnus_licence_file("${out_dir}" libxmp-prowizard-LICENSE.txt
                        "${xmp}/src/loaders/prowizard/LICENSE.txt")
    _agnus_licence_file("${out_dir}" minimp3-LICENSE.txt
                        "${mix}/src/codecs/minimp3/LICENSE")
    _agnus_licence_file("${out_dir}" dr_libs-LICENSE.txt
                        "${mix}/src/codecs/dr_libs/LICENSE")
    _agnus_licence_covers("${mix}/src/codecs/dr_libs/dr_flac.h")
    _agnus_licence_excerpt("${out_dir}" stb_vorbis-LICENSE.txt
        "${mix}/src/codecs/stb_vorbis/stb_vorbis.h"
        "stb_vorbis (SDL2_mixer src/codecs/stb_vorbis/stb_vorbis.h)"
        "This software is available under 2 licenses" "*/" LAST)

    # --- Header-only libraries the programs include ------------------------
    _agnus_licence_file("${out_dir}" nlohmann_json-LICENSE.txt
                        "${nlohmann_json_SOURCE_DIR}/LICENSE.MIT")
    _agnus_licence_excerpt("${out_dir}" nlohmann_json-hoehrmann-notice.txt
        "${nlohmann_json_SOURCE_DIR}/single_include/nlohmann/json.hpp"
        "nlohmann/json embedded notice: UTF-8 decoder"
        "SPDX-FileCopyrightText: 2008 - 2009" "SPDX-License-Identifier: MIT")
    _agnus_licence_excerpt("${out_dir}" nlohmann_json-loitsch-notice.txt
        "${nlohmann_json_SOURCE_DIR}/single_include/nlohmann/json.hpp"
        "nlohmann/json embedded notice: Grisu2 implementation"
        "The code is distributed under the MIT license" "Florian Loitsch.")
    _agnus_licence_file("${out_dir}" pugixml-LICENSE.txt
                        "${pugixml_SOURCE_DIR}/LICENSE.md")
    _agnus_licence_file("${out_dir}" glm-copying.txt
                        "${glm_SOURCE_DIR}/copying.txt")

    # Anything licence-shaped in a source tree that is not above is an error:
    # first files named LICENSE/COPYING, then notices inside source files.
    _agnus_licence_sweep(SDL2 "${sdl}"
        EXEMPT
            # HIDAPI is offered under three licences and the BSD one is taken
            # (licenses/NOTICES.txt says so). The other two texts are not the
            # licence this bundle is distributed under.
            "${sdl}/src/hidapi/LICENSE-gpl3.txt"
            "${sdl}/src/hidapi/LICENSE-orig.txt")
    _agnus_licence_sweep(SDL2_image "${img}")
    _agnus_licence_sweep(SDL2_ttf "${ttf}"
        EXEMPT
            # dlg is FreeType's debug-logging submodule, used by its Meson build
            # only; the CMake build SDL2_ttf adds does not compile it.
            "${ft}/subprojects/dlg/LICENSE")
    set(mixer_exempt)
    if(NOT SDL2MIXER_MIDI)
        # Timidity (Artistic Licence) is compiled only with MIDI support, which
        # cmake/Dependencies.cmake turns off. Turning it on makes this a miss.
        list(APPEND mixer_exempt "${mix}/src/codecs/timidity/COPYING")
    endif()
    _agnus_licence_sweep(SDL2_mixer "${mix}" EXEMPT ${mixer_exempt})
    _agnus_licence_sweep(nlohmann_json "${nlohmann_json_SOURCE_DIR}"
        EXEMPT
            # The documentation site's own licence page, not part of the headers.
            "${nlohmann_json_SOURCE_DIR}/docs/mkdocs/docs/home/license.md")
    _agnus_licence_sweep(pugixml "${pugixml_SOURCE_DIR}")
    _agnus_licence_sweep(glm "${glm_SOURCE_DIR}")

    _agnus_notice_sweep(SDL2 "${sdl}"
        EXEMPT
            # Sun's libm notice is staged from e_atan2.c; every file in the
            # directory repeats it.
            "^src/libm/"
            # Khronos headers: typedefs, enums and prototypes; no code from them
            # is emitted into a binary.
            "^include/SDL_(egl|opengl|opengl_glext|opengles2_khrplatform)\\.h$"
            "^src/video/khronos/"
            # Not compiled for this target: the ARM NEON/SIMD blitters
            # (SDL_ARMNEON and SDL_ARMSIMD are off), the X11 driver (SDL_X11 is
            # off) and the Sun audio driver (not Linux).
            "^src/video/arm/"
            "^src/video/x11/"
            "^src/audio/sun/")
    _agnus_notice_sweep(SDL2_image "${img}"
        EXEMPT
            # The GNU autotools helper script at the top of the tree; a build
            # tool, not compiled in.
            "^install-sh$")
    _agnus_notice_sweep(SDL2_ttf "${ttf}"
        EXEMPT
            # BDF and PCF drivers: their notices are the staged READMEs.
            "^external/freetype/src/(bdf|pcf)/"
            # md5.c is #included by ftobjs.c under FT_DEBUG_LEVEL_TRACE only
            # ("development builds only"); not compiled here.
            "^external/freetype/src/base/md5\\.[ch]$"
            # The HarfBuzz glue is compiled only with FT_DISABLE_HARFBUZZ off,
            # which cmake/Dependencies.cmake sets.
            "^external/freetype/src/autofit/ft-hb\\."
            # Developer tools and VMS build files, not part of the library.
            "^external/freetype/src/tools/"
            # fthash.h is the declaration side of fthash.c, staged above.
            "^external/freetype/include/freetype/internal/fthash\\.h$")
    _agnus_notice_sweep(SDL2_mixer "${mix}"
        HOLDER
            # libxmp's own notice, whose text is libxmp-COPYING.txt. A libxmp
            # file with a different holder carries its own notice and has to be
            # staged (src/miniz_tinfl.c is, through libxmp-CREDITS.txt).
            "Claudio Matsuoka"
        EXEMPT
            # Notices already carried by libxmp-COPYING.txt are matched by the
            # holder above. What follows is not compiled: the archive depackers
            # (LIBXMP_DISABLE_DEPACKERS), ProWizard (LIBXMP_DISABLE_PROWIZARD),
            # libxmp's retired loaders, its developer tests, and its autotools
            # helper.
            "^external/libxmp/src/(depackers|bitrot|loaders/prowizard)/"
            "^external/libxmp/(test-dev|lite)/"
            "^external/libxmp/install-sh$")
    _agnus_notice_sweep(nlohmann_json "${nlohmann_json_SOURCE_DIR}")
    _agnus_notice_sweep(pugixml "${pugixml_SOURCE_DIR}"
        HOLDER
            # pugixml's own notice, whose text is pugixml-LICENSE.txt.
            "Arseny Kapoulkine")
    _agnus_notice_sweep(glm "${glm_SOURCE_DIR}"
        EXEMPT
            # Sun's notice, as staged for SDL2's libm (SDL2-libm-notice.txt),
            # repeated in GLM's ULP code.
            "^glm/ext/scalar_ulp\\.inl$")

    # The index. Static: it says which of the above attaches to what, and which
    # obligations are acted on by it.
    _agnus_licence_file("${out_dir}" NOTICES.txt
        "${CMAKE_SOURCE_DIR}/devices/packaging/templates/portmaster/NOTICES.txt")
endfunction()
