# example-project

A small C++ engine scaffold for SDL2 toy games and live graphics, built to run
on Linux handhelds and ship on Steam for Linux.

Originally written in early 2016 and dormant since. This is a revival: the
organisation, tooling discipline, and output shape of the original are kept
deliberately; the language level, build system, and rendering path are being
brought forward.

## What it's for

**Primary goal** — build small SDL2 / SDL2+OpenGL games that run on Linux-based
retro handhelds (Anbernic, Miyoo Mini, and friends) *and* package cleanly as a
plain Linux application suitable for Steam.

**Secondary goal** — a fun toolkit for live multimedia: MIDI-controlled,
old-school demo-style graphics driven from a hardware controller.

The two goals pull in useful opposite directions. Handhelds force a tight,
portable, CPU-cheap core with no GPU assumptions. Live visuals want fast
iteration and expressive rendering. Keeping both honest is the point.

## Targets

| Preset | Devices | `gfx::renderer` driver | `gfx::gles2` |
|---|---|---|---|
| `desktop-debug`, `desktop-release` | your dev box | `opengl` | yes |
| `desktop-software` | your dev box, as a Miyoo Mini stand-in | `software` (forced) | no |
| `steam` | Steam, Steam Deck | `opengl` | yes |
| `miyoomini` | Miyoo Mini, Mini Plus, Mini Flip | `Miyoo Mini` or `software` — **no GPU at all** | never |
| `rk3326` | RG351, RG353 | `opengles2` | yes |
| `h700` | RG35XX Plus/H/SP/2024, RG40XX, RG28XX | `opengles2` | yes |
| `h700-sysroot` | the same, shippable (glibc 2.31 sysroot) | `opengles2` | yes |

Two renderers, both compiled where the hardware allows: `gfx::renderer` over
`SDL_Renderer` draws the game on every target, hardware-accelerated wherever a GPU
exists, and `gfx::gles2` owns a GL context for shaders and 3D.

Full detail, and the three constraints that drive every design decision here, in
[docs/TARGETS.md](docs/TARGETS.md).

The short version of those constraints:

1. **C++17 is the ceiling** — the Miyoo Mini toolchain is GCC 8.3.
2. **Never ship Debian 12's cross-GCC output** — a shipped binary must not ask
   for a newer glibc than the oldest firmware we target; shippable builds come
   from a container with an old-enough compiler and libc, and pass a ceiling
   test where one exists.
3. **Miyoo Mini has no GPU at all** — `gfx::renderer` without a GPU is the
   baseline, not a fallback.

## Layout

