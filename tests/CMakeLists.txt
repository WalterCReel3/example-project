# Test suite.
#
# wreel_add_test() (cmake/Testing.cmake) is the modern form of the original
# `test_module` macro, and keeps both of its important properties: one
# executable per test, and the repository root as the working directory so
# data/ fixture paths resolve.

# --- Currently building ------------------------------------------------------
#
# These need no graphics context, so they run on every target — including under
# qemu-user-static for cross builds.

wreel_add_test(test_ascii   LIBS wreel::util)
wreel_add_test(test_file    LIBS wreel::util wreel::posix)
wreel_add_test(test_logging LIBS wreel::util wreel::posix)
wreel_add_test(test_json    LIBS wreel::util)
wreel_add_test(test_number  LIBS wreel::util)
wreel_add_test(test_integer LIBS wreel::util)
# Header-only, but it links wreel::gfx for the Rect predicates in
# gfx/renderer/types.hpp — which needs no renderer, only the header.
wreel_add_test(test_algorithm LIBS wreel::util wreel::gfx)
wreel_add_test(test_obj     LIBS wreel::loaders wreel::posix)
wreel_add_test(test_string  LIBS wreel::util)
# Parses only — no Context, no texture, no image load — which is the property
# that keeps it in this group. See include/loaders/sparrow.hpp.
wreel_add_test(test_sparrow LIBS wreel::loaders wreel::posix)
wreel_add_test(test_xml     LIBS wreel::util wreel::posix)
# Where SDL has no dummy audio driver (miyoomini) the playback cases skip and one
# case asserts the silent contract instead; see audio_driver.hpp.
wreel_add_test(test_audio   LIBS wreel::audio)

# wreel::rig links SDL2, but neither of these initialises a subsystem:
# FrameTiming is arithmetic over supplied timestamps, and asset resolution is
# SDL_GetBasePath plus a stat.
wreel_add_test(test_assets  LIBS wreel::rig)
wreel_add_test(test_timing  LIBS wreel::rig)

# rig::Pad under synthetic events. A Pad initialises the game-controller
# subsystem, which needs no video device and finds no pad on a headless box; a
# machine with one attached makes the axis cases skip themselves.
wreel_add_test(test_rig_input LIBS wreel::rig)

# Controller mappings, against SDL's virtual joystick standing in for a handheld
# SDL does not know. Needs no video device. Where SDL has no virtual joystick
# driver the cases that need one return early.
wreel_add_test(test_rig_mappings LIBS wreel::rig)

# The demo harness: option parsing, the log session, the exception guard and the
# frame figures. Needs no video device — the render helper is exercised against a
# stand-in context, and the log session only writes a file under a scratch
# XDG_DATA_HOME.
wreel_add_test(test_app     LIBS wreel::app)

# Free functions over a TileLayer and two rectangles, so despite linking
# wreel::game — and through it wreel::gfx — it opens no window, loads no
# texture and reads no fixture. The layers are built in the test.
wreel_add_test(test_collide LIBS wreel::game)

# Arithmetic over supplied positions — the camera is told where its target is
# rather than reading one off an entity store, so this needs no context either.
wreel_add_test(test_camera  LIBS wreel::game)

# Sits here rather than with test_atlas because game::Level takes parsed layers
# instead of a gfx::TileMap, which is the whole reason it does: a TileMap owns a
# texture and would have pulled a Context into what is validation arithmetic.
# The layers are built in the test, so no .tmx is read either.
wreel_add_test(test_level   LIBS wreel::game)

# coppers/bars.cc is compiled into the test rather than linked, because the demo
# is an executable and its sources are not a library. Worth a library if a second
# consumer ever appears; not worth one for a single test.
wreel_add_test(test_bars
               SOURCES test_bars.cc ../demos/visuals/coppers/bars.cc
               LIBS wreel::gfx)

# Loads the real data/glyphs-16x16.png. Needs no video subsystem: IMG_Load does
# not require one, so the whole glyph path is covered headlessly and under qemu.
wreel_add_test(test_glyphs
               SOURCES test_glyphs.cc ../demos/visuals/coppers/glyphs.cc
               LIBS wreel::loaders wreel::rig wreel::gfx)

# Opens the mixer under the dummy audio driver and loads the real .mod files, so
# it covers libxmp actually accepting and rejecting them rather than a stand-in.
# Without a dummy audio driver (miyoomini) the playback cases skip and a silence
# case runs in their place.
wreel_add_test(test_playlist
               SOURCES test_playlist.cc ../demos/visuals/coppers/playlist.cc
               LIBS wreel::audio wreel::rig)

