# Anbernic H700: back in the build scope

**Status:** `in-progress` — the scope, the build route, the Docker image and
its wrapper script, the `h700-sysroot` CMake mode, the PortMaster bundle with its
survey launcher, the GUID-keyed mapping mechanism and the device checklist are
written and tested as far as [Tasks](#tasks) says. **The operator ran
`scripts/h700-docker.sh` three times on 2026-12-30, and the third exited 0**
([the three runs](#the-operators-three-docker-runs-2026-12-30)): the shippable
build, `ctest` 33/33 and the bundle were built and run **in the image, under qemu
with Debian 11's arm64 libc**. **The final gate on 2027-01-01**
([below](#the-final-gate-2027-01-01)) ran it again on `2c15cf2` (exit 0, nothing
recompiled, 33/33) and **built and tested `miyoomini` under GCC 8.3 (28/28 under
qemu, 0 warnings)**; its zip's hash differs from run 3's, so **the hash is per
run**. The firmware question is **answered**: stock first
([decision 3](#3-which-firmware-is-validated-first-stock-answered)). **Waiting
on the operator now:** the device run. **Nothing here has run on an H700 device.**
Revised 2026-12-30: the route moved from a custom sysroot downloader to a Docker
container ([decision 1](#1-a-bullseye-sysroot-and-bullseyes-gcc-10-cross-compiler-set-the-glibc-floor-at-231)).
**Written:** 2026-12-29

Branch `feat/h700-handheld`, cut from `master` at `69cc1a6`.

## Why

The operator asked on 2026-12-30 (in the coordinator's conversation) for "any
work in example-project for building for Anbernic (h700) targets. That would be
for the handheld ready demos like coppers, orchard and the like." That reverses
the 2026-10-16 narrowing recorded in
[TARGETS.md § Validation scope](../../docs/TARGETS.md#validation-scope-desktop-and-miyoomini)
for `h700`. It does **not** reverse it for `rk3326`, which stays as it was.

Related snapshots: [target-validation](../2026-07-25-target-validation/),
[rig-device-bindings](../2026-09-01-rig-device-bindings/) (the GUID-keyed
mapping route, which serves only `rk3326` and `h700`),
[packaging-distribution](../2026-07-25-packaging-distribution/). The bundle's own
decisions and open items are in [packaging.md](packaging.md); the operator's
device checklist is [docs/H700.md](../../docs/H700.md).

## Decisions

Each decision is settled here because it is how to do already-approved work and
can be undone. A reader who disagrees should argue with the reasoning given.

### 1. A bullseye sysroot and bullseye's GCC 10 cross compiler set the glibc floor at 2.31

**Revised 2026-12-30, twice.** First the compiler went from the host's GCC 12 to
bullseye's GCC 10 (below). Then the way both halves are obtained went from a
custom downloader to a Docker container: the operator refused the downloader and
chose Docker (decision `dq-34cdbe5e32e4`, raised in the coordinator's session and
relayed here, not seen), and the repository already uses Docker for `miyoomini`.
The compiler and the floor did not change; where they come from did.

Debian 12's cross GCC links against glibc 2.36
([TARGETS.md § 2](../../docs/TARGETS.md)), so its output is compile-check only.
The shippable build takes **both halves from Debian 11 (bullseye)** inside a
container, [docker/h700.Dockerfile](../../docker/h700.Dockerfile): bullseye's own
**GCC 10 aarch64 cross toolchain** and the arm64 libraries (glibc, kernel headers,
the headers and `.pc` files of the libraries SDL2 loads at run time), all
installed by apt from **one pinned `snapshot.debian.org` state**
(`20240915T000000Z`, the `bullseye`, `bullseye-updates` and `bullseye-security`
suites) on a dated base image (`debian:bullseye-20240904`) pinned by digest. The "sysroot" is the
container's own root (`WREEL_SYSROOT=/`): the arm64 `-dev` packages are installed
beside the amd64 ones by Debian multiarch. `scripts/h700-docker.sh` builds the
image and runs the `h700-sysroot` preset in it as the operator's own uid.
Programs link `-static-libstdc++ -static-libgcc` as before, against the GCC 10
runtime that was itself built against glibc 2.31. The pins and the rejected
alternatives are in [TARGETS.md § 2a](../../docs/TARGETS.md#2a-the-h700-route-a-glibc-231-sysroot-and-an-sdl2-that-brings-its-own-backends).

The glibc figures for each firmware come from web research on 2026-12-29. They
are **relayed and unverified on a device**:

| Firmware | Userland | glibc | SDL2 | Video path |
|---|---|---|---|---|
| Stock Anbernic | aarch64 from V1.1.4-240626 (Plus, 2024, H), V1.0.5-240625 (SP), V1.0.5-240729 (RG28XX), not researched for the RG40XX; older firmware versions 32-bit | at least 2.35 either way: Ubuntu 22.04 on V1.1.4 (S, one third-party note) / Debian bookworm on V1.2.4 (Grout pull request), unverified | 2.0.12 (S, same note) / 2.28.5 (Grout pull request, run on V1.2.4) | vendor 4.9 kernel, Mali blob, fbdev |
| muOS (Supernova 2612) | aarch64 | not found | not found | `mali` fbdev SDL driver; KMSDRM "not available" |
| Knulli | aarch64 | ~2.43 (buildroot HEAD; release pin unverified) | 2.32.10 with `--enable-video-mali` | Mali fbdev |
| ROCKNIX (`next`) | aarch64 | 2.44 | 2.32.10, KMSDRM + Wayland | mainline, Panfrost or Mali, Wayland compositor |
| PortMaster (runtime layer) | — | documents 2.31 as the floor ports should target | per port | — |

2.31 sits below every figure found, and it is the floor PortMaster asks its
ports to target, which means the ecosystem already treats it as safe.

**Why bullseye and not a device image.** A device image is tied to one firmware
and one release, and it is fetched from wherever that firmware publishes. The
bullseye root is the same for every firmware. It comes from Debian's signed
archive at a dated snapshot, through apt, so the image can be rebuilt with the
same package versions; the cost is that the first build needs the network
(Docker Hub, `snapshot.debian.org`, github.com) where the earlier route's was
meant to be offline after one fetch.

**Why not Ubuntu 20.04.** It has the same glibc; nothing here needed a second
distribution.

**Why bullseye's GCC 10 and not the host's GCC 12.** This decision was first
the other way round (the host's GCC 12 against the bullseye sysroot, so that the
compile-check and shippable modes shared one compiler and `-Werror` meant the
same in both) and was reversed on 2026-12-30, on evidence the lead ran:
`aarch64-linux-gnu-nm` on Debian 12's GCC 12 cross runtime shows

- `libgcc_eh.a(unwind-dw2-fde-dip.o)`: `U _dl_find_object`, which is
  `GLIBC_2.35`;
- `libstdc++.a`: `U __libc_single_threaded` (in 29 members, `GLIBC_2.32`) and
  `U arc4random` (`GLIBC_2.36`).

`-static-libstdc++ -static-libgcc` takes those references into the program, so
the result needs a glibc newer than 2.31 and cannot meet the floor. A shim that
defines the symbols would not be safe for the unwinder one: a reviewer read in
GCC 12's `unwind-dw2-fde-dip.c` (GCC PR 104207 and 100140) that when
`_dl_find_object` fails, `_Unwind_Find_FDE` returns NULL with no
`dl_iterate_phdr` fallback, so a stub would make every `throw` end in
`std::terminate`, and this tree throws (`posix::wrap()`). That is read, not run;
nobody built the stub. Shims were rejected in any case, because they fix the
symptom and the unwinder one is delicate. GCC 10 is above the GCC 8.3 floor, so
C++17 is unaffected.

**The cost:** the compile-check presets and the shippable preset no longer share
a compiler, so a `-Werror` warning can differ between them, as it does for
`miyoomini`'s GCC 8.3, and the shippable build is what catches it. The compiler
route is now apt's `g++-aarch64-linux-gnu` from bullseye. **Bullseye's GCC 10.2.1
was installed and run by the operator's three Docker runs (2026-12-30)**, and the
cost was paid once: `tests/test_json.cc` failed under it with
`-Werror=unused-result` (D46, fixed by `038d5f4`).

A post-link check (`scripts/check-glibc-floor.sh`) still reads every shipped
ELF's version needs and fails above 2.31, so a symbol that gets through anyway
cannot pass unnoticed. It is wired in as the ctest test `glibc_floor` in sysroot
mode, not as a post-link step, so a build that has not run `ctest` has not run
it. It reads `readelf` under `LC_ALL=C` and exits 2 rather than reporting `ok`
when it could not read a binary's version needs.

**The decision is enforced by the configure, because the preset alone did not
carry it** (found by the second review, confirmed and fixed by the builder who
owns the files). `cmake --preset h700 -DWREEL_SYSROOT=<sysroot>` is labelled a
shippable build too, and with no prefix it found Debian's GCC 12 on `PATH`, labelled the zip
shippable, and would have built a bundle that does not load on glibc 2.31; only
the `glibc_floor` ctest, which `bundle-portmaster` does not depend on, would have
caught it. Now, on h700 only: whenever `WREEL_SYSROOT` is set
`WREEL_TOOLCHAIN_PREFIX` must be given and `<prefix>gcc` must exist (there is no
default; the image sets `WREEL_H700_TOOLCHAIN`); the prefix must be absolute (a relative one is looked up on `PATH`); and a
shippable h700 configure stops after `project()` if the C or C++ compiler is
version 11 or higher. **The `h700-sysroot` preset remains the documented route**;
the bare route works only with an absolute `-DWREEL_TOOLCHAIN_PREFIX=` too.
`rk3326` is unaffected. Run against failure paths and, for the positive path,
against a wrapper that makes the host's GCC 12 report 10.2.0 to CMake's
compiler-id probe; **bullseye's real GCC 10.2.1 then passed the guard** at the
configure of the operator's runs 2 and 3 (2026-12-30).

**`CLAUDE.md` hard constraint 2** said never to ship Debian's cross-GCC output
and that shippable binaries come from the device SDK containers. This route was
an exception to the first half, and the operator ratified a replacement text on
2027-01-01 (open question 11), which now says what this route does: the rule is
the glibc floor of the oldest firmware, and Debian **12's** cross-GCC is the
compile-check tool.
It ships **Debian 11's** cross-GCC output, from a container this repository
defines and not a device SDK container, checked by the `glibc_floor` test. The
old constraint's stated reason was that Debian 12's cross GCC links glibc 2.36,
so its binary would not load on a handheld. That reason was narrower than the
sentence (see open question 11): the real constraint is the glibc floor of the
oldest firmware targeted, as the ratified text now says, and here the compiler
is Debian 11's, its runtime was built against glibc 2.31, and the libraries are
glibc 2.31's, all pinned. Whether the result really asks for no more than 2.31
was measured by the operator's third run (2026-12-30): highest `GLIBC_2.29`.
The ratified text, and the proposal it came from, are in open question 11.

### 2. SDL2 stays the pinned 2.32.10, built shared and bundled, with backends loaded at run time

The sysroot provides glibc and headers only. SDL2 is built from the pinned
source with KMSDRM, EGL/GLES, ALSA, PulseAudio, udev and Wayland enabled. Each
backend is `dlopen`ed (SDL's `*_SHARED` options), so the binary loads with none
of them installed and uses whatever the firmware has.

**Shared, not static**, so that one binary serves both kinds of firmware:

- **BSP-kernel firmwares** (stock, muOS, Knulli): the video path is a Mali
  fbdev driver that exists only in those firmwares' patched SDL2. Upstream SDL2
  has no such driver, so a bundled upstream SDL2 would most likely find no
  video device there (relayed, not tried).
- **ROCKNIX**: a mainline kernel with KMSDRM and Wayland, where upstream SDL2
  should work (inferred, not tried).

The launch script therefore chooses which `libSDL2-2.0.so.0` the binary loads.
It defaults to the firmware's, and can be switched to the bundled copy in
`libs.aarch64/` with one variable. Which default is right per firmware is
device-gated and goes on the device checklist. `wreel-probe` already prints
SDL's compiled and linked versions, so the probe output shows which copy
actually loaded.

**The cost**: the binary and the statically linked SDL2_image, SDL2_ttf and
SDL2_mixer are compiled against 2.32 headers. On a firmware SDL2 older than
the newest function they call, the call fails to resolve. The input route is not
a contributor: **`rig` uses no SDL API newer than 2.0.x**. Every SDL symbol
`librig.a` references is documented as available since SDL 2.0.10 or earlier
(newest `SDL_LoadFile`, 2.0.10, and `SDL_GameControllerMappingForDeviceIndex`,
2.0.9), because a GUID's CRC and version are decoded locally (`rig::decode_guid`)
instead of with `SDL_GetJoystickGUIDInfo`, which is SDL 2.26 and was in the first
round of this code. That is by the `\since` tags of the 2.32.10 headers, **not**
by compiling against 2.0.x headers, which are not in the tree. Knulli and ROCKNIX
ship 2.32.10. Stock's SDL is reported as 2.0.12 (S, one secondary snippet) and as
2.28.5 (the Grout pull request, run on V1.2.4); the sources disagree and neither
is picked. With 2.28.5 every symbol resolves. With 2.0.12 the SVG loader that
`coppers`, `orchard`, `sprites` and `wreel-probe` link calls `SDL_roundf`, which
SDL2_image's own guard puts at 2.0.16 (TARGETS.md § 2a), so the trace is
predicted to show one `undefined symbol: SDL_roundf` line and the program to run
on (lazy binding), failing only if an SVG is decoded or under `LD_BIND_NOW=1`.
Only a Mali-patched SDL2 is reported to draw on the stock kernel, so there the
**firmware's** SDL is the only candidate: the bundled one has no fbdev driver.

*Revised 2026-12-30:* this paragraph first said the bundled SDL2 was stock's only
candidate. That was backwards: the bundled upstream SDL2 is the one with no Mali
fbdev driver, so it is the firmware's SDL that can draw, as
[TARGETS.md § 2a](../../docs/TARGETS.md) says. It also said stock's 2.0.12 was
"almost certainly too old" and that stock "may not be reachable by this route at
all". Both are withdrawn: the predicted effect of 2.0.12 is a trace line followed
by a normal run, stock's SDL is also reported at 2.28.5, and a launch path for
stock is now reported ([decision 3](#3-which-firmware-is-validated-first-stock-answered)),
untested on a device.

**Finding, not a change: what an SDL floor of 2.0.12 would take.** `gfx` needs
2.0.12 (`SDL_SetTextureScaleMode`). The lead's measurement (run, 2026-12-30, over
the gate's compile-check archives and objects) found exactly one shipped symbol
newer than that: `SDL_roundf`, from SDL2_image's `IMG_svg.c`. Setting
`SDL2IMAGE_SVG` to OFF in `cmake/Dependencies.cmake` would remove it, and
nothing in the tree loads an SVG. It matters only if a firmware's SDL is older
than 2.0.16 **and** that proves to be a problem in practice; with lazy binding it
is predicted not to be, so this waits for the survey. The engine and the build
are not changed here.

### 3. Which firmware is validated first: stock (answered)

*Revised 2026-12-30:* the question went to the operator through the coordinator
and is **answered**. Decision `dq-68a6097fa864` (raised in the coordinator's
session; relayed): asked whether to use Knulli on a spare card, the operator
answered, verbatim, "Stay on stock. We'll probe the failures and compatiblity".
It replaces this section's first text, which recorded the question as
unanswered.

- **Stock Anbernic firmware is the first device target.** The first run
  **measures**: what stock has and where each demo fails. It is not expected to
  make every demo work. The firmware is never modified; what the survey and the
  programs write lands in our own folders on the user partition, with the
  exceptions listed in
  [H700.md step 4](../../docs/H700.md#start-here-model-firmware-version-copy-survey-demos)
  (a launcher-error note beside the scripts or in `/tmp`; after a refused
  survey, the `Wreel-Probe` launcher's note in `/tmp` or in the folder the
  menu's `$0` pointed to, which can be outside `Roms/APPS`; a PortMaster
  install's own writes; and whatever the firmware's libraries write).
- **The launch path** (relayed from web research on 2026-12-30, untested on a
  device; about 85% for the RG35XX family and about 65% for the RG28XX): a `.sh`
  at the top level of `Roms/APPS/` on the TF1 card's FAT partition is listed
  under App Center > APPS and run as root; the payload goes in a sibling folder;
  stdout and stderr go to `/dev/null`. The bundle's `ports/` contents are
  copied into `Roms/APPS/`, and `0-WREEL-Survey.sh` is run first. Sources and
  the disagreement between them are in [H700.md](../../docs/H700.md#what-the-first-stock-run-measures).
- **Knulli and ROCKNIX, then muOS, stay documented as the fallback**, not the
  first route. Its install note is the second-card method: write the custom
  firmware to a second card so the stock firmware is never modified.
- **The build is still firmware-neutral:** one PortMaster-layout bundle, the
  firmware's SDL2 by default and the bundled one a one-line switch, and the
  [checklist](../../docs/H700.md) with a section per firmware.

### 4. Decisions the builders took inside the above (reversible)

Recorded where the next reader will meet them. Each can be undone by editing
the file named.

- **The image installs by apt, not from a hand-written closure.** The arm64 `-dev`
  set is named in the Dockerfile (`libdrm`, `libgbm`, `libegl`, `libgles`,
  `libasound2`, `libpulse`, `libudev`, `libwayland`, `libxkbcommon` and
  `libffi`, with `libc6` and `libc6-dev`), recommends are off, and apt adds each
  one's own dependencies, so the X11 development stacks stay out unless a named
  package pulls them in. Not read: the closure at the snapshot. The image's last
  step runs `pkg-config` over the SDL backends' libraries and fails the build if
  one does not answer (`libffi` is there for `wayland-client.pc`'s
  `Requires.private`).
- **The sysroot is `/`.** `WREEL_H700_SYSROOT=/` and
  `WREEL_H700_TOOLCHAIN=/usr/bin/aarch64-linux-gnu-` are set by the image. With
  `/`, `pkg-config` prints no prefix and drops `-L` for a directory it thinks is a
  system one, so the configure's confinement check (`Dependencies.cmake`) asks
  instead that `libdrm`'s `libdir` be `/usr/lib/aarch64-linux-gnu` and that the
  `-I` and `-L` flags sit under `/usr/` and that directory. `find_*` stays
  `ONLY`, which confines nothing by path for `/`; what keeps the amd64 libraries
  out is the aarch64 `CMAKE_LIBRARY_ARCHITECTURE`. qemu runs with `-L /`, since
  `libc6:arm64` puts the loader at `/lib/ld-linux-aarch64.so.1`. Run on the host
  as a stand-in; not in the image.
- **CMake 3.31.6 and patchelf 0.19.1 are release binaries checked with SHA-256;
  Ninja is bullseye's 1.10.1 from apt**, because ninja publishes no checksum
  (patchelf's is the digest GitHub's API records, relayed).
- **Debian 11's git 2.30.2 cannot read `GIT_CONFIG_COUNT`** (git 2.31), which
  `cmake/Dependencies.cmake` uses to redirect FetchContent to the read-only
  cache, **and refuses the file transport for submodules** (Debian's
  CVE-2022-39253 backport, `1:2.30.2-1+deb11u1`: `protocol.file.allow` defaults to
  `user`, and `git submodule` runs with `GIT_PROTOCOL_FROM_USER=0`), which FreeType
  and libxmp, both submodules cloned from `file:///cache`, need. The wrapper's
  container script writes `url.insteadOf`, `protocol.file.allow always` and
  `safe.directory '*'` into the container's global git config (`HOME=/tmp`)
  when the cache is mounted. Untested under git 2.30.
- **The base image is the dated tag `debian:bullseye-20240904`, not `bullseye`,
  and apt sees all three suites** (`bullseye`, `bullseye-updates`,
  `bullseye-security`) at `20240915T000000Z`. The moving tag is rebuilt with each
  security update and by 2026 holds package versions newer than the snapshot
  (perl-base, libc6:amd64), which apt will not downgrade to match. Found by a
  non-writer's review, by reading; the tag's digest was re-read raw from Docker
  Hub. Reversible: move all three snapshots to a date at or after a newer base.
- **The wrapper passes `-DWREEL_TARGET_FIRMWARE=portmaster`** to the
  `h700-sysroot` configure: the preset does not set it, and without it there is
  no `bundle-portmaster` target. Found by running the container script's steps on
  the compile-check tree. Reversible: set it in the preset instead.
- **The container runs as the host uid and gid, with `HOME=/tmp`**, the cache
  mounted read-only and `.cache/h700-docker/` created beforehand, so nothing in
  the worktree is root-owned. No ccache in the image.
- **Retired:** `scripts/h700-sysroot-fetch.sh`, `scripts/h700-sysroot.sh`, the two
  package lists and `scripts/test-h700-sysroot.sh` (the 124-check suite), and the
  locks that were never written. Their tests ran against fixtures, never real
  bullseye content.
- **`WREEL_H700_TOOLCHAIN` is a full compiler prefix** (an **absolute** path
  ending in `aarch64-linux-gnu-`; a relative one is a configure error), unlike `WREEL_H700_SYSROOT`, which is a directory. It
  matches `WREEL_TOOLCHAIN_PREFIX`; neither has a default outside the image. Reversible, in `CMakePresets.json` and
  `cmake/toolchains/h700.cmake`.
- **Sysroot mode carries `WREEL_SYSROOT` and `WREEL_TOOLCHAIN_PREFIX` into every
  `try_compile`** (`CMAKE_TRY_COMPILE_PLATFORM_VARIABLES`): CMake re-reads the
  toolchain file for each one without the cache, and before this the re-read took
  the compile-check branch. Shown against a stand-in toolchain: 236 re-reads all
  saw both values and every `try_compile` used the prefixed compiler with
  `--sysroot`. Compile-check mode is unchanged.
- **The configure also requires each `*_DYNAMIC` define in SDL's generated
  config to be a versioned soname** (`lib...so.N`): a bare `libasound.so` would
  load on a build host and fail on a firmware that only has `libasound.so.2`.
- **In sysroot mode SDL2 is configured with an explicit feature set**:
  KMSDRM, Wayland, ALSA, PulseAudio, libudev and OpenGL ES on and `dlopen`ed;
  X11, desktop OpenGL, JACK, sndio, PipeWire, ESD, aRts, NAS, D-Bus, IBus,
  libdecor and libsamplerate forced off. **PipeWire is off only because it was
  not on the requested list**; ROCKNIX may want it, and it needs
  `libpipewire-dev` in the image. Undo in `cmake/Dependencies.cmake`.
- **The PortMaster layout is the one bundle format**, with `orchard` not
  defaulting to `--software` ([packaging.md](packaging.md)).
- **`rig` applies a bundle's `gamecontrollerdb.txt` by its own parsing**, not
  with `SDL_GameControllerAddMappingsFromFile`, because SDL's call would
  overwrite `SDL_GAMECONTROLLERCONFIG_FILE` at the same priority and so break
  "the field override wins".
- **`rig` offers a `gamecontrollerdb.txt` line that has no `platform:` field**,
  although SDL's own file loader drops such a line. The lead decided this on
  2026-12-30 because `rig`'s interface (`include/rig/mappings.hpp`) always
  allowed it. A line with a `platform:` that is not this platform is skipped, as
  SDL does. Reversible in `rig/mappings.cc`.
- **`rig` chooses among lines for one pad as SDL does, and derives the route
  label from SDL's mapping** (second review, confirmed by the fixer). Lines of one
  source are first reduced to what SDL would hold (the later of the same GUID and
  CRC replaces the earlier, except SDL's own quirk when a CRC-less line for that
  GUID comes first) and then offered CRC-bearing first and exact version first;
  each replacement or shadowing is logged. The label comes from
  `SDL_GameControllerMappingForDeviceIndex` with its GUID and `crc:` dropped,
  compared with the hint's lines. Checked differentially against real SDL 2.32.10
  in 8 orderings of duplicate lines on a virtual joystick. Not modelled: lines SDL
  declines for a `hint:` field, and entries already in SDL's database.
- **`rig::Pad` applies mappings on every construction**, not once per process,
  because SDL frees the mappings it was given when the joystick subsystem quits.
  `rig::optional_asset_path()` is the new lookup for a file that may be absent
  (the bundle's `gamecontrollerdb.txt`): it resolves the same root as
  `rig::asset_path()` without the "falling back to ./data/" warning. Every
  PortMaster program folder now ships a `data/` directory, an empty one for the
  probe.
- **The launcher does not forward its own arguments** and logs
  `arguments received (N, ignored): ...`. No firmware source was found that
  passes arguments to a port script (the Batocera and muOS sources tried
  returned 404, so the absence is not proof), and a demo exits 2 on an argument
  it does not know, so forwarding what a frontend might pass would stop every
  demo. The program's arguments come from `<NAME>_ARGS` in `local.env`.
- **The launcher takes PortMaster's controller database as a path, not as
  text**: `SDL_GAMECONTROLLERCONFIG_FILE`, which `control.txt` exports, not
  `sdl_controllerconfig` (the whole database, which can pass the 128 KiB limit on
  one environment string, make `execve` fail, and would outrank the bundle's
  file). `local.env` is read with carriage returns stripped (from a temporary
  copy, `local.env` itself is not touched) and so is a UTF-8 byte order mark, and
  an early failure (no folder, no `log.txt` possible) writes
  `<folder>-launcher-error.txt` beside the script, else in `/tmp`. **The next
  launch that reaches `log.txt` removes the note beside the script** and logs it;
  the `/tmp` copy is left (it is gone at reboot).
- **The loader trace in `log.txt` runs with `LD_BIND_NOW=1 LD_WARN=1`**, which
  is what `ldd -r` sets, so an unresolvable symbol prints `undefined symbol:
  NAME` (the library resolution section, capped at 60 lines). That is how a
  firmware SDL2 older than 2.32 shows up in the log. Tried under glibc 2.36 and
  qemu only: a different loader may ignore `LD_WARN` and print the library list
  alone.
- **`wreel-probe` now rejects unknown arguments** (exit 2); it ignored them.

## Survey

### Compile-check build at `69cc1a6` (run, 2026-12-29)

- `h700`, Debian 12 cross GCC 12, offline through `WREEL_DEP_CACHE`:
  - configures and builds every target (six demos, two tools, 30 tests) with
    zero warnings under `WREEL_WERROR`;
  - `ctest` under `qemu-aarch64-static` passed 30/30;
  - the binaries need `GLIBC_2.36`, as documented, so none of them is
    shippable.
- **The compile-check SDL2's feature set says nothing about a shippable one.**
  Host x86 `pkg-config` puts `-isystem /usr/include` into the aarch64 SDL
  configure. KMSDRM came out ON from host headers, while ALSA and libudev came
  out OFF because the arm64 libraries are absent. Decision 2's sysroot build
  must check SDL's configure summary rather than trust "it built".
- **qemu smoke runs** (`SDL_VIDEODRIVER=dummy`, `SDL_AUDIODRIVER=dummy`,
  `WREEL_DATA_DIR` set; without it the demos cannot find `data/` from a build
  tree):
  - `coppers`, `orchard` and `sprites` ran end to end at ~60 fps and wrote
    screenshots;
  - `wreel-diag`'s render checks passed;
  - `wreel-probe` reported, with its GL section failing on the dummy driver;
  - `metaballs`, `marchingcubes` and `skratch` cannot start under qemu: the
    Debian arm64 root has no EGL or GLES. Their only evidence is that they
    build and link.
- Baselines at `69cc1a6`: `desktop-software` 27/27, `desktop-debug` 30/30,
  zero warnings.
- `miyoomini` cannot be built in this session: the GCC 8.3 toolchain is
  container-only, and docker is out of reach. Without it the preset falls back
  to Debian's armhf GCC and fails inside the vendored SDL2 (`mi_sys.h`, and
  `SDL_ibus.c` from the same host-header leak). That is the expected failure
  without the container, not a regression. (That was 2026-12-29, at
  `69cc1a6`. The operator's final gate built it in the container on 2027-01-01:
  [the final gate](#the-final-gate-2027-01-01).)

### Demos (read)

Nothing in the tree gates a demo off for handhelds. Only the gles2 demos are
gated, and only on targets without a GPU, so all eight targets build for
`h700`. Both renderers size themselves from `SDL_WINDOW_FULLSCREEN_DESKTOP`, so
nothing assumes 640×480 beyond the requested window size.

| Demo | Status for h700 | What is missing |
|---|---|---|
| `coppers` | ready | **a device**: the shippable build and bundle exist since 2026-12-30 (built and `ctest`ed in the image under qemu), never on a card |
| `orchard` | ready | same; malmen's credit is in the bundle |
| `sprites` | ready | same |
| `wreel-probe` | ready | same; it is the device report |
| `wreel-diag` | nearly | its checks were written around the Miyoo fbdev path, and on Mali they mean less |
| `metaballs`, `marchingcubes` | nearly | no `WREEL_BUNDLE_ASSETS` list; the gles2 path has never run on a device |
| `skratch` | desktop-shaped | its input is its own raw-joystick code, not `rig::Pad` |

## What the input work found

Read from SDL 2.32.10's source in the offline cache (tag `release-2.32.10`,
`src/joystick/linux/SDL_sysjoystick.c`, `src/joystick/SDL_gamecontroller.c`,
`src/core/linux/SDL_evdev_capabilities.c`), not exercised on any real pad.

- **SDL does create an automatic GameController mapping for an evdev device,
  but only if the device reports `BTN_GAMEPAD` (`BTN_SOUTH`, 0x130).**
  `LINUX_JoystickGetGamepadMapping` returns false without it ("Not a gamepad
  according to the specs"); past that gate it maps from the device's own key
  codes, and the result is installed at the `DEFAULT` priority, so
  `SDL_IsGameController` becomes true. **An H700 pad whose driver reports
  `BTN_SOUTH` needs no mapping entry at all**; the device check is "does
  `SDL_IsGameController` return true, and do the buttons land right".
- **Upstream of that, a node is a joystick only if** SDL's fallback enumeration
  sees `ABS_X` and `ABS_Y` plus a button or a further axis. A `gpio-keys`-only
  node, which is what the mainline device tree is reported to use for the H700's
  buttons, is not one: its buttons would arrive as keyboard events, no GUID
  mapping applies, and the fix would be new `from_key` rows in `rig/input.cc`
  (new behaviour, not written). With udev enumeration the class comes from
  `ID_INPUT_JOYSTICK` instead; which one the shipped H700 SDL2 uses is not
  established. `wreel-probe --input` prints key events too, so one device run
  answers it.
- **Precedence**, as in
  [rig-device-bindings](../2026-09-01-rig-device-bindings/) (with the correction
  below): only the `SDL_GAMECONTROLLERCONFIG` text is `USER` priority. `SDL_GAMECONTROLLERCONFIG_FILE`
  is loaded by `SDL_GameControllerAddMappingsFromFile`, so it is at `API`
  priority, the same as `rig`'s bundle file and table (both added with
  `SDL_GameControllerAddMapping`), over the built-in database and the automatic
  mapping. So **a pad that PortMaster's `/tmp/gamecontrollerdb.txt` covers is
  already a controller when `rig` runs, and the bundle's
  `data/gamecontrollerdb.txt` cannot override it**; `SDL_GAMECONTROLLERCONFIG="<line>"`
  in `local.env` can, **but only with the GUID exactly as `wreel-probe` prints
  it, CRC included.** Priority is not all SDL looks at: a mapping whose `crc:`
  matches the device is returned at once, a CRC-less one is only the fallback,
  and a CRC-less `USER` line does not overwrite a CRC-bearing `API` line
  (`SDL_PrivateMatchControllerMappingForGUID`, `SDL_PrivateAddMappingForGUID`;
  read, and shown differentially against SDL's virtual joystick). So a CRC-less
  override loses to a CRC-bearing line in PortMaster's file, whatever the
  priority; the launcher's log line and the docs were wrong about this ("takes
  priority over any file") and now say "over a file line with the same GUID, CRC
  included". Whether PortMaster's lines carry CRCs is open
  ([H700.md § 8](../../docs/H700.md#8-the-device-gated-questions), question 28).
  Read from `SDL_gamecontroller.c` by two builders and re-read by the reviewer.
- **Matching** is SDL's, as the review found it needed to be (read, then run
  against SDL's virtual joystick). A GUID that carries a name CRC, or a `crc:`
  field, matches only a device whose name has that CRC; the version is compared
  first and then ignored when vendor and product are non-zero. An earlier version
  of this section said SDL ignores the CRC and `rig` did the same; both were
  wrong. Candidates are offered until `SDL_IsGameController` is true. Lines whose
  `platform:` names another platform are skipped; **a line with no `platform:`
  is kept and offered** (decision 4). The probe's stub line carries the CRC, so a
  line built from it fits only the firmware that printed it unless bytes 2-3 of
  the GUID (hex characters 5-8) are zeroed. That is for a bundle or table line; a
  `SDL_GAMECONTROLLERCONFIG` override must keep them (see Precedence above).
- **No licence-compatible public source for any H700 mapping was found**
  (relayed: SDL_GameControllerDB is zlib, and has no H700 entry), so the table
  ships empty and no entry is marked confirmed. "H700 Gamepad" on ROCKNIX and
  "Deeplay-keys" on Knulli are relayed names, unverified.

## Tasks

Taken from the session board at hand-over. **Basis** is how the account was
established: *run* means the builder executed it and reported the output.

| Task | State | Basis | What it established, and what it did not |
|---|---|---|---|
| Survey: configure and build every target with `h700` in compile-check mode | done | run | clean: 674 steps, zero warnings, 30/30 under qemu; the compile-check SDL feature set is unrepresentative (host-header leak, D36); GL demos cannot start under qemu; `miyoomini` not buildable offline |
| Custom sysroot downloader: `h700-sysroot-fetch.sh`, `h700-sysroot.sh` (`assemble`, `resolve`), two package lists, a 124-check fixture suite, with fetch fixes and the toolchain fetch | **retired 2026-12-30**, scripts removed | run, against a fixture | the operator refused the downloader and chose Docker (decision 1). Its tests ran against fixtures, never against real bullseye content, and nothing it fetched or assembled was ever run. The one finding that outlives it: the `Architecture: all` duplicate stanza (D37) was a fixture blind spot, kept in `defects.md` as a record |
| Shippable CMake: sysroot-correct toolchain, SDL2 shared with `dlopen`ed backends, `h700-sysroot` preset, `glibc_floor` | done, against a stand-in, **then in the image (2026-12-30)** | run | mechanics proven on Debian 12's glibc 2.36 laid out as a bullseye root; compile-check configuration unchanged (SDL summary byte-identical). The sysroot branch of `aarch64-handheld.cmake` is shared with `rk3326` and changed (below). **The operator's runs 2 and 3 then configured, built and tested it against the real bullseye root** (`ctest` 33/33, including `glibc_floor`) |
| Packaging: PortMaster-layout bundle with launchers, licences and credits | done | run | built and launched under qemu in compile-check mode; the Onion bundle is byte-identical in its generated files and was not built; never on a card |
| Input: GUID-keyed mapping route and `wreel-probe --input` | done | run (virtual joystick), read (SDL source) | mechanism and tests on desktop and under qemu; the `h700` table is empty; see above |
| Docs (this and `docs/H700.md`), first pass | done | read | records the above |
| Review by a non-writer of the whole diff | done | read | nothing was executed by the reviewer. Its findings, each confirmed by the fixing builder before it was changed: the launcher passed no controller mapping on any firmware with upstream PortMaster while logging that it had, and the docs said so; the SDL `yuv2rgb` BSD-3 notice was missing from every bundle; rig's matching was not SDL's; `check-glibc-floor.sh` could pass a binary it had not read under a translated locale; `try_compile` did not see the toolchain prefix; the docs' false claims (rk3326, the CRC, probe strings) |
| Review fixes: launcher, licences | done | run | `SDL_GAMECONTROLLERCONFIG_FILE` handed back as a path with a truthful log line for every outcome; `log.txt` fallbacks and `<folder>-launcher-error.txt`; CRLF `local.env`; the trace's `LD_BIND_NOW=1 LD_WARN=1`; yuv2rgb, libxmp's prowizard and the 16 wayland-protocols notices staged and a configure-time sweep that fails on any unstaged licence file in a compiled tree. `scripts/test-portmaster-launcher.sh` (not in ctest; run by hand against a generated launcher) passed for the four launchers under `dash` and `bash`. A bash stand-in for `control.txt`, modelled on upstream main read through WebFetch; **no real PortMaster** |
| Review fixes: rig mappings | done | run (virtual joystick) | SDL-exact matching, keep offering, platform filter, route labels, BOM and indentation, `optional_asset_path()`, apply on every `Pad`; `tests/test_rig_mappings.cc` 20 cases. `desktop-software` 28/28, `desktop-debug` 31/31, `h700` 31/31 under qemu, zero warnings. **`miyoomini` never built with it (GCC 8.3 not available offline)** |
| Review fixes: glibc check, toolchain wiring | done | run, against a stand-in | `check-glibc-floor.sh` exits 2 when `libc.so.6` is needed but no `GLIBC_` version was parsed, and runs under `LC_ALL=C`; `scripts/test-check-glibc-floor.sh` (10 cases; ctest `glibc_floor_script`, sysroot builds only) fails 8 of 10 against the previous script; `WREEL_TOOLCHAIN_PREFIX` wired and carried into `try_compile`; soname check. The default toolchain path was proven by its error message, not by a configure that found a compiler there |
| Docs follow-up (first pass after the review) | done | read, relayed | the compiler decision, the review's docs findings, the final launcher, rig and check behaviour, the fetch state |
| Second review of the three review-fix tasks | done | read | nothing was executed by the reviewer. Nine findings, each confirmed by the fixer before it was changed: three compiled-in notices not carried (SDL `imKStoUCS`, libxmp `miniz_tinfl`, SDL2_image GIF) and a sweep that could not see them and could pass vacuously; rig calling an SDL 2.26 function; a shippable h700 configure that could use host GCC 12; rig choosing among duplicate lines differently from SDL; the override-priority claim and the route label; a stale launcher error note; a BOM in `local.env`; a sweep regex applied to absolute paths; a false hidapi exemption reason. The reviewer built and ran nothing |
| Re-review fixes: licences, launcher | done | run | the three notices and four more that a new source-phrase sweep found, staged (excerpts, and libxmp's `docs/CREDITS` whole); GIF kept on; both sweeps filter on relative paths and fail when they check nothing; hidapi taken under its BSD text; launcher: stale note removed, BOM stripped, priority wording corrected, bundle README Controllers section. `scripts/test-portmaster-launcher.sh` new cases pass under dash, bash and busybox ash and 8 fail against the previous launcher; configure and `bundle-portmaster` run in compile-check mode; Onion's generated files unchanged. **The sweep's "compiled" judgement is hand-written regexes with reasons, and libxmp and pugixml files pass on a holder string; a pin bump is caught only outside them** |
| Re-review fixes: rig | done | run (virtual joystick) | local `rig::decode_guid` (no SDL newer than 2.0.10 referenced, by `\since` tags, not by compiling against 2.0.x), duplicates as SDL chooses with logging, route label from `SDL_GameControllerMappingForDeviceIndex`; `test_rig_mappings` 27 cases / 2744 assertions, five new mutations caught, a differential test against real SDL 2.32.10 over 8 duplicate orderings. `desktop-software` 28/28, `desktop-debug` 31/31, `h700` 31/31 under qemu, zero warnings. **`miyoomini` never built with it** |
| GCC 10 enforcement | done | run, against stand-ins | the default prefix whenever `WREEL_SYSROOT` is set on h700, an absolute prefix required, a `GCC < 11` guard after `project()`, preset and warning texts pointing at `h700-sysroot`; `rk3326` unaffected (log checked). `h700` 31/31, `rk3326` 31/31, `desktop-software` 28/28, `desktop-debug` 31/31, zero warnings. **The guard's positive path was seen with a wrapper reporting 10.2.0; bullseye's real GCC 10.2.1 passed it in the operator's runs 2 and 3** |
| Docs: final pass for round 2 | done | read, relayed | brings H700.md, TARGETS.md, DEVELOPMENT.md, THIRD-PARTY.md, packaging.md, the rig-device-bindings snapshot, this README and `defects.md` (D43 to D45) in line with the four tasks above, and adds device questions 27 and 28. Written before the Docker route; the route's own docs task follows below |
| Docker route for the shippable build: `docker/h700.Dockerfile`, `scripts/h700-docker.sh`, `.dockerignore`, a toolchain file and preset that take a `/` sysroot, and the downloader's retirement | done, written without Docker; **run by the operator 2026-12-30 (three runs, the third exit 0)** | run (on the host), read, relayed | `shellcheck -x scripts/*.sh` clean; the wrapper against a fake `docker` (daemon unreachable, build failure, run failure with status 7, no cache); the container script's five steps against the `h700` compile-check tree (31/31 under qemu; the evidence block fails only on GCC 12's `GLIBC_2.36`, as it must); the pkg-config confinement check under `cmake -P`; a real `h700-sysroot` configure on the host with `WREEL_H700_SYSROOT=/`, refused by the GCC 11-or-higher guard on the host's GCC 12; `desktop-software` 28/28 and `h700` 31/31, zero warnings. Base-image digest and patchelf's SHA-256 relayed from web APIs through a summariser; CMake's compared against Kitware's raw file. Docker was refused where this was written; **the image, apt at the snapshot, the final version-check step, the build in the image and git 2.30 against the cache first ran in the operator's runs of 2026-12-30** ([below](#the-operators-three-docker-runs-2026-12-30)) |
| Docs for the Docker route (this edit): TARGETS § 2a, DEVELOPMENT, H700.md § 1, this snapshot, `defects.md`, and the proposed `CLAUDE.md` constraint 2 text | done | read | the docs claim nothing about the route beyond the row above. `CLAUDE.md` is not edited. Written on top of the stay-on-stock commit, not undoing it |
| **First real build: the operator runs `scripts/h700-docker.sh`** (image, configure, build, `ctest` with `glibc_floor`, `bundle-portmaster`, evidence) | **done 2026-12-30, in the image; never on a device** | relayed (command records), read (run 3's log) | three runs, the third exit 0: [the record below](#the-operators-three-docker-runs-2026-12-30). The command, what it writes and its undo are in [DEVELOPMENT.md § Anbernic H700](../../docs/DEVELOPMENT.md#anbernic-h700) |
| Docs: the three runs recorded (`h700-docs-run-record`) | done | read | TARGETS § 2a (each expected risk given its outcome), DEVELOPMENT.md Status, H700.md § 1, this snapshot, `README.md`, the other planning indexes and `PR-DESCRIPTION.md`. No code or CMake change; the anchor check was run on the changed docs |
| The full gate on `393fedc` by a non-writer | done, on `393fedc` only | run | desktop-software 28/28, desktop-debug 31/31, `h700` compile-check 31/31 and `rk3326` 31/31 under qemu, all with zero warnings; the compile-check `bundle-portmaster` and the launcher test under `sh`, `dash`, `bash` and busybox; the sysroot and glibc-floor script suites; qemu smoke runs of the demos and the probe. **Not run: `miyoomini` (its GCC 8.3 container is not available offline; the vendored SDL stops at `mi_sys.h`), anything on a device, the real `h700-sysroot` build.** That gate predates the stock work below |
| Stock follow-up docs: the original RG35XX's chip, RG28XX and 2024 edition in the model lists, stock steps in the checklist; non-writer review and re-review, and the fixes between them | done | read | uncommitted at the time; the reviewers executed nothing. Reviewer-7's eight findings were confirmed and fixed before the second review (kernel vendor, the SDL floor with lazy binding, contradictions between sources, the second card as a recommendation) |
| Stock survey: `0-WREEL-Survey.sh`, the launch from `Roms/APPS`, and the docs for staying on stock (decision 3) | done | run, read | the survey was run under `qemu-aarch64-static` with the dummy video driver (14 runs, all exit 0) and its test under `sh`, `dash`, `bash` and busybox; the docs are read only. Follow-up: each demo's way back to the menu in `survey.txt` and the bundle README. **Nothing about the Roms/APPS path, the menu's HOME and working directory, or the stock tools has been seen on a device** |
| Review by a non-writer of the survey and the stay-on-stock docs | done | read | nothing was executed by the reviewer. Six findings: a timed-out run lost the program's own log and the probe's report sat in an unflushed buffer; the menu's working directory was never recorded; the quit texts contradicted `rig/input.cc` and a coppers screenshot run does poll input; the orphan sweep did the killing in every mode and was untested without `readlink`, the plain and old `timeout` forms had no KILL, and a wrong `$0` could write outside the folder; docs claiming more than their source (including that the stock card is never written, which it is, in our own folders); a compile-check text that said it would not load on any handheld |
| Stock review fixes | done | run | uncommitted at the time; the findings above applied: the program's log copied after each run, the probe's stdout line-buffered, `cwd at start:` recorded, the quit texts corrected, the watchdog preferred to a `timeout` without `-k`, a `readlink`-free sweep, a guard on `$0`, `local.env` warnings per variable and `survey.prev.txt`. The one code change outside the launchers is `setvbuf` in `probe/main.cc`, which the lead approved. Device-gated behaviour is unchanged: still untried on a device |
| Stock re-review fixes (h700-stock-fix-3), after a focused re-review by a non-writer that found every item of the row above done | done | run, read | uncommitted at the time. A re-run now removes each run's screenshot and log copies before that run, skipped ones included, so none of the last run's survives under this run's name; the "already in log.txt above" check looks only at the 300 lines printed; the silent refusal on stock is documented (H700.md step 4 and question 22, the bundle README); `local.env` advice covers anything in it, and the note column names only the two variables the survey sets; coppers' layer-for-screenshot fallback is a note; time-limit wording says who is sent which signal; the index row for this snapshot records the firmware answer. Run: the survey test under `sh`, `dash`, `bash` and busybox (new re-run case, mutation-checked), the launcher test, shellcheck, and a two-run survey under qemu on a fresh compile-check bundle. Under Debian's busybox 1.35 the no-`readlink` case is real (the shell supplies none); the test now skips it where a shell would. Nothing about a device is changed |
| Stock fixes after the second re-review (h700-stock-fix-4) | done | run, read | uncommitted at the time. The survey removes every `*.bmp` and `*.log` in its own folder before its first run, so a re-run cut short keeps nothing of the last one for the runs it never reaches (the survey header, H700.md step 4 and the DEVELOPMENT.md row now hold as written); the note column appends instead of overwriting, and coppers' read-back line is also looked for in the `log.txt` copy; docs only: the probe launcher's note after a refused survey can sit in `/tmp` or the folder the menu's `$0` pointed to (outside `Roms/APPS` included), a read-only card and an unfound `$0` folder are named as further silent causes with an old `survey.txt` surviving a re-run, and H700.md § 7 item 2 keys on a missing `--- exited N ---` line. `launch.sh.in` unchanged. Run: the survey test under `sh`, `dash`, `bash` and busybox `ash` (new cut-short, `cp`-failure and read-back-in-`log.txt` cases; the cut-short case fails 12 checks with the new line removed), the launcher test for coppers and wreel-probe under the same four, shellcheck. Not run: the survey under qemu against a built bundle, `miyoomini`, anything on a device. A survey killed with TERM under the background watchdog (no `timeout -k`) leaves the program it was running, as before this change |
| The final gate on `2c15cf2` by a non-writer (h700-final-gate-2) | done | run (the sandbox checks), read (the operator's two logs) | desktop-software 28/28, desktop-debug 31/31, `h700` compile-check 31/31 and `rk3326` 31/31 under qemu, all with 0 warnings; the survey and launcher tests under `sh`, `dash`, `bash` and busybox; shellcheck; the shippable zip inspected (230 files, credits and licences present, no home paths); 732 links, none broken. It found the docs citing run 3's zip hash where the final run's zip differed, and the `miyoomini` rows stale. Not run: the Docker container (forbidden to it), anything on a device, the survey against the shippable bundle |

Rows above written before 2027-01-01 that say `miyoomini` was never built or
was not run are dated history and stay as written; the
[final gate](#the-final-gate-2027-01-01) supersedes them for `2c15cf2`.

### The operator's three Docker runs (2026-12-30)

Outcomes are from the command records, read by the lead (**relayed**); run 3's
figures were read against its log, `.cache/h700-docker/log.txt` (a copy is at
`.cache/lead-notes/h700-docker-run3-log.txt`). Neither file is committed.

| Run | Command id | Result |
|---|---|---|
| 1 | `cmd-20261230T191916Z-1bb290c75d4f` | exit 128. `docker build` succeeded; the image reports `aarch64-linux-gnu-g++` 10.2.1, cmake 3.31.6, ninja 1.10.1, patchelf 0.19.1, qemu-aarch64 5.2.0, git 2.30.2, wayland-scanner 1.18.0, `libc6:arm64` 2.31-13+deb11u11, every pkg-config module resolved. The container failed at "starting": git found the linked worktree's gitfile. Fixed by `a36c2a1` |
| 2 | `cmd-20261230T213248Z-e238a7a5ab13` | exit 1. Configure passed, including the dependency clones from `/cache` under git 2.30; the build (`-k 0`) completed 674 of 675 steps. The one failure was `tests/test_json.cc`, 3x `-Werror=unused-result` (D46). Fixed by `038d5f4` |
| 3 | `cmd-20261230T215317Z-a581cb18fc00` | exit 0 in 59.8 s on `038d5f4`. 0 compiler warnings; `ctest` 100% passed, 0 failed out of 33, including `glibc_floor` and `glibc_floor_script`, in the image under qemu with Debian 11's arm64 libc. Highest `GLIBC_` per shipped binary: 2.29 for `coppers`, `orchard`, `wreel-probe` and the bundled `libSDL2-2.0.so.0`, 2.17 for `sprites`. `NEEDED`: `libSDL2-2.0.so.0` (bundled in `libs.aarch64`), `libm`, `libc`, and `libdl` and `libpthread` for SDL. Zip `pkg/wreel-0.2.0-h700-portmaster.zip`, sha256 `3fcf950c56d300e161bedd32297fa024ddc8ab0eb7e3b64e8bcdc163d634f168` |

Lazy binding: the lead ran the host's `aarch64-linux-gnu-readelf -d` on the four
shipped executables: `FLAGS_1` is `PIE` only, with no `BIND_NOW` and no `FLAGS
NOW`. That settles the ELF flags. Whether the launcher's environment sets
`LD_BIND_NOW` for a real run is still not observed (read: it sets it only for the
loader trace).

Two non-fatal log warnings are known and harmless: CMake's "Compatibility with
CMake < 3.10" deprecation warnings from SDL2 and from the FreeType that SDL2_ttf
vendors, and `wayland-scanner`'s DTD warnings on SDL's `wayland.xml`
`type="destructor"` (bullseye's 1.18.0 scanner predates the attribute; in run 2's
build, relayed: run 3 was incremental).

**Still not run** (as of run 3; the final gate below changes the `miyoomini`
line): anything on a device; the wrapper's Ctrl-C against a real Docker CLI; the
survey against the shippable bundle; `miyoomini`, which had not been rebuilt.

<a id="the-final-gate-2027-01-01"></a>

### The final gate (2027-01-01), on `2c15cf2`

One operator command, `cmd-20270101T150443Z-98fd45d521aa`, ran both containers on
the tip, `2c15cf2`, which is docs-only over `038d5f4` (10 files: docs, planning,
README, `THIRD-PARTY.md`). The exit lines are the command's own, relayed by the
lead; the figures below were read against the kept logs
(`.cache/lead-notes/h700-docker-gate-log.txt` and
`.cache/lead-notes/miyoomini-gate-log.txt`, not committed) except where marked.

| Part | Result |
|---|---|
| `h700` (`scripts/h700-docker.sh`) | `h700 exit: 0`. **Nothing compiled**: ninja had no work, so the GCC 10 compile evidence is still run 3's (which itself rebuilt only `test_json`). `ctest` 33/33 including `glibc_floor` and `glibc_floor_script`. Highest `GLIBC_`: 2.29 (`sprites` 2.17). Zip `pkg/wreel-0.2.0-h700-portmaster.zip`, sha256 `0408d64c8c13d041b36b5b6717bc3ef9cfbd71b778cbe3bc01271d93f54ec396` |
| `miyoomini` (`wreel-miyoomini` image) | `miyoomini exit: 0`. GCC 8.3.0. Release build, 562 steps under `-Werror`, 0 `warning:` lines (604 GCC 7.1 parameter-passing *notes* from doctest are not warnings). `ctest` 28/28 under `qemu-arm-static -L <sysroot>` with the D35 `SDL_RENDER_DRIVER=software` setup (relayed; the kept log does not show it), including `test_audio`, `test_playlist`, `test_renderer`, `test_entities`, `test_atlas`, `test_animation` and `test_orchard`. `skratch`, `metaballs` and `marchingcubes` are skipped at configure (no `gfx::gles2` there) and GCC 8.3 has not compiled them |

**The zip's hash is per run.** Run 3's zip was
`3fcf950c56d300e161bedd32297fa024ddc8ab0eb7e3b64e8bcdc163d634f168`; this run's is
`0408d64c…`, with the same binaries and the same `GLIBC_` figures. The archive is
not byte-stable across runs. Entry mtimes are the likely cause; that is **not
established**. A hash quoted in a document belongs to the run named beside it, and
a zip is checked against the run that built that file
([docs/H700.md](../../docs/H700.md#start-here-model-firmware-version-copy-survey-demos),
step 3).

**Basis for "zero GCC 10 warnings".** Run 2 compiled 674 of 675 steps and its
only diagnostics were the three `test_json` errors (read by a reviewer from run
2's full log; that log is not among the kept copies, so **relayed** here). Run 3
recompiled `test_json` with 0 warnings. This run compiled nothing. No single run
compiled all 675 steps clean; the claim is the three put together.

**Still not run:** anything on a device (no one here has one); the wrapper's
Ctrl-C against a real Docker CLI; the survey against the shippable bundle; the
sandbox gate's glibc 2.36 qemu runs prove load-and-run, not glibc 2.31. The
`miyoomini` run is an emulator run of the tree at `2c15cf2`, not `master` and not
a Miyoo Mini.

### What the real build was expected to hit

From the builders, written before the runs; **each item's outcome is in
[TARGETS.md § 2a](../../docs/TARGETS.md#2a-the-h700-route-a-glibc-231-sysroot-and-an-sdl2-that-brings-its-own-backends)**
(the **Outcome** lines). In short: `docker build` succeeded; `glibc_floor` passed
with a highest need of 2.29; the one GCC 10 `-Werror` warning was D46; the CA
bundle, apt resolution, git 2.30 against the cache, `libffi.pc`, `libpthread` and
`libdl`, and the Wayland scanner pairing raised no failure. The list below is kept
as it was written. The Docker route's own entries are also in
[TARGETS.md § 2a](../../docs/TARGETS.md#2a-the-h700-route-a-glibc-231-sysroot-and-an-sdl2-that-brings-its-own-backends).

- **`docker build` itself.** apt resolving `libc6:arm64` and the arm64 `-dev` set
  beside amd64 at the snapshot in one `apt-get install` (the `Multi-Arch` fields
  that matter were read in Debian sources, not the full closure; a refusal fails
  the second `RUN` for the host tools or the third for the arm64 set, with apt's
  own message), the snapshots' `Release` files verifying under the base image's
  keyring, the patchelf SHA-256 (read through a summariser; a wrong digit fails
  at `sha256sum -c`; the base-image digest was read raw, and a wrong one fails at
  `FROM`), and the final step's version checks.
- **A link or `glibc_floor` result above 2.31 from the GCC 10 runtime.** That
  is the decision's premise and nothing has tested it: the GCC 12 runtime was
  measured with `nm`, the GCC 10 one was not. With `--sysroot=/` the cross GCC
  also searches its own `/usr/aarch64-linux-gnu/include` first (probed on the
  host's GCC 12), so whether its libc headers and libraries are the ones that
  count is part of the question.
- **bullseye's `pkg-config` 0.29.2** printing what the `/` confinement check
  expects (`libdrm`'s `libdir` `/usr/lib/aarch64-linux-gnu`), and CMake under
  `--sysroot=/` finding every SDL2 backend, so the SDL2 backend check passes.
- **How bullseye's GCC 10 identifies itself** to the compiler-version guard
  (11 or higher refuses), seen only against a wrapper reporting 10.2.0.
- **qemu 5.2 running the 31 tests with `-L /`.**
- **git 2.30 cloning from the `file://` cache** with the container script's
  `url.insteadOf` and `protocol.file.allow always`, and `safe.directory '*'`
  being enough for a mount owned by another uid.
- **A warning GCC 10 raises that GCC 12 did not**, or the reverse, under
  `-Werror`: compile-check and shippable no longer share a compiler.
- glibc 2.31 has separate `libpthread` and `libdl`, which every build so far
  (glibc 2.36) hides.
- `libffi.pc` for `wayland-client.pc`, if bullseye's carries
  `Requires.private: libffi`.
- SDL's Wayland protocol code is generated by the container's `wayland-scanner`
  and compiled against `libwayland-dev`, both from bullseye's one source package:
  `wl_proxy_marshal_flags` should not be missing. Not shown.
- Download sizes and time: not measured. The first run downloads the base image
  and every package, then builds SDL2 and its siblings.

## Open questions

**Waiting on the operator** (the device run, and the items below)

1. **Which firmware first?** Answered 2026-12-30: stock (decision 3,
   `dq-68a6097fa864`, "Stay on stock. We'll probe the failures and
   compatiblity"). Nothing has been built for one firmware in particular.
2. **The operator's run of `scripts/h700-docker.sh`: done, 2026-12-30.** It
   builds `docker/h700.Dockerfile`, then runs the `h700-sysroot` preset in the
   image (configure with `-DWREEL_TARGET_FIRMWARE=portmaster`, build, `ctest` with
   `glibc_floor`, `bundle-portmaster`) and prints the evidence. Three runs, the
   third exit 0 ([record](#the-operators-three-docker-runs-2026-12-30)). The
   remaining operator step is the device: copy the zip and follow
   [docs/H700.md](../../docs/H700.md). Its undo is `scripts/h700-docker.sh
   --clean`, which removes the image and the worktree files and leaves the base
   image and BuildKit's build cache (it says so). Recorded as a command, not a
   decision. The details are in
   [DEVELOPMENT.md § Anbernic H700](../../docs/DEVELOPMENT.md#anbernic-h700).

**Licence items: decided** (personal use for now, 2027-01-01,
dq-538de4f91141; to settle items 3–5 (malmen, the Coppers assets, a LICENSE
file) before any sharing).
The bundles are **personal-use** until then:

3. **malmen / `emerald-droplets.xm`.** The credit is in orchard's `CREDITS.txt`
   and in the module's instrument names. Whether that meets the attribution
   requirement is still undecided, and the exact licence text is not recorded
   ([data/PROVENANCE.md](../../data/PROVENANCE.md)).
4. **Coppers ships assets of unknown licence**: `glyphs-16x16.png` (PROVENANCE:
   "not shippable as it stands"), `Speedy.fon` and three `.mod` files. Orchard
   also carries `Speedy.fon`.
5. **The repository has no LICENSE file for its own code.**
6. **libstdc++ and libgcc** are statically linked under the GCC Runtime Library
   Exception and no text for them is shipped. Recorded, not a known problem.

**Technical, answered only by a device or by an offline `nm`**

7. Everything in [docs/H700.md § 8](../../docs/H700.md#8-the-device-gated-questions),
   in particular: whether stock firmware's SDL runs our 2.32-built programs (reported as
   2.0.12 and as 2.28.5, which disagree; decision 2 predicts one
   `undefined symbol: SDL_roundf` trace line and a normal run on 2.0.12, and
   a clean run on 2.28.5), whether bundled
   upstream SDL2 finds a video device on the Mali fbdev firmwares (predicted
   not), whether the H700 pad is a joystick or a `gpio-keys` keyboard, and what
   `get_controls` does on each firmware (upstream's `control.txt` was read and
   the launcher is written to it; the muOS and Knulli forks were not read), and
   whether a firmware SDL2 is too old, which the `undefined symbol` lines in
   `log.txt` answer, and exactly which `libSDL2` each firmware ships (question
   27); and whether PortMaster's `get_controls` lines carry CRCs, which decides
   whether a CRC-less `local.env` override can win (question 28).
8. Whether this PortMaster layout, written from documentation, is what each
   firmware reads. Relayed from web research, not checked on a card.
9. Whether to add PipeWire to the sysroot and SDL for ROCKNIX (the builder's
   note), and whether `wreel-diag` belongs in the bundle (it is not in it).
10. Whether any firmware passes arguments to a port script. The launcher
    ignores them and logs `arguments received (N, ignored): ...`; the device
    checklist asks the operator to report that line
    ([docs/H700.md § 8](../../docs/H700.md#8-the-device-gated-questions),
    question 25).
11. **`CLAUDE.md` hard constraint 2: ratified 2027-01-01.** The operator
    ratified the replacement text below in its "Short form", by decision
    `dq-2aa6fea6e494` (raised in the coordinator's session and relayed by the
    coordinator, message `c-a88e245af875`; **relayed**, not seen by this
    session's agents). The "Short form" is the proposal's heading and body with
    one change to the compile-check sentence, which now reads "Debian 12's
    cross-GCC, for armhf as for aarch64, is a **compile-check** tool", and
    without the sentence "The containers differ in how far they are pinned:"
    and the three per-container bullets under it, which the short form leaves
    out; a reworded form of them is in
    [docs/TARGETS.md § 2](../../docs/TARGETS.md#2-the-glibc-forward-compatibility-trap).
    `CLAUDE.md` is edited to that text; what follows is the proposal as first
    written, kept as the reasoning. Before ratification `CLAUDE.md` said
    Debian's cross-GCC output is never shipped, that such a binary "will not load
    on any handheld", and that shippable binaries come from the device SDK
    containers. Four things in it do not hold against the tree:
    - the `h700` route ships **Debian 11's** cross GCC 10 output (bullseye's
      libraries, one pinned `snapshot.debian.org` state, a dated base image
      pinned by digest) from a container this repository defines, checked by
      `glibc_floor`;
    - "will not load on any handheld" is contradicted by the glibc figures in
      `docs/TARGETS.md § 2a` (Knulli about 2.43, ROCKNIX 2.44, stock V1.2.4 2.36:
      a 2.36 binary starts on those) and by `docs/H700.md`; the actual
      constraint is the glibc floor of the oldest firmware targeted;
    - only `h700` has a glibc ceiling test (`cmake/Testing.cmake` registers
      `glibc_floor` only for a shippable build with
      `WREEL_SDL2_DLOPEN_BACKENDS`, which is h700 with a sysroot), and
      `cmake/toolchains/aarch64-handheld.cmake` still documents a `rk3326`
      "Device sysroot — SHIPPABLE" route with no compiler guard, whose bundles
      the build still labels shippable;
    - "shippable binaries come from the device SDK containers" is not the same
      as pinned: the `miyoomini` container is an unpinned local build with
      unchecked downloads, while `h700`'s is pinned by digest, snapshot and
      SHA-256.

    `CLAUDE.md` was deliberately left unedited until the run showed
    `glibc_floor` passing, which it did (2026-12-30, highest `GLIBC_2.29`), and
    then ratified (above). How the route meets the ratified rule is recorded in
    `docs/TARGETS.md` § 2.
    Proposed replacement for the heading and body of "### 2", **as proposed**
    (the ratified short form differs as described above):

    > ### 2. Never ship Debian 12's cross-GCC output
    >
    > Debian 12's `aarch64-linux-gnu-g++` (GCC 12) targets glibc 2.36, and even
    > against an older sysroot its static `libstdc++` and `libgcc_eh` pull in
    > `GLIBC_2.32` to `2.36` symbols (`__libc_single_threaded`,
    > `_dl_find_object`, `arc4random`). The constraint is the **glibc floor of
    > the oldest firmware we target**: a shipped binary must not ask for a newer
    > glibc than that. The relayed figures differ widely (PortMaster documents
    > 2.31 as the floor for ports; Knulli about 2.43, ROCKNIX 2.44, stock
    > V1.2.4 2.36 and stock V1.1.4 2.35, Ubuntu 22.04 by one secondary source;
    > older stock firmware is 32-bit and a different question), so a GCC 12
    > binary loads on some and fails with `version 'GLIBC_2.36' not found` on
    > others, V1.1.4 among them. Cross-GCC is a **compile-check** tool.
    > Shippable binaries come from a container whose compiler and libc are old
    > enough, and pass a ceiling test where one exists. The containers differ in
    > how far they are pinned:
    >
    > - `h700`: `docker/h700.Dockerfile`, run by `scripts/h700-docker.sh`: Debian
    >   11's GCC 10 cross compiler against bullseye's glibc 2.31, apt pinned to
    >   one `snapshot.debian.org` state, the base image pinned by digest, CMake
    >   and patchelf checked against a SHA-256. That is Debian's cross-GCC
    >   output, allowed because it is Debian 11's, built in that container, and
    >   checked twice: the configure refuses GCC 11 or newer for a shippable h700
    >   build, and `glibc_floor` (`scripts/check-glibc-floor.sh`, ceiling 2.31,
    >   label `shippable`) fails a ctest run if a shipped ELF asks for more.
    > - `miyoomini`: the device SDK container, `docker/miyoomini.Dockerfile`
    >   (GCC 8.3 against the toolchain sysroot's glibc 2.28; one binary from it
    >   loaded on a device). It is **not pinned**: its base image is built
    >   locally from an unpinned `git clone` of `union-miyoomini-toolchain`, and
    >   its CMake, Ninja and patchelf are fixed by version but downloaded with no
    >   checksum. It has **no** automated glibc ceiling test.
    > - `rk3326`: not shippable, and **the build does not say so**. It is outside
    >   the validated build scope, yet `aarch64-handheld.cmake`'s "Device
    >   sysroot" mode still marks the build shippable (no `-compile-check` in the
    >   bundle name, "SHIPPABLE" in that file) and takes whatever
    >   `aarch64-linux-gnu-g++` is on `PATH`, by default Debian 12's GCC 12, with
    >   no version guard and no `glibc_floor`. Do not trust that label: under
    >   this rule a sysroot bundle for `rk3326` is compile-check until it gets
    >   what `h700` has (a pinned container, a compiler guard, a ceiling test).
    >
    > A new shippable target needs an old-enough compiler and libc in a container
    > pinned as `h700`'s is, and a test that fails above its ceiling where one
    > can be written.
12. **Whether the generated Wayland protocol code needs the wayland-protocols
    notices.** **Decided: the notices stay in the bundles** (personal use for
    now, 2027-01-01, dq-538de4f91141; to settle items 3–5 (malmen, the Coppers
    assets, a LICENSE file) before any sharing). The shippable `libSDL2` is
    compiled with `wayland-scanner` output generated from SDL's
    `wayland-protocols/*.xml`, whose MIT-style notices ask to be kept in "all
    copies or substantial portions". The bundles carry the 16 `<copyright>`
    blocks verbatim (`SDL2-wayland-protocols-notices.txt`) to be safe; whether
    the generated interface tables need them at all is left open, and they stay
    while the bundles are personal-use. SDL's `yuv2rgb` BSD-3 notice and
    libxmp's prowizard MIT notice are staged as well, and so, after the second review,
    are SDL's `imKStoUCS.c` (MIT/X11), libxmp's `docs/CREDITS` whole (it carries
    `miniz_tinfl.c`, `vorbis.c` and `mkstemp.c`), SDL2_image's XPaint GIF notice
    and excerpts for FreeType's `fthash.c` and libxmp's `lzw.c` and `xmf_load.c`.
    Two configure-time sweeps fail on a licence file, or a source file carrying a
    notice phrase, in a swept source tree that is not staged, covered, held by a
    holder string or exempted with a reason; the second is a heuristic whose
    "compiled" judgement is hand-written ([packaging.md](packaging.md)).
13. **Whether to turn GIF loading off.** It is on (SDL2_image's default), with
    the XPaint notice staged, by the lead's choice; no demo loads a `.gif` and
    turning it off would change the binary. Not decided here.
14. **Whether the `imKStoUCS` and `tinfl` objects survive linking** (`nm` on the
    h700 image's build, which the operator's runs left in
    `.cache/h700-docker/build`): **pending verification**, the `nm` not yet run;
    not a device question. The notices are carried regardless.