One static library per engine module under `engine/`, each exporting only its
own headers from `engine/<module>/include/agnus/<module>/`, so a target sees the
headers of what it links and no more. Programs built on the engine are in
`demos/`, and everything specific to a device (toolchains, containers, packaging,
the probe and diagnostic tools) is in `devices/`. Each library is the CMake
target `agnus::<module>` (`agnus_<module>` underneath) and the archive
`libagnus_<module>.a`. Dependencies run one way: `loaders` and `game` → `gfx`;
`gfx`, `rig` and `audio` → `util` → `posix`; `app` → `rig` and `gfx`;
`loaders_image` → SDL2 and SDL2_image only; executables on top. Module charters in
[docs/TARGETS.md § Modules](docs/TARGETS.md#modules).

| Directory | Output | Role |
|---|---|---|
| [engine/posix/](engine/posix/) | `agnus::posix` | errno → typed C++ exceptions |
| [engine/util/](engine/util/) | `agnus::util` | file I/O, logging, string/tokenizing, XML; links no SDL |
| [engine/rig/](engine/rig/) | `agnus::rig` | asset paths, frame timing, input mapping |
| [engine/audio/](engine/audio/) | `agnus::audio` | sound effects and music — SDL2_mixer |
| [engine/gfx/](engine/gfx/) | `agnus::gfx` | `gfx::renderer` (SDL_Renderer), `gfx::gles2`, atlases, animation, tilemaps |
| [engine/loaders/](engine/loaders/) | `agnus::loaders` | OBJ, Sparrow atlases, animation sidecars, Tiled TMX |
| [engine/loaders/image/](engine/loaders/image/) | `agnus::loaders_image` | image loading through SDL2_image; no `gfx` |
| [engine/game/](engine/game/) | `agnus::game` | entity store, collision, camera, level spawn tables |
| [engine/app/](engine/app/) | `agnus::app` | the demo harness: command-line values, log session, exception guard, frame figures, event pump, sheet upload. Links neither `gfx::gles2` nor `audio`, so it builds everywhere |
| [engine/app/gles2/](engine/app/gles2/) | `agnus::app_gles2` | the shader-demo skeleton `metaballs` and `marchingcubes` share; built only where `gfx::gles2` is |
| [demos/games/orchard/](demos/games/orchard/) | executable | the small game the `game` layer is shaped around |
| [demos/games/sprites/](demos/games/sprites/) | executable | 2D game-path demo — atlas, animation, tilemap |
| [demos/visuals/coppers/](demos/visuals/coppers/) | executable | copper-bar cracktro over `gfx::renderer`; also a fill-rate instrument |
| [demos/visuals/skratch/](demos/visuals/skratch/) | executable | free camera over a model grid through `gfx::gles2`; needs a GPU |
| [demos/visuals/metaballs/](demos/visuals/metaballs/) | executable | full-screen metaballs shaders on `gfx::gles2`, with `emerald-droplets.xm` playing; needs a GPU |
| [demos/visuals/marchingcubes/](demos/visuals/marchingcubes/) | executable | metaballs as a 3D surface, extracted on the CPU by marching cubes every frame and drawn through `gfx::gles2` from an orbiting camera, with `emerald-droplets.xm` playing; needs a GPU |
| [devices/probe/](devices/probe/) | executable | `agnus-probe` — what the device's SDL says it offers |
| [devices/diag/](devices/diag/) | executable | `agnus-diag` — what the device's SDL actually draws, read back |
| [devices/toolchains/](devices/toolchains/) | CMake toolchain files | one per cross target |
| [devices/docker/](devices/docker/) | Dockerfiles | the `miyoomini` and `h700` build environments |
| [devices/packaging/](devices/packaging/) | CMake modules, launcher templates | the Onion and PortMaster bundles |
| [devices/platform/miyoomini/sdl2/](devices/platform/miyoomini/sdl2/) | — | SSD202D SDL2 drivers grafted onto the pinned SDL2 |
| [tests/](tests/) | CTest suite | doctest, run from repo root against `data/`; the engine's tests, shared fixtures in `tests/support/`, and `tests/consumer/`, the `find_package(agnus)` check. Each demo's tests are in its own `tests/` |
| [tools/](tools/) | Python scripts | offline asset generators; not part of the build |
| [data/](data/) | assets | one asset root for every demo and test fixture |
| [cmake/](cmake/) | CMake modules | options, dependencies, testing, the install package |
| [scripts/](scripts/) | shell | host setup, the offline dependency cache, worktrees, the H700 Docker wrapper |

Two patterns from the original that are worth keeping, and are being kept:

- **Compile-time platform pimpl.** `util::File` swaps
  [engine/util/posix/fileimpl.cc](engine/util/posix/fileimpl.cc) for
  [engine/util/mswin/fileimpl.cc](engine/util/mswin/fileimpl.cc) at build time
  rather than through virtual dispatch — zero overhead, no vtable, no runtime
  branch.
- **Errors as types.**
  [engine/posix/include/agnus/posix/errors.hpp](engine/posix/include/agnus/posix/errors.hpp)
  macro-generates an exception class per errno value, and `posix::wrap()` turns
  any failing syscall into the matching throw.

### Using the engine from another project

`AGNUS_INSTALL_PACKAGE` (default `OFF`) installs the libraries, their headers and
a CMake package; with it off, `cmake --install` installs only the runtime bundle.
Build and install with it on, then:

```cmake
find_package(agnus CONFIG REQUIRED)
target_link_libraries(game PRIVATE agnus::gfx agnus::loaders)
```

with `-DCMAKE_PREFIX_PATH=<prefix>`. The pinned SDL2, its satellites, glm,
nlohmann_json and pugixml are installed into the same prefix. Steps, the
component list and the known gaps are in
[docs/DEVELOPMENT.md § Installing the engine as a package](docs/DEVELOPMENT.md#installing-the-engine-as-a-package).

## Getting started

Debian 12 or a derivative (Ubuntu 22.04+, Mint 21+, Pop!_OS 22.04+):

```sh
./scripts/bootstrap-debian.sh --dry-run   # inspect first
./scripts/bootstrap-debian.sh             # install

cmake --preset desktop-software
cmake --build --preset desktop-software
ctest --preset desktop-software

./build/desktop-software/bin/agnus-probe  # what does this machine offer?
```

`desktop-software` builds the same renderer the Miyoo Mini uses, natively — so
you can work on the handheld code path without a device or a cross-compiler.
Full detail in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Status

Revival in progress. The 2016 code is modernized, the 2D game path (atlases,
animation, tilemaps, a `game` layer) exists, and a small game, `orchard`, runs
on a Miyoo Mini. Validation is currently narrowed to desktop and `miyoomini`,
and, since 2026-12-30, `h700` again
([why](docs/TARGETS.md#validation-scope-desktop-and-miyoomini)).

- [x] Debian dev environment, scripted and documented
- [x] Target matrix, toolchain, and constraint research
- [x] Editor/format configuration
- [x] Dependencies settled — SDL2, nlohmann/json, pugixml, glm, doctest ([why](docs/TARGETS.md#pinned-dependencies))
- [x] Modern CMake build with pinned `FetchContent` dependencies
- [x] Restructured into `engine/`, `demos/` and `devices/` with per-module include
      directories, and installable as a CMake package (`find_package(agnus)`)
- [x] Cross-compile toolchain files and `CMakePresets.json` (8 presets)
- [x] `devices/probe/` → `agnus-probe`, replacing `project1/`
- [x] `gfx::renderer` — the SDL_Renderer path, on every target. `software` or
      `Miyoo Mini` driver on the Miyoo Mini, `opengles2` on the Mali handhelds
- [x] doctest suite — 29 suites, 32 where `gfx::gles2` is built (`test_gles2`, `test_metaballs` and `test_marchingcubes`; their GL cases return green without asserting if no GLES2 context can be made). The four coppers and orchard demo suites drop out under `-DAGNUS_BUILD_DEMOS=OFF`
- [x] Audio as a base requirement — SDL2_mixer, tiered codecs, tracker-first ([why](docs/TARGETS.md#audio))
- [x] C++17 cleanup of the 2016 sources — **167 warnings to zero**, `AGNUS_WERROR=ON`
- [x] `util::xml` — pugixml behind a facade, so Sparrow atlases and TMX are read as
      authored
- [x] `gfx::gles2` for shaders and 3D; the 2016 fixed-function backend retired, with
      `skratch` ported onto it as the modern-GL reference
- [x] Miyoo Mini: GCC 8.3 device toolchain, SDL2 built from source with the
      SSD202D drivers, and runs on hardware
- [x] 2D game path — `gfx::Atlas`, `gfx::AnimatedSprite`, `gfx::TileMap`, and
      the `game` layer, exercised by `orchard`
- [ ] Verify the Mali handhelds and Steam on real toolchains and hardware
- [ ] Packaging: the OnionOS bundle exists and runs; other firmwares and a Steam
      depot layout do not

What has been run, and where. Entries dated before 2027-01-02 ran under the
engine's former name, and the names in them were updated by the rename
(what moved on disk: [docs/DEVELOPMENT.md § Moving from the former name](docs/DEVELOPMENT.md#moving-from-the-former-name)):

- **Dev box:** `desktop-software` (full compile, ccache disabled) and
  `desktop-debug` both build with zero warnings under `AGNUS_WERROR` and pass
  26/26 suites, 2026-10-16, on the tree since committed through `9921511`
  (those branch commits reached `master` squashed, in #19).
- **GCC 8.3 (`miyoomini` device toolchain), 2026-10-16:** the same tree did
  **not** build under `-Werror`: two `-Wcast-align` errors in the mirroring
  tests (D34 in
  [defects.md](planning/2026-07-25-cxx17-modernization/defects.md)). Incremental
  build; library and demo code compiled. **Fixed in #20.** On 2026-11-25 a fresh
  full `miyoomini` build in the container built clean under `-Werror`, and
  `test_atlas` and `test_animation` passed under qemu. That was the tree
  mid-edit, not `master`, and the rest of the suite was not run after the fix.
- **Miyoo Mini hardware**, from the GCC 8.3 bundle: `coppers` and `agnus-diag`
  (2026-07-28 to 2026-08-08; `coppers` on stock firmware as well as OnionOS),
  and `orchard`, played to the goal at 59.7 fps on the `software` driver under
  OnionOS ([results.md](planning/2026-07-25-target-validation/results.md),
  2026-10-06 entry).
- **Under qemu only:** the `rk3326` cross build and its tests, last on
  2026-07-27 when the suite was 15; and `h700`, on 2026-12-30: compile-check
  build and `ctest` against Debian's glibc 2.36 and its qemu loader, plus a
  PortMaster bundle launched under qemu. The shippable `h700-sysroot` build
  (bullseye's GCC 10 against glibc 2.31, in the `devices/docker/h700.Dockerfile`
  container) was built and tested **in the image, under qemu with Debian 11's
  arm64 libc**, by the operator's third run of `scripts/h700-docker.sh` on
  2026-12-30 (exit 0, `ctest` 33/33, highest `GLIBC_` 2.29 against the 2.31
  floor; [docs/H700.md](docs/H700.md)). That is still not a device. The GCC 8.3 `miyoomini` build
  under qemu, 2026-10-16: 20 of the 24 suites that built passed (`test_atlas` and
  `test_animation` did not build then, D34); `test_audio`,
  `test_playlist` and `test_renderer` fail on that target's premises, and
  `test_entities` segfaults (D33, open: the cause was read from a core on
  2026-11-30, and the remedy, forcing the software render driver under an
  emulator, has not run under qemu).
- **`metaballs`, 2026-11-30, on branch `feat/metaballs-and-cleanup` at `220678f`
  (not yet on `master`):** `desktop-debug` built with zero warnings under
  `AGNUS_WERROR` and passed 29/29, including `test_gles2` and `test_metaballs`
  executing for real; `desktop-software` configured with the demo off, built and
  passed 27/27. The demo ran only under SDL's `offscreen` driver on Mesa
  llvmpipe and with the `dummy` audio driver: no real display and no real audio
  device. The `miyoomini` gating was seen only as the configure
  step's skip line, and GCC 8.3 has not compiled it.
- **`marchingcubes`, 2026-11-30, on branch `feat/metaballs-and-cleanup` at
  `83d4efc` (not yet on `master`; figures relayed from the builder's result):**
  `desktop-debug` built with zero warnings under `AGNUS_WERROR` and passed 30/30,
  the GL cases executing rather than skipping; `desktop-software` configured with
  all three `gfx::gles2` demos off, built and passed 27/27. Same limits as
  `metaballs`: only SDL's `offscreen` driver on Mesa llvmpipe and the `dummy`
  audio driver, no real display, no real audio device, no GPU frame rate; the
  `miyoomini`, `rk3326`, `h700` and `steam` presets were not configured with it
  present, and GCC 8.3 has not compiled it.
- **Final gate, 2027-01-01, on `feat/h700-handheld` at `2c15cf2` (not yet on
  `master`), the operator's command, run in both containers:** `h700`'s
  `scripts/h700-docker.sh` exited 0 having compiled nothing (the tip is
  docs-only over `038d5f4`), `ctest` 33/33 including `glibc_floor`, highest
  `GLIBC_` 2.29. **`miyoomini` under GCC 8.3.0** built all 562 steps under
  `-Werror` with 0 warnings and passed `ctest` 28/28 under `qemu-arm-static`,
  including `test_audio`, `test_playlist`, `test_renderer` and `test_entities`,
  which failed under emulation on 2026-10-16 (D33, D35; the software-render
  setup is the lead's account and is not in the kept log). `skratch`, `metaballs`
  and `marchingcubes` are not built there (no `gfx::gles2`), so GCC 8.3 has still
  not compiled them. The `h700` zip's sha256 is **per run**: run 3 gave
  `3fcf950c…`, this run `0408d64c…`, same binaries
  ([docs/H700.md](docs/H700.md) step 3). Emulators only.
- **Restructure and rename, 2027-01-02, branch `refactor/agnus-restructure` from
  `04b302e` (not yet on `master`; figures relayed from the build tasks' results):**
  `desktop-software` built and passed 29/29 and `desktop-debug` 32/32, both under
  `-Werror`; `desktop-software` with `-DAGNUS_INSTALL_PACKAGE=ON` passed 30/30,
  including the `find_package(agnus)` consumer. `h700` and `rk3326` compile-check
  builds (Debian's GCC 12, not shippable) built and passed 32/32 under qemu.
  **Not run on this tree:** `miyoomini` (GCC 8.3), `steam` and the `h700-sysroot`
  Docker route; no task result records a run of the Onion or PortMaster bundle
  target, and nothing ran on a device.
- **Never run:** anything on the Mali handhelds (`rk3326`, `h700`; the `h700` device checklist is [docs/H700.md](docs/H700.md)), the `steam`
  preset, the Mini Flip, and `sprites` and `agnus-probe` on any device;
  `metaballs` and `marchingcubes` on a real display or heard through a real audio
  device.

[docs/DEVELOPMENT.md § Status](docs/DEVELOPMENT.md#status) has the per-component
detail.

## Documentation

- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) — host setup, toolchains, building
- [docs/TARGETS.md](docs/TARGETS.md) — device matrix, backends, dependency pins
- [docs/MIYOO-MINI.md](docs/MIYOO-MINI.md) — the SSD202D, its firmware, and its SDL2
- [docs/H700.md](docs/H700.md) — the Anbernic H700 device checklist; nothing in it has been tried
- [planning/README.md](planning/README.md) — index of dated planning snapshots
- [tools/README.md](tools/README.md) — offline asset tooling
- [THIRD-PARTY.md](THIRD-PARTY.md) — shipped libraries this project did not build
- [data/PROVENANCE.md](data/PROVENANCE.md) — where the assets came from