# Needs a video subsystem, so it runs under SDL_VIDEODRIVER=dummy like the audio
# tests run under the dummy audio driver. It clears SDL_RENDER_DRIVER, which
# cmake/Testing.cmake sets under an emulator, and expects the miyoomini "Miyoo
# Mini" render driver there instead of software.
wreel_add_test(test_renderer LIBS wreel::gfx)

# Same, and for a stronger reason: half of it reads back rendered pixels through
# Context::save_screenshot to assert which atlas cell landed where. That is the
# assertion test_renderer.cc could not make before Texture and the source-rect
# draw existed.
wreel_add_test(test_atlas    LIBS wreel::gfx wreel::loaders)

# Playback is arithmetic over supplied deltas, so most of this needs nothing —
# but the cases that resolve animation names against the real atlas need a
# texture, and therefore a Context.
wreel_add_test(test_animation
               LIBS wreel::gfx wreel::loaders wreel::posix)

# Parser cases are headless; the culling cases need a Context, because "drew the
# whole map" and "drew the visible rectangle" look identical on screen and only
# differ in the tile count draw() returns.
#
# wreel::game is here for the data/orchard.tmx cases, which are the only ones in
# the suite that run a file through loaders::load_tmx and then into game::Level.
# test_level keeps building its layers in-test — that is what lets the level
# rules run under qemu with no fixture — so the two-module contract has nowhere
# else to be checked.
wreel_add_test(test_tmx      LIBS wreel::game wreel::gfx wreel::loaders
                                  wreel::posix)

# Links the store rather than compiling it in, because it is a module now and
# not a source file inside one demo. A third of its cases need a Context — the
# draw counts, the pixel-rounding cases and the two that pin draw order by
# reading back which colour landed on top — which is why it sits with test_atlas
# rather than in the headless group.
wreel_add_test(test_entities LIBS wreel::game)

# orchard/player.cc is compiled in rather than linked, for the reason test_bars
# gives: the demo is an executable and its sources are not a library. It is the
# half of orchard that has no gfx and no rig in it, which is what lets the real
# data/orchard.tmx be crossed here without a window — the map's 48 px branch
# steps and 32 px ground walls are a claim about playability that loading the
# file cannot check.
wreel_add_test(test_orchard
               SOURCES test_orchard.cc ../demos/games/orchard/player.cc ../demos/games/orchard/actors.cc
                       ../demos/games/orchard/rules.cc
               LIBS wreel::game wreel::gfx wreel::loaders wreel::rig
                    wreel::posix)

# --- Needs a GLES2 context ---------------------------------------------------
#
# These open a real GL context under SDL's offscreen video driver (Mesa's
# llvmpipe on a dev box) and return without asserting when there is none; see
# gles2_fixture.hpp. Not built where gfx::gles2 is not.
if(WREEL_ENABLE_GLES2)
    wreel_add_test(test_gles2 LIBS wreel::gfx)
endif()

# metaballs/shaders.cc is compiled in rather than linked, for the reason
# test_bars gives.
if(WREEL_BUILD_METABALLS)
    wreel_add_test(test_metaballs
                   SOURCES test_metaballs.cc ../demos/visuals/metaballs/shaders.cc
                   LIBS wreel::gfx)
endif()

# marchingcubes/mc.cc and shaders.cc are compiled in for the same reason. Most
# of this test is pure arithmetic on a grid; the cases that need a GLES2 context
# return without asserting when there is none, like test_metaballs.
if(WREEL_BUILD_MARCHINGCUBES)
    wreel_add_test(test_marchingcubes
                   SOURCES test_marchingcubes.cc ../demos/visuals/marchingcubes/mc.cc
                           ../demos/visuals/marchingcubes/shaders.cc
                   LIBS wreel::gfx)
endif()

# --- Priority queue ----------------------------------------------------------
#
# test_string.cc above is the important one and is not yet complete.
# include/util/string.hpp is 688 lines — a fifth of the codebase — and its
# std::ptr_fun usage must be removed for C++17. Its only consumer is
# loaders/obj.cc, so a broken tokenizer edge case shows up as malformed geometry
# rather than a compile error. Cover it *before* that refactor.
#
# Still to write:
#   test_errors   — posix::wrap() errno dispatch across the generated types
#
# See docs/TARGETS.md § "Where the test surface actually is".
