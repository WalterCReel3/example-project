# Development environment

Setting up a Debian-based machine to build for desktop, Steam on Linux, and
Linux retro handhelds.

See [Status](#status) at the bottom for exactly which targets have been built and
run, and which have not. That distinction is maintained deliberately — treat
anything not listed as verified with suspicion.

**Assumed audience:** Debian 12 (bookworm) or a derivative. Ubuntu 22.04+,
Linux Mint 21+, and Pop!_OS 22.04+ use identical package names. Package names
below were verified against bookworm's apt metadata, not written from memory.

---

## Host setup

### Quick start

```sh
git clone <your-fork> example-project
cd example-project

# See what would be installed, change nothing:
./scripts/bootstrap-debian.sh --dry-run

# Install the default set (core + SDL deps + codecs + tools):
./scripts/bootstrap-debian.sh

# Or everything, including cross-compilers, Docker, and MIDI:
./scripts/bootstrap-debian.sh --all
```

The script is idempotent, uses `--no-install-recommends`, and finishes with a
verification pass over the installed toolchain. `--list` shows the groups.

### What gets installed, and why

Run `./scripts/bootstrap-debian.sh --list` for the summary. The reasoning:

#### `core` — build tooling

`build-essential cmake ninja-build git pkg-config ccache file`

Bookworm ships **CMake 3.25.1**, comfortably past the 3.21 minimum this project
needs for `CMakePresets.json` schema v3. `ccache` matters more than usual here:
building SDL2 from source for five targets means a lot of repeated compilation.

#### `sdl` — SDL2's *build* dependencies

This is the group people get wrong. Because SDL2 is built **from source** (see
[TARGETS.md § Why source builds](TARGETS.md#why-source-builds-instead-of-libsdl2-dev)),
what's needed is what *SDL* needs to compile, not `libsdl2-dev`.

SDL2's configure step is permissive: if a backend's headers are missing it
**silently omits that backend** and the build still succeeds. You find out later,
at runtime, as `SDL_Init` failing with *"no available video device"*. So install
all of them:

| Sub-group | Packages | Backend enabled |
|---|---|---|
| Audio | `libasound2-dev libpulse-dev libjack-dev libsndio-dev` | ALSA, PulseAudio, JACK, sndio |
| X11 | `libx11-dev libxext-dev libxrandr-dev libxcursor-dev libxfixes-dev libxi-dev libxss-dev libxkbcommon-dev` | X11 video |
| Wayland | `libwayland-dev wayland-protocols libdecor-0-dev` | Wayland video |
| KMSDRM | `libdrm-dev libgbm-dev` | direct-to-display video |
| GL | `libgl1-mesa-dev libegl1-mesa-dev libgles-dev libegl-dev` | desktop GL, GLES, EGL |
| Input | `libudev-dev libdbus-1-dev libibus-1.0-dev` | hotplug, gamepads, IME |

Two notes worth keeping:

- **KMSDRM is not optional even on desktop.** It is the backend the handhelds
  actually use. Keeping it buildable on your dev box is how you notice device
  breakage without flashing an SD card.
- **`libgles2-mesa-dev` is a transitional dummy package** on bookworm. The real
  one is **`libgles-dev`**. Older guides still name the dummy.

#### `codecs` — image and font codecs

`libpng-dev libjpeg-dev libfreetype-dev libharfbuzz-dev`

Optional. SDL2_image and SDL2_ttf can both vendor their own copies
(`SDLIMAGE_VENDORED=ON`, `SDLTTF_VENDORED=ON`), which is what the cross builds
do so they don't need per-arch codec libraries. On the host, using the system
copies builds faster.

#### `tools` — analysis and debugging

`clang-format clang-tidy gdb cppcheck shellcheck`

`clang-format` 14 on bookworm, which is what [.clang-format](../.clang-format)
targets.

#### `cross` — cross compilers

`crossbuild-essential-armhf crossbuild-essential-arm64 qemu-user-static binfmt-support patchelf`

Read [TARGETS.md § the glibc forward-compatibility trap](TARGETS.md#2-the-glibc-forward-compatibility-trap)
before using these. Short version: **Debian's cross-GCC is for compile-checking
only.** It links against bookworm's glibc 2.36 and its output will not run on any
handheld. It is still worth having — it catches `-Werror` and ABI problems in
seconds rather than minutes.

`qemu-user-static` + `binfmt-support` register ARM binary handlers with the
kernel, which means cross-built **test binaries execute directly on your dev
box**:

```sh
$ file build/miyoomini/bin/test_file
... ELF 32-bit LSB pie executable, ARM, EABI5 ...
$ ./build/miyoomini/bin/test_file      # just works, via qemu
```

Verify registration:

```sh
ls /proc/sys/fs/binfmt_misc/ | grep qemu
# if empty:
sudo systemctl restart systemd-binfmt
```

#### `container` — device SDKs

`docker.io`

The device toolchains and the Steam Runtime are distributed as container images.
Podman works too if you prefer it — substitute `podman` for `docker` throughout.

Add yourself to the `docker` group to avoid `sudo` on every invocation:

```sh
sudo usermod -aG docker "$USER"
newgrp docker      # or log out and back in
```

#### `midi` and `math` — optional

`librtmidi-dev alsa-utils` and `libglm-dev`.

RtMidi 5.0 covers the MIDI-driven live-visuals goal. `aconnect -l` (from
`alsa-utils`) lists ALSA sequencer ports, which is how you find a controller.
GLM is header-only matrix/vector math for when the shader backends need it.

### Older Debian / Ubuntu

CMake older than 3.21 cannot read this project's presets:

| Distro | CMake | OK? |
|---|---|---|
| Debian 12 bookworm | 3.25.1 | yes |
| Debian 11 bullseye | 3.18.4 | **no** |
| Ubuntu 24.04 | 3.28 | yes |
| Ubuntu 22.04 | 3.22 | yes |
| Ubuntu 20.04 | 3.16 | **no** |

Easiest fix without touching system packages:

```sh
python3 -m venv ~/.venv/cmake
~/.venv/cmake/bin/pip install cmake ninja
export PATH="$HOME/.venv/cmake/bin:$PATH"    # add to ~/.bashrc
```

Or use [Kitware's APT repository](https://apt.kitware.com/) for a system-wide
current CMake.

---

## Repository layout

The 2016 organisation is deliberately preserved: flat top-level module
directories, each building one static library, with all public headers hoisted
into a single `include/<module>/` tree.

```
include/            public headers, one directory per module
  audio/  game/  gfx/  loaders/  posix/  rig/  util/
posix/              libposix   — errno → typed C++ exceptions
util/               libutil    — file I/O, logging, string/tokenizing, XML
  posix/  mswin/      compile-time platform backends (pimpl, not virtual)
rig/                librig     — asset paths, pref path, frame timing, input
audio/              libaudio   — sound effects and music (SDL2_mixer)
gfx/                libgfx     — SDL2 + rendering; atlas, animation, tilemap
  renderer/           gfx::renderer (SDL_Renderer), every target
  gles2/              gfx::gles2, GPU targets only
loaders/            libloaders — OBJ, image, Sparrow atlas, TMX, .anim.xml
game/               libgame    — entity store, collision, camera, level
coppers/            demo: copper bars and a fill-rate measurement
sprites/            demo: atlas, animation and tilemap
orchard/            the game: game:: put together, plus player, rules, cues
skratch/            demo: gfx::gles2
metaballs/          demo: gfx::gles2 fragment shaders, with a tracker module
marchingcubes/      demo: CPU marching cubes through gfx::gles2, with a tracker module
probe/              wreel-probe — device capability diagnostic
diag/               wreel-diag  — device BEHAVIOUR diagnostic (draws, reads back)
tests/              doctest suite, run from the repo root against data/
data/               fixtures and assets
platform/miyoomini/sdl2/   the SSD202D drivers grafted onto SDL2
cmake/              ProjectOptions, Dependencies, Testing, Packaging
  toolchains/         one file per cross target
docker/             build environments for device SDKs
scripts/            developer tooling
tools/              offline asset generators (Python; not a build step)
docs/               this
```

Dependencies run one way only, as the modules' `target_link_libraries` lines
give them: `loaders` and `game` → `gfx`; `gfx`, `rig` and `audio` → `util` →
`posix`; executables on top.

Tests run with the **repository root** as their working directory, so fixture
paths like `data/test.json` resolve. That is intentional and worth preserving.

---

## Building

```sh
# List available configurations
cmake --list-presets

# Native build with the software renderer — this is the Miyoo Mini code path,
# at native speed, with no cross-compile. Verified working.
cmake --preset desktop-software
cmake --build --preset desktop-software
ctest --preset desktop-software

# Native build with both renderers, so the skratch, metaballs and marchingcubes
# demos build
cmake --preset desktop-debug
cmake --build --preset desktop-debug

# Handhelds and Steam — see "Cross-compiling" below for prerequisites
cmake --preset miyoomini
cmake --preset rk3326
cmake --preset h700
cmake --preset steam
```

Each preset gets its own build tree under `build/<preset>/` and its own install
prefix under `dist/<preset>/`, so switching targets never triggers a reconfigure
storm. Binaries land in `build/<preset>/bin/`, static libraries in `lib/`.

The first configure of any preset clones and builds eight pinned dependencies
from source and takes a couple of minutes. Subsequent configures are ~2 seconds.
`ccache` is picked up automatically if installed, which matters a lot when
building the same dependencies for several targets.

### Configure-time options

| Option | Default | Meaning |
|---|---|---|
| `WREEL_ENABLE_GLES2` | follows `WREEL_TARGET_HAS_GPU` | build `gfx::gles2`. Rejected on a target with no GPU. Empty means auto; set `ON`/`OFF` to override |
| `WREEL_USE_SYSTEM_SDL2` | `OFF` | link the sysroot's SDL2 instead of building the pinned copy |
| `WREEL_MINI_SDL2` | `OFF`; `ON` from the `miyoomini` toolchain file | build SDL2 with the SSD202D drivers grafted in. Meaningless on other targets |
| `WREEL_SDL2_LINKAGE` | `STATIC` | `STATIC` or `SHARED`. Forced `SHARED` whenever `WREEL_MINI_SDL2` is on, because the grafted drivers are LGPL-2.1 and must stay relinkable |
| `WREEL_TARGET_FIRMWARE` | empty | handheld bundle layout: `onion`, or empty/`none` for a plain install tree. `onion` adds the `bundle-onion` target |
| `WREEL_ONION_DROP_GLES` | `ON` | strip the bundled SDL2's unused `libGLESv2.so` `DT_NEEDED` entry |
| `WREEL_BUILD_TESTS` | `ON` | build the doctest suite |
| `WREEL_BUILD_DEMOS` | `ON` | build the demo applications. Gated per demo: `skratch`, `metaballs` and `marchingcubes` are skipped where `gfx::gles2` is unavailable (each has its own computed `WREEL_BUILD_SKRATCH` / `WREEL_BUILD_METABALLS` / `WREEL_BUILD_MARCHINGCUBES`, the same condition today, not cache options), but a `gfx::renderer` demo builds on every target |
| `WREEL_BUILD_PROBE` | `ON` | build `wreel-probe` and `wreel-diag` |
| `WREEL_WERROR` | `ON` | treat warnings as errors. The tree is at zero warnings on all five configured presets, verified 2026-07-27. `option()` will not overwrite a cache entry, so changing this default did not reach a directory configured before 2026-07-26, which kept `OFF` (D19). Every preset now sets it `ON` in `CMakePresets.json`, so `cmake --preset X` resets an old directory; `-DWREEL_WERROR=OFF` on that command line opts out for that configure. A directory configured without a preset keeps whatever it was given, so check the summary line |
| `WREEL_STATIC_CXX` | `OFF` | static-link libstdc++/libgcc. Forced `ON` by every device toolchain |
| `WREEL_AUDIO_CODECS` | per-target | `minimal` \| `standard` \| `full`. Affects **binary size only** — see below |
| `WREEL_AUDIO_RATE` | 44100 / 22050 | mixer sample rate. Affects **per-frame CPU** |
| `WREEL_AUDIO_BUFFER` | 1024 / 2048 | mixer buffer in samples |
| `WREEL_AUDIO_CHANNELS` | `2` | 1 mono, 2 stereo |
| `WREEL_AUDIO_VOICES` | 16 / 8 | simultaneous sound effect voices |

Audio is a base requirement — `wreel::audio` always builds. The codec tier and the
mixer profile are independent knobs and cost different things: extra codecs cost
bytes on disk (`full` is ~282 KB over `minimal`), while the mixer profile costs
cycles every callback. So a FLAC-capable audio player on a handheld is one flag,
not a tradeoff:

```sh
cmake --preset miyoomini -DWREEL_AUDIO_CODECS=full
```

Full reasoning in [TARGETS.md § Audio](TARGETS.md#audio).

Configuring prints a summary of all of these, so you can confirm what you got:

```
-- === wreel 0.2.0 ===
--   target id .......... desktop
--   system ............. Linux / x86_64
--   build type ......... Debug
--   compiler ........... GNU 12.2.0
--   C++ standard ....... 17
--   gfx renderer ....... gfx::renderer (always)
--   gfx gles2 .......... OFF
--   target has GPU ..... OFF
...
```

### A note on CMake 4.x

CMake 4.0 removed support for `cmake_minimum_required(VERSION < 3.5)`, and
SDL2_ttf's bundled FreeType still declares one. The build sets
`CMAKE_POLICY_VERSION_MINIMUM=3.5` for dependency builds to work around this, so
CMake 3.21 through 4.x all configure. Debian 12's 3.25 never hits it.

---

## Cross-compiling

### Compile-check pass (fast, not shippable)

The `rk3326` and `h700` presets default to Debian's cross-GCC, which catches
breakage in seconds. They print a warning saying the output is not shippable, and
[TARGETS.md § 2](TARGETS.md#2-the-glibc-forward-compatibility-trap) explains why.

```sh
sudo apt install crossbuild-essential-arm64 qemu-user-static binfmt-support

cmake --preset rk3326
cmake --build --preset rk3326
ctest --preset rk3326      # test binaries run under qemu-user-static
```

For a shippable build, add a device sysroot:

```sh
cmake --preset rk3326 -DWREEL_SYSROOT=/path/to/device/rootfs \
                      -DWREEL_USE_SYSTEM_SDL2=ON
```

### Miyoo Mini

The `miyoomini` preset has two modes, like the aarch64 ones.

**Compile-check (no download, not shippable).** With no device toolchain present
it falls back to Debian's `arm-linux-gnueabihf` cross-GCC automatically:

```sh
sudo apt install crossbuild-essential-armhf qemu-user-static binfmt-support
cmake --preset miyoomini && cmake --build --preset miyoomini
ctest --preset miyoomini          # runs under qemu-arm
```

This is genuinely useful — it exercises 32-bit ARM codegen, the Cortex-A7 flags
and `off_t` width in a couple of minutes rather than after a 279 MB toolchain
download. **Two things it does not prove:**

- **The compiler.** It uses GCC 12, not the device toolchain's GCC 8.3, so C++17
  library gaps stay invisible.
- **The display path.** Debian's armhf cross has no target libdrm/libgbm, so SDL2
  silently builds *without KMSDRM* — the probe reports `wayland, offscreen,
  dummy, evdev`. Since KMSDRM is how a handheld actually reaches its panel, video
  is untested by this mode.

**Device toolchain (shippable).** GCC 8.3 and a matched sysroot, from
[union-miyoomini-toolchain](https://github.com/shauninman/union-miyoomini-toolchain):

```sh
git clone https://github.com/shauninman/union-miyoomini-toolchain.git
cd union-miyoomini-toolchain
make shell        # builds the image on first run, then drops into a shell
```

The container binds its `~/workspace` to `./workspace` on the host, so clone or
symlink this repo into `union-miyoomini-toolchain/workspace/` and build from
inside the container shell.

What the image sets up:

| Thing | Value |
|---|---|
| Toolchain root | `/opt/miyoomini-toolchain` |
| Compiler prefix | `/opt/miyoomini-toolchain/usr/bin/arm-linux-gnueabihf-` |
| Target triple | `arm-linux-gnueabihf` |
| Sysroot | `/opt/miyoomini-toolchain/usr/arm-linux-gnueabihf/sysroot` |
| `$CROSS_COMPILE` | set to the compiler prefix |
| `$PREFIX` | `<sysroot>/usr` |
| GCC | **8.3** (ARM A-profile 8.3-2019.03) |

**One gotcha, already handled:** the upstream image is Debian 10 buster, whose
CMake is 3.13 — too old for this project's presets, which need 3.21.
[docker/miyoomini.Dockerfile](../docker/miyoomini.Dockerfile) layers a pinned
current CMake and Ninja on top so no manual setup is needed:

```sh
# 1. Build the upstream base image (not published to any registry)
git clone https://github.com/shauninman/union-miyoomini-toolchain.git
cd union-miyoomini-toolchain && make .build     # tags 'miyoomini-toolchain'

# 2. Layer a modern CMake over it, from this repository
cd /path/to/example-project
docker build -f docker/miyoomini.Dockerfile -t wreel-miyoomini .

# 3. Build
docker run --rm -it -v "$PWD":/src -w /src wreel-miyoomini bash
cmake --preset miyoomini && cmake --build --preset miyoomini
```

The Dockerfile sets `MIYOOMINI_TOOLCHAIN_ROOT` so the toolchain file finds the
compiler without further configuration. To use the upstream image directly
instead, install a current CMake into it yourself and set that variable by hand.

### Steam on Linux

Steam games should be built against the **Steam Runtime**, not your host, so
they run on any user's distribution. The `sniper` runtime is Debian 11 based
(glibc 2.31).

```sh
docker pull registry.gitlab.steamos.cloud/steamrt/sniper/sdk:latest

docker run --rm -it \
  -v "$PWD":/src -w /src \
  registry.gitlab.steamos.cloud/steamrt/sniper/sdk:latest \
  bash
```

Same CMake-version caveat applies inside that container.

### Anbernic (RK3326 / H700)

These run real Linux distributions — ArkOS, ROCKNIX, muOS, Batocera — with Mesa
or vendor Mali drivers and a distro SDL2. Two approaches:

1. **Device sysroot** (recommended for shipping): copy `/usr` off a device image
   and point CMake at it with `-DWREEL_SYSROOT=`, as above. Set
   `-DWREEL_USE_SYSTEM_SDL2=ON` to link the firmware's SDL2.
2. **Debian cross-GCC** for compile-checking, per above.

Check the target's glibc before shipping — see
[TARGETS.md](TARGETS.md#2-the-glibc-forward-compatibility-trap).

---

## Worktrees

Several branches can be built at once, each in its own `git worktree`. A fresh
worktree has no `build/`, so its first configure would clone eight dependencies
from GitHub; the offline cache removes that, and `scripts/new-worktree.sh` makes
a worktree and proves it works.

### The offline dependency cache

A directory of read-only shallow git mirrors, one per upstream, each holding
only the tag `cmake/Dependencies.cmake` pins (about 65 MB for all of them,
including FreeType, libxmp and FreeType's own `dlg` submodule). It is shared by
every worktree and every preset.

```sh
# Once, with network. Reads the pins from cmake/Dependencies.cmake.
scripts/fetch-deps-cache.sh                  # -> ~/.cache/wreel-deps
scripts/fetch-deps-cache.sh --cache /srv/wreel-deps

# Opt in. Either spelling; unset, configure behaves exactly as before.
export WREEL_DEP_CACHE=/srv/wreel-deps
cmake --preset desktop-software              # or -DWREEL_DEP_CACHE=...
```

**Refreshing after a pin changes.** Edit the `WREEL_PIN_*` line, then re-run the
same `fetch-deps-cache.sh` command with network. It fetches only what is
missing and leaves the rest: a ref the mirror already has is reported as `have`
and skipped, so re-running on an existing directory with unchanged pins fetches
nothing and verifies nothing (it still prints `cache ready`). "Refresh" is true
only for new pins; to re-fetch, use a fresh `--cache` directory. Until it has been re-run, configure stops with the
command to run, rather than failing inside a git checkout of a tag the cache
never fetched: the script writes `PINS` last, and configure compares it with the
pins it is about to use. Old tags stay in the mirrors; delete the directory to
reclaim them. A dependency *added* to `Dependencies.cmake` needs the same
refresh, because the script takes its repositories from the `FetchContent_Declare`
blocks.

**Why mirrors, and not `FETCHCONTENT_SOURCE_DIR_<NAME>`.** Configure rewrites
`https://github.com/` to `file://$WREEL_DEP_CACHE/github.com/`, so FetchContent
still clones, checks out the tag and runs `PATCH_COMMAND`. A source-dir override
skips `PATCH_COMMAND`, and for `miyoomini` that is SDL2's graft:
`_wreel_sync_mini_drivers` would — rightly — refuse the ungrafted tree, and the
only way to satisfy it from a cache is a second, pre-grafted SDL2 that goes stale
whenever `platform/miyoomini/sdl2/` changes and that the guard cannot tell from a
real one. It could not be read-only either, since the tree is built in place.
With mirrors the cache holds one pristine SDL2, each build tree clones and grafts
its own, and the guard still means what it says. Because the whole of
`https://github.com/` is rewritten, a repository missing from the cache fails
loudly instead of reaching for the network. `FETCHCONTENT_FULLY_DISCONNECTED` was
not an option: it needs the trees to exist already, which is what is being
provided.

The cost is that every build tree still clones its dependencies (seconds, from
local disk) rather than sharing a checkout.

### `scripts/new-worktree.sh`

```sh
scripts/new-worktree.sh ../example-project-fix fix/something
scripts/new-worktree.sh --sunny --base feature/orchard-demo ../wt-x chore/x
scripts/new-worktree.sh --no-verify ../wt-y chore/y     # no cache needed
```

It runs `git worktree add` (creating the branch from `--base`, default `HEAD`,
if it does not exist), then brings across what git does not:

| File | Handling |
|---|---|
| `local.env` | copied, never overwriting |
| `.claude/settings.local.json` | copied |
| `tools/.venv` | symlinked to the main checkout's by default. A venv cannot be *moved*, but a symlink works: the interpreter and site-packages are found through the path it is invoked by, and the scripts' shebangs name the main checkout's copy, which exists. `--venv create` builds a fresh one and needs PyPI |
| `data/Sunny-land-files/` | only with `--sunny` |

and finishes with an offline `cmake --preset desktop-software`, build and
`ctest`, so a broken tree is found now and not by the next session. The files
are taken *from* the main worktree (or `--from DIR`) and never written to it; the
only change outside the new directory is git's worktree metadata. `.gitignore`
lists `/tools/.venv` without a trailing slash so that the symlink is ignored too.

### The containers

`docker run -v "$PWD":/src` mounts only the worktree. In a linked worktree `.git`
is a *file* naming `<main>/.git/worktrees/<name>`, which is not in the container,
so **git does not work inside it** — commit, branch and `git worktree` from the
host. CMake itself does not need the repository, but FetchContent does need
`git` to clone, and the cache is not in the container either. Mount it read-only
and pass the variable:

```sh
docker run --rm -it -v "$PWD":/src -v "$WREEL_DEP_CACHE":/cache:ro \
    -e WREEL_DEP_CACHE=/cache -w /src wreel-miyoomini bash
```

That invocation has not been run (no Docker where it was written). If git
objects to the cache's ownership inside the container, that is `safe.directory`.

### ccache

Worktrees at different paths share ccache hits only with both of these set,
because a path is part of the hash:

```sh
export CCACHE_BASEDIR="$(git rev-parse --show-toplevel)"   # per worktree
export CCACHE_NOHASHDIR=1
```

`CCACHE_BASEDIR` rewrites absolute paths under the worktree to relative ones.
`CCACHE_NOHASHDIR` is needed on top of it for the Debug presets: with `-g` the
compiler embeds the working directory, which ccache hashes by default. Measured
with a two-directory test, ccache 4.7.5, `-g`: 0 of 2 hits with `BASEDIR` alone,
1 of 2 with `NOHASHDIR` too. The price of `NOHASHDIR` is that a cached object's
debug info names the directory of whichever worktree compiled it first.
`new-worktree.sh` sets both for its own build.

### Sandboxed sessions

A session sandboxed to its own worktree cannot write outside it, which breaks
three things here:

- **ccache.** `~/.cache/ccache` is read-only, and ccache *fails the compile*
  rather than falling back. `export CCACHE_DISABLE=1` (the script does this when
  it finds the directory unwritable), or point `CCACHE_DIR` into the worktree.
- **`/tmp`.** `test_renderer`, `test_atlas` and `test_animation` write their
  scratch BMPs under `$TMPDIR` when it is set and non-empty, else `/tmp`
  (`tests/temp_path.hpp`), so a read-only `/tmp` no longer fails them.
- **The cache and the main checkout** are readable but not writable, which is
  all the build asks of them. Populating or refreshing the cache needs network
  and write access, so it is an operator step.
- **`build/`.** A sandbox may mask `build/` in its own worktree. A worktree made
  under it (`.worktrees/<name>/`, kept out of git with `.worktrees/` in
  `$(git rev-parse --git-path info/exclude)`) has a `build/` of its own.

---

## Code style

[.clang-format](../.clang-format) and [.editorconfig](../.editorconfig) codify
the style already in the tree: 4-space indent, 80 columns, brace-on-next-line
for functions and types, attached braces for control flow, `Type* name` pointer
binding.

```sh
# Format a file in place
clang-format -i gfx/atlas.cc

# Check the whole tree without modifying it
find . -name '*.cc' -o -name '*.hpp' | grep -v '^./build' \
  | xargs clang-format --dry-run --Werror
```

Two inherited quirks these files intentionally settle:

- The old sources carry `vim: set sts=2 sw=2 expandtab` modelines that
  **contradict** their own 4-space indentation. The modelines are wrong; drop
  them as you touch files.
- Include guards are `__NAME_HPP__`. Identifiers with leading double
  underscores are reserved for the implementation; new headers should use
  `#pragma once` or an unreserved guard.

---

## Status

| Thing | State |
|---|---|
| `scripts/bootstrap-debian.sh` | **verified** — full `--all` install on Debian 12, 50/50 packages, shellcheck clean |
| `.clang-format` | **verified** — config parses under clang-format 14; all authored files conform |
| [TARGETS.md](TARGETS.md) constraints | researched and verified upstream |
| Dependency choices | settled — SDL2, nlohmann/json, pugixml, glm, doctest |
| Modern CMake build | **verified** on system CMake 3.25 |
| `CMakePresets.json` | **verified** — 7 presets enumerate; six have been configured. `steam` never has: there is no `build/steam` in this tree as of 2026-10-16, and the preset needs the sniper container |
| `gfx::renderer` (SDL_Renderer) | **verified** — builds on x86_64, aarch64 and armv7. `test_renderer` pins driver selection: `PreferAccelerated` degrades to software, `Accelerated` refuses to |
| Accelerated 2D on Mali | **build verified only** — `rk3326`/`h700` now compile SDL with the `opengles2` render driver (D18). Whether the vendor blobs expose it is a hardware question |
| `audio` module | **verified** — opens on pulseaudio and dummy; 3 codec tiers build |
| `wreel-probe` | **verified** — runs on x86_64 and as an aarch64 binary under qemu; reports audio |
| `wreel-diag` | **verified on the Miyoo Mini 2026-08-01** — the companion to the probe, and the difference is the point: the probe asks SDL what it offers, this draws known content and reads `/dev/fb0` back, because this device's backend advertises capabilities it does not implement and returns success from calls that do nothing. Eleven checks; the same binary on `desktop-software` runs against SDL's own software renderer and is the control to diff against. It found D27 by taking a SIGSEGV, then measured it deliberately without touching freed memory |
| `rig::Pad` | **verified on the dev box, keyboard path only; the keyboard path has also run on the Miyoo Mini**, whose pad is a keyboard (Miyoo Mini input, below) — `SDL_GameController` when SDL recognises the device, raw `SDL_Joystick` otherwise, keyboard always. No pad has been enumerated on a handheld yet, which is the point: it logs name, GUID, axis/button/hat counts and whether a mapping existed, so a device answers the question instead of being guessed at. **The raw fallback's button order is unverified and says so in the log** |
| `coppers::Playlist` | **verified** — `test_playlist`, 6 cases stepping the three real `.mod` files both ways, and skipping a missing file, a non-module and an all-dead playlist without throwing. Asserts `playing()` at each step, not just the track name: the first version checked only the name and passed straight through D20, which left the mixer silent |
| `audio::Music` lifetime | **verified** — two tracks alive at once, releasing the superseded one leaves the current one playing (D20). Both regression tests were confirmed to fail against the old destructor before the fix was kept |
| `gfx::renderer::Texture` | **verified** — owning, movable, colour-modulated. `Context::draw()` takes source and destination rects, so an atlas cell is expressible for the first time; `coppers`' scroller is the first consumer and `draw_surface` is now built on it. This is what [software-2d-sprites-tiling](../planning/2026-07-25-software-2d-sprites-tiling/) was blocked on |
| `gfx::renderer::Layer` | **verified** — CPU-plotted streaming texture with a scope-guarded lock. `coppers` draws its bar field through it on x86-64 and armv7; the two produce byte-identical screenshots. This is the locked-pixels view two snapshots were holding open as a design question |
| `coppers` demo | **verified on the dev box** — builds on all five presets including `miyoomini`, renders copper bars through `gfx::renderer` on both the software and `opengl` drivers, and its `--screenshot`/`--seconds` make a fill-rate run a command. Has run on the Miyoo Mini: 2026-07-28 with nothing reaching the panel, and rendering from 2026-08-01 (results.md; SDL2 on `miyoomini` below). Root `coppers-stdout.log` shows the mixer opening on `driver Miyoo Mini` and `music: playing complications.mod`; 2026-10-16: confirmed audible by the user on the device (sound effects and module playback in orchard and coppers); not logged |
| Fill rate | **measured on the dev box only** — [target-validation/results.md](../planning/2026-07-25-target-validation/results.md). A lower internal resolution is a net *loss* on the software driver and a 2.8× win on an accelerated one; the answer inverts, so there is no single default |
| `miyoomini` **device** toolchain | **verified 2026-07-27** — GCC 8.3.0 from `union-miyoomini-toolchain`, via `docker/miyoomini.Dockerfile`. Zero errors and zero warnings under `-Werror` after one fix (D21: `POSIX_ERROR_DECL`'s trailing semicolon, 53 errors, silent on GCC 12), 15/15 suites under qemu, `GLIBC_2.28` floor against the Debian cross build's 2.36. Every C++17 library gap this was expected to hit — `from_chars`, `inline constexpr` callables, `if constexpr`, nlohmann/json, doctest's fast asserts — compiled without complaint. **The 2026-10-16 tree did not build under it**: two `-Wcast-align` errors in test code added by the 2026-10-09 mirroring work, D34 in [defects.md](../planning/2026-07-25-cxx17-modernization/defects.md), since fixed (#20, `26443ae`). After the fix, a fresh configure and full build of the `miyoomini` preset in the container (operator-run, 2026-11-25, as recorded in D34) built clean under `-Werror`, 555 steps, and `test_atlas` and `test_animation` passed under qemu. That build was of the tree as it stood that day, not of `master`; the rest of the suite was not run under qemu afterwards, and nothing here re-ran it on `783d16b` |
| `coppers` pixel fixture | **verified across three builds** — x86-64 GCC 12, armv7 GCC 12, and armv7 **GCC 8.3 at `-Os`** produce byte-identical screenshots at 1,228,922 bytes. **Requires `--no-hud`**: the HUD draws measured microseconds, so with it on one binary does not reproduce itself. The recipe recorded in results.md omitted that and has been corrected |
| `gfx::renderer::Layer` read-back | **verified** — `set_readback(true)` plots into a buffer the Layer owns and uploads on unlock, making the frame readable where the renderer cannot be (a locked texture is write-only by contract, and the Miyoo Mini's SDL2 returns `SDL_Unsupported` from `SDL_RenderReadPixels`). `coppers --screenshot` tries the renderer, then falls back to `Layer::save_bmp()`. Off by default so timed runs do not pay the copy. 3 cases in `test_renderer`; the renderer path still produces the byte-identical cross-arch fixture |
| Miyoo Mini input | **fixed; two of the seven added bindings confirmed on device** — on that device the pad *is* the keyboard: its SDL2 translates Linux `KEY_*` straight to keysyms and enumerates no joystick. `rig::Pad` now accepts Onion's `keymap_sw.h` bindings (A=`SPACE`, B=`LCTRL`, X=`LSHIFT`, Y=`LALT`, L1=`e`, R1=`t`, Select=`RCTRL`) alongside the letter keys. The first device run (2026-07-28, before these were added) took the D-pad and Escape only because arrows and Escape happened to coincide. Since, both on OnionOS: `LSHIFT` reached `Button::X` on 2026-08-02, and `SPACE` reached `Button::A` in `orchard`'s run (root `stdout.log`, 36 `-> a` key lines). The other five are unconfirmed; no run on stock firmware records which controls were pressed. `rig::Pad` logs every keydown at debug level and the bundle starts `orchard` with `--verbose`, so one session pressing each control closes the rest. Per-binding state in [MIYOO-MINI.md § 6.3](MIYOO-MINI.md) |
| OnionOS bundle | **verified on the device 2026-08-01** — launched from MainUI's Apps menu, ran, and wrote its log back to the SD card, which closes the open question of whether MainUI would launch it at all. **Two entries then** (four now; see Onion bundle below), `App/Coppers/` and `App/WreelDiag/`, because MainUI builds that menu from one `config.json` per directory — a variable in `local.env` would have meant editing a file on the card to reach the diagnostics with the device in hand. Staged size fell **8.8 MiB → 4.7 MB** once `lib/` held only the SDL2 we build. The layout came from real OnionUI packages; `launch.sh` is `sh -n` and shellcheck clean, and the bundle runs on **stock firmware as well as Onion** |
| SDL2 on `miyoomini` | **built from source and verified on the device 2026-08-01** — pinned upstream 2.32.10 with steward-fu's SSD202D video, render and audio drivers grafted in (`WREEL_MINI_SDL2`, ON by default there). 42 additive lines patch upstream to register them; six backend signatures needed porting from 2.0.20, one of which — the frontend owning the `SDL_Renderer` allocation from 2.24 — would otherwise have been a double free. Exports **839 functions against the prebuilt's 798, a strict superset**, and all 176 SDL-family symbols our binaries import resolve. `coppers` ran **859 frames at 59.7 fps with audio**, indistinguishable from the prebuilt. `libSDL2` is 1.48 MB where the prebuilt was 5.74, and needs no EGL, no GLESv2 and no json-c. Provenance and every modification in [platform/miyoomini/sdl2/PROVENANCE.md](../platform/miyoomini/sdl2/PROVENANCE.md) |
| `gfx::Atlas` | **verified on the dev box** — named frames over one `Texture`, trim-aware, integer-scaled. `test_atlas`, 20 cases, the drawing ones reading rendered pixels back through `save_screenshot` to assert *which* cell landed *where* — the assertion `test_renderer.cc` had a note asking for. The trim sign was mutation-checked: flipping it fails exactly one case. **Mirrored drawing (2026-10-09, committed in `1b811fd`):** `gfx::Mirror { None, Horizontal }`, and an `Atlas` built from an `SDL_Surface` uploads a second, row-reversed copy of the sheet, because the Miyoo Mini's render driver ignores `SDL_RenderCopyEx` ([MIYOO-MINI.md](MIYOO-MINI.md)). It reflects about the untrimmed frame; the cost is the sheet held twice, only for atlases built that way. 8 of the 20 cases, one of them a pixel-for-pixel check of a real `critters.xml` frame; `gfx::AnimatedSprite::draw` and `game::Entity` carry the `Mirror` through. Not in the bundle that ran on the device, which predates it. Under GCC 8.3 on 2026-10-16 the library code compiled but `test_atlas` did not (D34); after D34's fix (#20) it builds there and passed under qemu on 2026-11-25 (see the `miyoomini` **device** toolchain row), so the mirrored-atlas cases have run under qemu as well as on the dev box, and on no device |
| `loaders::load_sparrow` | **verified on the dev box** — the 2016 loader, rewritten against `util::xml` and returning plain data, so `test_sparrow` runs headless like `test_obj`. 18 cases / 189 assertions against `data/jetpackdude.xml` (untrimmed) and `data/foxy.xml` (all 36 frames trimmed), plus scratch files for the malformed cases |
| `gfx::AnimatedSprite` | **verified on the dev box** — `Animation` is shared definition, `AnimatedSprite` per-entity playback state. `test_animation`, 31 cases, nearly all headless because playback is arithmetic over supplied deltas. Pins the parts that are easy to get wrong: a delta spanning several frames landing where stepping would, `Loop::Once` completing only after the last frame has had its own time, and `PingPong` showing each end once. Writing them found one real defect — `frame()` required an atlas it does not need |
| Animation sidecar | **verified on the dev box** — Sparrow carries no timing, so `fps` and loop mode live in `<name>.anim.xml`, read through `util::xml`. Seeded by `tools/pack_atlas.py`, which merges rather than overwrites so hand-tuning survives a regenerate. XML rather than JSON because there is still no `util::json` facade and the atlas beside it is XML, as TMX will be |
| `sprites` demo | **verified on the dev box** — the 2D game-path demo, as `coppers` is the raster one. Builds on all five presets; 12 animations playing independently off one sheet plus a 4× hero, `--screenshot` for a headless check. Confirmed the hero's box stays fixed at rows 64..151 while it walks. Never run on a device |
| `tools/pack_atlas.py` | **verified on the dev box** — packs frame PNGs into a Sparrow atlas with trimming. Regeneration is byte-identical (checked by sha256 across runs), and the verify pass — on by default, `--no-verify` to skip — rebuilds every frame from the atlas and compares it to its source, which is what actually checks the trim sign convention rather than restating it. Offline and supplemental: the build has no Python dependency |
| `gfx::TileMap` / `loaders::load_tmx` | **verified on the dev box** — Tiled TMX with CSV layers, an external `.tsx`, and object layers; `gfx::TileSet` computes its source rects arithmetically so it stores nothing per tile. Global ids become 0-based indexes in the loader and Tiled's flip bits are masked, so nothing downstream holds two conventions. `test_tmx`, 25 cases, the culling half asserting on the tile count `draw()` returns because "drew the map" and "drew the screen" look identical otherwise |
| Tilemap fill rate | **measured on the dev box, and it inverted the expectation** — [target-validation/results.md](../planning/2026-07-25-target-validation/results.md). Painting 640×480 with 1295 tile blits costs 1.162 ms; doing the *same screen* with 315 larger blits is **2.6× slower**. Cost per pixel is flat at 3.5 ns across resolutions, so a tile cache or dirty-rectangle scheme has nothing to win — the lever is overdraw, and scaled blits are the thing to avoid. The `sprites --tilemap` sweep has not been run on a device. One device figure exists, from `orchard`'s run on the software driver: 316 tiles/frame on average at 7.21 µs/tile, 2.274 ms/frame (root `stdout.log`) |
| `util::floor_div` / `floor_mod` / `ceil_div` | **verified** — `test_integer`, 6 cases / 5650 assertions, checked against `std::floor`/`std::ceil` over a neighbourhood of zero rather than against chosen literals. Exists because C division truncates toward zero, so a tilemap scrolled one pixel past its left edge silently drops a column; it replaces a `static_cast<int>(std::floor(static_cast<double>(...)))` that was both wrong-looking and needlessly floating-point on a Cortex-A7 |
| `util::algorithm` / `gfx::renderer` rect predicates | **verified** — `test_algorithm`, 13 cases / 58 assertions. Extraction of shapes the tree wrote inline more than once: `index_of` replaced three copies of find-by-name (`Atlas`, `AnimationSet`, `TileMap`), `contains`/`bounds_of` replaced two rect-inside-bounds checks, `all_positive` replaced a dozen `w <= 0 \|\| h <= 0` guards across five files, and `in_grid` named the four-comparison grid test. Writing the tests found a real defect: `intersects` claimed zero-area rectangles never overlap and did not implement it |
| `game::Entities` | **verified on the dev box; ran on the device inside `orchard`** — flat store, update tick, draw order by (layer, y), now in `wreel::game` with `sprites` and `orchard` as its two consumers. Handles carry a generation because slots are reused and a stale index addresses whoever took the slot; writing the tests found `clear()` releasing the slots so a pre-clear handle matched a fresh one. `test_entities`, 31 cases. **Segfaults under qemu-arm on the GCC 8.3 `miyoomini` build** and passes there with `SDL_RENDER_DRIVER=software`. Reproduced 2026-10-16 on the current tree: the crash is in the case at `test_entities.cc:774`, after 24 cases pass, and the software driver gives 31/31. Cause read from a core on 2026-11-30: `vid_win` is null in the grafted `Miyoo Mini` driver's `Mini_QueueCopy` (run under `SDL_VIDEODRIVER=dummy`; the core's library was matched by segment size, not read from `NT_FILE`, and that `Mini_CreateWindow` never ran is inferred). The remedy is the D35 test setup, `SDL_RENDER_DRIVER=software` under an emulator, and it **has not run under qemu through `ctest`**: still open. D33 in [defects.md](../planning/2026-07-25-cxx17-modernization/defects.md) |
| `game::collide` | **verified on the dev box** — free functions over plain data: a half-open box against a solid tile layer, a box against a box, and `slide()` resolving a move axis by axis. `test_collide`, 30 cases, all headless. Ran on the device inside `orchard` |
| `game::Camera` | **verified on the dev box** — a following camera with a deadzone and a clamp to the level's bounds, arithmetic over supplied positions, both axes treated identically. `test_camera`, 21 cases, headless. Ran on the device inside `orchard` |
| `game::Level` | **verified on the dev box** — what is solid and what to place, built from a loaded TMX: the collision layer and the spawn objects. `test_level`, 19 cases, headless. Ran on the device inside `orchard` |
| `orchard` | **ran on the Miyoo Mini** (OnionOS, from the bundle's `App/Orchard`, `--software --verbose`): GCC 8.3.0, SDL 2.32.10, **4383 frames at 59.7 fps**, played to the goal and ended by the rules. Per frame: step 0.045 ms, clear 1.378, tilemap 2.274, entities 0.119, HUD 0.299, present 12.582; longest frame 37.9 ms, none clamped. The run was capped at 60, so present is not a cost. The binary is the 2026-10-06 build; the device clock is unset, so the run date is not recorded. Root `stdout.log`, written up in [results.md](../planning/2026-07-25-target-validation/results.md) § 2026-10-06. On the dev box, `test_orchard` has 30 cases and crosses the real `data/orchard.tmx` headless, compiling `player`, `actors` and `rules` into the test. `player` has no `gfx` or `rig` in it; `actors` and `rules` reach `gfx` through `game/entities.hpp`, and the test links `gfx` and `rig`. **On `master` since #19 (`0d760e5`, 2026-11-25)**: `orchard/` was committed 2026-10-16 on `feature/orchard-demo` from `3af0cb9` (feat(orchard): add the orchard platformer demo) and landed as one squash, so the branch's own SHAs are not ancestors of `master`. `git diff 37bd1bb HEAD` over the source and test directories shows only #20's changes, so `master` carries the branch tip's code. The log shows the cues and `emerald-droplets.xm` executing (`voices 8 configured, peak 2 concurrent, 0 dropped`); 2026-10-16: confirmed audible by the user on the device (sound effects and module playback in orchard and coppers); not logged, firmware not stated. Not run: the `Miyoo Mini` render driver, mute versus unmuted cost (the mixer's cost is still unisolated), and the 2026-10-09 mirroring changes on a device. Under qemu on the GCC 8.3 build, 2026-10-16, `test_orchard` passed with its facing cases. The tree as a whole did not build there then (D34, since fixed, see the `miyoomini` **device** toolchain row); `test_orchard` has not been re-run under qemu since |
| Onion bundle | **built under GCC 8.3 on 2026-10-06; `Orchard` has run from this build on the device** (`Coppers` and `WreelDiag` ran from the earlier bundles; `Sprites` has never run there) — four entries (`Coppers`, `Orchard`, `Sprites`, `WreelDiag`) in `pkg/wreel-0.2.0-onion.tar.gz`, since it stopped being one demo's bundle. Staged binaries are **stripped**: a Release build here still carries debug info from the toolchain's static libstdc++, which took `sprites` to 8.79 MB for 1.67 MB of code. Stripped, `orchard` is 2.29 MB, `sprites` 1.71, `coppers` 1.63 and `wreel-diag` 0.16, and the tarball is **5.59 MB with four apps**; the three-app one was 3.72 and the two-app one 3.17 |
| doctest suite | **26 executables. 26/26 on `desktop-software` and on `desktop-debug`, 2026-10-16**, both with `WREEL_WERROR` on and zero warnings, against the working tree including the unstaged layer, committed the same day through `9921511`. `desktop-software` was a full compile with ccache disabled. `desktop-debug` recompiled 35 TUs (ccache misses). Under qemu, on the GCC 8.3 `miyoomini` build, 2026-10-16: **20 of 24 runnable suites pass**. `test_atlas` and `test_animation` didn't build there (D34, since fixed; both passed under qemu on 2026-11-25, and the other 24 were not re-run). The failing four are the same as September's 22 of 26 (that figure is relayed from the orchard handoff; no log of it is in the tree). `test_audio` and `test_playlist` fail because that SDL2 has no dummy audio driver, `test_renderer` fails 3 of 8 cases (`:78`/`:79` and `:117` assert `software`, `:102` expects `Accelerated` to throw) because the grafted `Miyoo Mini` driver is picked and reports itself accelerated, and `test_entities` is D33 (cause read from a core on 2026-11-30; its remedy is in the D35 setup below and has not run under qemu). Run detail in [results.md](../planning/2026-07-25-target-validation/results.md) § 2026-10-16. D35 (`dcdf101`, 2026-11-30) settled what the three premise failures assert on that target, in the tests and not the library: audio is already forced to `dummy` in `cmake/Testing.cmake`, but the `miyoomini` SDL2 is built with `SDL_DUMMYAUDIO` off, so `test_audio` and `test_playlist` detect the missing driver, skip the cases that need an open device and assert silence; `test_renderer` clears `SDL_RENDER_DRIVER` and expects the `Miyoo Mini` driver where it is listed; and under an emulator `Testing.cmake` sets `SDL_RENDER_DRIVER=software` for every suite. **None of that has run under qemu or on the `miyoomini` build**: it was run on `desktop-software` only, and the `Miyoo Mini` branches in `test_renderer` have never run anywhere. The counts above are the 2026-10-16 ones, from before D35. `rk3326` and `h700` have not run the suites added since the 15-suite pass. **Since then** `test_rig_input` (`962f53a`, on `feat/metaballs-and-cleanup`), `test_gles2`, `test_metaballs` and `test_marchingcubes` have been added, making 27 suites on every target and 30 where `gfx::gles2` is built; see the 2026-11-30 rows of *Later runs* for the 29/29 and 27/27 results at `220678f` and the 30/30 and 27/27 at `83d4efc` |
| `util::ascii` predicates | **verified** — `test_ascii`, 12 cases / 1017 assertions; replaces the `<ctype.h>` predicates in `string.hpp` |
| `util::logging` | **verified** — `test_logging`, 11 cases / 38 assertions. printf-style, no iostreams; armv7 `wreel-probe` dropped 865 KB (28%) |
| `util::xml` | **verified** — `test_xml`, 19 cases / 116 assertions against the real Sparrow atlas in `data/`. pugixml `v1.16`, XPath compiled out, and confirmed private to `util/xml.cc`: no consumer of `wreel::util` gets pugixml's include path |
| `util::from_string` | **verified** — `test_number`, 11 cases / 77 assertions. Strict whole-string conversion; `include/util/number.hpp` |
| `rig::FrameTiming` | **verified** — `test_timing`, 10 cases. Clamped delta, monotonicity, fps seeding and smoothing, all over supplied timestamps so nothing sleeps. `rig::FrameClock` is deliberately untested: it adds a `steady_clock` read and an `SDL_Delay` |
| `rig::asset_path` | **verified for the shipped layout** — `test_assets` covers the `WREEL_DATA_DIR` override, caching and separator handling; the "beside the executable" rule was confirmed against a real `cmake --install` tree run from `/tmp`, which resolved `bin/data/` and rendered. That invocation failed before |
| `rk3326` / `h700` toolchains | **verified** — cross-build plus `ctest` under qemu |
| `miyoomini` toolchain, compile-check mode | **verified** — Debian's armv7 cross-GCC, build + `ctest` under qemu-arm. The device toolchain (GCC 8.3) is the separate row above |
| `gfx::gles2` | **verified on the dev box** — `skratch` renders a 20×20 grid through it, confirmed with `--screenshot`, and `metaballs` and `marchingcubes` render through it (rows below). ES 2.0 profile from Mesa. No GL library linked; entry points come from `SDL_GL_GetProcAddress`. Never run on a device |
| `gfx::gles2::Program` vec4 uniforms | **verified on the dev box, offscreen** — `set_uniform(name, glm::vec4)` and `(name, const glm::vec4*, count)`, added for `metaballs`; `GetUniformfv` joined `WREEL_GLES2_FUNCTIONS` so a test can read an upload back. **That is a new required entry point on every driver**: `gfx/gles2/api.cc` resolves the whole list through `SDL_GL_GetProcAddress` and a missing one makes the load throw. It is core ES 2.0, so none is expected to lack it, but no driver other than Mesa llvmpipe's has been asked. `test_gles2` now has 6 cases / 28 assertions (counted from source, and the same figures final-gate-2 saw run on `5eea5c7`); this row's three are 10 of those assertions (round trip, every array element read back, absent uniform a no-op), and the other three cases, 18, are the `TriangleStream` row's; the array case was mutation-checked by forcing the `Uniform4fv` count to 1. **Both this test and `test_metaballs` return without asserting when no GLES2 context can be made**, printing `SKIPPED` on stderr, so a machine without EGL reports them green having tested nothing; they ran for real in the 2026-11-30 run below |
| `metaballs` demo | **verified offscreen on the dev box; never seen on a real display or heard on a real audio device** — eight balls on Lissajous paths in one full-screen fragment shader, three GLSL ES 1.00 variants (lava, chrome, neon) with analytic gradient normals and field-distance anti-aliasing, so no `GL_OES_standard_derivatives`. `emerald-droplets.xm` plays through `audio::Music`, looped, with the malmen credit on screen, in the window title and in the log; the radius pulse is phased from `Music::position()`. Desktop only: `WREEL_BUILD_METABALLS` has `skratch`'s condition. Branch `feat/metaballs-and-cleanup`, `220678f`, 2026-11-30. **Ran:** `desktop-debug` full build, zero warnings under `-Werror` (GCC 12.2), 29/29 including `test_metaballs` (2 cases / 6 assertions: all three programs compile and link, and each draws a ball at the centre and not in the corner; mutation-checked with the iso threshold set to 40, which failed all three variants); `--variant 1\|2\|3 --seconds N --screenshot`, with and without `--mute`, 1280×720 BMPs converted to PNG and looked at, exit 0; `desktop-software` configured with the demo off (skip line printed), built and passed 27/27. **Only under SDL's `offscreen` driver on Mesa 22.3.6 llvmpipe (OpenGL ES 3.2), and with `SDL_AUDIODRIVER=dummy`**: the fullscreen takeover, the real audio path, whether the eight-row pulse lines up with what is audible (the period is a choice by eye; 62.1 ms per row comes from the XM header's speed 4 / 161 BPM and a throwaway read of the pattern data that found no tempo changes), and frame rate on a GPU are all unobserved. **Not run:** `miyoomini`, whose configure stops at `Dependencies.cmake:199` in the builder's setup because the shared `sdl2-src` it was pointed at lacks the Miyoo patch, so the gating was seen only as the `needs gfx::gles2 ... skipping` status line printed before that stop; GCC 8.3, so the demo is unchecked against the toolchain that sets the language ceiling; `desktop-release`; anything under qemu. `FrameClock` clamps its delta to 0.1 s, so below about 10 fps the animation runs slow |
| `gfx::gles2::TriangleStream` | **verified on the dev box, offscreen** — unindexed triangles from two caller-held arrays (positions, normals), each re-uploaded every frame with `GL_STREAM_DRAW` and drawn with one `glDrawArrays`; added for `marchingcubes` because `MeshBuffer` is static, uses three buffers and is 16-bit indexed. `include/gfx/gles2/triangle_stream.hpp`, `gfx/gles2/triangle_stream.cc`. It needs no new entry point: `BufferData` and `DrawArrays` were already in `WREEL_GLES2_FUNCTIONS`. Three cases were added to `tests/test_gles2.cc`, which now has six: a stream draws what was last uploaded, an upload replaces rather than appends and an empty one draws nothing, a count that is not whole triangles or a null pointer throws, and a moved stream draws while the moved-from one has nothing. They ran, asserting, in the builder's `83d4efc` run (relayed; not re-run when this row was written, and no mutation check is recorded). Like the rest of `test_gles2` they return without asserting, printing `SKIPPED`, where no GLES2 context can be made. Mesa llvmpipe only; no other driver has been asked |
| `marchingcubes` demo | **verified offscreen on the dev box; never seen on a real display or heard on a real audio device** — eight balls on three-axis Lissajous paths, each contributing `(1-(d/R)^2)^3` inside its radius, summed onto a 33^3 grid (32^3 cubes over a ±1.7 box, threshold 0.3); the surface is extracted by marching cubes on the CPU every frame, vertex normals come from the analytic field gradient rather than the faces, and the unindexed triangles go through `gfx::gles2::TriangleStream`. A camera orbits with an elevation bob; the surface is two-sided and not culled. Three GLSL ES 1.00 variants (lava, chrome, neon) on `1` `2` `3` and Space. `emerald-droplets.xm` loops through `audio::Music` with the malmen credit on screen, in the window title and in the log; the radius pulse is phased from `Music::position()` as in `metaballs`. Desktop only: `WREEL_BUILD_MARCHINGCUBES` has `skratch`'s condition and its own variable. Branch `feat/metaballs-and-cleanup`, `83d4efc`, 2026-11-30. **The 256-case table is generated, not transcribed** — `build_cases()` in `marchingcubes/mc.cc` cuts each cube face from that face's four corner values alone (inside corners kept apart on a four-crossing face) and joins the cuts into loops, so two cubes sharing a face always agree; that is checked, not assumed (below). `test_marchingcubes`, 11 cases / 26049 assertions (relayed): the table (empty and full cubes emit nothing, every one of the 254 other cases of a lone cube touches exactly its crossed edges); 6000 random 3×3×3 fields, half with exact-threshold ties, are closed except on the outer box; empty, full and all-at-threshold fields give no triangles; one ball is a sphere (vertices within 0.01 of the analytic radius, unit normals radial to better than 0.9999, wound outward, area within 1% of 4πr², Euler characteristic 2); two balls swept from a gap of 2.0 to 0.4 stay closed and finite and merge at a gap strictly between; 600 frames of the demo's own scene stay closed, finite and inside the grid (at most 4832 triangles; 1 to 4 separate bodies over the run); the gradient matches central differences; and every shader compiles and links and draws a ball where the camera sees it and not outside. **'Closed' here means every side is crossed equally often each way, not strictly 2-manifold:** in 1 of the 600 scene frames one side is shared by four triangles (a fan diagonal across an ambiguous face meets its neighbour's), with no crack and no visible effect, so the Euler-characteristic assertions are made only for the one-ball and two-ball cases. `test_marchingcubes` takes about 20-30 s under `desktop-debug` (`-O0`, depending on load: 21 s in the builder's run, 31 s in final-gate-2's; 5.7 s at `-O2`, builder's run), because each of the 600 frames welds vertices through a `std::map`. **Cost, `-O2`, offscreen llvmpipe, a busy 16-core host (relayed; this row's author measured nothing):** about 3 900 triangles a frame and 1.5 ms of extraction at 32^3, the default, 0.04 ms to upload; 0.9 ms at 24^3, 3.3 ms at 48^3, 5.9 ms at 64^3. 32 is the largest grid inside the 3 ms budget the task set; frame rate on a GPU was not measured. **The `-O2` figures are the demo builder's and nobody else has reproduced them; final-gate-2 measured only `-O0` (`desktop-debug`, `5eea5c7`), where extraction at 32^3 had a mean of 15.98 ms and a worst of 28.59 ms, and upload 0.05 ms (relayed from its result; the log is not in the tree).** **Ran:** `desktop-debug` full build with zero warnings under `WREEL_WERROR` (GCC 12.2), 30/30; `--variant 1\|2\|3 --seconds N --screenshot`, at 2 s and several later times, converted to PNG and looked at (one iteration followed: the balls were too spread out and mostly separate, so the amplitude was cut to 0.7 and the radii raised to 0.70 to 0.84); `desktop-software` configured with all three gles2 demos off, built and passed 27/27; `desktop-release` (RelWithDebInfo) built `marchingcubes` and `test_marchingcubes` and the latter passed 11/11. **Only under SDL's `offscreen` driver on Mesa 22.3.6 llvmpipe (OpenGL ES 3.2), and with `SDL_AUDIODRIVER=dummy` or `--mute`**: the fullscreen takeover, a real audio device, whether the eight-row pulse lines up with what is audible (the `metaballs` period, chosen by eye), interactive keys, the pad, and any GPU frame rate are unobserved. **Not run:** `miyoomini`, `rk3326`, `h700` and `steam` were not configured by the builder, so the gating there is by condition identical to `skratch`'s plus the `desktop-software` configure that shows it off, not by a configure of those presets; GCC 8.3, so the demo and its test are unchecked against the toolchain that sets the language ceiling; anything under qemu. `marchingcubes/main.cc` repeats about 250 lines of `metaballs/main.cc` (command line, music and credit, title, labels, pulse) rather than sharing them. A separate GPU version is planned, not built: [planning/2026-11-30-modern-gl-demo](../planning/2026-11-30-modern-gl-demo/README.md), which leaves this demo as it is |
| 2016 fixed-function backend | **deleted** 2026-07-26 with GLEW and GLU, once `skratch` was ported |
| `steam` preset | not run — needs the sniper container |
| `docker/miyoomini.Dockerfile` | **built** — it is the `wreel-miyoomini` image behind every GCC 8.3 result above, from 2026-07-27 to the 2026-10-06 bundle |
| C++17 cleanup of 2016 sources | **done.** From 167 warnings to **zero on all five configured presets**, with `WREEL_WERROR=ON` since 2026-07-26. As of 2026-10-16 the tree was zero-warning on both desktop presets but failed under GCC 8.3 on two test-file casts (D34, fixed in #20 and built clean there on 2026-11-25; see the `miyoomini` **device** toolchain row for how far that was run). The last 30 went with the 2016 fixed-function sources rather than being polished in place, which is what [the renderer snapshot](../planning/2026-07-26-gfx-renderer-and-gles2/) was for |

### What has actually been run

On Debian 12 / GCC 12.2 / CMake 3.25 / clang-format 14, after a full
`./scripts/bootstrap-debian.sh --all`:

| Check | Result |
|---|---|
| All five presets rebuilt with `-DWREEL_WERROR=ON` | 2026-07-27: **15/15 tests and zero warnings on every one.** This is the first run in which `-Werror` was actually in effect — see D19 |
| `coppers` on all five presets | builds everywhere, including `miyoomini` where no demo could be built before. Renders through the software driver and through `opengl` |
| `coppers` armv7 under qemu-arm | runs the full path — layer, lock, plot, scaled blit, present, BMP. Its *timings* are meaningless under qemu and must not be quoted as Cortex-A7 figures |
| `skratch` from an installed bundle, launched from `/tmp` | resolves `bin/data/` via `rig::asset_path`, loads font and model, screenshots correctly. The relative-path landmine is gone |
| `desktop-software` cold configure → build → test | pass, zero errors, zero warnings |
| `rk3326` cross-build → `ctest` under qemu | pass |
| `h700` cross-build → `ctest` under qemu | pass, `-mcpu=cortex-a53` confirmed |
| `miyoomini` armv7 build → `ctest` under qemu-arm | pass, `-march=armv7-a -mtune=cortex-a7 -mfpu=neon-vfpv4` confirmed. `util/ascii.hpp` and the new logger compile warning-free on both ARM cross compilers, where `char` is unsigned. This preset caught a `long`-width assumption in `test_number` that both 64-bit presets accepted |
| `desktop-debug` build → test | pass, zero warnings under `-Werror`; `skratch` renders and screenshots |
| `wreel-probe` as an aarch64 binary under qemu | runs, reports correctly |
| `shellcheck scripts/bootstrap-debian.sh` | clean |
| `clang-format --dump-config` | parses; authored files conform |
| Configure guards ×4 | all reject correctly with actionable messages |

Later runs, each recorded in its Status row above:

| Check | Result |
|---|---|
| `miyoomini` under GCC 8.3, `-DWREEL_TARGET_FIRMWARE=onion`, `bundle-onion` | 2026-10-06, in `build/miyoomini-83`: the four-app tarball, whose `orchard` then ran on the device |
| `miyoomini` GCC 8.3 suite under qemu-arm | September: 22/26 (relayed; no log in the tree). 2026-10-16: **20 of 24 runnable**, same four failures; `test_atlas` and `test_animation` excluded because they don't build. See the doctest suite row and D33 |
| `miyoomini` under GCC 8.3, the 2026-10-16 tree, default target | 2026-10-16, incremental, in `build/miyoomini-83`: **fails under `-Werror`**, two `-Wcast-align` errors in test code (D34) |
| `miyoomini` under GCC 8.3, after D34's fix | 2026-11-25, operator-run in the `wreel-miyoomini` container (`cmd-20261125T200652Z-90db24650172`, as recorded in D34): a fresh configure and full build of the `miyoomini` preset with `WREEL_WERROR` on built clean, 555 steps, the log carrying only GCC 7.1 ABI `note:` lines; `test_atlas` and `test_animation` 2/2 under qemu through `ctest`. The tree was still being edited that day, so this is not a build of `master`; the rest of the suite was not run under qemu, and no log of the run is in the tree beyond D34's account |
| `desktop-software` full compile → `ctest` | 2026-10-16: `CCACHE_DISABLE=1`, `--clean-first`, 658/658 steps, zero warnings, **26/26** |
| Offline worktree, `desktop-software` configure → build → `ctest` | 2026-11-30, in a sandboxed session (`/tmp` read-only, ccache directory unwritable), as `scripts/new-worktree.sh`'s own verify step (not `--no-verify`) from `5cc9549`, run twice, once per cache directory: `~/.cache/wreel-deps` (populated 2026-11-25) and `~/.cache/wreel-deps-github` (fetched by `scripts/fetch-deps-cache.sh` from github.com, operator-run, exit 0, 18 s, 11 `fetch` lines, 66 MB). Each log shows `cloning from the offline cache`, the `CCACHE_DISABLE` branch taken, 658/658 steps, no line matching `warning:` or `error:` under `WREEL_WERROR`, `100% tests passed, 0 tests failed out of 26`, `worktree ready and verified`, no network. The two caches have identical `PINS` and all 11 mirror `HEAD`s agree, so the 2026-11-25 cache, whose provenance was recorded as local clones, held the same upstream commits. The script takes `WREEL_DEP_CACHE`, else `${XDG_CACHE_HOME:-$HOME/.cache}/wreel-deps`, and exports it to its own configure; a bare `cmake --preset` finds a cache only when `WREEL_DEP_CACHE` is set, and the default directory is still the 2026-11-25 one. Relayed from the `deps-cache-offline` task result; not re-run when this row was written. Not run: `desktop-debug` or `miyoomini` against the cache, the `docker run -v "$WREEL_DEP_CACHE":/cache:ro` path, a ccache-enabled build, `--venv create`, `--sunny` |
| `desktop-debug` build → `ctest` | 2026-10-16: 35 TUs recompiled (ccache misses), zero warnings, **26/26** |
| `metaballs` tree, `desktop-debug` and `desktop-software` | 2026-11-30, out-of-tree builds under `$TMPDIR` with ccache redirected (the sandbox's `~/.cache/ccache` is read-only) and dependencies from the main checkout's pristine `_deps` sources, via `FETCHCONTENT_SOURCE_DIR_*`; branch `feat/metaballs-and-cleanup` at `220678f`, GCC 12.2. `desktop-debug`: zero warnings under `WREEL_WERROR`, **29/29**, `test_gles2` and `test_metaballs` asserting rather than skipping (10 and 6 assertions; `test_gles2` has since gained the `TriangleStream` cases and is 6 cases / 28 assertions at `5eea5c7`). `desktop-software`: configures with `skratch` and `metaballs` off, zero warnings, **27/27**, neither binary built. Relayed from the builder's task result; the suite counts agree with `tests/CMakeLists.txt`, but nothing was rebuilt when this row was written. Not run: `miyoomini`, GCC 8.3, real display, real audio device |
| `marchingcubes` tree, `desktop-debug`, `desktop-software` and `desktop-release` | 2026-11-30, out-of-tree builds under `$TMPDIR` with `CCACHE_DISABLE=1` and dependencies from `WREEL_DEP_CACHE=$HOME/.cache/wreel-deps`; branch `feat/metaballs-and-cleanup` at `83d4efc`, GCC 12.2. `desktop-debug`: all targets, zero warnings and zero errors under `WREEL_WERROR`, **30/30**, `test_marchingcubes` 21 s (relayed; final-gate-2 saw 31 s at `5eea5c7`, so about 20-30 s at `-O0` depending on load). `desktop-software`: configures with `skratch`, `metaballs` and `marchingcubes` all off, builds with zero warnings, no `marchingcubes` binary, **27/27**. `desktop-release` (a RelWithDebInfo preset): built `marchingcubes` and `test_marchingcubes`, which passed 11/11 in 5.7 s, the figure the cost numbers above come from. The three GL cases ran for real and printed no `SKIPPED`. Relayed from the builder's task result; the suite counts agree with `tests/CMakeLists.txt` (27 unconditional `wreel_add_test` calls plus `test_gles2`, `test_metaballs` and `test_marchingcubes`), but nothing was rebuilt when this row was written. Not run: `miyoomini`, `rk3326`, `h700`, `steam`, GCC 8.3, a real display, a real audio device |

Two things this pass found and fixed, both of which had been asserted as working
without being tested:

- **`.clang-format` did not parse at all.** It used `ConstructorInitializerIndentation`,
  which is not a clang-format key. Every invocation errored out, so "the tree is
  formatted" was meaningless. Now `ConstructorInitializerIndentWidth`.
- **Cross-built tests could not run under qemu.** The binaries are dynamically
  linked against `/lib/ld-linux-aarch64.so.1`, which does not exist on an x86_64
  host, so every test failed with `Could not open`. The toolchain files now pass
  `-L <sysroot>` to qemu so it finds the target loader.

### The `gles2` renderer

```sh
cmake --preset desktop-debug && cmake --build --preset desktop-debug
./build/desktop-debug/bin/wreel-probe        # what does this machine offer?
```

**Verified working on the dev box.** The probe asks for an ES 2.0 profile and Mesa
returns a real one — `OpenGL ES 3.2 Mesa 22.3.6`, GLSL ES 3.20, max texture 16384 —
which is what makes GLES2 developable natively rather than only on a device. It
also reports a default-profile context separately, so a driver that offers desktop
GL but no ES profile is visible rather than silently absent.

No GL library is linked anywhere in the tree. `gfx/gles2/api.cc` resolves every
entry point through `SDL_GL_GetProcAddress`, and `wreel-probe` does the same for
the two it reports with. Three reasons, in
[include/gfx/gles2/api.hpp](../include/gfx/gles2/api.hpp); the decisive one is that
both renderers live in one library, so a `DT_NEEDED` on `libGLESv2` would stop a
**2D-only** binary from starting on a device whose firmware has no GLES blob — the
dynamic loader resolves that before `main()` and there is no degrading from it.

`GLEW` and `GLU` are gone with the 2016 backend, and so is the `--legacy` bootstrap
group.

### Running the `skratch` demo

`skratch` is not the game. It is the worked example of how GL is structured now
versus how it was structured in 2016 — explicit matrices instead of `glRotatef`,
shaders instead of the fixed-function pipeline, object lifetimes instead of global
state. The game path is `gfx::renderer`, whose own demo is scoped in
[planning/2026-07-25-software-2d-sprites-tiling](../planning/2026-07-25-software-2d-sprites-tiling/).

Read this before the first run — it goes fullscreen and takes over the display,
which is the intended presentation, not an accident.

```sh
./build/desktop-debug/bin/skratch
```

**Or don't take over the display at all:**

```sh
./build/desktop-debug/bin/skratch --screenshot /tmp/frame.bmp
```

That renders two frames, writes the second to a BMP and exits 0. It is the
automated evidence that `skratch` draws anything — "the process did not crash"
is not the same as "geometry appeared". It is also how a handheld gets checked
over SSH, where nobody can see the panel. (`gfx::gles2` has since gained three
context-owning tests, `test_gles2`, `test_metaballs` and `test_marchingcubes`,
which run under SDL's `offscreen` video driver; see the `gfx::gles2` row in
Status.)

**Three things that will bite otherwise:**

- **Its assets resolve through `rig::asset_path()`**: `$WREEL_DATA_DIR`, then
  `data/` beside the executable, then `data/` under the working directory. From
  a build tree that last one is what finds `Speedy.fon` and `ico.obj`, so run it
  from the repo root or set `WREEL_DATA_DIR`.
- **It is fullscreen at the panel's native mode**, via
  `SDL_WINDOW_FULLSCREEN_DESKTOP`, with the cursor hidden.
- **The log is not in the working directory.** It goes to
  `SDL_GetPrefPath("wreel", "skratch")` — on Linux
  `~/.local/share/wreel/skratch/skratch.log`. A silent instant exit means *read
  that file*. It used to be `runlog.txt` beside the binary, which fails silently on
  a read-only mount.

**Controls** (from `skratch/input.cc`):

| | |
|---|---|
| `Escape` | quit |
| `W` / `S` | forward / back |
| `A` / `D` | strafe left / right |
| `Space` / `Left Ctrl` | up / down |
| Arrow keys | pitch and yaw |
| Mouse | pitch and yaw (relative) |
| Joystick axes 0/1, 3/4, hat | move and look, if a pad is attached |

Roll is wired into `InputState` but has **no** keyboard binding, so it is
unreachable. Joystick axis mapping is hardcoded for an Xbox 360 pad.

**If input does not work**, `Escape` is not the only way out:

- `Ctrl+C` in the launching terminal — SDL2 turns `SIGINT` into `SDL_QUIT`, which
  `translate_input()` maps to `EXIT`, so this exits cleanly.
- `pkill -x skratch` from another terminal or over SSH.
- `Ctrl+Alt+F3` to switch VT, then `pkill`.

**What you should see**, and what was observed 2026-07-26 via `--screenshot`: a
20×20 grid of icosahedra receding with correct perspective on a dark blue
background, each shaded by interpolated vertex colours, with a white HUD line at
top-left showing camera position, orientation and joystick axis values. No
lighting — vertex colours are faked from position by the OBJ loader — and the far
plane is 100 units, so the far end of the grid clips out.

The camera now starts at `(25, 25, 30)` looking into the grid. The 2016 demo
started at the origin, which is exactly where its first instance sits, so it opened
from *inside* an icosahedron with one model's gradient filling the screen. The port
reproduced that faithfully before the starting position was changed.

### Running the `metaballs` demo

Desktop only, like `skratch`, and built by the same preset. Like it, it takes the
display over by default; `--windowed` does not.

```sh
cmake --preset desktop-debug && cmake --build --preset desktop-debug
./build/desktop-debug/bin/metaballs --windowed
./build/desktop-debug/bin/metaballs --variant 1 --seconds 3 \
    --screenshot /tmp/mb.bmp --mute          # no display or audio device needed
```

`1` `2` `3` pick a shader, Space cycles, Esc quits; flags and the shaders are in
[metaballs/README.md](../metaballs/README.md). `--screenshot` needs a GL context
but not a display, because SDL falls back to its `offscreen` driver. The music is
`data/emerald-droplets.xm`, whose licence requires crediting malmen: the credit
is drawn on screen, set in the window title and logged for as long as it plays,
and `--mute` plays nothing and so shows none. The log goes to
`rig::pref_path("metaballs")`.

### Running the `marchingcubes` demo

Desktop only, like `skratch` and `metaballs`, built by the same preset and taking
the display over by default; `--windowed` does not. It is a separate executable
from `metaballs`: that one evaluates a field in two dimensions in a fragment
shader, this one extracts a triangle surface from it in three on the CPU.

```sh
cmake --preset desktop-debug && cmake --build --preset desktop-debug
./build/desktop-debug/bin/marchingcubes --windowed
./build/desktop-debug/bin/marchingcubes --variant 1 --seconds 12 \
    --screenshot /tmp/mc.bmp --mute          # no display or audio device needed
```

`1` `2` `3` pick a shader, Space cycles, Esc quits; `--cells N` sets the grid
(8 to 128, default 32) and the other flags match `metaballs`. Flags, the shaders
and the cost per grid size are in
[marchingcubes/README.md](../marchingcubes/README.md). `--screenshot` needs a GL
context but not a display, as for `metaballs`. Use a `desktop-release` build to
judge speed: an unoptimised `desktop-debug` build spent 18 to 31 ms a frame in
extraction (relayed from the builder). The music is the same
`data/emerald-droplets.xm`, with the same credit to malmen on screen, in the
window title and in the log for as long as it plays; `--mute` plays nothing and so
shows none. The log goes to `rig::pref_path("marchingcubes")`.

### Still not run

- **`steam`** — needs the sniper container.
- **`desktop-release`** — no run recorded.
- **Any Mali handheld** (`rk3326`, `h700`) — cross-build and qemu only, on
  Debian's cross-GCC, so nothing shippable has been built for them. The
  accelerated `opengles2` render driver and `gfx::gles2` have never run on a
  device.
- **The Miyoo Mini Flip** (752×560).
- **`metaballs` anywhere but SDL's `offscreen` driver and the `dummy` audio
  driver**: not on a real display, not through a real audio device, not under
  GCC 8.3, and its `miyoomini` skip seen only as a status line.
- **`marchingcubes`, on the same terms as `metaballs`**: offscreen and `dummy`
  audio only, no GPU frame rate, not under GCC 8.3, and `miyoomini`, `rk3326`,
  `h700` and `steam` not configured with it present.
- **On the Miyoo Mini:** `sprites`, `wreel-probe`, the `sprites --tilemap` sweep,
  `orchard` on the `Miyoo Mini` render driver, and five of the seven added pad
  bindings.
- **The GCC 8.3 suite on `master` as merged.** D34's fix was built clean under
  GCC 8.3 and `test_atlas` and `test_animation` passed under qemu on
  2026-11-25, on a tree that was still being edited that day. The other 24
  suites have not run under qemu since 2026-10-16, no build of `master` itself
  has run there, and the 2026-10-09 mirroring work has not run on a device.

## See also

- [TARGETS.md](TARGETS.md) — device matrix, graphics backends, dependency pins
- [../README.md](../README.md) — project overview
