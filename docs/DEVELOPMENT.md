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
before using these. Short version: the constraint is the **glibc floor of the
oldest firmware targeted**, and **Debian 12's cross-GCC is a compile-check
tool.** It targets bookworm's glibc 2.36, and even against an older sysroot its
static runtime asks for `GLIBC_2.32` to `2.36` symbols, so its output fails to
load on firmware below that. Shippable builds come from a container whose
compiler and libc are old enough, and pass a ceiling test where one exists. The
cross-GCC is still worth having: it catches `-Werror` and ABI problems in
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
The exception is the shippable `h700` build, whose image,
[devices/docker/h700.Dockerfile](../devices/docker/h700.Dockerfile), this repository defines and
`scripts/h700-docker.sh` builds and runs ([Anbernic H700](#anbernic-h700)).
For the device SDK containers, Podman works too if you prefer it: substitute
`podman` for `docker`. Not for `scripts/h700-docker.sh`, which calls `docker` and
refuses a rootless or `userns-remap` Docker engine; through a `podman-docker` shim
that check cannot read the engine and only warns. Podman is untested there
([Anbernic H700](#anbernic-h700)).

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

The 2016 organisation is kept in spirit: one static library per module, each
with its headers beside it. What changed is that the modules live under
`engine/`, the programs under `demos/`, and everything specific to a device under
`devices/`, and that no module exports more than its own headers.

```
engine/             one static library per module: target agnus::<module>,
                    archive libagnus_<module>.a
  <module>/include/agnus/<module>/   the module's public headers, and only its own
                      (loaders/image has agnus/loaders/image.hpp, app/gles2 agnus/app/gles2/)
  posix/              errno → typed C++ exceptions
  util/               file I/O, logging, string/tokenizing, XML
    posix/  mswin/      compile-time platform backends (pimpl, not virtual)
  rig/                asset paths, pref path, frame timing, input
  audio/              sound effects and music (SDL2_mixer)
  gfx/                SDL2 + rendering; atlas, animation, tilemap
    renderer/           gfx::renderer (SDL_Renderer), every target
    gles2/              gfx::gles2, GPU targets only
  loaders/            agnus::loaders — OBJ, Sparrow atlas, TMX, .anim.xml parsers
    image/              agnus::loaders_image — image loading; SDL2_image, no gfx
  game/               entity store, collision, camera, level
  app/                agnus::app — the demo harness: command-line values, log
                      session, exception guard, frame figures, event pump, sheet
                      upload. Links neither gfx::gles2 nor audio
    gles2/              agnus::app_gles2 — the shader-demo skeleton; GPU targets only
demos/
  games/              sprites/ (atlas, animation, tilemap), orchard/ (the game:
                      game:: put together, plus player, rules, cues)
  visuals/            coppers/ (copper bars and a fill-rate measurement),
                      skratch/ (gfx::gles2), metaballs/ (gfx::gles2 fragment
                      shaders), marchingcubes/ (CPU marching cubes through
                      gfx::gles2); metaballs and marchingcubes play a tracker module
  <demo>/tests/       that demo's own tests, registered from its CMakeLists.txt
devices/
  probe/              agnus-probe — device capability diagnostic
  diag/               agnus-diag  — device BEHAVIOUR diagnostic (draws, reads back)
  toolchains/         one CMake toolchain file per cross target
  docker/             build environments for device SDKs
  packaging/          the Onion and PortMaster bundles: CMake modules, launcher templates
  platform/miyoomini/sdl2/   the SSD202D drivers grafted onto SDL2
tests/              the engine's doctest suite, run from the repo root against data/
  support/            fixtures shared with the demos' tests (audio driver, GLES2 context, temp path)
  consumer/           a project that find_package(agnus)s an installed prefix
data/               fixtures and assets, one root for every demo and test
cmake/              ProjectOptions, Dependencies, Testing, Package
scripts/            developer tooling
tools/              offline asset generators (Python; not a build step)
docs/               this
planning/           dated scope snapshots
```

A header is included as `<agnus/<module>/name.hpp>`, and a target sees the
headers of the modules it links and no more: the include directory is a
`PUBLIC` property of each module, not a project-wide root.

Dependencies run one way only, as the modules' `target_link_libraries` lines
give them: `loaders` and `game` → `gfx`; `gfx`, `rig` and `audio` → `util` →
`posix`; `app` → `rig` and `gfx`, with `loaders_image` private to it;
`app_gles2` → `app`, `gfx` and `audio`; executables on top.

Tests run with the **repository root** as their working directory, so fixture
paths like `data/test.json` resolve. That is intentional and worth preserving.
A demo's tests live in `demos/<kind>/<demo>/tests/` and compile the demo's own
sources in, because a demo is an executable and not a library; with
`AGNUS_BUILD_DEMOS=OFF` they are not built (see the option table below).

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
cmake --preset h700            # compile-check only; not shippable
cmake --preset h700-sysroot    # shippable; only inside its container: scripts/h700-docker.sh,
                               # see "Anbernic H700"
cmake --preset steam
```

Each preset gets its own build tree under `build/<preset>/` and its own install
prefix under `dist/<preset>/`, so switching targets never triggers a reconfigure
storm. Binaries land in `build/<preset>/bin/`, the engine's static libraries in `lib/` as
`libagnus_<module>.a` (`libagnus_loaders_image.a`, `libagnus_app_gles2.a`), not
`libutil.a` and the like: an installed `libutil.a` would collide with glibc's.

The first configure of any preset clones and builds eight pinned dependencies
from source and takes a couple of minutes. Subsequent configures are ~2 seconds.
`ccache` is picked up automatically if installed, which matters a lot when
building the same dependencies for several targets.

### Configure-time options

| Option | Default | Meaning |
|---|---|---|
| `AGNUS_ENABLE_GLES2` | follows `AGNUS_TARGET_HAS_GPU` | build `gfx::gles2`. Rejected on a target with no GPU. Empty means auto; set `ON`/`OFF` to override |
| `AGNUS_USE_SYSTEM_SDL2` | `OFF` | link the sysroot's SDL2 instead of building the pinned copy |
| `AGNUS_MINI_SDL2` | `OFF`; `ON` from the `miyoomini` toolchain file | build SDL2 with the SSD202D drivers grafted in. Meaningless on other targets |
| `AGNUS_SDL2_LINKAGE` | `STATIC` | `STATIC` or `SHARED`. Forced `SHARED` whenever `AGNUS_MINI_SDL2` is on, because the grafted drivers are LGPL-2.1 and must stay relinkable, and whenever `AGNUS_SDL2_DLOPEN_BACKENDS` is on (the `h700-sysroot` route, so one binary can use the firmware's SDL2 or the bundled one) |
| `AGNUS_SYSROOT` | empty | a sysroot to compile and link against. Set, the aarch64 toolchains label the build **shippable**, but only the `h700-sysroot` route, in its container with `glibc_floor` passing, is: an `rk3326` sysroot build has no container, compiler guard or `glibc_floor` and is compile-check ([TARGETS.md § 2](TARGETS.md#2-the-glibc-forward-compatibility-trap)). In sysroot mode `pkg-config` is confined to it, `find_*` look only there, and a path with no `usr/include/stdio.h` is a configure error. Empty, on the aarch64 toolchains, means compile-check: Debian's cross root, glibc 2.36, output that will not load on an older device. **On `h700` a sysroot also means bullseye's GCC 10**, enforced (below): the `h700-sysroot` preset is the documented way to get both |
| `AGNUS_SYSROOT_REQUIRED` | `OFF`; `ON` in the `h700-sysroot` preset | with `h700`, a missing sysroot or compiler is an error instead of a quiet compile-check build. Unset `AGNUS_SYSROOT` is an error: the preset reads `$AGNUS_H700_SYSROOT` (a directory; `/` in the h700 image) and there is no default path. The error names `scripts/h700-docker.sh` |
| `AGNUS_TOOLCHAIN_PREFIX` | empty | the cross compiler's prefix, so `<prefix>gcc` and `<prefix>g++` are found. Empty means Debian's `aarch64-linux-gnu-` GCC 12 (compile-check). **On `h700` whenever `AGNUS_SYSROOT` is set (the preset, or `-DAGNUS_SYSROOT=...` by hand) it must be given and be an absolute path with a `<prefix>gcc`**: empty, a relative one (looked up on `PATH`, where GCC 12 is) or one with no compiler is a configure error naming `scripts/h700-docker.sh`; there is no default. `rk3326` has no such rule. In sysroot mode it is carried into every `try_compile`. The preset reads `$AGNUS_H700_TOOLCHAIN` (`/usr/bin/aarch64-linux-gnu-` in the h700 image), **a full prefix ending in `aarch64-linux-gnu-`, unlike `$AGNUS_H700_SYSROOT`, which is a directory**. A shippable `h700` configure whose C or C++ compiler reports version 11 or higher is a `FATAL_ERROR` after `project()` |
| `AGNUS_SDL2_DLOPEN_BACKENDS` | set by `h700.cmake` when `AGNUS_SYSROOT` is | not a user option. SDL2 shared, with KMSDRM, Wayland, ALSA, PulseAudio, libudev and OpenGL ES on and `dlopen`ed, and a list of others forced off. The configure fails if SDL's own summary lacks a requested backend. Ignored with `AGNUS_USE_SYSTEM_SDL2` |
| `AGNUS_GLIBC_FLOOR` | `2.31` | the highest `GLIBC_x.y` a shipped ELF may need; `h700` sysroot mode, unless `AGNUS_USE_SYSTEM_SDL2` is on, registers a ctest test `glibc_floor` (label `shippable`) that checks every executable and `libSDL2` against it |
| `AGNUS_TARGET_FIRMWARE` | empty | handheld bundle layout: `onion` (Miyoo Mini), `portmaster` (the aarch64 handhelds: `ports/<Name>.sh` and `ports/<name>/`), or empty/`none` for a plain install tree. `onion` adds `bundle-onion`; `portmaster` adds `bundle-portmaster`, which writes `pkg/agnus-<ver>-<target>-portmaster.zip`, with `-compile-check` before `.zip` unless `AGNUS_BUILD_IS_SHIPPABLE` is on. `portmaster` does nothing on a desktop preset and is a configure error on `miyoomini`. Build steps in [Anbernic H700](#anbernic-h700) (`scripts/h700-docker.sh` passes `portmaster` itself); design in [planning/2026-12-29-h700-handheld/packaging.md](../planning/2026-12-29-h700-handheld/packaging.md) |
| `AGNUS_ONION_DROP_GLES` | `ON` | strip the bundled SDL2's unused `libGLESv2.so` `DT_NEEDED` entry |
| `AGNUS_BUILD_TESTS` | `ON` | build the doctest suite |
| `AGNUS_INSTALL_PACKAGE` | `OFF` | install the engine as a CMake package: the `development` component and the pinned dependencies' own install rules. Off, `cmake --install` installs the runtime bundle only. A configure error with `AGNUS_MINI_SDL2`. [Installing the engine as a package](#installing-the-engine-as-a-package) |
| `AGNUS_BUILD_DEMOS` | `ON` | build the demo applications. Gated per demo: `skratch`, `metaballs` and `marchingcubes` are skipped where `gfx::gles2` is unavailable (each has its own computed `AGNUS_BUILD_SKRATCH` / `AGNUS_BUILD_METABALLS` / `AGNUS_BUILD_MARCHINGCUBES`, the same condition today, not cache options), but a `gfx::renderer` demo builds on every target. A demo's tests follow it: with `OFF`, `test_bars`, `test_glyphs`, `test_playlist` and `test_orchard` are not built, and neither are the `gfx::gles2` demos' tests (29 tests become 25 on `desktop-software`, counted by `ctest -N` on a fresh configure, 2027-01-02). No preset sets it |
| `AGNUS_BUILD_PROBE` | `ON` | build `agnus-probe` and `agnus-diag` |
| `AGNUS_WERROR` | `ON` | treat warnings as errors. The tree is at zero warnings on all five configured presets, verified 2026-07-27. `option()` will not overwrite a cache entry, so changing this default did not reach a directory configured before 2026-07-26, which kept `OFF` (D19). Every preset now sets it `ON` in `CMakePresets.json`, so `cmake --preset X` resets an old directory; `-DAGNUS_WERROR=OFF` on that command line opts out for that configure. A directory configured without a preset keeps whatever it was given, so check the summary line |
| `AGNUS_STATIC_CXX` | `OFF` | static-link libstdc++/libgcc. Forced `ON` by every device toolchain |
| `AGNUS_AUDIO_CODECS` | per-target | `minimal` \| `standard` \| `full`. Affects **binary size only** — see below |
| `AGNUS_AUDIO_RATE` | 44100 / 22050 | mixer sample rate. Affects **per-frame CPU** |
| `AGNUS_AUDIO_BUFFER` | 1024 / 2048 | mixer buffer in samples |
| `AGNUS_AUDIO_CHANNELS` | `2` | 1 mono, 2 stereo |
| `AGNUS_AUDIO_VOICES` | 16 / 8 | simultaneous sound effect voices |

Audio is a base requirement — `agnus::audio` always builds. The codec tier and the
mixer profile are independent knobs and cost different things: extra codecs cost
bytes on disk (`full` is ~282 KB over `minimal`), while the mixer profile costs
cycles every callback. So a FLAC-capable audio player on a handheld is one flag,
not a tradeoff:

```sh
cmake --preset miyoomini -DAGNUS_AUDIO_CODECS=full
```

Full reasoning in [TARGETS.md § Audio](TARGETS.md#audio).

Configuring prints a summary of all of these, so you can confirm what you got:

```
-- === agnus 0.2.0 ===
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

### Installing the engine as a package

`AGNUS_INSTALL_PACKAGE` defaults to `OFF` on every target, so the install tree
stays what it was:

- **Off.** `cmake --install` installs the `runtime` component: the executables
  and `data/`, which the Onion and PortMaster bundles and the desktop tarball are
  made from. 115 files on `desktop-software` (counted from a `cmake --install` of
  the branch's build, 2027-01-02).
- **On.** The `development` component is installed as well: the headers under
  `include/agnus/<module>/`, `lib/libagnus_<module>.a`, and
  `lib/cmake/agnus/` with `agnusConfig.cmake`, `agnusConfigVersion.cmake` and
  `agnusTargets.cmake`. The pinned SDL2, SDL2_image, SDL2_ttf, SDL2_mixer, glm,
  nlohmann_json and pugixml are built from source on every target and exist as no
  system package, so their own install rules are switched on and they land in the
  same prefix; `agnusConfig.cmake` finds each in that prefix, at least the pinned
  release. Their rules use install components of their own (`Unspecified`,
  `Development`, `devel`, `Devel`, `DEVEL`, `library`; `AGNUS_PACKAGE_COMPONENTS`
  in `cmake/Package.cmake`). A plain `cmake --install <build> --prefix <prefix>`
  installs them all, with `runtime`. The `gfx::gles2` headers and `agnus::app_gles2`
  are installed only from a build that has `gfx::gles2`.

```sh
cmake --preset desktop-software -DAGNUS_INSTALL_PACKAGE=ON
cmake --build --preset desktop-software
cmake --install build/desktop-software --prefix ~/agnus-prefix   # all components
```

A consumer:

```cmake
cmake_minimum_required(VERSION 3.21)
project(consumer LANGUAGES CXX)

find_package(agnus 0.2 CONFIG REQUIRED)
add_executable(consumer main.cc)
target_link_libraries(consumer PRIVATE agnus::gfx agnus::loaders)
```

```sh
cmake -S . -B build -DCMAKE_PREFIX_PATH=~/agnus-prefix
```

The targets are `agnus::posix`, `util`, `rig`, `audio`, `gfx`, `loaders`,
`loaders_image`, `game`, `app` and, from a build with `gfx::gles2`, `app_gles2`;
a library's own dependencies follow it, so linking `agnus::gfx` brings `util`,
`posix`, glm and SDL2. The C++17 requirement travels with them (`agnus::options`).
The version check is `SameMinorVersion`: the major version is 0, so a minor bump
may break, and `find_package(agnus 0.2)` accepts 0.2.x and refuses 0.3 (tried with a
stand-in version file written by the same CMake call; no request at all also
accepts it). The package is `0.2.0`, from `project()` in the top-level
`CMakeLists.txt`.

**Known gap: a consumer also needs the host's `libjpeg-dev`, because the
installed SDL2_image config looks for JPEG.** The check below tolerates that
on purpose.

`tests/consumer/` is this snippet, built and run: the `find_package_consumer`
ctest installs every component into a scratch prefix inside the build tree,
configures and builds it, and fails if any of the seven dependencies resolved
outside the prefix. It is registered only with `AGNUS_INSTALL_PACKAGE=ON` and not
when cross-compiling, so `desktop-software` has 29 tests and 30 with it on.
**Not run:** a consumer on any cross preset, `AGNUS_INSTALL_PACKAGE=ON` with the
Docker route, and a Release-configuration consumer (the Debug and
RelWithDebInfo presets were tried).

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

A device sysroot builds against the device's own libraries. It is still
compile-check, not shippable: the compiler is whatever `aarch64-linux-gnu-g++`
is on `PATH`, by default Debian 12's GCC 12, with no compiler guard and no
`glibc_floor` test, which is the output CLAUDE.md constraint 2 says not to ship
([TARGETS.md § 2](TARGETS.md#2-the-glibc-forward-compatibility-trap)):

```sh
cmake --preset rk3326 -DAGNUS_SYSROOT=/path/to/device/rootfs \
                      -DAGNUS_USE_SYSTEM_SDL2=ON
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
[devices/docker/miyoomini.Dockerfile](../devices/docker/miyoomini.Dockerfile) layers a pinned
current CMake and Ninja on top so no manual setup is needed:

```sh
# 1. Build the upstream base image (not published to any registry)
git clone https://github.com/shauninman/union-miyoomini-toolchain.git
cd union-miyoomini-toolchain && make .build     # tags 'miyoomini-toolchain'

# 2. Layer a modern CMake over it, from this repository
cd /path/to/example-project
docker build -f devices/docker/miyoomini.Dockerfile -t agnus-miyoomini .

# 3. Build
docker run --rm -it -v "$PWD":/src -w /src agnus-miyoomini bash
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

1. **Device sysroot**: copy `/usr` off a device image and point CMake at it
   with `-DAGNUS_SYSROOT=`, as above. For `rk3326` this is still compile-check,
   not shippable: no container, no compiler guard and no `glibc_floor`
   ([TARGETS.md § 2](TARGETS.md#2-the-glibc-forward-compatibility-trap)). Set
   `-DAGNUS_USE_SYSTEM_SDL2=ON` to link the firmware's SDL2. This is still how
   `rk3326` builds against device libraries; `h700` has its own route, below.
   **Caution: the sysroot branch of `devices/toolchains/aarch64-handheld.cmake` is
   shared with `h700` and changed
   with it** (a `usr/include/stdio.h` check, `pkg-config` confined to the sysroot,
   `find_*` in `ONLY` mode instead of `BOTH`), so an `rk3326` sysroot build behaves
   differently from before. No `rk3326` sysroot configure has been run since.
2. **Debian cross-GCC** for compile-checking, per above.

Shipping follows CLAUDE.md constraint 2: a container whose compiler and libc are
old enough for the oldest firmware targeted, and binaries that pass a ceiling
test where one exists. For `h700` that is the route below; `rk3326` has none
yet; see
[TARGETS.md § 2](TARGETS.md#2-the-glibc-forward-compatibility-trap).

### Anbernic H700

`h700` is the compile-check preset, as above. `h700-sysroot` is the shippable
one: **bullseye's own GCC 10 aarch64 cross compiler** against **Debian 11
(bullseye)'s arm64 libraries**, so the binaries ask for glibc 2.31 and no more,
with SDL2 built shared and its backends loaded at run time. Both live in a
container, `devices/docker/h700.Dockerfile`, whose apt points at one pinned
`snapshot.debian.org` state, and **`scripts/h700-docker.sh` is the one command**
that builds the image and runs the preset in it. (The compile-check presets keep
Debian 12's GCC 12; the shippable route does not use it, because its static
runtime needs glibc 2.35 and 2.36 symbols.) Why, what is pinned, and the
alternatives that were rejected are in
[TARGETS.md § 2a](TARGETS.md#2a-the-h700-route-a-glibc-231-sysroot-and-an-sdl2-that-brings-its-own-backends).

**A shippable h700 build is made only through bullseye's GCC 10, and the
`h700-sysroot` preset is the documented route to it.** The bare route,
`cmake --preset h700 -DAGNUS_SYSROOT=<sysroot>`, is enforced to the same end
rather than forbidden: on h700, whenever `AGNUS_SYSROOT` is set,
`AGNUS_TOOLCHAIN_PREFIX` must be given, absolute, with a `<prefix>gcc` that
exists, and a shippable h700 configure stops after `project()` if the C or C++
compiler is version 11 or higher. A sysroot without
`-DAGNUS_TOOLCHAIN_PREFIX=<absolute prefix>` therefore fails at configure, where
it once built quietly with Debian's GCC 12 and called the zip shippable.
`rk3326` is unaffected. Run against failure paths and against a wrapper that
reports GCC 10.2.0 for the positive path, and then, in the operator's runs of
2026-12-30, against bullseye's real GCC 10.2.1, which the guard passed.

**The operator ran `scripts/h700-docker.sh` three times on 2026-12-30.** Run 1
(`cmd-20261230T191916Z-1bb290c75d4f`, exit 128): `docker build` succeeded and the
container failed at "starting", git finding the linked worktree's gitfile (fixed
by `a36c2a1`). Run 2 (`cmd-20261230T213248Z-e238a7a5ab13`, exit 1): configure
passed, including the dependency clones from `/cache` under git 2.30, and the
build (`-k 0`) completed 674 of 675 steps; the one failure was
`tests/test_json.cc`, three `-Werror=unused-result` (D46, fixed by `038d5f4`).
Run 3 (`cmd-20261230T215317Z-a581cb18fc00`, exit 0 in 59.8 s on `038d5f4`): 0
compiler warnings, `ctest` 33/33 including `glibc_floor` and `glibc_floor_script`
under qemu 5.2 with Debian 11's arm64 libc, and
`pkg/wreel-0.2.0-h700-portmaster.zip` (sha256
`3fcf950c56d300e161bedd32297fa024ddc8ab0eb7e3b64e8bcdc163d634f168` **for that run**:
the zip is not byte-stable, see below). The outcomes are from the command records
(relayed); run 3's figures were read against its log.

**The final gate, 2027-01-01** (operator command
`cmd-20270101T150443Z-98fd45d521aa`, on tip `2c15cf2`, which is docs-only over
`038d5f4`), ran two things in turn; both exited 0 (the `exit:` lines are relayed from
the command record, the rest read from the log copies). **`scripts/h700-docker.sh`**:
ninja had no work to do, so **nothing was compiled in that run**; `ctest` passed
33/33 under qemu 5.2 including `glibc_floor` and `glibc_floor_script`; the highest
`GLIBC_` is 2.29 (`sprites` 2.17); the zip's sha256 is
`0408d64c8c13d041b36b5b6717bc3ef9cfbd71b778cbe3bc01271d93f54ec396`. **The
`miyoomini` preset under GCC 8.3.0** in the `wreel-miyoomini` image, as the caller's
uid, with the host's static `qemu-arm-static` mounted: the configure reports
"Tests will run under emulator: /usr/bin/qemu-arm-static;-L;/opt/miyoomini-toolchain/usr/arm-linux-gnueabihf/sysroot",
the Release build ran 562 steps under `-Werror` with 0 `warning:` lines (only GCC
7.1 ABI `note:` lines, as on 2026-11-25), and `ctest` passed **28/28 under qemu with
`SDL_RENDER_DRIVER=software`** (the D35 setup) in 3.15 s, including `test_audio`,
`test_playlist`, `test_renderer`, `test_entities`, `test_atlas`, `test_animation`
and `test_rig_mappings`. The `gfx::gles2` suites are not built on `miyoomini`
(`skratch`, `metaballs` and `marchingcubes` are skipped there, as the configure
says), so 28 is that preset's whole count.

**The zip's hash is per run, not a property of the tree.** Run 3
(`cmd-20261230T215317Z-a581cb18fc00`) gave `3fcf950c...4f168` and the final run
(`cmd-20270101T150443Z-98fd45d521aa`) gave `0408d64c...ec396`, with identical
binaries and identical glibc figures. Entry modification times are the likely cause;
that is not established. Compare bundles by their executables, not by the zip's
hash, and quote a hash only with the run it came from.

**Zero GCC 10 warnings, and on what basis.** Run 2 compiled 674 of 675 steps and its
only diagnostics were the three `test_json` errors (established by a reviewer
reading run 2's full log); run 3 recompiled `test_json` with 0 warnings (its log);
the final run compiled nothing. So the GCC 10 claim is the union of runs 2 and 3,
and no single run compiled every step to a clean result.

**Not run:** anything on a device; the wrapper's Ctrl-C against a real CLI; the
survey against the shippable bundle. What has run is described in the Status table.

Paths are from the repository root; `.cache/` is gitignored.

**1. Build, test and bundle: one command, run by the operator.**

```sh
scripts/h700-docker.sh            # build and test; log to .cache/h700-docker/log.txt
scripts/h700-docker.sh --clean    # undo it
```

It needs an `x86_64` host with `docker` and a daemon your user can reach, which
is the `docker` group ([Prerequisites, `container`](#container--device-sdks)). It
checks that first and stops with a message, and it stops there too if `docker info`
says the engine is rootless or remaps user namespaces (below), or if a
dependency cache exists whose `PINS` differ from `cmake/Dependencies.cmake`'s (the
message names the `scripts/fetch-deps-cache.sh --cache <dir>` to run on the host,
by absolute path); it then runs, in order:

1. `docker build -f devices/docker/h700.Dockerfile -t agnus-h700 .`: the base image
   (`debian:bullseye-20240904`, by digest), apt at the snapshot (the three
   suites `bullseye`, `bullseye-updates` and `bullseye-security`), the bullseye
   cross compiler, the arm64 `-dev` set,
   CMake 3.31.6 and patchelf 0.19.1 (each with a SHA-256) and bullseye's
   Ninja 1.10.1. Its last step prints the tool versions and **fails the build**
   unless `g++` is 10.x and `libc6:arm64` is 2.31.
2. `docker run --init --name agnus-h700-run-<pid>` as **your uid and gid** with
   `HOME=/tmp`, the worktree mounted at `/src` and, if `~/.cache/agnus-deps` (or
   `$AGNUS_DEP_CACHE`) exists, that cache mounted **read-only** at `/cache`. The
   script is passed with `bash -c`, not on stdin. **Ctrl-C** (or `SIGTERM` to the
   process group) runs `docker kill` on that name, up to ten times over five
   seconds, and exits 130 (143): `--init` alone would not stop it, because tini
   signals only its child and a non-interactive `bash` goes on after a foreground
   child that did not die of the signal. The handler ignores `INT`, `TERM` and
   `PIPE` and kills before it writes anything, because a `SIGTERM` to the group
   also kills `tee` and leaves stderr without a reader. The name is printed, so
   `docker kill <name>` also works from another terminal; a bare `kill` of the
   wrapper's own pid does not stop the container. `--rm` still removes the
   container. Each `docker kill` waits on the daemon, so a daemon that hangs
   rather than answering blocks the handler; only Ctrl-\ or restarting `dockerd`
   ends that. `SIGHUP` is not trapped: run it in `tmux` or `screen`, and after a
   lost terminal, `docker ps --filter name=agnus-h700-run-` and `docker kill`
   what it lists before running again. **Tried only against a fake `docker`.**
   Inside it, five steps, each named in the log, the first failure stopping the run
   with `FAILED at: <step>`, except that a failing `ctest` or `glibc_floor` check
   does not skip step 5 and still fails the run:
   1. `cmake --preset h700-sysroot -B /src/.cache/h700-docker/build
      -DAGNUS_TARGET_FIRMWARE=portmaster`. **The wrapper passes
      `-DAGNUS_TARGET_FIRMWARE=portmaster`** because the preset does not set it,
      and without it there is no `bundle-portmaster` target. Quote it wherever
      you type this configure line by hand.
   2. `cmake --build` on that tree, with ninja's `-k 0`, so one run lists every
      compile error: this tree has not been compiled with GCC 10 before, and
      `-Werror` is on.
   3. `ctest --output-on-failure`, which includes `glibc_floor` and
      `glibc_floor_script`, under `qemu-aarch64-static -L /`. Known:
      the compile-check `h700` runs showed 31 tests (**run**), and
      `cmake/Testing.cmake` adds exactly these two for a shippable build
      (**read**), so 33 is expected; the real number is in the log.
   4. `cmake --build --target bundle-portmaster`.
   5. The evidence: the compiler and its version, the `NEEDED` entries and the
      highest `GLIBC_` version of each shipped binary against the 2.31 floor, and
      the zip's path and SHA-256.

Its exit status is the first failing command's, not `tee`'s. The host then
checks that the container left a non-empty bundle record
(`.cache/h700-docker/build/bundle-zip.txt`) naming a zip that exists, so a run
that exits 0 without having built anything is reported as a failure. It can be
started from any directory: it resolves its own path before changing into the
worktree. The bundle's `README.txt` and survey line say "Debian 11 sysroot (glibc
2.31)" only when the configure runs in the image, which sets `AGNUS_H700_IMAGE`
(`devices/packaging/Packaging.cmake` tests its presence, nothing else); a shippable h700
configure elsewhere, with a bare `-DAGNUS_SYSROOT=`, names the compiler version it
found and says the sysroot is outside this script.

**What it writes:** the `agnus-h700` image, the layers its build caches (BuildKit's
build cache, which may be large) and the base image
`debian:bullseye-20240904`, all in Docker's storage; `.cache/h700-docker/` (the
build tree and `log.txt`); and `pkg/agnus-<version>-h700-portmaster.zip`. Nothing
it writes in the worktree is root-owned, because the container runs as you and the
state directory is created beforehand.
**Undo:** `scripts/h700-docker.sh --clean` removes the `agnus-h700` image,
`.cache/h700-docker/` and `pkg/agnus-*-h700-portmaster.zip`, and then `.cache/` and
`pkg/` if they are empty, and reports `docker rmi`'s real result. **It does not
remove the base image or BuildKit's build cache**, which other builds may share,
and says so. Find the base image with `docker images --digests debian`: a pull by
digest keeps no tag, so it is listed as `<none>`; remove it by its IMAGE ID with
`docker image rm`. `docker builder prune` clears every unused build cache on the
host, not only this one's. Under the classic builder (the default of Debian 12's
`docker.io` 20.10) there is no BuildKit cache, and the intermediate layers go with
the image. A rootless engine or one with `userns-remap` (`name=rootless` or
`name=userns` in `docker info`'s security options) is refused up front: `--user`
maps to a subordinate uid that cannot write the bind-mounted worktree. A docker
CLI whose `docker info --format` fails skips that check, with a warning.
**Podman is untested**; the script calls `docker`, and a `podman-docker` shim or a rewritten script is your
own.

**The network.** `docker build` fetches the base image (Docker Hub), the packages
(`snapshot.debian.org`, over http) and the CMake and patchelf release binaries
(github.com). The configure fetches the pinned dependencies from github.com
unless the cache is mounted, and the script prints which of the two it found.
Make a cache once with `scripts/fetch-deps-cache.sh`, as
[The offline dependency cache](#the-offline-dependency-cache) describes. The first
run is slow: the image, then SDL2 and its siblings.

**Git inside the container** is Debian 11's 2.30.2, and it differs from what
`cmake/Dependencies.cmake` assumes in two ways. It ignores the `GIT_CONFIG_COUNT`
variables that point FetchContent at the cache (they need 2.31). And it refuses the
`file` transport for submodule clones: Debian backported CVE-2022-39253 in
`1:2.30.2-1+deb11u1`, so `protocol.file.allow` defaults to `user`, and `git
submodule` runs with `GIT_PROTOCOL_FROM_USER=0`; FreeType (under SDL2_ttf) and
libxmp (under SDL2_mixer) are submodules, cloned from `file:///cache`. When the
cache is mounted, the container script therefore writes `url.insteadOf` for it,
`protocol.file.allow always` and `safe.directory '*'` into the container's own
global git config (`HOME=/tmp`, discarded with the container), and touches no
git config on the host. A linked worktree's `.git` is a file naming a gitdir
outside the mount, and any git command that looks for a repository (`git config
--global` included) exits 128 on finding it, so the script sets
`GIT_CEILING_DIRECTORIES=/src` and runs the config calls as `git -C / config
--global`. **Untested against a real mirror under git 2.30.**

**By hand**, for a shell in the image:

```sh
docker build -f devices/docker/h700.Dockerfile -t agnus-h700 .
docker run --rm -it --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "$PWD":/src -w /src agnus-h700 bash
cmake --preset h700-sysroot -B /src/.cache/h700-docker/build \
    -DAGNUS_TARGET_FIRMWARE=portmaster
```

`AGNUS_H700_SYSROOT=/` and `AGNUS_H700_TOOLCHAIN=/usr/bin/aarch64-linux-gnu-`
are set in the image, and the preset reads them. **A full prefix ending in
`aarch64-linux-gnu-`, not a directory**, for the compiler; a directory for the
sysroot, which here is the image's own root, with the arm64 packages installed
beside the amd64 ones. Unset, a missing compiler, a relative prefix and a
nonexistent sysroot are each a configure error naming `scripts/h700-docker.sh`,
never a quiet compile-check build and never a GCC 12 one. Outside the container
the same configure fails that way unless you supply your own bullseye-style
root and absolute compiler prefix.

When you read the log, read SDL's configure summary: KMSDRM, Wayland, ALSA,
PulseAudio, libudev and OpenGL ES ON, each `*_SHARED` ON, X11 OFF. The configure
itself stops if one is missing, if a `*_DYNAMIC` define is not a versioned
soname, or if `pkg-config` is not confined to arm64: for the `/` sysroot, where
`pkg-config` prints no prefix, that check asks that `libdrm`'s `libdir` be
`/usr/lib/aarch64-linux-gnu`, with `-I` under `/usr/` and `-L` under
`/usr/lib/aarch64-linux-gnu`. There is no RUNPATH in these binaries: to run one
from the build tree by hand, `LD_LIBRARY_PATH=<build>/lib`.

**2. The bundle.** Step 1 builds `pkg/agnus-<ver>-h700-portmaster.zip`. The same
target on the `h700` preset
(`cmake --preset h700 -DAGNUS_TARGET_FIRMWARE=portmaster`) writes
`...-h700-portmaster-compile-check.zip`, which needs glibc 2.36 and exists to
check the layout and the launchers under qemu. Each bundle holds the survey
launcher `0-AGNUS-Survey.sh`, then `coppers`, `orchard`, `sprites` and
`agnus-probe`, each with `licenses/` and `CREDITS.txt`. **The wrapper names the
zip and does not run the survey: that is a device step.** Copy it to a device by
[H700.md](H700.md).

**3. qemu smoke runs.** The 2D demos run end to end headless; the GL ones do not
start under the compile-check build (Debian 12's arm64 root has no EGL or GLES
library to load). Whether they start in the h700 image, whose arm64 `-dev` set
includes `libegl-dev` and `libgles-dev`, is not known: the wrapper does not run
them, and the three runs of 2026-12-30 did not either.

```sh
# <root> is /usr/aarch64-linux-gnu for the compile-check build, or / inside the
# h700 image (where an h700-sysroot build also needs LD_LIBRARY_PATH=<build>/lib).
export SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy SDL_RENDER_DRIVER=software
export AGNUS_DATA_DIR=$PWD/data               # from a build tree only
qemu-aarch64-static -L <root> <build>/bin/coppers --screenshot /tmp/f.bmp --frames 30
qemu-aarch64-static -L <root> <build>/bin/orchard --windowed --seconds 3
qemu-aarch64-static -L <root> <build>/bin/agnus-probe --input 2
# or through a bundle's launcher, with qemu in front of the program. The launcher
# ignores its own arguments (it logs "arguments received (N, ignored)"), so the
# program's come from COPPERS_ARGS, in the environment or in local.env:
COPPERS_ARGS="--screenshot /tmp/f.bmp --frames 30" \
AGNUS_EXEC_PREFIX="qemu-aarch64-static -L <root>" dash ports/Coppers.sh
```

`dummy` video has no OpenGL, so `agnus-probe`'s GL section reports failure under
it; that is the environment, not a defect. `test_audio` fails without
`SDL_AUDIODRIVER=dummy`; ctest sets it.

**4. The scripts' own tests, and the checks.**

```sh
scripts/test-check-glibc-floor.sh     # 10 cases; also ctest glibc_floor_script, sysroot builds only
scripts/test-portmaster-launcher.sh <build>/portmaster-gen/coppers/Coppers.sh
                                      # NOT in ctest: run by hand against a generated launcher
                                      # (a configure with AGNUS_TARGET_FIRMWARE=portmaster is
                                      # enough); LAUNCH_SHELL=dash|bash picks the shell; exits 77
                                      # without a static C compiler
shellcheck -x scripts/*.sh
scripts/check-glibc-floor.sh --max 2.31 <elf>...   # exit 1 above the floor, 2 unusable input
```

`check-glibc-floor.sh` runs `readelf` under `LC_ALL=C` and exits 2, never `ok`,
for a binary that needs `libc.so.6` but yields no `GLIBC_` version. The launcher
test runs the generated launcher against a static stand-in program and a bash
stand-in for PortMaster's `control.txt`, modelled on upstream's (it exports
`SDL_GAMECONTROLLERCONFIG_FILE` and leaves `SDL_GAMECONTROLLERCONFIG` unset);
it needs no build of the program and no qemu. Its cases include a `local.env`
with a byte order mark, with and without CRLF, a plain file left untouched, the
reworded controller log line, and a stale error note removed and one not
mentioned when there is none.

**5. Pending after the Docker run, offline.** `nm` on the unstripped
`libSDL2` and programs in `.cache/h700-docker/build`, for the symbols of SDL's `imKStoUCS.c`
(`SDL_KeySymToUcs4`; use the unstripped build, since the bundle's copies are
stripped) and libxmp's `tinfl_decompress`:
whether those objects survive `--gc-sections` into the linked result. It
decides nothing about what the bundle carries (the notices are staged either
way), only whether they are strictly required. **Not run.**

---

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
scripts/fetch-deps-cache.sh                  # -> ~/.cache/agnus-deps
scripts/fetch-deps-cache.sh --cache /srv/agnus-deps

# Opt in. Either spelling; unset, configure behaves exactly as before.
export AGNUS_DEP_CACHE=/srv/agnus-deps
cmake --preset desktop-software              # or -DAGNUS_DEP_CACHE=...
```

A cache filled before 2027-01-02 is under the old directory name: see
[Moving from the former name](#moving-from-the-former-name).

**Refreshing after a pin changes.** Edit the `AGNUS_PIN_*` line, then re-run the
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
`https://github.com/` to `file://$AGNUS_DEP_CACHE/github.com/`, so FetchContent
still clones, checks out the tag and runs `PATCH_COMMAND`. A source-dir override
skips `PATCH_COMMAND`, and for `miyoomini` that is SDL2's graft:
`_agnus_sync_mini_drivers` would — rightly — refuse the ungrafted tree, and the
only way to satisfy it from a cache is a second, pre-grafted SDL2 that goes stale
whenever `devices/platform/miyoomini/sdl2/` changes and that the guard cannot tell from a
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
docker run --rm -it -v "$PWD":/src -v "$AGNUS_DEP_CACHE":/cache:ro \
    -e AGNUS_DEP_CACHE=/cache -w /src agnus-miyoomini bash
```

That invocation has not been run (no Docker where it was written). If git
objects to the cache's ownership inside the container, that is `safe.directory`.

**The h700 image does this for you.** `scripts/h700-docker.sh` mounts the
worktree at `/src` and the cache read-only at `/cache`, runs as your uid and gid
with `HOME=/tmp`, and, because the image's Debian 11 git is 2.30 and ignores
`GIT_CONFIG_COUNT` and refuses the `file` transport for submodules, writes
`url.insteadOf`, `protocol.file.allow always` and `safe.directory '*'` into the
container's own global git config before it configures
([Anbernic H700](#anbernic-h700)). It checks the cache's `PINS`
against `cmake/Dependencies.cmake` before the image build, the comparison
configure makes later. Its build tree and log are under
`.cache/h700-docker/`, which `.dockerignore` keeps out of the image's build
context, with `/build`, `/pkg`, `/.git` and the other local directories. **Not
run.**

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
  (`tests/support/temp_path.hpp`), so a read-only `/tmp` no longer fails them.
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
clang-format -i engine/gfx/atlas.cc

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

## Moving from the former name

The engine was called `wreel` until 2027-01-02 (decision dq-3af3d9fce1ca). Git
history keeps that name. Four things it named on disk moved with it, and none has
a fallback to the old one:

- **Offline dependency cache.** The default directory is
  `${XDG_CACHE_HOME:-~/.cache}/agnus-deps`. To keep a cache you have:
  `mv ~/.cache/wreel-deps ~/.cache/agnus-deps`. A cache under a name of its own,
  such as `~/.cache/wreel-deps-github`, keeps working with `AGNUS_DEP_CACHE` pointed
  at it; its `PINS` stamp still validates, because the comparison ignores the
  variable prefix (`c6cca89`).
- **Pref and log directory.** `rig::pref_path()` in `engine/rig/assets.cc` asks
  SDL for organisation `agnus`, not `wreel`, so on Linux
  `~/.local/share/wreel/<program>/` is now `~/.local/share/agnus/<program>/`.
- **Devices.** The Onion and PortMaster launchers write the same log under the
  bundle, at `.local/share/agnus/<program>/<program>.log`, and the survey writes
  `Roms/APPS/agnus-survey/` beside `0-AGNUS-Survey.sh` (it was `wreel-survey/` and
  `0-WREEL-Survey.sh`; a copy of the old script on a card is not replaced). Logs and
  saves earlier builds wrote stay under the old directory and are not read.
- **Docker images.** They are tagged `agnus-h700` and `agnus-miyoomini` (it was
  `wreel-h700` and `wreel-miyoomini`). An image under the old tag is not reused,
  and `scripts/h700-docker.sh --clean` removes only the new one.

---

## Status

Entries dated before 2027-01-02 ran under the engine's former name, `wreel`; the rename (dq-3af3d9fce1ca) updated the names inside them, so a name in an earlier row is what the thing is called now, not what it was called then. Git history and `planning/` keep the old name.

| Thing | State |
|---|---|
| `scripts/bootstrap-debian.sh` | **verified** — full `--all` install on Debian 12, 50/50 packages, shellcheck clean |
| `.clang-format` | **verified** — config parses under clang-format 14; all authored files conform |
| [TARGETS.md](TARGETS.md) constraints | researched and verified upstream |
| Dependency choices | settled — SDL2, nlohmann/json, pugixml, glm, doctest |
| Modern CMake build | **verified** on system CMake 3.25 |
| `CMakePresets.json` | **verified** — 8 presets enumerate; seven have been configured. `steam` never has: there is no `build/steam` in this tree as of 2026-10-16, and the preset needs the sniper container. `h700-sysroot` (added 2026-12-30) was configured first only against a stand-in sysroot and a stand-in compiler (Debian 12's cross root laid out like a bullseye one, and its GCC 12 laid out like bullseye's GCC 10 cross package), and has since been configured and built in the bullseye image by the operator's runs of 2026-12-30 and 2027-01-01 (below); on the Debian 12 host it stops at the GCC 11-or-higher guard (sandbox gate `h700-final-gate-2`, `2c15cf2`) |
| `gfx::renderer` (SDL_Renderer) | **verified** — builds on x86_64, aarch64 and armv7. `test_renderer` pins driver selection: `PreferAccelerated` degrades to software, `Accelerated` refuses to |
| Accelerated 2D on Mali | **build verified only** — `rk3326`/`h700` now compile SDL with the `opengles2` render driver (D18). Whether the vendor blobs expose it is a hardware question |
| `audio` module | **verified** — opens on pulseaudio and dummy; 3 codec tiers build |
| `agnus-probe` | **verified** — runs on x86_64 and as an aarch64 binary under qemu; reports audio |
| `agnus-diag` | **verified on the Miyoo Mini 2026-08-01** — the companion to the probe, and the difference is the point: the probe asks SDL what it offers, this draws known content and reads `/dev/fb0` back, because this device's backend advertises capabilities it does not implement and returns success from calls that do nothing. Eleven checks; the same binary on `desktop-software` runs against SDL's own software renderer and is the control to diff against. It found D27 by taking a SIGSEGV, then measured it deliberately without touching freed memory |
| `rig::Pad` | **verified on the dev box, keyboard path only; the keyboard path has also run on the Miyoo Mini**, whose pad is a keyboard (Miyoo Mini input, below) — `SDL_GameController` when SDL recognises the device, raw `SDL_Joystick` otherwise, keyboard always. No pad has been enumerated on a handheld yet, which is the point: it logs name, GUID, axis/button/hat counts and whether a mapping existed, so a device answers the question instead of being guessed at. **The raw fallback's button order is unverified and says so in the log**. The GUID-keyed mapping route that the 2026-10-16 narrowing held back is now built, with an empty `h700` table: see the `rig` GUID-keyed mappings row |
| `coppers::Playlist` | **verified** — `test_playlist`, 6 cases stepping the three real `.mod` files both ways, and skipping a missing file, a non-module and an all-dead playlist without throwing. Asserts `playing()` at each step, not just the track name: the first version checked only the name and passed straight through D20, which left the mixer silent |
| `audio::Music` lifetime | **verified** — two tracks alive at once, releasing the superseded one leaves the current one playing (D20). Both regression tests were confirmed to fail against the old destructor before the fix was kept |
| `gfx::renderer::Texture` | **verified** — owning, movable, colour-modulated. `Context::draw()` takes source and destination rects, so an atlas cell is expressible for the first time; `coppers`' scroller is the first consumer and `draw_surface` is now built on it. This is what [software-2d-sprites-tiling](../planning/2026-07-25-software-2d-sprites-tiling/) was blocked on |
| `gfx::renderer::Layer` | **verified** — CPU-plotted streaming texture with a scope-guarded lock. `coppers` draws its bar field through it on x86-64 and armv7; the two produce byte-identical screenshots. This is the locked-pixels view two snapshots were holding open as a design question |
| `coppers` demo | **verified on the dev box** — builds on all five presets including `miyoomini`, renders copper bars through `gfx::renderer` on both the software and `opengl` drivers, and its `--screenshot`/`--seconds` make a fill-rate run a command. Has run on the Miyoo Mini: 2026-07-28 with nothing reaching the panel, and rendering from 2026-08-01 (results.md; SDL2 on `miyoomini` below). Root `coppers-stdout.log` shows the mixer opening on `driver Miyoo Mini` and `music: playing complications.mod`; 2026-10-16: confirmed audible by the user on the device (sound effects and module playback in orchard and coppers); not logged |
| Fill rate | **measured on the dev box only** — [target-validation/results.md](../planning/2026-07-25-target-validation/results.md). A lower internal resolution is a net *loss* on the software driver and a 2.8× win on an accelerated one; the answer inverts, so there is no single default |
| `miyoomini` **device** toolchain | **verified 2026-07-27** — GCC 8.3.0 from `union-miyoomini-toolchain`, via `devices/docker/miyoomini.Dockerfile`. Zero errors and zero warnings under `-Werror` after one fix (D21: `POSIX_ERROR_DECL`'s trailing semicolon, 53 errors, silent on GCC 12), 15/15 suites under qemu, `GLIBC_2.28` floor against the Debian cross build's 2.36. Every C++17 library gap this was expected to hit — `from_chars`, `inline constexpr` callables, `if constexpr`, nlohmann/json, doctest's fast asserts — compiled without complaint. **The 2026-10-16 tree did not build under it**: two `-Wcast-align` errors in test code added by the 2026-10-09 mirroring work, D34 in [defects.md](../planning/2026-07-25-cxx17-modernization/defects.md), since fixed (#20, `26443ae`). After the fix, a fresh configure and full build of the `miyoomini` preset in the container (operator-run, 2026-11-25, as recorded in D34) built clean under `-Werror`, 555 steps, and `test_atlas` and `test_animation` passed under qemu. That build was of the tree as it stood that day, not of `master`; the rest of the suite was not run under qemu afterwards, and nothing here re-ran it on `783d16b`. **2027-01-01, the final gate** (operator-run, `cmd-20270101T150443Z-98fd45d521aa`, in the `agnus-miyoomini` image as the caller's uid with the host's `qemu-arm-static` mounted, tree `2c15cf2` on `feat/h700-handheld`, which is `69cc1a6` plus this branch and not `master` itself): GCC 8.3.0, Release, 562 steps under `-Werror`, 0 `warning:` lines (GCC 7.1 ABI `note:` lines only), exit 0; `ctest` **28/28 under qemu** with `SDL_RENDER_DRIVER=software`, 3.15 s. That is the first full-suite qemu run on GCC 8.3 since 2026-10-16 and the first since D35. Relayed from the command record, counts read against the log copy. Not run: anything on a device, the `Miyoo Mini` render driver, `bundle-onion` |
| `coppers` pixel fixture | **verified across three builds** — x86-64 GCC 12, armv7 GCC 12, and armv7 **GCC 8.3 at `-Os`** produce byte-identical screenshots at 1,228,922 bytes. **Requires `--no-hud`**: the HUD draws measured microseconds, so with it on one binary does not reproduce itself. The recipe recorded in results.md omitted that and has been corrected |
| `gfx::renderer::Layer` read-back | **verified** — `set_readback(true)` plots into a buffer the Layer owns and uploads on unlock, making the frame readable where the renderer cannot be (a locked texture is write-only by contract, and the Miyoo Mini's SDL2 returns `SDL_Unsupported` from `SDL_RenderReadPixels`). `coppers --screenshot` tries the renderer, then falls back to `Layer::save_bmp()`. Off by default so timed runs do not pay the copy. 3 cases in `test_renderer`; the renderer path still produces the byte-identical cross-arch fixture |
| Miyoo Mini input | **fixed; two of the seven added bindings confirmed on device** — on that device the pad *is* the keyboard: its SDL2 translates Linux `KEY_*` straight to keysyms and enumerates no joystick. `rig::Pad` now accepts Onion's `keymap_sw.h` bindings (A=`SPACE`, B=`LCTRL`, X=`LSHIFT`, Y=`LALT`, L1=`e`, R1=`t`, Select=`RCTRL`) alongside the letter keys. The first device run (2026-07-28, before these were added) took the D-pad and Escape only because arrows and Escape happened to coincide. Since, both on OnionOS: `LSHIFT` reached `Button::X` on 2026-08-02, and `SPACE` reached `Button::A` in `orchard`'s run (root `stdout.log`, 36 `-> a` key lines). The other five are unconfirmed; no run on stock firmware records which controls were pressed. `rig::Pad` logs every keydown at debug level and the bundle starts `orchard` with `--verbose`, so one session pressing each control closes the rest. Per-binding state in [MIYOO-MINI.md § 6.3](MIYOO-MINI.md) |
| OnionOS bundle | **verified on the device 2026-08-01** — launched from MainUI's Apps menu, ran, and wrote its log back to the SD card, which closes the open question of whether MainUI would launch it at all. **Two entries then** (four now; see Onion bundle below), `App/Coppers/` and `App/AgnusDiag/`, because MainUI builds that menu from one `config.json` per directory — a variable in `local.env` would have meant editing a file on the card to reach the diagnostics with the device in hand. Staged size fell **8.8 MiB → 4.7 MB** once `lib/` held only the SDL2 we build. The layout came from real OnionUI packages; `launch.sh` is `sh -n` and shellcheck clean, and the bundle runs on **stock firmware as well as Onion** |
| SDL2 on `miyoomini` | **built from source and verified on the device 2026-08-01** — pinned upstream 2.32.10 with steward-fu's SSD202D video, render and audio drivers grafted in (`AGNUS_MINI_SDL2`, ON by default there). 42 additive lines patch upstream to register them; six backend signatures needed porting from 2.0.20, one of which — the frontend owning the `SDL_Renderer` allocation from 2.24 — would otherwise have been a double free. Exports **839 functions against the prebuilt's 798, a strict superset**, and all 176 SDL-family symbols our binaries import resolve. `coppers` ran **859 frames at 59.7 fps with audio**, indistinguishable from the prebuilt. `libSDL2` is 1.48 MB where the prebuilt was 5.74, and needs no EGL, no GLESv2 and no json-c. Provenance and every modification in [devices/platform/miyoomini/sdl2/PROVENANCE.md](../devices/platform/miyoomini/sdl2/PROVENANCE.md) |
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
| `game::Entities` | **verified on the dev box; ran on the device inside `orchard`** — flat store, update tick, draw order by (layer, y), now in `agnus::game` with `sprites` and `orchard` as its two consumers. Handles carry a generation because slots are reused and a stale index addresses whoever took the slot; writing the tests found `clear()` releasing the slots so a pre-clear handle matched a fresh one. `test_entities`, 31 cases. **Segfaults under qemu-arm on the GCC 8.3 `miyoomini` build** and passes there with `SDL_RENDER_DRIVER=software`. Reproduced 2026-10-16 on the current tree: the crash is in the case at `test_entities.cc:774`, after 24 cases pass, and the software driver gives 31/31. Cause read from a core on 2026-11-30: `vid_win` is null in the grafted `Miyoo Mini` driver's `Mini_QueueCopy` (run under `SDL_VIDEODRIVER=dummy`; the core's library was matched by segment size, not read from `NT_FILE`, and that `Mini_CreateWindow` never ran is inferred). The remedy is the D35 test setup, `SDL_RENDER_DRIVER=software` under an emulator, and it **has not run under qemu through `ctest`**: still open. D33 in [defects.md](../planning/2026-07-25-cxx17-modernization/defects.md) |
| `game::collide` | **verified on the dev box** — free functions over plain data: a half-open box against a solid tile layer, a box against a box, and `slide()` resolving a move axis by axis. `test_collide`, 30 cases, all headless. Ran on the device inside `orchard` |
| `game::Camera` | **verified on the dev box** — a following camera with a deadzone and a clamp to the level's bounds, arithmetic over supplied positions, both axes treated identically. `test_camera`, 21 cases, headless. Ran on the device inside `orchard` |
| `game::Level` | **verified on the dev box** — what is solid and what to place, built from a loaded TMX: the collision layer and the spawn objects. `test_level`, 19 cases, headless. Ran on the device inside `orchard` |
| `orchard` | **ran on the Miyoo Mini** (OnionOS, from the bundle's `App/Orchard`, `--software --verbose`): GCC 8.3.0, SDL 2.32.10, **4383 frames at 59.7 fps**, played to the goal and ended by the rules. Per frame: step 0.045 ms, clear 1.378, tilemap 2.274, entities 0.119, HUD 0.299, present 12.582; longest frame 37.9 ms, none clamped. The run was capped at 60, so present is not a cost. The binary is the 2026-10-06 build; the device clock is unset, so the run date is not recorded. Root `stdout.log`, written up in [results.md](../planning/2026-07-25-target-validation/results.md) § 2026-10-06. On the dev box, `test_orchard` has 30 cases and crosses the real `data/orchard.tmx` headless, compiling `player`, `actors` and `rules` into the test. `player` has no `gfx` or `rig` in it; `actors` and `rules` reach `gfx` through `agnus/game/entities.hpp`, and the test links `gfx` and `rig`. **On `master` since #19 (`0d760e5`, 2026-11-25)**: `orchard/` was committed 2026-10-16 on `feature/orchard-demo` from `3af0cb9` (feat(orchard): add the orchard platformer demo) and landed as one squash, so the branch's own SHAs are not ancestors of `master`. `git diff 37bd1bb HEAD` over the source and test directories shows only #20's changes, so `master` carries the branch tip's code. The log shows the cues and `emerald-droplets.xm` executing (`voices 8 configured, peak 2 concurrent, 0 dropped`); 2026-10-16: confirmed audible by the user on the device (sound effects and module playback in orchard and coppers); not logged, firmware not stated. Not run: the `Miyoo Mini` render driver, mute versus unmuted cost (the mixer's cost is still unisolated), and the 2026-10-09 mirroring changes on a device. Under qemu on the GCC 8.3 build, 2026-10-16, `test_orchard` passed with its facing cases. The tree as a whole did not build there then (D34, since fixed, see the `miyoomini` **device** toolchain row); `test_orchard` passed under qemu again on 2027-01-01 (the 28/28 `miyoomini` run in the doctest suite row) |
| Onion bundle | **built under GCC 8.3 on 2026-10-06; `Orchard` has run from this build on the device** (`Coppers` and `AgnusDiag` ran from the earlier bundles; `Sprites` has never run there) — four entries (`Coppers`, `Orchard`, `Sprites`, `AgnusDiag`) in `pkg/agnus-0.2.0-onion.tar.gz`, since it stopped being one demo's bundle. Staged binaries are **stripped**: a Release build here still carries debug info from the toolchain's static libstdc++, which took `sprites` to 8.79 MB for 1.67 MB of code. Stripped, `orchard` is 2.29 MB, `sprites` 1.71, `coppers` 1.63 and `agnus-diag` 0.16, and the tarball is **5.59 MB with four apps**; the three-app one was 3.72 and the two-app one 3.17 |
| doctest suite | **26 executables. 26/26 on `desktop-software` and on `desktop-debug`, 2026-10-16**, both with `AGNUS_WERROR` on and zero warnings, against the working tree including the unstaged layer, committed the same day through `9921511`. `desktop-software` was a full compile with ccache disabled. `desktop-debug` recompiled 35 TUs (ccache misses). Under qemu, on the GCC 8.3 `miyoomini` build, 2026-10-16: **20 of 24 runnable suites pass**. `test_atlas` and `test_animation` didn't build there (D34, since fixed; both passed under qemu on 2026-11-25, and the other 24 were not re-run). The failing four are the same as September's 22 of 26 (that figure is relayed from the orchard handoff; no log of it is in the tree). `test_audio` and `test_playlist` fail because that SDL2 has no dummy audio driver, `test_renderer` fails 3 of 8 cases (`:78`/`:79` and `:117` assert `software`, `:102` expects `Accelerated` to throw) because the grafted `Miyoo Mini` driver is picked and reports itself accelerated, and `test_entities` is D33 (cause read from a core on 2026-11-30; its remedy is in the D35 setup below, and `test_entities` passed under qemu on 2027-01-01). Run detail in [results.md](../planning/2026-07-25-target-validation/results.md) § 2026-10-16. D35 (`dcdf101`, 2026-11-30) settled what the three premise failures assert on that target, in the tests and not the library: audio is already forced to `dummy` in `cmake/Testing.cmake`, but the `miyoomini` SDL2 is built with `SDL_DUMMYAUDIO` off, so `test_audio` and `test_playlist` detect the missing driver, skip the cases that need an open device and assert silence; `test_renderer` clears `SDL_RENDER_DRIVER` and expects the `Miyoo Mini` driver where it is listed; and under an emulator `Testing.cmake` sets `SDL_RENDER_DRIVER=software` for every suite. **That setup first ran under qemu on 2027-01-01, in the final gate: the `miyoomini` build (GCC 8.3.0, Release, 562 steps, `-Werror`, 0 warnings) passed `ctest` 28/28 with `SDL_RENDER_DRIVER=software`, 3.15 s, `test_audio`, `test_playlist`, `test_renderer`, `test_entities`, `test_atlas`, `test_animation` and `test_rig_mappings` among them** (relayed from the operator's command record, `cmd-20270101T150443Z-98fd45d521aa`, and read against its log copy; the tree was `2c15cf2` on `feat/h700-handheld`, not `master`). `ctest` reports pass or fail, so whether the `Miyoo Mini` branches in `test_renderer` ran there (they need that driver listed) is not established, and none has run on a device. The 20-of-24 and four-failure counts above are the 2026-10-16 ones, from before D35, and are kept as that day's record; 28/28 supersedes them for the suite. `rk3326` and `h700` ran 31/31 under qemu on compile-check builds at `2c15cf2` (sandbox gate `h700-final-gate-2`, read from its task result), and `h700` ran 33/33 in the image (above). **Since then** `test_rig_input` (`962f53a`, on `feat/metaballs-and-cleanup`), `test_gles2`, `test_metaballs` and `test_marchingcubes` have been added, making 27 suites on every target and 30 where `gfx::gles2` is built (`test_rig_mappings`, from the h700 work, makes it 28 and 31, counted from `tests/CMakeLists.txt` and seen as 28/28 and 31/31 in the h700 builders' runs); see the 2026-11-30 rows of *Later runs* for the 29/29 and 27/27 results at `220678f` and the 30/30 and 27/27 at `83d4efc` |
| `util::ascii` predicates | **verified** — `test_ascii`, 12 cases / 1017 assertions; replaces the `<ctype.h>` predicates in `string.hpp` |
| `util::logging` | **verified** — `test_logging`, 11 cases / 38 assertions. printf-style, no iostreams; armv7 `agnus-probe` dropped 865 KB (28%) |
| `util::xml` | **verified** — `test_xml`, 19 cases / 116 assertions against the real Sparrow atlas in `data/`. pugixml `v1.16`, XPath compiled out, and confirmed private to `engine/util/xml.cc`: no consumer of `agnus::util` gets pugixml's include path |
| `util::from_string` | **verified** — `test_number`, 11 cases / 77 assertions. Strict whole-string conversion; `engine/util/include/agnus/util/number.hpp` |
| `rig::FrameTiming` | **verified** — `test_timing`, 10 cases. Clamped delta, monotonicity, fps seeding and smoothing, all over supplied timestamps so nothing sleeps. `rig::FrameClock` is deliberately untested: it adds a `steady_clock` read and an `SDL_Delay` |
| `rig::asset_path` | **verified for the shipped layout** — `test_assets` covers the `AGNUS_DATA_DIR` override, caching and separator handling; the "beside the executable" rule was confirmed against a real `cmake --install` tree run from `/tmp`, which resolved `bin/data/` and rendered. That invocation failed before |
| `rk3326` / `h700` toolchains, compile-check mode | **verified** — Debian's aarch64 cross-GCC, build plus `ctest` under qemu, as of the 2026-07-27 suite. `h700` has since been rebuilt in full (below); `rk3326` has not, apart from a configure (rc 0) after the sysroot-mode changes. **Its sysroot mode is not untouched**: the `AGNUS_SYSROOT` branch of `aarch64-handheld.cmake` is shared with `h700` and gained the `stdio.h` check, `pkg-config` confinement and `find_*` in `ONLY` mode; no `rk3326` sysroot configure has been run |
| `h700` compile-check, 2026-12-30 | **verified under qemu with Debian's 2.36 loader; not shippable, and never on a device** — at `69cc1a6` on `h700` with the offline dependency cache: configure and all 674 build steps, zero warnings and no link failure under `-Werror` (six demos, `agnus-probe`, `agnus-diag`, 30 tests); `ctest` under `qemu-aarch64-static -L /usr/aarch64-linux-gnu` **30/30**, and 31/31 once `test_rig_mappings` was added. Binaries need `GLIBC_2.36` (`readelf`), so none will load on an older device. Smoke runs with `SDL_VIDEODRIVER=dummy` and the dummy audio driver: `coppers`, `orchard` and `sprites` ran to exit 0 at about 60 fps with screenshots; `agnus-diag`'s render checks passed; `agnus-probe` reported. `metaballs`, `marchingcubes` and `skratch` cannot start under qemu (no EGL or GLES in Debian's arm64 root), so their only evidence is that they build, link and pass `test_*`. Baselines the same day: `desktop-software` 27/27 and `desktop-debug` 30/30 at `69cc1a6`; with this branch's tests 28/28 and 31/31. Builds were in `$TMPDIR` because `build/` was a sandbox placeholder. **Not run then:** `miyoomini` (run since, on 2027-01-01, in the container by the operator: see the doctest suite row; the GCC 8.3 container was not reachable offline from that session; on Debian's armhf fallback it fails in the vendored SDL2, `mi_sys.h` and `SDL_ibus.c`, which is the expected result of that fallback, not a regression), the `Release` `h700` build under qemu with `SDL_RENDER_DRIVER` unset, interactive input, real audio, KMSDRM |
| `h700-sysroot` toolchain and preset | **exercised against stand-ins, then in the image by the operator's runs 2 and 3 (2026-12-30)**; the stand-in account follows, and the image's result is in the next row — the sysroot-mode toolchain (`pkg-config` confined to the sysroot or, for the container's `/` sysroot, to `/usr/lib/aarch64-linux-gnu`, `find_*` in `ONLY` mode, a clear error for a path with no `usr/include/stdio.h` or a compiler prefix with no `<prefix>gcc`), `AGNUS_TOOLCHAIN_PREFIX` carried into every `try_compile` (CMake re-reads the toolchain file for each one without the cache; with a canary, about 230 re-reads all saw empty values before the change and all 236 saw both values after), SDL2 shared with every backend `dlopen`ed, a configure that fails when SDL drops one or defines a `*_DYNAMIC` that is not a versioned soname (tested with a bare `libasound.so`), no build-tree RUNPATH, and the `glibc_floor` and `glibc_floor_script` ctest tests. **Against a prefixed stand-in** (Debian 12's glibc 2.36 laid out as a sysroot, the host's GCC 12 wrapped as the cross compiler): configure rc 0, 675 steps zero warnings under `-Werror`, `readelf -d` showing `NEEDED` only `libSDL2`/`libm`/`libc` and no `RUNPATH`, `ctest` under qemu 32/33 with `glibc_floor` failing as it must on 2.36, and five negative cases each failing loudly. **Against the container's layout, run on the host (the Docker route's builder, 2026-12-30):** the container script's five steps against the `h700` compile-check tree: configure, build, `ctest` 31/31 under qemu, `bundle-portmaster` and the evidence block, which fails at step 5 only on the GCC 12 build's `GLIBC_2.36` (correct) and, with the floor relaxed to 2.36, prints the `NEEDED` lists, the per-binary `GLIBC_` and the zip's path and SHA-256; the pkg-config confinement function under `cmake -P` (`/` with arm64 `.pc` files passes, `/` with an x86 libdir is refused, `/` with no `libdrm` is refused with the help, a prefixed root passes with `PKG_CONFIG_SYSROOT_DIR` and is refused without it); a real `cmake --preset h700-sysroot` with `AGNUS_H700_SYSROOT=/ AGNUS_H700_TOOLCHAIN=/usr/bin/aarch64-linux-gnu-` on the host, which passes the toolchain file, detects both compilers with `--sysroot=/`, records `CMAKE_LIBRARY_ARCHITECTURE aarch64-linux-gnu` and is then refused by the GCC 11-or-higher guard because the host's compiler is GCC 12 (the guard stays); the four misconfigurations outside the container (unset, no compiler prefix, relative prefix, nonexistent prefix), each a `FATAL_ERROR` naming `scripts/h700-docker.sh`. `desktop-software` 28/28, `h700` compile-check 31/31, zero compiler warnings, `rk3326` configures, eight presets listed. **Not run against the stand-ins, and since run in the image (2026-12-30, relayed from the operator's runs 2 and 3):** the glibc 2.31 link and GCC 10's static `libstdc++` and `libgcc` against it (`glibc_floor` passed, highest `GLIBC_2.29`), the Wayland protocol code against bullseye's `libwayland-dev` (it built), and qemu with the 2.31 loader (33/33). The positive path of the GCC guard was seen with a wrapper that makes GCC 12 report 10.2.0, and then with bullseye's real GCC 10.2.1, which it accepted at the configure of both runs. Only cmake 3.25.1 was tried outside the image (the project minimum is 3.21; the image has 3.31.6) |
| `devices/docker/h700.Dockerfile` and `scripts/h700-docker.sh` | **run by the operator three times, 2026-12-30, the third exiting 0, and a fourth time in the final gate, 2027-01-01, exit 0** (`cmd-20261230T191916Z-1bb290c75d4f` exit 128, the container's git and a linked worktree, fixed by `a36c2a1`; `cmd-20261230T213248Z-e238a7a5ab13` exit 1, 674 of 675 steps built, `tests/test_json.cc` failed `-Werror=unused-result` ×3, D46, fixed by `038d5f4`; `cmd-20261230T215317Z-a581cb18fc00` exit 0 in 59.8 s on `038d5f4`: 0 compiler warnings, `ctest` 33/33 under qemu with Debian 11's arm64 libc, highest `GLIBC_` 2.29 (`sprites` 2.17), zip sha256 `3fcf950c56d300e161bedd32297fa024ddc8ab0eb7e3b64e8bcdc163d634f168` for that run; the final gate's run on `2c15cf2`, `cmd-20270101T150443Z-98fd45d521aa`, compiled nothing, passed 33/33 and gave `0408d64c8c13d041b36b5b6717bc3ef9cfbd71b778cbe3bc01271d93f54ec396` with the same binaries, so the zip's hash is per run); the image reported GCC 10.2.1, cmake 3.31.6, ninja 1.10.1, patchelf 0.19.1, qemu 5.2.0, git 2.30.2, wayland-scanner 1.18.0 and `libc6:arm64` 2.31-13+deb11u11. Relayed from the command records; run 3 read against its log. Docker was refused where the files were written. The Dockerfile: `debian:bullseye-20240904` pinned by digest, apt at `snapshot.debian.org` `20240915T000000Z` for `bullseye`, `bullseye-updates` and `bullseye-security`, the GCC 10 cross compiler, the arm64 `-dev` set, CMake 3.31.6 and patchelf 0.19.1 with SHA-256 checks, Ninja 1.10.1 from apt, and a last step that fails the build unless `g++` is 10.x and `libc6:arm64` is 2.31. The wrapper: a dependency check, `docker build`, then a `docker run --init --name` as the host's uid with the cache read-only (the script passed with `bash -c`; Ctrl-C and `SIGTERM` to the process group run `docker kill` on the name), whose five steps are configure, build, `ctest`, `bundle-portmaster` and the evidence block (run even when `ctest` fails, which still fails the run), logging to `.cache/h700-docker/log.txt`, a host check that the bundle record is non-empty, and `--clean`, which reports the image removal's real status and states what it leaves behind (the base image, BuildKit's cache); before `docker build` it also refuses a rootless or `userns-remap` engine and a dependency cache whose `PINS` differ from `cmake/Dependencies.cmake`'s. **Run:** `shellcheck -x scripts/*.sh` clean; `bash -n` on the wrapper and on the container script captured from a fake-docker run; the wrapper against a fake `docker` (started from the worktree root, from `scripts/`, from another directory by absolute path and through a symlink; a simulated `ctest` failure still prints the evidence and exits with `ctest`'s status; a simulated Ctrl-C and a `SIGTERM` to the process group (with a real `tee` in the pipeline, repeated) call `docker kill` and exit 130 and 143, also when the signal comes before the container exists; a stale or empty cache, a rootless engine and a `userns-remap` engine stop at "dependency check", and a `docker info --format` that fails only warns; a container that exits 0 without a bundle record fails; `--clean` with the image present, absent, `docker rmi` failing and the daemon down; daemon unreachable stops at "dependency check" with the docker-group message, exit 1; a build failure exits 1 at "docker build"; a run failure with status 7 exits 7 at "docker run"; no cache prints the network note; the log is written). **Before the runs, not run:** `docker build`, the wrapper against a real daemon, the five steps in the image, qemu `-L /`, git 2.30 cloning from the read-only cache, ninja's `-k 0` under GCC 10 and a run as a non-root user: all of these ran in the operator's runs, which were as the operator's uid. **Still not run:** a real Ctrl-C through the CLI and tini (only a fake `docker` was signalled), the rootless and `userns-remap` check against a real `docker info --format`, `--clean` against the real image, and SELinux hosts (`:Z`). Known, harmless log warnings: CMake's deprecation warnings (minimum below 3.10) from SDL2 and FreeType, and `wayland-scanner` DTD warnings on SDL's `wayland.xml` `type="destructor"` (bullseye's scanner predates the attribute; seen in run 2's build, relayed). `hadolint` is not installed. The checksums: CMake's was compared against the raw bytes of Kitware's published file (**run**); patchelf's was read from GitHub's API through WebFetch's summariser (**relayed**); the base image's digest, `debian:bullseye-20240904`'s, was read from Docker Hub's tag API (**read**, 2026-12-30) |
| `check-glibc-floor.sh` | **tests pass, and it passed a real 2.31 link on 2026-12-30** (`glibc_floor` and `glibc_floor_script` in the operator's run 3, in the image, highest `GLIBC_2.29`; relayed and read against the log) — `scripts/test-check-glibc-floor.sh` 10 cases and `shellcheck -x scripts/*.sh` clean. It has rejected binaries built with the host GCC (2.34 and 2.36), passed a static one and exits 2 on an unreadable one. It runs `readelf` under `LC_ALL=C` and fails closed. The custom fetch and assemble scripts that once produced the sysroot, their package lists and their 124-check suite were removed on 2026-12-30 when the route moved to Docker; none of them ever ran against real bullseye content |
| PortMaster bundle (`AGNUS_TARGET_FIRMWARE=portmaster`) | **the compile-check zip built and launched under qemu; the shippable zip built in the image by the operator's run 3 (2026-12-30) with its binaries' glibc floor checked, its launchers not run; never on a card or a device** — `bundle-portmaster` writes a zip (184 files, 16 MB before the licence additions; `unzip -tq` clean; launchers and binaries mode 755 in it) holding `coppers`, `orchard`, `sprites` and `agnus-probe` with their data (a `data/` directory in every folder, empty for the probe), `licenses/`, `CREDITS.txt` and `README.txt`. The four generated launchers pass `sh -n`, `dash -n`, `bash -n` and `shellcheck -s sh`. Each ran under `dash` with `AGNUS_EXEC_PREFIX` pointing at qemu: `coppers`, `orchard` and `sprites` exit 0 and write a screenshot, `agnus-probe` writes its report to `log.txt`. `scripts/test-portmaster-launcher.sh` (by hand, not in ctest) runs a generated launcher against a static stand-in program and a bash stand-in for `control.txt` that models upstream's (exports `SDL_GAMECONTROLLERCONFIG_FILE`, fills `sdl_controllerconfig`, leaves `SDL_GAMECONTROLLERCONFIG` unset): it passed for all four under `dash` and `bash` and for two under busybox `ash`, and failed 17 checks against the first launcher, which took `SDL_GAMECONTROLLERCONFIG` back and so passed nothing while logging that it had. It checks the `_FILE` hand-off, that no `SDL_GAMECONTROLLERCONFIG` is invented, each outcome's log line, a `local.env` override kept, CRLF stripped, arguments ignored and logged, `$0` resolved through a symlink, the early-exit note and the three trace messages; and the launcher end to end under qemu with a CRLF `local.env`. Re-review additions (run): `local.env` with a UTF-8 byte order mark, alone and with CRLF, is read with both removed and the log names what was found; a plain file is left alone; a stale `<folder>-launcher-error.txt` beside the script is removed once `log.txt` is open, and the log says so (a `/tmp` copy is not removed); the controller log line now reads "takes priority over a file line with the same GUID, CRC included", and the bundle `README.txt` has a Controllers section saying an override line must carry the GUID exactly as `agnus-probe` prints it. The new checks pass for coppers and agnus-probe under `dash`, `bash` and busybox `ash`, and 8 of them fail against the previous generated launcher; end to end under qemu with `SDL_VIDEODRIVER=dummy`, `Coppers.sh` with a BOM+CRLF `local.env` and a stale note exits 0, removes the note and writes a 1.2 MB screenshot. The loader trace runs with `LD_BIND_NOW=1 LD_WARN=1` and was shown to name `undefined symbol` lines against a fake `libSDL2` lacking symbols, under glibc 2.36 and qemu only. The SDL fallback and forced-bundled paths logged correctly on a tree built `SHARED`. The Onion bundle's generated files and `bundle-onion` command are byte-identical before and after (path-normalised); **it was not built**, because the Miyoo SDL2 needs the device SDK's `mi_sys.h`. Two configure-time sweeps now guard the licence texts. The first fails on any `LICENSE*`, `LICENCE*` or `COPYING*` file in a swept source tree that is neither staged nor exempted with a reason; the review found SDL's `yuv2rgb` notice missing and it found libxmp's prowizard one, and the 16 `wayland-protocols` notices are carried. The second, added after the re-review showed the first could not see a notice inside a source file, fails on a source file (C, C++, assembler, XML) under SDL2, SDL2_image, SDL2_ttf, SDL2_mixer, nlohmann_json, pugixml or glm that carries a notice phrase ("permission is hereby granted", "redistribution and use in source", "is freely granted", "free and unencumbered" and others, matched case- and whitespace-insensitively) and is neither staged, nor covered by a staged text, nor holds a **holder string**, nor matches an exempt path regex with its reason written beside it. It found four notices beyond the three the reviewer reported, all now staged: FreeType's `fthash.c` and libxmp's `lzw.c` and `xmf_load.c` as excerpts, and libxmp's `vorbis.c` and `mkstemp.c` through libxmp's `docs/CREDITS`, staged whole. The three the reviewer reported are staged: SDL's `imKStoUCS.c` (MIT/X11; compiled with the Wayland driver, which is on in both h700 modes), libxmp's `miniz_tinfl.c` (MIT, via `docs/CREDITS`) and SDL2_image's `IMG_gif.c` (XPaint, HPND-style; **GIF stays on**, because no `.gif` is in the tree but turning it off would change the binary, which was not wanted: a separate decision). `hidapi` is taken under its BSD-style licence, and `NOTICES.txt` says so (the exemption's old reason claimed SDL's `LICENSE.txt` made the choice; it does not). Both sweeps now match on paths relative to the swept root, so a build directory under a path containing `/tests/` no longer filters everything away, and both fail if they examined nothing. **What the notice sweep is, honestly:** a heuristic, not a proof. "Compiled" is decided by hand-written exempt regexes with reasons, checked against the survey's `build.ninja` and SDL's and FreeType's cache values and **not computed from the build**, so a pin bump that moves a file is caught only if the file falls outside them; libxmp's files pass on the holder string "Claudio Matsuoka" and pugixml's on "Arseny Kapoulkine", so a file that copies that string without carrying the notice would pass; excerpt markers are exact text (a reworded pin fails the configure, which is the intent). Run: the driver over the survey's `_deps` passes; un-staging `imKStoUCS`, the CREDITS cover (`miniz_tinfl.c`) or the XPaint excerpt each fails the configure naming the file; the same tree under a path containing `/tests/` passes and still fails when one is un-staged; an empty root fails with "checked nothing"; a real `h700` configure with `-DAGNUS_TARGET_FIRMWARE=portmaster` passed and `bundle-portmaster` built (464 steps) into the compile-check zip, which holds the new licence files. Neither sweep is a ctest test; they run at configure. **Not checked:** whether `--gc-sections` keeps the `imKStoUCS` and `tinfl` objects in a linked binary (`nm` on the h700 image's build would say; the operator's runs left that build in `.cache/h700-docker/build`, and the `nm` has not been run). The notices are carried regardless. Not run: real PortMaster (the stand-in is bash and modelled on upstream's `control.txt` as read through WebFetch summaries; the muOS and Knulli forks were not read), any firmware reading this layout or passing arguments to a port script, whether zip permissions survive FAT or exFAT, the launchers against the shippable zip (the glibc floor of its binaries was checked in the image, run 3: highest `GLIBC_2.29`), anything on a card |
| `rig` GUID-keyed mappings, `agnus-probe --input` | **mechanism verified on the desktop presets and under qemu against SDL's virtual joystick; the `h700` table is empty and nothing is confirmed** — `engine/rig/mappings`: a per-target table (`engine/rig/mappings/<target>.cc`, `none.cc` where there is none) and an optional `gamecontrollerdb.txt` found through `rig::optional_asset_path()` (no "falling back to ./data/" warning), offered, bundle first, **on every `Pad` construction**, only for a joystick SDL has no mapping for, **until `SDL_IsGameController` is true**, logging each candidate and the route that mapped it (`SDL_GAMECONTROLLERCONFIG`, SDL's database or `SDL_GAMECONTROLLERCONFIG_FILE`, SDL's built-in database or its automatic mapping, the bundle file, the table, none). Matching is SDL's: a CRC in the GUID or a `crc:` field must equal the device's, and the version is ignored on a second pass when vendor and product are non-zero. **So is the choice among lines for one pad**: a source's lines are first reduced to what SDL would hold after adding them in order (the later of two lines with the same GUID and CRC replaces the earlier, except SDL's own quirk when a CRC-less line for that GUID comes first, reproduced and checked), then offered CRC-bearing before CRC-less and exact version before version-ignored, and the log says when a line replaces or is shadowed by another. **The route label comes from SDL's actual mapping** (`SDL_GameControllerMappingForDeviceIndex`, GUID and `crc:` dropped) compared with the `SDL_GAMECONTROLLERCONFIG` lines, not re-derived from the hint, so a CRC-less override that lost to a CRC-bearing line is not labelled as the winner. **A GUID's CRC and version are decoded locally** (`rig::decode_guid`), and **every SDL symbol `librig.a` references is documented as available since SDL 2.0.10 or earlier** (the newest: `SDL_LoadFile`, 2.0.10; `SDL_GameControllerMappingForDeviceIndex`, 2.0.9), below the 2.0.20 runtime the `miyoomini` escape hatch links: read from the `\since` tags of the 2.32.10 headers, **not** shown by compiling against 2.0.x headers. An override in `local.env` must carry the GUID as `agnus-probe` prints it, CRC included, because a CRC-less line loses to a CRC-bearing one whatever the priority ([H700.md § 6](H700.md#6-if-the-pad-is-not-mapped-or-is-mapped-wrongly-writing-the-mapping)). A `platform:` that is not this platform is skipped; **a line with no `platform:` is kept and offered**, though SDL's own loader would drop it (the lead's decision). A BOM and indentation are tolerated; a comma-bearing line with no GUID is logged. Precedence read from SDL 2.32.10's source: only `SDL_GAMECONTROLLERCONFIG` is `USER` priority; `SDL_GAMECONTROLLERCONFIG_FILE` (applied through `SDL_GameControllerAddMappingsFromFile`) is `API`, the same as rig's `SDL_GameControllerAddMapping`, so a pad PortMaster's database covers is already a controller and the bundle's file never sees it. `test_rig_mappings`, 27 cases / 2744 assertions, with the original five behaviours (CRC, version retry, stop at the first accepted string, platform, BOM) and the re-review's five mutation-checked (CRC-bearing before CRC-less reversed: 2 cases fail; replace-in-place off: 3; the local decode reading the vendor at the wrong offset: 3; the route comparison always true: the route test; SDL's blocked-append quirk removed: the differential test fails). The local decode is compared with `SDL_GetJoystickGUIDInfo` on the desktop SDL over virtual-joystick GUIDs and 10 buses x 4 CRCs x 4 reserved words x 4 vendors of hand-made ones, and a differential test over 8 orderings of duplicate lines gives one virtual device its lines through `SDL_GameControllerAddMapping` and a same-named twin through `rig`, asserting the same mapping (real SDL 2.32.10, virtual joystick). `desktop-software` 28/28 and `desktop-debug` 31/31, zero warnings; `h700` compile-check 31/31 under qemu. `agnus-probe --input [seconds]` (default 20, 1 to 3600) prints each joystick's name, GUID, counts and a mapping stub, then every raw button, hat and axis event with its index, ending on a timeout or a 3 s long press; under qemu it ran and reported "no joystick was attached", and a throwaway driver that attached a virtual joystick exercised the event, hot-plug and long-press paths (not committed). Finding, read from the source and not exercised: SDL builds an **automatic** mapping for any evdev device that reports `BTN_SOUTH`, so such an H700 pad needs no entry; and SDL's fallback enumeration lists a node as a joystick only with `ABS_X`, `ABS_Y` and a button, so a `gpio-keys`-only pad would arrive as keyboard events and no mapping could help. **Not run:** any real pad, the keyboard events and window creation of `--input` on KMS/DRM, `SDL_GAMECONTROLLERCONFIG_FILE` precedence beyond one database-labelled line (the `SDL_GAMECONTROLLERCONFIG` text is what is exercised), the model's blind spots (it does not know lines SDL declines for a `hint:` field, and it replays only one source's lines, not entries already in SDL's database), and `miyoomini` (GCC 8.3 has never compiled the new code; it uses no C++17 library gap, but whether `test_rig_mappings`' `REQUIRE` that the joystick subsystem comes up holds on that SDL is not established, and `test_rig_mappings` has used `SDL_JoystickAttachVirtualEx`, SDL 2.24, since round one, so its tests would not build against 2.0.x headers even though `librig.a` would). Unknown arguments to `agnus-probe` now exit 2 where they were ignored |
| [H700.md](H700.md), the device checklist | **written; nothing in it has been tried** — starts with stock Anbernic firmware, the operator's first target (decision `dq-68a6097fa864`): the six steps (model, firmware version, copy the contents of `ports/` into `Roms/APPS/`, run the survey from App Center > APPS, read back `survey.txt`, try each demo), what the first stock run measures, and the symbol floor with its basis. It also covers, for the fallback firmwares (Knulli, ROCKNIX, muOS), where the `ports/` tree goes and how to launch, then what to send back, how to switch SDL2, how to override a wrong pad mapping, and 28 numbered device-gated questions, each with the log line or file that answers it. The firmware paths, the stock launch path (about 85% for the RG35XX family, about 65% for the RG28XX, relayed) and the glibc and SDL figures are relayed from web research, and the stock SDL figures disagree (2.0.12 against 2.28.5) |
| Stock survey, `0-AGNUS-Survey.sh` (`devices/packaging/templates/portmaster/survey.sh.in`, `scripts/test-portmaster-survey.sh`) | **written and qemu-run on compile-check bundles; not run on a device, and not run against the shippable bundle** — the bundle's first-run script: shell-only system facts (firmware version candidates, the ELF class of `/bin/sh`, libc, `libSDL2*` files, display and input devices, mounts), then `agnus-probe` and each demo through their own launchers under both `AGNUS_SDL` choices, each run time-limited (the survey's own watchdog, TERM then KILL, unless `timeout -s TERM -k` works; then a sweep that KILLs whatever still has the program's folder as its working directory, through `readlink` or `ls -ld`), a summary table at the end, all written to `agnus-survey/` beside the script, with the menu's starting directory (`cwd at start:`), a copy of each program's own log taken straight after its run (a run cut off at the limit never reaches the launcher's fold into `log.txt`), a note per run when `local.env` sets `AGNUS_SDL` or the program's `_ARGS` (no other variable is flagged) or when coppers' screenshot is its own layer after a failed renderer read-back (looked for in the program-log copy and in the `log.txt` copy), each note appended to the others in the note column, the previous `survey.txt` kept as `survey.prev.txt`, every screenshot and log copy of an earlier survey removed (`rm -f` of `*.bmp` and `*.log` in its own folder) before the first run, and each run's own again before that run (a skipped run's too), so a re-run, even one cut short, leaves none of the last run's, and a refusal to write anything unless a launcher from its table sits beside it (silent on stock, where stderr is `/dev/null`). Relayed from the h700-stock-survey result, not re-run when this row was written: on the compile-check bundle under `qemu-aarch64-static` with `SDL_VIDEODRIVER=dummy`, all 14 runs exited 0 with 1228922-byte screenshots and none timed out (the two SDL choices are indistinguishable there: that bundle links SDL statically). Relayed from the h700-stock-fix result (builder-26): the six-situation test, the stubs that write a program log, and the refusal; the fixes after the review (program-log copy, `cwd at start:`, the watchdog, the `readlink`-free sweep, the guard, `local.env` notes, `survey.prev.txt`) were run on the compile-check bundle under qemu with the dummy video driver, once at the 60 s limit (14 runs exit 0) and once at 2 s, where each live run timed out and its program log was recovered. `scripts/test-portmaster-survey.sh` (by hand, not in ctest) passes under `sh`, `dash`, `bash` and a busybox wrapper with stub programs that exit 0, crash, hang (one ignoring TERM), exit before logging, print past the survey's 300-line cut or log coppers' read-back failure, and which also write a program log, in six situations: GNU `timeout`, busybox's, none, one without `-k`, no `readlink` (skipped, not passed, under a shell that supplies its own `readlink`; Debian's busybox 1.35 does not, so there the `ls -ld` branch is exercised, and the case asserts the sweep killed something), and SIGTERM ignored on entry; it also runs the survey twice and asserts that no first-run screenshot, log copy or program-log copy survives under a name the second run owns, runs it a second time with TERM sent after `agnus-probe` and asserts that none of the first run's files for the programs it never reached survives, makes `cp` fail for program-log copies and asserts the note column keeps "program log not copied" beside the later notes, finds coppers' read-back failure when it is only in `log.txt`, and refuses to run beside no launcher. The re-run was also run under qemu on a fresh compile-check bundle (h700-stock-fix-3): a second survey with `sprites` removed and orchard's binary gone left no `.bmp`, `.log` or `.program.log` of either from the first; `agnus-probe`'s stdout is now line-buffered in bare mode (`devices/probe/main.cc`). **Not run: anything on a device or on stock firmware** (whether App Center > APPS lists it and how it passes the path, the HOME and working directory the menu gives, whether `dmenu.bin` keeps the display, which stock tools exist, the real version files), the shippable bundle's survey (that bundle was unbuilt when this row was written; the image has since built it, and the survey has not been run against it), and `miyoomini` (no survey route there) |
| `miyoomini` toolchain, compile-check mode | **verified** — Debian's armv7 cross-GCC, build + `ctest` under qemu-arm. The device toolchain (GCC 8.3) is the separate row above |
| `gfx::gles2` | **verified on the dev box** — `skratch` renders a 20×20 grid through it, confirmed with `--screenshot`, and `metaballs` and `marchingcubes` render through it (rows below). ES 2.0 profile from Mesa. No GL library linked; entry points come from `SDL_GL_GetProcAddress`. Never run on a device |
| `gfx::gles2::Program` vec4 uniforms | **verified on the dev box, offscreen** — `set_uniform(name, glm::vec4)` and `(name, const glm::vec4*, count)`, added for `metaballs`; `GetUniformfv` joined `AGNUS_GLES2_FUNCTIONS` so a test can read an upload back. **That is a new required entry point on every driver**: `engine/gfx/gles2/api.cc` resolves the whole list through `SDL_GL_GetProcAddress` and a missing one makes the load throw. It is core ES 2.0, so none is expected to lack it, but no driver other than Mesa llvmpipe's has been asked. `test_gles2` now has 6 cases / 28 assertions (counted from source, and the same figures final-gate-2 saw run on `5eea5c7`); this row's three are 10 of those assertions (round trip, every array element read back, absent uniform a no-op), and the other three cases, 18, are the `TriangleStream` row's; the array case was mutation-checked by forcing the `Uniform4fv` count to 1. **Both this test and `test_metaballs` return without asserting when no GLES2 context can be made**, printing `SKIPPED` on stderr, so a machine without EGL reports them green having tested nothing; they ran for real in the 2026-11-30 run below |
| `metaballs` demo | **verified offscreen on the dev box; never seen on a real display or heard on a real audio device** — eight balls on Lissajous paths in one full-screen fragment shader, three GLSL ES 1.00 variants (lava, chrome, neon) with analytic gradient normals and field-distance anti-aliasing, so no `GL_OES_standard_derivatives`. `emerald-droplets.xm` plays through `audio::Music`, looped, with the malmen credit on screen, in the window title and in the log; the radius pulse is phased from `Music::position()`. Desktop only: `AGNUS_BUILD_METABALLS` has `skratch`'s condition. Branch `feat/metaballs-and-cleanup`, `220678f`, 2026-11-30. **Ran:** `desktop-debug` full build, zero warnings under `-Werror` (GCC 12.2), 29/29 including `test_metaballs` (2 cases / 6 assertions: all three programs compile and link, and each draws a ball at the centre and not in the corner; mutation-checked with the iso threshold set to 40, which failed all three variants); `--variant 1\|2\|3 --seconds N --screenshot`, with and without `--mute`, 1280×720 BMPs converted to PNG and looked at, exit 0; `desktop-software` configured with the demo off (skip line printed), built and passed 27/27. **Only under SDL's `offscreen` driver on Mesa 22.3.6 llvmpipe (OpenGL ES 3.2), and with `SDL_AUDIODRIVER=dummy`**: the fullscreen takeover, the real audio path, whether the eight-row pulse lines up with what is audible (the period is a choice by eye; 62.1 ms per row comes from the XM header's speed 4 / 161 BPM and a throwaway read of the pattern data that found no tempo changes), and frame rate on a GPU are all unobserved. **Not run:** `miyoomini`, whose configure stops at `Dependencies.cmake:199` in the builder's setup because the shared `sdl2-src` it was pointed at lacks the Miyoo patch, so the gating was seen only as the `needs gfx::gles2 ... skipping` status line printed before that stop; GCC 8.3, so the demo is unchecked against the toolchain that sets the language ceiling; `desktop-release`; anything under qemu. `FrameClock` clamps its delta to 0.1 s, so below about 10 fps the animation runs slow |
| `gfx::gles2::TriangleStream` | **verified on the dev box, offscreen** — unindexed triangles from two caller-held arrays (positions, normals), each re-uploaded every frame with `GL_STREAM_DRAW` and drawn with one `glDrawArrays`; added for `marchingcubes` because `MeshBuffer` is static, uses three buffers and is 16-bit indexed. `engine/gfx/include/agnus/gfx/gles2/triangle_stream.hpp`, `engine/gfx/gles2/triangle_stream.cc`. It needs no new entry point: `BufferData` and `DrawArrays` were already in `AGNUS_GLES2_FUNCTIONS`. Three cases were added to `tests/test_gles2.cc`, which now has six: a stream draws what was last uploaded, an upload replaces rather than appends and an empty one draws nothing, a count that is not whole triangles or a null pointer throws, and a moved stream draws while the moved-from one has nothing. They ran, asserting, in the builder's `83d4efc` run (relayed; not re-run when this row was written, and no mutation check is recorded). Like the rest of `test_gles2` they return without asserting, printing `SKIPPED`, where no GLES2 context can be made. Mesa llvmpipe only; no other driver has been asked |
| `marchingcubes` demo | **verified offscreen on the dev box; never seen on a real display or heard on a real audio device** — eight balls on three-axis Lissajous paths, each contributing `(1-(d/R)^2)^3` inside its radius, summed onto a 33^3 grid (32^3 cubes over a ±1.7 box, threshold 0.3); the surface is extracted by marching cubes on the CPU every frame, vertex normals come from the analytic field gradient rather than the faces, and the unindexed triangles go through `gfx::gles2::TriangleStream`. A camera orbits with an elevation bob; the surface is two-sided and not culled. Three GLSL ES 1.00 variants (lava, chrome, neon) on `1` `2` `3` and Space. `emerald-droplets.xm` loops through `audio::Music` with the malmen credit on screen, in the window title and in the log; the radius pulse is phased from `Music::position()` as in `metaballs`. Desktop only: `AGNUS_BUILD_MARCHINGCUBES` has `skratch`'s condition and its own variable. Branch `feat/metaballs-and-cleanup`, `83d4efc`, 2026-11-30. **The 256-case table is generated, not transcribed** — `build_cases()` in `demos/visuals/marchingcubes/mc.cc` cuts each cube face from that face's four corner values alone (inside corners kept apart on a four-crossing face) and joins the cuts into loops, so two cubes sharing a face always agree; that is checked, not assumed (below). `test_marchingcubes`, 11 cases / 26049 assertions (relayed): the table (empty and full cubes emit nothing, every one of the 254 other cases of a lone cube touches exactly its crossed edges); 6000 random 3×3×3 fields, half with exact-threshold ties, are closed except on the outer box; empty, full and all-at-threshold fields give no triangles; one ball is a sphere (vertices within 0.01 of the analytic radius, unit normals radial to better than 0.9999, wound outward, area within 1% of 4πr², Euler characteristic 2); two balls swept from a gap of 2.0 to 0.4 stay closed and finite and merge at a gap strictly between; 600 frames of the demo's own scene stay closed, finite and inside the grid (at most 4832 triangles; 1 to 4 separate bodies over the run); the gradient matches central differences; and every shader compiles and links and draws a ball where the camera sees it and not outside. **'Closed' here means every side is crossed equally often each way, not strictly 2-manifold:** in 1 of the 600 scene frames one side is shared by four triangles (a fan diagonal across an ambiguous face meets its neighbour's), with no crack and no visible effect, so the Euler-characteristic assertions are made only for the one-ball and two-ball cases. `test_marchingcubes` takes about 20-30 s under `desktop-debug` (`-O0`, depending on load: 21 s in the builder's run, 31 s in final-gate-2's; 5.7 s at `-O2`, builder's run), because each of the 600 frames welds vertices through a `std::map`. **Cost, `-O2`, offscreen llvmpipe, a busy 16-core host (relayed; this row's author measured nothing):** about 3 900 triangles a frame and 1.5 ms of extraction at 32^3, the default, 0.04 ms to upload; 0.9 ms at 24^3, 3.3 ms at 48^3, 5.9 ms at 64^3. 32 is the largest grid inside the 3 ms budget the task set; frame rate on a GPU was not measured. **The `-O2` figures are the demo builder's and nobody else has reproduced them; final-gate-2 measured only `-O0` (`desktop-debug`, `5eea5c7`), where extraction at 32^3 had a mean of 15.98 ms and a worst of 28.59 ms, and upload 0.05 ms (relayed from its result; the log is not in the tree).** **Ran:** `desktop-debug` full build with zero warnings under `AGNUS_WERROR` (GCC 12.2), 30/30; `--variant 1\|2\|3 --seconds N --screenshot`, at 2 s and several later times, converted to PNG and looked at (one iteration followed: the balls were too spread out and mostly separate, so the amplitude was cut to 0.7 and the radii raised to 0.70 to 0.84); `desktop-software` configured with all three gles2 demos off, built and passed 27/27; `desktop-release` (RelWithDebInfo) built `marchingcubes` and `test_marchingcubes` and the latter passed 11/11. **Only under SDL's `offscreen` driver on Mesa 22.3.6 llvmpipe (OpenGL ES 3.2), and with `SDL_AUDIODRIVER=dummy` or `--mute`**: the fullscreen takeover, a real audio device, whether the eight-row pulse lines up with what is audible (the `metaballs` period, chosen by eye), interactive keys, the pad, and any GPU frame rate are unobserved. **Not run:** `miyoomini`, `rk3326`, `h700` and `steam` were not configured by the builder, so the gating there is by condition identical to `skratch`'s plus the `desktop-software` configure that shows it off, not by a configure of those presets; GCC 8.3, so the demo and its test are unchecked against the toolchain that sets the language ceiling; anything under qemu. The command line, music and credit, title, labels and pulse that `marchingcubes` and `metaballs` once each carried (about 250 lines repeated) are now shared in `engine/app/gles2/` (`agnus::app_gles2`), so their `main.cc` files hold only what differs. A separate GPU version is planned, not built: [planning/2026-11-30-modern-gl-demo](../planning/2026-11-30-modern-gl-demo/README.md), which leaves this demo as it is |
| 2016 fixed-function backend | **deleted** 2026-07-26 with GLEW and GLU, once `skratch` was ported |
| Restructure into `engine/`, `demos/` and `devices/`, and the rename to `agnus` | 2027-01-02, branch `refactor/agnus-restructure` from `04b302e` (the tip of PR #24), **not on `master`**. Moves, per-module include directories, the `app` harness and de-duplication, the loaders split with each demo's tests moved beside it, install/export, the rename at `6766142`, then these docs. **Ran** (relayed from the build tasks' results; fresh build trees, `-Werror`, dependencies from the offline cache, Debian 12 GCC 12.2): at the harness commit and at the loaders-and-tests commit, `desktop-software` 29/29 and `desktop-debug` 32/32, with the sorted `ctest -N` name lists identical between the two; at the rename, `desktop-software` 29/29, `desktop-debug` 32/32, `desktop-software` with `-DAGNUS_INSTALL_PACKAGE=ON` 30/30 (the `find_package(agnus)` consumer included), and `h700` and `rk3326` compile-check builds 32/32 under `qemu-aarch64-static` with Debian's loader (glibc 2.36; not shippable). Help and bad-argument output of the six demos was diffed against the base for the harness commit: no change in stdout, stderr or exit code (relayed). A plain `cmake --install` of `desktop-software` installs the same 115 files as before the package work (sorted lists diffed against `7fcaefd`, relayed), and 115 again when counted from the branch's build (**run** when this row was written, with `ctest -N` giving 29 on that build and 25 on a fresh configure with `-DAGNUS_BUILD_DEMOS=OFF`). **Not run on this tree:** `miyoomini` under GCC 8.3 (so `agnus::app`, its new library, has not been compiled by the language-ceiling compiler), `steam`, the `h700-sysroot` Docker route, `bundle-onion` and `bundle-portmaster`, `-DAGNUS_INSTALL_PACKAGE=ON` on `desktop-debug` or any cross preset, a consumer under the Release configuration, and anything on a device, a real display or a real audio device. The final gate on the tip is recorded in [the planning note](../planning/2027-01-02-restructure-agnus/README.md), not here |
| `steam` preset | not run — needs the sniper container |
| `devices/docker/miyoomini.Dockerfile` | **built** — it is the `agnus-miyoomini` image behind every GCC 8.3 result above, from 2026-07-27 to the 2026-10-06 bundle |
| C++17 cleanup of 2016 sources | **done.** From 167 warnings to **zero on all five configured presets**, with `AGNUS_WERROR=ON` since 2026-07-26. As of 2026-10-16 the tree was zero-warning on both desktop presets but failed under GCC 8.3 on two test-file casts (D34, fixed in #20 and built clean there on 2026-11-25; see the `miyoomini` **device** toolchain row for how far that was run). The last 30 went with the 2016 fixed-function sources rather than being polished in place, which is what [the renderer snapshot](../planning/2026-07-26-gfx-renderer-and-gles2/) was for |

### What has actually been run

On Debian 12 / GCC 12.2 / CMake 3.25 / clang-format 14, after a full
`./scripts/bootstrap-debian.sh --all`:

| Check | Result |
|---|---|
| All five presets rebuilt with `-DAGNUS_WERROR=ON` | 2026-07-27: **15/15 tests and zero warnings on every one.** This is the first run in which `-Werror` was actually in effect — see D19 |
| `coppers` on all five presets | builds everywhere, including `miyoomini` where no demo could be built before. Renders through the software driver and through `opengl` |
| `coppers` armv7 under qemu-arm | runs the full path — layer, lock, plot, scaled blit, present, BMP. Its *timings* are meaningless under qemu and must not be quoted as Cortex-A7 figures |
| `skratch` from an installed bundle, launched from `/tmp` | resolves `bin/data/` via `rig::asset_path`, loads font and model, screenshots correctly. The relative-path landmine is gone |
| `desktop-software` cold configure → build → test | pass, zero errors, zero warnings |
| `rk3326` cross-build → `ctest` under qemu | pass |
| `h700` cross-build → `ctest` under qemu | pass, `-mcpu=cortex-a53` confirmed |
| `miyoomini` armv7 build → `ctest` under qemu-arm | pass, `-march=armv7-a -mtune=cortex-a7 -mfpu=neon-vfpv4` confirmed. `util/ascii.hpp` and the new logger compile warning-free on both ARM cross compilers, where `char` is unsigned. This preset caught a `long`-width assumption in `test_number` that both 64-bit presets accepted |
| `desktop-debug` build → test | pass, zero warnings under `-Werror`; `skratch` renders and screenshots |
| `agnus-probe` as an aarch64 binary under qemu | runs, reports correctly |
| `shellcheck scripts/bootstrap-debian.sh` | clean |
| `clang-format --dump-config` | parses; authored files conform |
| Configure guards ×4 | all reject correctly with actionable messages |

Later runs, each recorded in its Status row above:

| Check | Result |
|---|---|
| `miyoomini` under GCC 8.3, `-DAGNUS_TARGET_FIRMWARE=onion`, `bundle-onion` | 2026-10-06, in `build/miyoomini-83`: the four-app tarball, whose `orchard` then ran on the device |
| `miyoomini` GCC 8.3 suite under qemu-arm | September: 22/26 (relayed; no log in the tree). 2026-10-16: **20 of 24 runnable**, same four failures; `test_atlas` and `test_animation` excluded because they don't build. See the doctest suite row and D33. **2027-01-01: 28/28** (below) |
| `miyoomini` under GCC 8.3, the 2026-10-16 tree, default target | 2026-10-16, incremental, in `build/miyoomini-83`: **fails under `-Werror`**, two `-Wcast-align` errors in test code (D34) |
| `miyoomini` under GCC 8.3, after D34's fix | 2026-11-25, operator-run in the `agnus-miyoomini` container (`cmd-20261125T200652Z-90db24650172`, as recorded in D34): a fresh configure and full build of the `miyoomini` preset with `AGNUS_WERROR` on built clean, 555 steps, the log carrying only GCC 7.1 ABI `note:` lines; `test_atlas` and `test_animation` 2/2 under qemu through `ctest`. The tree was still being edited that day, so this is not a build of `master`; the rest of the suite was not run under qemu that day (it ran on 2027-01-01, below), and no log of the run is in the tree beyond D34's account |
| `desktop-software` full compile → `ctest` | 2026-10-16: `CCACHE_DISABLE=1`, `--clean-first`, 658/658 steps, zero warnings, **26/26** |
| Offline worktree, `desktop-software` configure → build → `ctest` | 2026-11-30, in a sandboxed session (`/tmp` read-only, ccache directory unwritable), as `scripts/new-worktree.sh`'s own verify step (not `--no-verify`) from `5cc9549`, run twice, once per cache directory: `~/.cache/agnus-deps` (populated 2026-11-25) and `~/.cache/agnus-deps-github` (fetched by `scripts/fetch-deps-cache.sh` from github.com, operator-run, exit 0, 18 s, 11 `fetch` lines, 66 MB). Each log shows `cloning from the offline cache`, the `CCACHE_DISABLE` branch taken, 658/658 steps, no line matching `warning:` or `error:` under `AGNUS_WERROR`, `100% tests passed, 0 tests failed out of 26`, `worktree ready and verified`, no network. The two caches have identical `PINS` and all 11 mirror `HEAD`s agree, so the 2026-11-25 cache, whose provenance was recorded as local clones, held the same upstream commits. The script takes `AGNUS_DEP_CACHE`, else `${XDG_CACHE_HOME:-$HOME/.cache}/agnus-deps`, and exports it to its own configure; a bare `cmake --preset` finds a cache only when `AGNUS_DEP_CACHE` is set, and the default directory is still the 2026-11-25 one. Relayed from the `deps-cache-offline` task result; not re-run when this row was written. Not run: `desktop-debug` or `miyoomini` against the cache, the `docker run -v "$AGNUS_DEP_CACHE":/cache:ro` path, a ccache-enabled build, `--venv create`, `--sunny` |
| `desktop-debug` build → `ctest` | 2026-10-16: 35 TUs recompiled (ccache misses), zero warnings, **26/26** |
| `metaballs` tree, `desktop-debug` and `desktop-software` | 2026-11-30, out-of-tree builds under `$TMPDIR` with ccache redirected (the sandbox's `~/.cache/ccache` is read-only) and dependencies from the main checkout's pristine `_deps` sources, via `FETCHCONTENT_SOURCE_DIR_*`; branch `feat/metaballs-and-cleanup` at `220678f`, GCC 12.2. `desktop-debug`: zero warnings under `AGNUS_WERROR`, **29/29**, `test_gles2` and `test_metaballs` asserting rather than skipping (10 and 6 assertions; `test_gles2` has since gained the `TriangleStream` cases and is 6 cases / 28 assertions at `5eea5c7`). `desktop-software`: configures with `skratch` and `metaballs` off, zero warnings, **27/27**, neither binary built. Relayed from the builder's task result; the suite counts agree with `tests/CMakeLists.txt`, but nothing was rebuilt when this row was written. Not run: `miyoomini`, GCC 8.3, real display, real audio device |
| `marchingcubes` tree, `desktop-debug`, `desktop-software` and `desktop-release` | 2026-11-30, out-of-tree builds under `$TMPDIR` with `CCACHE_DISABLE=1` and dependencies from `AGNUS_DEP_CACHE=$HOME/.cache/agnus-deps`; branch `feat/metaballs-and-cleanup` at `83d4efc`, GCC 12.2. `desktop-debug`: all targets, zero warnings and zero errors under `AGNUS_WERROR`, **30/30**, `test_marchingcubes` 21 s (relayed; final-gate-2 saw 31 s at `5eea5c7`, so about 20-30 s at `-O0` depending on load). `desktop-software`: configures with `skratch`, `metaballs` and `marchingcubes` all off, builds with zero warnings, no `marchingcubes` binary, **27/27**. `desktop-release` (a RelWithDebInfo preset): built `marchingcubes` and `test_marchingcubes`, which passed 11/11 in 5.7 s, the figure the cost numbers above come from. The three GL cases ran for real and printed no `SKIPPED`. Relayed from the builder's task result; the suite counts agree with `tests/CMakeLists.txt` (27 unconditional `agnus_add_test` calls plus `test_gles2`, `test_metaballs` and `test_marchingcubes`), but nothing was rebuilt when this row was written. Not run: `miyoomini`, `rk3326`, `h700`, `steam`, GCC 8.3, a real display, a real audio device |
| `scripts/h700-docker.sh`, three operator runs | 2026-12-30, in the image (Debian 11, GCC 10.2.1): run 1 `cmd-20261230T191916Z-1bb290c75d4f` exit 128 (git and the linked worktree, fixed by `a36c2a1`), run 2 `cmd-20261230T213248Z-e238a7a5ab13` exit 1 (674 of 675 steps, `tests/test_json.cc` ×3 `-Werror=unused-result`, D46, fixed by `038d5f4`), run 3 `cmd-20261230T215317Z-a581cb18fc00` exit 0 in 59.8 s on `038d5f4`: 0 warnings, `ctest` 33/33 under qemu with Debian 11's arm64 libc, zip sha256 `3fcf950c...4f168` for that run (per run: the fourth gives a different one, below). Relayed from the command records; run 3 read against its log |
| `h700` compile-check and the `h700` work, `desktop-software` and `desktop-debug` baselines | 2026-12-30, on `feat/h700-handheld` from `69cc1a6`, builds in `$TMPDIR` because `build/` was a sandbox placeholder, dependencies from `~/.cache/agnus-deps`, GCC 12.2 (Debian 12). Survey, unmodified tree: `h700` 674 steps zero warnings, `ctest` under qemu 30/30; `desktop-software` 660 steps, 27/27; `desktop-debug` 693 steps, 30/30. With the branch's changes, from the builders' own runs: `desktop-software` 28/28, `desktop-debug` 31/31, `h700` 31/31, all zero warnings; the sysroot-mode build and ctest against stand-ins 32/33 (`glibc_floor` failing as intended on glibc 2.36, `glibc_floor_script` passing) and, from the launcher task, `scripts/test-portmaster-launcher.sh` for four launchers. All relayed from the task results on the h700 board, none re-run when this row was written. **Not run:** `miyoomini` (no GCC 8.3 container offline), `rk3326`, `steam`, `desktop-release`, the h700 image and everything in it (bullseye's GCC 10, the glibc 2.31 link), anything on a device. The full gate on the final tip is the next two rows |
| Final gate, operator command `cmd-20270101T150443Z-98fd45d521aa`, 2027-01-01, tip `2c15cf2` (docs-only over `038d5f4`) | Line 1, `scripts/h700-docker.sh` in the image (GCC 10.2.1): `h700 exit: 0`; ninja had no work to do, so nothing compiled; `ctest` 33/33 under qemu, `glibc_floor` and `glibc_floor_script` among them; highest `GLIBC_` 2.29 (`sprites` 2.17); zip sha256 `0408d64c8c13d041b36b5b6717bc3ef9cfbd71b778cbe3bc01271d93f54ec396`. Run 3's zip, from identical binaries, was `3fcf950c...4f168`: **the hash is per run**, entry mtimes being the likely but unestablished cause. Line 2, the `miyoomini` GCC 8.3.0 build in the `agnus-miyoomini` image, caller's uid, host `qemu-arm-static` mounted: `miyoomini exit: 0`, 562 steps under `-Werror`, 0 warnings, `ctest` 28/28 under qemu with `SDL_RENDER_DRIVER=software`, 3.15 s. **Basis for "zero GCC 10 warnings":** run 2 compiled 674 of 675 steps with only the three `test_json` errors as diagnostics (a reviewer read run 2's full log), run 3 recompiled `test_json` with 0 warnings, and this run compiled nothing. Relayed from the command record for the `exit:` lines; counts read against the log copies in `.cache/lead-notes/` |
| Sandbox gate `h700-final-gate-2` (a non-writer, on `2c15cf2`), GCC 12 | `desktop-software` 28/28, `desktop-debug` 31/31, `h700` compile-check 31/31 under qemu and `rk3326` 31/31 under qemu, all with 0 warnings. `h700-sysroot` on the host stops at the compiler guard. The survey test passes under `sh`, `dash`, `bash` and busybox; the launcher tests 16/16; `shellcheck` and `bash -n` clean. The shippable zip carries its licences and credits, has no home paths, and its executables are PIE with no `BIND_NOW`. `agnus-probe`, `coppers`, `sprites` and `orchard` from the shippable bundle load and run under qemu **against the host's glibc 2.36, so this proves nothing about 2.31**. 732 links checked, none broken. Relayed from the task result on the board; not re-run when this row was written |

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
./build/desktop-debug/bin/agnus-probe        # what does this machine offer?
```

**Verified working on the dev box.** The probe asks for an ES 2.0 profile and Mesa
returns a real one — `OpenGL ES 3.2 Mesa 22.3.6`, GLSL ES 3.20, max texture 16384 —
which is what makes GLES2 developable natively rather than only on a device. It
also reports a default-profile context separately, so a driver that offers desktop
GL but no ES profile is visible rather than silently absent.

No GL library is linked anywhere in the tree. `engine/gfx/gles2/api.cc` resolves every
entry point through `SDL_GL_GetProcAddress`, and `agnus-probe` does the same for
the two it reports with. Three reasons, in
[engine/gfx/include/agnus/gfx/gles2/api.hpp](../engine/gfx/include/agnus/gfx/gles2/api.hpp); the decisive one is that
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

- **Its assets resolve through `rig::asset_path()`**: `$AGNUS_DATA_DIR`, then
  `data/` beside the executable, then `data/` under the working directory. From
  a build tree that last one is what finds `Speedy.fon` and `ico.obj`, so run it
  from the repo root or set `AGNUS_DATA_DIR`.
- **It is fullscreen at the panel's native mode**, via
  `SDL_WINDOW_FULLSCREEN_DESKTOP`, with the cursor hidden.
- **The log is not in the working directory.** It goes to
  `SDL_GetPrefPath("agnus", "skratch")` — on Linux
  `~/.local/share/agnus/skratch/skratch.log`. A silent instant exit means *read
  that file*. It used to be `runlog.txt` beside the binary, which fails silently on
  a read-only mount.

**Controls** (from `demos/visuals/skratch/input.cc`):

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
[demos/visuals/metaballs/README.md](../demos/visuals/metaballs/README.md). `--screenshot` needs a GL context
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
[demos/visuals/marchingcubes/README.md](../demos/visuals/marchingcubes/README.md). `--screenshot` needs a GL
context but not a display, as for `metaballs`. Use a `desktop-release` build to
judge speed: an unoptimised `desktop-debug` build spent 18 to 31 ms a frame in
extraction (relayed from the builder). The music is the same
`data/emerald-droplets.xm`, with the same credit to malmen on screen, in the
window title and in the log for as long as it plays; `--mute` plays nothing and so
shows none. The log goes to `rig::pref_path("marchingcubes")`.

### Still not run

- **`steam`** — needs the sniper container.
- **`desktop-release`** — no run recorded.
- **Any Mali handheld** (`rk3326`, `h700`) — cross-build and qemu only, so the
  accelerated `opengles2` render driver and `gfx::gles2` have never run on a
  device. `rk3326` has had no shippable build. `rk3326`'s sysroot mode has not been configured since
  the shared sysroot branch changed. For `h700` the shippable build
  (`h700-sysroot`, bullseye's GCC 10 against the glibc 2.31 libraries, in the
  `devices/docker/h700.Dockerfile` container) **has run in the image**: the operator's
  third run of `scripts/h700-docker.sh` (2026-12-30, exit 0) built it with
  bullseye's GCC 10.2.1, passed `ctest` 33/33 under qemu with Debian 11's arm64
  libc, measured the highest `GLIBC_` at 2.29 and wrote the zip
  ([Anbernic H700](#anbernic-h700)). What has not run: anything on a device, the
  wrapper's Ctrl-C through a real Docker CLI, and the survey against the shippable
  bundle. `miyoomini` has since run (2027-01-01, below). The PortMaster bundle has never been on a
  card, and no pad has been enumerated, so every entry in the `h700` mapping
  table, which is empty, is device-gated: [H700.md](H700.md).
- **Whether the `imKStoUCS` and `tinfl` objects survive linking** (`nm` on the
  h700 image's build, which the operator's runs left in `.cache/h700-docker/build`, [Anbernic H700](#anbernic-h700) step 5): their licence notices
  are carried either way, so this is pending verification, not a device question.
- **The Miyoo Mini Flip** (752×560).
- **`metaballs` anywhere but SDL's `offscreen` driver and the `dummy` audio
  driver**: not on a real display, not through a real audio device, not under
  GCC 8.3, and its `miyoomini` skip seen only as a status line.
- **`marchingcubes`, on the same terms as `metaballs`**: offscreen and `dummy`
  audio only, no GPU frame rate, not under GCC 8.3, and `miyoomini`, `rk3326`,
  `h700` and `steam` not configured with it present.
- **On the Miyoo Mini:** `sprites`, `agnus-probe`, the `sprites --tilemap` sweep,
  `orchard` on the `Miyoo Mini` render driver, and five of the seven added pad
  bindings.
- **The GCC 8.3 suite on `master` as merged.** On 2027-01-01 the `miyoomini`
  preset built clean under GCC 8.3.0 (562 steps, `-Werror`, 0 warnings) and
  passed `ctest` 28/28 under qemu with `SDL_RENDER_DRIVER=software`, at `2c15cf2`
  on `feat/h700-handheld` (`69cc1a6` plus that branch). That is not `master`
  itself, and it is not a device: a build of `master` under GCC 8.3 has not run, and
  the 2026-10-09 mirroring work has not run on a device.

## See also

- [TARGETS.md](TARGETS.md) — device matrix, graphics backends, dependency pins
- [../README.md](../README.md) — project overview
