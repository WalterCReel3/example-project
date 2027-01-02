# Test suite for the engine modules.
#
# agnus_add_test() (cmake/Testing.cmake) is the modern form of the original
# `test_module` macro, and keeps both of its important properties: one
# executable per test, and the repository root as the working directory so
# data/ fixture paths resolve.
#
# A demo's own tests are not here: they live in <demo>/tests/ and are registered
# from the demo's CMakeLists.txt, inside `if(AGNUS_BUILD_TESTS)`. Fixtures shared
# by both are in tests/support/, on every test's include path.

# --- Currently building ------------------------------------------------------
#
# These need no graphics context, so they run on every target — including under
# qemu-user-static for cross builds.

agnus_add_test(test_ascii   LIBS agnus::util)
agnus_add_test(test_file    LIBS agnus::util agnus::posix)
agnus_add_test(test_logging LIBS agnus::util agnus::posix)
agnus_add_test(test_json    LIBS agnus::util)
agnus_add_test(test_number  LIBS agnus::util)
agnus_add_test(test_integer LIBS agnus::util)
# Header-only, but it links agnus::gfx for the Rect predicates in
# gfx/renderer/types.hpp — which needs no renderer, only the header.
agnus_add_test(test_algorithm LIBS agnus::util agnus::gfx)
agnus_add_test(test_obj     LIBS agnus::loaders agnus::posix)
agnus_add_test(test_string  LIBS agnus::util)
# Parses only — no Context, no texture, no image load — which is the property
# that keeps it in this group. See agnus/loaders/sparrow.hpp.
agnus_add_test(test_sparrow LIBS agnus::loaders agnus::posix)
agnus_add_test(test_xml     LIBS agnus::util agnus::posix)
# Where SDL has no dummy audio driver (miyoomini) the playback cases skip and one
# case asserts the silent contract instead; see audio_driver.hpp.
agnus_add_test(test_audio   LIBS agnus::audio)

# agnus::rig links SDL2, but neither of these initialises a subsystem:
# FrameTiming is arithmetic over supplied timestamps, and asset resolution is
# SDL_GetBasePath plus a stat.
agnus_add_test(test_assets  LIBS agnus::rig)
agnus_add_test(test_timing  LIBS agnus::rig)

# rig::Pad under synthetic events. A Pad initialises the game-controller
# subsystem, which needs no video device and finds no pad on a headless box; a
# machine with one attached makes the axis cases skip themselves.
agnus_add_test(test_rig_input LIBS agnus::rig)

# Controller mappings, against SDL's virtual joystick standing in for a handheld
# SDL does not know. Needs no video device. Where SDL has no virtual joystick
# driver the cases that need one return early.
agnus_add_test(test_rig_mappings LIBS agnus::rig)

# The demo harness: option parsing, the log session, the exception guard and the
# frame figures. Needs no video device — the render helper is exercised against a
# stand-in context, and the log session only writes a file under a scratch
# XDG_DATA_HOME.
agnus_add_test(test_app     LIBS agnus::app)

# Free functions over a TileLayer and two rectangles, so despite linking
# agnus::game — and through it agnus::gfx — it opens no window, loads no
# texture and reads no fixture. The layers are built in the test.
agnus_add_test(test_collide LIBS agnus::game)

# Arithmetic over supplied positions — the camera is told where its target is
# rather than reading one off an entity store, so this needs no context either.
agnus_add_test(test_camera  LIBS agnus::game)

# Sits here rather than with test_atlas because game::Level takes parsed layers
# instead of a gfx::TileMap, which is the whole reason it does: a TileMap owns a
# texture and would have pulled a Context into what is validation arithmetic.
# The layers are built in the test, so no .tmx is read either.
agnus_add_test(test_level   LIBS agnus::game)

# Needs a video subsystem, so it runs under SDL_VIDEODRIVER=dummy like the audio
# tests run under the dummy audio driver. It clears SDL_RENDER_DRIVER, which
# cmake/Testing.cmake sets under an emulator, and expects the miyoomini "Miyoo
# Mini" render driver there instead of software.
agnus_add_test(test_renderer LIBS agnus::gfx)

# Same, and for a stronger reason: half of it reads back rendered pixels through
# Context::save_screenshot to assert which atlas cell landed where. That is the
# assertion test_renderer.cc could not make before Texture and the source-rect
# draw existed.
agnus_add_test(test_atlas    LIBS agnus::gfx agnus::loaders agnus::loaders_image)

# Playback is arithmetic over supplied deltas, so most of this needs nothing —
# but the cases that resolve animation names against the real atlas need a
# texture, and therefore a Context.
agnus_add_test(test_animation
               LIBS agnus::gfx agnus::loaders agnus::loaders_image
                    agnus::posix)

# Parser cases are headless; the culling cases need a Context, because "drew the
# whole map" and "drew the visible rectangle" look identical on screen and only
# differ in the tile count draw() returns.
#
# agnus::game is here for the data/orchard.tmx cases, which are the only ones in
# the suite that run a file through loaders::load_tmx and then into game::Level.
# test_level keeps building its layers in-test — that is what lets the level
# rules run under qemu with no fixture — so the two-module contract has nowhere
# else to be checked.
agnus_add_test(test_tmx      LIBS agnus::game agnus::gfx agnus::loaders
                                  agnus::loaders_image agnus::posix)

# Links the store rather than compiling it in, because it is a module now and
# not a source file inside one demo. A third of its cases need a Context — the
# draw counts, the pixel-rounding cases and the two that pin draw order by
# reading back which colour landed on top — which is why it sits with test_atlas
# rather than in the headless group.
agnus_add_test(test_entities LIBS agnus::game)

# --- Needs a GLES2 context ---------------------------------------------------
#
# These open a real GL context under SDL's offscreen video driver (Mesa's
# llvmpipe on a dev box) and return without asserting when there is none; see
# gles2_fixture.hpp. Not built where gfx::gles2 is not.
if(AGNUS_ENABLE_GLES2)
    agnus_add_test(test_gles2 LIBS agnus::gfx)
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

# --- Installed package -------------------------------------------------------
#
# Installs the development components to a scratch prefix and builds a consumer
# that find_package()s it. Uses the build tree's own compiler and generator, so it
# is native-only: a cross build's consumer could not run.
if(AGNUS_INSTALL_PACKAGE AND NOT CMAKE_CROSSCOMPILING)
    add_test(NAME find_package_consumer
        COMMAND "${CMAKE_COMMAND}"
            "-DBUILD_DIR=${CMAKE_BINARY_DIR}"
            "-DSOURCE_DIR=${CMAKE_CURRENT_SOURCE_DIR}/consumer"
            "-DWORK_DIR=${CMAKE_BINARY_DIR}/consumer-test"
            "-DGENERATOR=${CMAKE_GENERATOR}"
            "-DBUILD_TYPE=${CMAKE_BUILD_TYPE}"
            "-DCXX_COMPILER=${CMAKE_CXX_COMPILER}"
            "-DCOMPONENTS=${AGNUS_PACKAGE_COMPONENTS}"
            -P "${CMAKE_CURRENT_SOURCE_DIR}/consumer/run.cmake")
endif()
