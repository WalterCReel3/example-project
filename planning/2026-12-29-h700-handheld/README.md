# Anbernic H700: back in the build scope

**Status:** `in-progress` — the scope, the build route, the fetch and assemble
scripts, the `h700-sysroot` CMake mode, the PortMaster bundle, the GUID-keyed
mapping mechanism and the device checklist are written and tested as far as
[Tasks](#tasks) says. **Waiting on the operator:** the operator-run fetch (two
invocations of `scripts/h700-sysroot-fetch.sh`: the sysroot list, then
`--packages scripts/h700-toolchain.packages`). The firmware question is
**answered**: stock first ([decision 3](#3-which-firmware-is-validated-first-stock-answered)).
Nothing has been built against the real bullseye sysroot or compiler. **Nothing
here has run on an H700 device.**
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

Debian 12's cross GCC links against glibc 2.36
([TARGETS.md § 2](../../docs/TARGETS.md)), so its output is compile-check only.
The shippable build takes **both halves from Debian 11 (bullseye)**, from one
pinned `snapshot.debian.org` archive state: an arm64 root (glibc, kernel
headers, the headers and `.pc` files of the libraries SDL2 loads at run time)
and bullseye's own **GCC 10 aarch64 cross toolchain**, amd64 `.deb`s unpacked and
relocated into the cache beside the sysroot, with `as` and `ld` taken from the
host's binutils 2.40. Programs link `-static-libstdc++ -static-libgcc` as
before, against the GCC 10 runtime that was itself built against glibc 2.31.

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
bullseye root is the same for every firmware. It is fetched once from a signed,
content-addressed archive (`gpgv` against the bullseye archive key, then SHA-256
for each file), it is re-fetchable byte for byte, and after that the build is
offline.

**Why not Ubuntu 20.04.** It has the same glibc. The host is Debian, and its
keyring already carries the bullseye archive keys.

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
route also means `scripts/h700-sysroot.sh assemble` must relocate a Debian cross
compiler into the cache (below, decision 4), and **bullseye's GCC 10 `.deb`s have
never been unpacked, relocated or run here**: that was exercised only with the
host's GCC 12 files laid out as Debian's cross packages lay them out, under
`gcc-10-*` names, in the test fixture.

A post-link check (`scripts/check-glibc-floor.sh`) still reads every shipped
ELF's version needs and fails above 2.31, so a symbol that gets through anyway
cannot pass unnoticed. It is wired in as the ctest test `glibc_floor` in sysroot
mode, not as a post-link step, so a build that has not run `ctest` has not run
it. It reads `readelf` under `LC_ALL=C` and exits 2 rather than reporting `ok`
when it could not read a binary's version needs.

**The decision is enforced by the configure, because the preset alone did not
carry it** (found by the second review, confirmed and fixed by the builder who
owns the files). `cmake --preset h700 -DWREEL_SYSROOT=<sysroot>` is a shippable
build too, and with no prefix it found Debian's GCC 12 on `PATH`, labelled the zip
shippable, and would have built a bundle that does not load on glibc 2.31; only
the `glibc_floor` ctest, which `bundle-portmaster` does not depend on, would have
caught it. Now, on h700 only: whenever `WREEL_SYSROOT` is set
`WREEL_TOOLCHAIN_PREFIX` defaults to the fetched GCC 10's and `<prefix>gcc` must
exist; the prefix must be absolute (a relative one is looked up on `PATH`); and a
shippable h700 configure stops after `project()` if the C or C++ compiler is
version 11 or higher. **The `h700-sysroot` preset remains the documented route**;
the bare route works only with an absolute `-DWREEL_TOOLCHAIN_PREFIX=` too.
`rk3326` is unaffected. Run against failure paths and, for the positive path,
against a wrapper that makes the host's GCC 12 report 10.2.0 to CMake's
compiler-id probe: **bullseye's real GCC 10 has never been seen by the guard**,
and how it identifies itself is the first thing to check at the first real
configure.

**`CLAUDE.md` hard constraint 2** says never to ship Debian's cross-GCC output
and that shippable binaries come from the device SDK containers. This route is
an exception to it, and not yet ratified: see open question 11. The constraint's
stated reason is that Debian 12's cross GCC links glibc 2.36, so its binary will
not load on a handheld. That does not apply here: the compiler is Debian 11's,
its runtime was built against glibc 2.31, and the link is against a glibc 2.31
sysroot, both pinned and verified, with no container. Whether the result really
asks for no more than 2.31 is what the pending build measures.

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

- **The sysroot's package list is a hand-written closure, not an apt resolve**
  (`scripts/h700-sysroot.packages`): what is in the sysroot is what the file
  says, and a resolver cannot pull in the X11 development stacks. The cost is
  that it was written without sight of bullseye's `Packages` index, so the
  first fetch will probably report unmet dependencies. `h700-sysroot.sh
  resolve` settles an edited list offline.
- **The compiler's package list is hand-written too**
  (`scripts/h700-toolchain.packages`, `arch amd64`): 15 packages listed and 13
  marked absent (the host's binutils, `libgmp10`, `libisl23`, `libmpc3`,
  `libmpfr6` and `zlib1g` are present on the build host; the sysroot's libc is
  used, not the cross packages'). It is fetched by a **second invocation of the
  same script** with `--packages`, from `binary-amd64`, with its own lock, and
  the script's refusal of a C++ library applies to the arm64 sysroot list only.
  The package names, versions and `Depends` came from `packages.debian.org`
  through WebFetch summaries: read, not run.
- **`assemble` needs both lists and both locks**, which must name the same
  snapshot. It stages the sysroot and the toolchain in a work directory, links
  and runs a C and a C++ program (with `throw`/`catch` and a `std::shared_ptr`,
  `-static-libstdc++ -static-libgcc`) with the staged compiler, runs
  `check-glibc-floor.sh --max` on them and runs them under qemu, **before**
  replacing anything: a failed proof leaves the previous sysroot and toolchain
  untouched. Tested against a fixture only.
- **The relocated compiler finds `as` and `ld` through links to the host's**
  aarch64 binutils in its own `aarch64-linux-gnu/bin`: without them GCC falls
  back to the host's plain `as`, which is x86 (a mutation of the fixture failed
  with `as: unrecognized option '-EL'`). Unversioned names
  (`aarch64-linux-gnu-gcc`, `-g++`, `-cpp`) are added beside the versioned ones,
  so `WREEL_TOOLCHAIN_PREFIX` can name `.../toolchain/usr/bin/aarch64-linux-gnu-`.
- **`WREEL_H700_TOOLCHAIN` is a full compiler prefix** (an **absolute** path
  ending in `aarch64-linux-gnu-`; a relative one is a configure error), unlike `WREEL_H700_SYSROOT`, which is a directory. It
  matches `WREEL_TOOLCHAIN_PREFIX`. Reversible, in `CMakePresets.json` and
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
- **The keyring set includes bookworm's** keys as well as bullseye's, because
  the key that signed the pinned snapshot's `InRelease` cannot be read offline.
- **Symlinks in the assembled sysroot are sysroot-relative**, so it can be
  moved. The locks live at `scripts/h700-sysroot.lock` and
  `scripts/h700-toolchain.lock`, **both committed after the first fetch**
  (neither exists yet).
- **In sysroot mode SDL2 is configured with an explicit feature set**:
  KMSDRM, Wayland, ALSA, PulseAudio, libudev and OpenGL ES on and `dlopen`ed;
  X11, desktop OpenGL, JACK, sndio, PipeWire, ESD, aRts, NAS, D-Bus, IBus,
  libdecor and libsamplerate forced off. **PipeWire is off only because it was
  not on the requested list**; ROCKNIX may want it, and it needs
  `libpipewire-dev` in the sysroot. Undo in `cmake/Dependencies.cmake`.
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
  without the container, not a regression.

### Demos (read)

Nothing in the tree gates a demo off for handhelds. Only the gles2 demos are
gated, and only on targets without a GPU, so all eight targets build for
`h700`. Both renderers size themselves from `SDL_WINDOW_FULLSCREEN_DESKTOP`, so
nothing assumes 640×480 beyond the requested window size.

| Demo | Status for h700 | What is missing |
|---|---|---|
| `coppers` | ready | a shippable build and a bundle |
| `orchard` | ready | same, plus malmen's credit in the bundle |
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
| Sysroot script: fetch, assemble, `check-glibc-floor.sh` | done | run, against a fixture | the verification chain and the assemble logic are tested; the real bullseye content, the snapshot timestamp's resolution and the signing key are not |
| Split the fetch into a self-contained script (400 lines / 16,000 characters) and add offline `resolve` | done | run, against a fixture | the operator can read the whole script before running it |
| Fix the fetch before the operator runs it | done | run (tests), read (Debian facts) | `arch: all` duplicates (D37), `--log` with the script's own exit status, curl timeouts, single-signed-block check with the signer printed, a warning on an old `Release` date; the package list grew by `libffi`, six `libdrm-*` and `libpulse-mainloop-glib0`. Bullseye's package facts came from `packages.debian.org` through WebFetch summaries |
| Toolchain fetch: bullseye's GCC 10 cross compiler from the same snapshot, assemble relocates it and proves it, plus fetch hardening | done | run, against a fixture | `scripts/h700-toolchain.packages`, a second invocation with its own lock, InRelease verified before it is cached, `--retry 5 --retry-delay 15`, environment hooks logged; assemble needs both lists. Fixture suite 121 checks. **Real GCC 10 `.deb`s never unpacked or run**; sizes (about 160 MB toolchain, 20 MB sysroot) are estimates from package pages |
| Fetch: retry on mid-transfer failures and a locale-independent lock | done | run, against a fixture | `--retry-all-errors` (a reset connection is retried; a permanent 404 now costs five attempts) and `LC_ALL=C` for the lock's sort and comparison; the suite (124 checks) fails when either is removed. Fetch script 384 lines, 15,965 characters. Retrying on a real connection reset was not observed |
| Shippable CMake: sysroot-correct toolchain, SDL2 shared with `dlopen`ed backends, `h700-sysroot` preset, `glibc_floor` | done, **against a stand-in** | run | mechanics proven on Debian 12's glibc 2.36 laid out as a bullseye root; compile-check configuration unchanged (SDL summary byte-identical). The sysroot branch of `aarch64-handheld.cmake` is shared with `rk3326` and changed (below). Nothing against the real sysroot |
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
| GCC 10 enforcement | done | run, against stand-ins | the default prefix whenever `WREEL_SYSROOT` is set on h700, an absolute prefix required, a `GCC < 11` guard after `project()`, preset and warning texts pointing at `h700-sysroot`; `rk3326` unaffected (log checked). `h700` 31/31, `rk3326` 31/31, `desktop-software` 28/28, `desktop-debug` 31/31, zero warnings. **The guard's positive path was seen only with a wrapper reporting 10.2.0, never real GCC 10** |
| Docs: final pass for round 2 (this edit) | done | read, relayed | brings H700.md, TARGETS.md, DEVELOPMENT.md, THIRD-PARTY.md, packaging.md, the rig-device-bindings snapshot, this README and `defects.md` (D43 to D45) in line with the four tasks above, and adds device questions 27 and 28 |
| **Real-sysroot build: assemble, `h700-sysroot` build and ctest, `readelf`, `glibc_floor`, qemu with the 2.31 loader, a shippable bundle** | **pending** | none | waits on the operator-run fetch; the commands and the offline follow-ups are in [DEVELOPMENT.md § Anbernic H700](../../docs/DEVELOPMENT.md#anbernic-h700). Until it runs, **no result in this directory is a claim about glibc 2.31 or about bullseye's GCC 10** |
| The full gate on the final tip by a non-writer | done, on `393fedc` | run | desktop-software 28/28, desktop-debug 31/31, `h700` compile-check 31/31 and `rk3326` 31/31 under qemu, all with zero warnings; the compile-check `bundle-portmaster` and the launcher test under `sh`, `dash`, `bash` and busybox; the sysroot and glibc-floor script suites; qemu smoke runs of the demos and the probe. **Not run: `miyoomini` (its GCC 8.3 container is not available offline; the vendored SDL stops at `mi_sys.h`), anything on a device, the real `h700-sysroot` build.** That gate predates the stock work below |
| Stock follow-up docs: the original RG35XX's chip, RG28XX and 2024 edition in the model lists, stock steps in the checklist; non-writer review and re-review, and the fixes between them | done | read | uncommitted at the time; the reviewers executed nothing. Reviewer-7's eight findings were confirmed and fixed before the second review (kernel vendor, the SDL floor with lazy binding, contradictions between sources, the second card as a recommendation) |
| Stock survey: `0-WREEL-Survey.sh`, the launch from `Roms/APPS`, and the docs for staying on stock (decision 3) | done | run, read | the survey was run under `qemu-aarch64-static` with the dummy video driver (14 runs, all exit 0) and its test under `sh`, `dash`, `bash` and busybox; the docs are read only. Follow-up: each demo's way back to the menu in `survey.txt` and the bundle README. **Nothing about the Roms/APPS path, the menu's HOME and working directory, or the stock tools has been seen on a device** |
| Review by a non-writer of the survey and the stay-on-stock docs | done | read | nothing was executed by the reviewer. Six findings: a timed-out run lost the program's own log and the probe's report sat in an unflushed buffer; the menu's working directory was never recorded; the quit texts contradicted `rig/input.cc` and a coppers screenshot run does poll input; the orphan sweep did the killing in every mode and was untested without `readlink`, the plain and old `timeout` forms had no KILL, and a wrong `$0` could write outside the folder; docs claiming more than their source (including that the stock card is never written, which it is, in our own folders); a compile-check text that said it would not load on any handheld |
| Stock review fixes | done | run | uncommitted at the time; the findings above applied: the program's log copied after each run, the probe's stdout line-buffered, `cwd at start:` recorded, the quit texts corrected, the watchdog preferred to a `timeout` without `-k`, a `readlink`-free sweep, a guard on `$0`, `local.env` warnings per variable and `survey.prev.txt`. The one code change outside the launchers is `setvbuf` in `probe/main.cc`, which the lead approved. Device-gated behaviour is unchanged: still untried on a device |
| Stock re-review fixes (h700-stock-fix-3), after a focused re-review by a non-writer that found every item of the row above done | done | run, read | uncommitted at the time. A re-run now removes each run's screenshot and log copies before that run, skipped ones included, so none of the last run's survives under this run's name; the "already in log.txt above" check looks only at the 300 lines printed; the silent refusal on stock is documented (H700.md step 4 and question 22, the bundle README); `local.env` advice covers anything in it, and the note column names only the two variables the survey sets; coppers' layer-for-screenshot fallback is a note; time-limit wording says who is sent which signal; the index row for this snapshot records the firmware answer. Run: the survey test under `sh`, `dash`, `bash` and busybox (new re-run case, mutation-checked), the launcher test, shellcheck, and a two-run survey under qemu on a fresh compile-check bundle. Under Debian's busybox 1.35 the no-`readlink` case is real (the shell supplies none); the test now skips it where a shell would. Nothing about a device is changed |
| Stock fixes after the second re-review (h700-stock-fix-4) | done | run, read | uncommitted at the time. The survey removes every `*.bmp` and `*.log` in its own folder before its first run, so a re-run cut short keeps nothing of the last one for the runs it never reaches (the survey header, H700.md step 4 and the DEVELOPMENT.md row now hold as written); the note column appends instead of overwriting, and coppers' read-back line is also looked for in the `log.txt` copy; docs only: the probe launcher's note after a refused survey can sit in `/tmp` or the folder the menu's `$0` pointed to (outside `Roms/APPS` included), a read-only card and an unfound `$0` folder are named as further silent causes with an old `survey.txt` surviving a re-run, and H700.md § 7 item 2 keys on a missing `--- exited N ---` line. `launch.sh.in` unchanged. Run: the survey test under `sh`, `dash`, `bash` and busybox `ash` (new cut-short, `cp`-failure and read-back-in-`log.txt` cases; the cut-short case fails 12 checks with the new line removed), the launcher test for coppers and wreel-probe under the same four, shellcheck. Not run: the survey under qemu against a built bundle, `miyoomini`, anything on a device. A survey killed with TERM under the background watchdog (no `timeout -k`) leaves the program it was running, as before this change |

### What the real build is expected to hit

From the builders, all unverified; whoever runs the pending task should look
here first.

- **The GCC 10 `.deb`s themselves.** Unpacking and relocating them has been
  exercised only with GCC 12 files in Debian's cross layout. The assumptions
  are the layout (`usr/lib/gcc-cross/aarch64-linux-gnu/10`,
  `usr/aarch64-linux-gnu/include/c++/10`, relative library links), that `cc1`
  of GCC 10 needs only the host libraries its `Depends` name (`libisl23`,
  `libmpc3`, `libmpfr6`, `libgmp10`, `zlib1g`, all present on this host), and
  that `binary-amd64/Packages` carries the `Architecture: all` stanzas for the
  `*-arm64-cross` packages (inferred from `No-Support-for-Architecture-all`; if
  wrong the fetch fails loudly with `MISSING`). A compiler version that is not
  the package's major fails assemble's proof.
- **A link or `glibc_floor` result above 2.31 from the GCC 10 runtime.** That
  is the decision's premise and nothing has tested it: the GCC 12 runtime was
  measured with `nm`, the GCC 10 one was not.
- **A warning GCC 10 raises that GCC 12 did not**, or the reverse, under
  `-Werror`: compile-check and shippable no longer share a compiler.
- glibc 2.31 has separate `libpthread` and `libdl`, which the stand-in hides.
- `libffi.pc` for `wayland-client.pc`, if bullseye's carries
  `Requires.private: libffi`.
- SDL's Wayland protocol code is generated by the host's `wayland-scanner`
  1.21 and compiled against `libwayland-dev` 1.18: `wl_proxy_marshal_flags`.
- `binary-arm64/Packages` may not carry the `arch: all` stanzas (the fetch then
  fails loudly with `MISSING`).
- Download sizes: the toolchain run is estimated at about 160 MB (the three
  compiler `.deb`s are about 52, 49 and 46 MB) and the sysroot run at about 20
  MB, from `packages.debian.org` summaries; the installed size those pages
  showed (about 650 MB for the three compilers) looks large. None of it
  measured.

## Open questions

**Waiting on the operator**

1. **Which firmware first?** Answered 2026-12-30: stock (decision 3,
   `dq-68a6097fa864`, "Stay on stock. We'll probe the failures and
   compatiblity"). Nothing has been built for one firmware in particular.
2. **The operator-run fetch.** Two invocations of
   `scripts/h700-sysroot-fetch.sh`, each with its own `--log`: the sysroot list,
   then `--packages scripts/h700-toolchain.packages`. It is in front of the
   operator and **has not run**. It was re-issued after the fetch fixes (retry on
   mid-transfer failures, a locale-independent lock). After it come the offline
   `assemble`, the committing of **both** locks (`scripts/h700-sysroot.lock` and
   `scripts/h700-toolchain.lock`) and the pending build, in
   [DEVELOPMENT.md § Anbernic H700](../../docs/DEVELOPMENT.md#anbernic-h700).
   Recorded as a command, not a decision.

**Licence items, reported and not decided.** The bundles are **personal-use** until
the operator decides these:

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

**Technical, answered only by a device or by the pending build**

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
11. **`CLAUDE.md` hard constraint 2: for the operator to ratify.** It says
    Debian's cross-GCC output is never shipped and shippable binaries come from
    the device SDK containers. The h700 route (**bullseye's own cross GCC 10 plus
    a bullseye sysroot**, both pinned to one `snapshot.debian.org` state and
    verified by `gpgv`, SHA-256 and a lock, **no container**) is an exception to
    it, and `CLAUDE.md` is deliberately not edited. The constraint's stated
    reason, glibc 2.36 linkage, does not apply to this route, because the
    compiler is Debian 11's and its runtime was built against glibc 2.31;
    whether the output truly asks for no more than 2.31 is what the pending
    build and `glibc_floor` measure. It is recorded as an exception in
    `docs/TARGETS.md`. The operator should ratify it, or say to build in a
    container, after the pending build shows it works.
12. **Whether the generated Wayland protocol code needs the wayland-protocols
    notices.** The shippable `libSDL2` is compiled with `wayland-scanner` output
    generated from SDL's `wayland-protocols/*.xml`, whose MIT-style notices ask
    to be kept in "all copies or substantial portions". The bundles carry the
    16 `<copyright>` blocks verbatim (`SDL2-wayland-protocols-notices.txt`) to be
    safe; whether the generated interface tables need them at all is a legal
    call that is the operator's. SDL's `yuv2rgb` BSD-3 notice and libxmp's
    prowizard MIT notice are staged as well, and so, after the second review,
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
14. **Whether the `imKStoUCS` and `tinfl` objects survive linking** (`nm` on a
    sysroot build): **pending verification** after the operator-run fetch, not a
    device question. The notices are carried regardless.
