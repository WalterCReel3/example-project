# Targets

The project builds one codebase for three quite different worlds: a desktop dev
box, Steam on Linux, and Linux-based retro handhelds. The handhelds are what
constrain everything — this page records those constraints so decisions
elsewhere don't have to re-derive them.

## Target matrix

| Preset | Devices | SoC | Arch | GPU | `gfx::renderer` driver | Toolchain |
|---|---|---|---|---|---|---|
| `desktop-debug` / `-release` | your dev box | any | `x86_64` | any | `opengl` | host GCC/Clang |
| `desktop-software` | your dev box | any | `x86_64` | any | `software` (forced) | host GCC/Clang |
| `steam` | Steam / Steam Deck | any | `x86_64` | any | `opengl` | Steam Runtime **sniper** container |
| `miyoomini` | Miyoo Mini, Mini Plus, Mini Flip | SigmaStar SSD202D | `armv7-a` | **none** | `Miyoo Mini` (SDL's pick) or `software` (forced); no GL | `union-miyoomini-toolchain` (GCC 8.3) |
| `rk3326` | RG351P/M/V, RG353P/M/V | Rockchip RK3326 | `aarch64` | Mali-G31 | `opengles2` | device sysroot or Debian cross |
| `h700` | RG35XX Plus/H/SP/2024, RG40XX, RG28XX | Allwinner H700 | `aarch64` | Mali-G31 MP2 | `opengles2` | Debian cross, **compile-check only** |
| `h700-sysroot` | same | same | `aarch64` | same | `opengles2` | bullseye's own cross GCC 10 against Debian 11's arm64 libraries (glibc 2.31), inside the `devices/docker/h700.Dockerfile` container whose apt is pinned to one snapshot, run by `scripts/h700-docker.sh`; the shippable route, **run in the image on 2026-12-30 (never on a device)**, [below](#2a-the-h700-route-a-glibc-231-sysroot-and-an-sdl2-that-brings-its-own-backends) |

Every preset builds `gfx::renderer`; the driver column is what SDL selects
underneath it. The two Mali rows were `software` until 2026-07-26, when D18 was
fixed — they had been compiled as though they had no GPU. `rk3326` is
**build-verified only**: no part of it has run on hardware. `h700` has had
more work since 2026-12-30, and its status is stated in four separate levels,
because "verified" is not one claim:

| Level | `h700` | State |
|---|---|---|
| **Compile-check**, Debian 12 GCC 12 against glibc 2.36 | configures and builds all six demos, both tools and the test suite, zero warnings under `-Werror` | **run**. Binaries need `GLIBC_2.36` and **will not load on a device whose libc is older** |
| **qemu, Debian's 2.36 loader** (`qemu-aarch64-static -L /usr/aarch64-linux-gnu`) | `ctest` 31/31 including the input-mapping tests; `coppers`, `orchard`, `sprites`, `agnus-probe` and the `portmaster` launchers run headless with the `dummy` drivers. `metaballs`, `marchingcubes` and `skratch` cannot start: Debian's arm64 root has no EGL or GLES | **run**. Proves behaviour under emulation, never compatibility |
| **qemu, bullseye's 2.31 loader** (`h700-sysroot`, bullseye's GCC 10) | the sysroot build, `glibc_floor`, readelf and the smoke runs | **run, 2026-12-30, in the image, never on a device.** The operator's third run of `scripts/h700-docker.sh` (`cmd-20261230T215317Z-a581cb18fc00`, exit 0, on `038d5f4`; [DEVELOPMENT.md § Anbernic H700](DEVELOPMENT.md#anbernic-h700)): bullseye's GCC 10.2.1 built all of it with 0 warnings, `ctest` 33/33 including `glibc_floor` and `glibc_floor_script` under qemu 5.2 with Debian 11's arm64 libc, highest `GLIBC_` 2.29 (`sprites` 2.17) against the floor of 2.31. The survey was not run against this bundle. Runs 1 and 2 failed first (git on a linked worktree; D46). **Final gate, 2027-01-01** (`cmd-20270101T150443Z-98fd45d521aa`, exit 0, on `2c15cf2`, which is docs-only over `038d5f4`): nothing compiled (ninja had no work), `ctest` 33/33 again including `glibc_floor`, highest `GLIBC_` 2.29 (`sprites` 2.17) again, and a zip of a **different hash** from run 3's, so the hash is per run ([§ 2a](#2a-the-h700-route-a-glibc-231-sysroot-and-an-sdl2-that-brings-its-own-backends)) |
| **On an H700 device** | everything | **never.** Nobody working on this has the device. [H700.md](H700.md) lists every question that only it can answer |

**One preset, three panels.** All three Miyoo devices are the same SSD202D with two
Cortex-A7 cores at 1.2 GHz and 128 MB of DDR3, so one toolchain row covers them —
but their displays differ, and the newest is the most expensive:

| Device | Panel | Pixels |
|---|---|---|
| Miyoo Mini | 2.8", 640×480 | 307,200 |
| Miyoo Mini Plus | 3.5", 640×480 | 307,200 |
| Miyoo Mini Flip | 2.8", **752×560** | **421,120** |

The Flip is therefore the binding target for anything fill-rate bound: 37% more
pixels than the other two on identical silicon. 752×560 is also a non-standard
mode, so whether the firmware reports it to SDL or interposes a scaler is a real
unknown — ask `agnus-probe` on the device rather than assuming. Note that several
planning documents pose cost questions at "320×240", which matches no device here;
see [planning/2026-07-26-coppers-cracktro](../planning/2026-07-26-coppers-cracktro/).

`desktop-software` is how you exercise the Miyoo Mini code path without a device.
It sets `AGNUS_TARGET_HAS_GPU=OFF`, so SDL is built with no GL at all and the
software driver is the only one available. That is the SSD202D with `software`
forced, which is how `orchard` ships, at native speed and without a
cross-compiler. It does not exercise the device's default `Miyoo Mini` render
driver, which exists only in the grafted SDL2
([below](#gfxrenderers-driver-is-not-always-software)).

### Out of scope

- **Original RG35XX (2022/23)** — a different SoC and userland, so no preset here
  applies. Anbernic lists it as a quad-core Cortex-A9 (`armv7`) with a PowerVR
  SGX544MP ([Anbernic's comparison
  page](https://anbernic.com/blogs/news/differences-and-similarities-about-rg35xx-series));
  Knulli calls it an "Actions Semi 7039" on an Actions BSP 4.9 kernel and does not
  support it ([Knulli's device
  page](https://knulli.org/devices/anbernic/rg35xx/)). Both pages were read on
  2026-12-30. The exact chip name (`ATM7039S`) appears only in secondary sources
  and is not relied on. A unit that came with Garlic OS preinstalled is this machine (relayed);
  GarlicOS 2 also exists as a bootloader for the Plus, H and SP (secondary), so
  running Garlic OS is not by itself the tell.
- **Windows / macOS.** The 2016 tree had a Win32 file backend
  ([engine/util/mswin/fileimpl.cc](../engine/util/mswin/fileimpl.cc)) and scattered `__APPLE__`
  branches. Those stay in the tree because the platform-pimpl pattern is worth
  keeping, but neither is a build target and neither is tested.

<a id="validation-scope-desktop-and-miyoomini"></a>

### Validation scope: desktop, `miyoomini`, and `h700` again since 2026-12-30

**2026-10-16: narrowed.** Recorded in
[planning/2026-09-01-rig-device-bindings](../planning/2026-09-01-rig-device-bindings/)
(its **Target scope** header, committed in `69d6aff`, "docs: record the Miyoo
Mini input evidence and orchard's first device run", on the orchard branch and
reaching `master` squashed in #19, `0d760e5`). In its
words, as of 2026-10-16: "the build is narrowed to **desktop
and `miyoomini`** … The `rk3326` and `h700` presets remain in the tree and
cross-compile — what has narrowed is what is being built and validated, not
what exists." The same document records the consequence for input — the
GUID-keyed mapping route serves only `rk3326` and `h700`, so it waits until they
"re-enter the build scope" — and it records no reason for the narrowing itself.
None is supplied here.

**2026-12-30: `h700` is back in scope.** The operator asked, in the
coordinator's conversation, for builds for Anbernic H700 targets, for the
handheld-ready demos such as coppers and orchard
([h700 snapshot](../planning/2026-12-29-h700-handheld/README.md#why)). That
reverses the narrowing for `h700` only. **`rk3326` stays narrowed**: it is still
a preset that cross-compiles and it has had none of this work. **Its sysroot mode
was changed, though**: the `AGNUS_SYSROOT` branch of
`devices/toolchains/aarch64-handheld.cmake` is shared with `h700`, and gained a
check that `usr/include/stdio.h` exists, `pkg-config` confined to the sysroot
(`PKG_CONFIG_LIBDIR`, `PKG_CONFIG_SYSROOT_DIR`, `PKG_CONFIG_PATH` unset), and
`find_*` in `ONLY` mode where it was `BOTH`. An `rk3326` sysroot build that used
to find a library on the host will now fail not-found. **No `rk3326` sysroot
configure was run**; the compile-check `rk3326` configure was (rc 0). `steam` is as before (outside the scope, never configured).

What re-entering the scope has produced, and at what level of verification, is
the table under [the target matrix](#target-matrix) and
[§ 2a](#2a-the-h700-route-a-glibc-231-sysroot-and-an-sdl2-that-brings-its-own-backends).
The two consequences the narrowing recorded have both moved:

- the GUID-keyed mapping route is now built (`engine/rig/mappings`, which uses no SDL
  API newer than 2.0.10), with an **empty**
  `h700` table, because no GUID for any H700 device exists in a public source
  that was found. The mechanism is tested on the desktop presets and under qemu,
  against SDL's virtual joystick and no real pad. Entries: none, all
  device-gated;
- the `h700` preset gained a shippable sibling, `h700-sysroot`.

<a id="the-miyoomini-gate-2027-01-01"></a>

**`miyoomini` at the end of the branch, 2027-01-01.** The operator's final-gate
command (`cmd-20270101T150443Z-98fd45d521aa`, on `2c15cf2`) also ran the
`miyoomini` preset in the `wreel-miyoomini` container: **GCC 8.3.0**
(`/opt/miyoomini-toolchain`), Release, `WREEL_WERROR=ON`, printed `miyoomini
exit: 0` (relayed from the lead's reading of the command; the kept log has no
exit line). The build linked all 562 steps with **0 `warning:` lines** and no
errors (**run**: counted in the kept log; it does hold 604 GCC "parameter passing
… changed in GCC 7.1" ABI *notes* from doctest, which are not warnings).
`ctest` passed **28/28** under `qemu-arm-static -L <sysroot>`, including
`test_audio`, `test_playlist`, `test_renderer` and `test_entities`, which
failed under emulation on 2026-10-16 (D33, D35), and `test_atlas`,
`test_animation` and `test_orchard`. The lead's account is that the run carried the D35
remedy, `SDL_RENDER_DRIVER=software` under the emulator (relayed; the kept log
does not show the variable). The
`miyoomini` preset leaves `gfx::gles2` off, so `skratch`, `metaballs` and
`marchingcubes` were skipped at configure, as designed, and **GCC 8.3 has still
not compiled them**. That is a tree at `2c15cf2`, not `master`. It is an emulator
run, not a Miyoo Mini: nothing in this paragraph ran on the device.

The source does not name `steam`, so whether "desktop" includes it is not
recorded. The planning index and target-validation treat it as outside the
scope. Either way it has never been configured: there is no `build/steam` in
this tree as of 2026-10-16.

## The three constraints that actually matter

### 1. C++17 is the ceiling, and GCC 8.3 sets it

The Miyoo Mini toolchain
([union-miyoomini-toolchain](https://github.com/shauninman/union-miyoomini-toolchain))
bundles the **GNU Toolchain for A-profile 8.3-2019.03** — that is **GCC 8.3**.
It is the oldest compiler in the matrix, so it defines the language floor for
all shared code.

GCC 8.3 has good C++17 language support but an incomplete C++17 library. What
this rules out:

| Not available | Needs | Use instead |
|---|---|---|
| `std::from_chars` / `to_chars` for **float/double** | GCC 11 | `strtod` / `strtof` / `snprintf` |
| `std::span` | GCC 10 (C++20) | pointer + length, or a small local `span` |
| Ranges, concepts, `<=>`, `consteval` | GCC 10+ (C++20) | — |
| Parallel STL (`std::execution`) | needs TBB | — |
| `std::filesystem` **without** `-lstdc++fs` | GCC 10 | link `stdc++fs` explicitly on this target |
| `<ascii>` — ASCII character classification | C++26 ([P3688](https://www.open-std.org/jtc1/sc22/wg21/docs/papers/2026/p3688r6.html)) | `engine/util/include/agnus/util/ascii.hpp`, which borrows P3688's names |

Integer `std::from_chars` **is** available in GCC 8. `std::optional`,
`std::variant`, `std::string_view`, structured bindings, `if constexpr`,
`std::not_fn`, and fold expressions are all fine. Inline variables are available,
which is what lets `agnus/util/ascii.hpp` expose `inline constexpr` predicate objects.

> This is why [util/number.hpp](../engine/util/include/agnus/util/number.hpp) dispatches on type:
> integers go through `std::from_chars`, which GCC 8 has and which is
> locale-independent, while floating point falls back to the `strtod` family. It is
> the one place in the tree that has to care, and `util::from_string` is what
> everything else — the OBJ loader, `util::xml`, TMX — calls instead.

> **Do not use `<cctype>` for parsing.** `::isspace` and friends are
> locale-dependent, take `int`, and are undefined for negative `char` — and `char`
> is signed on the x86-64 dev box but **unsigned** on both ARM targets, so the same
> asset byte takes a different path on the dev box than on any device. Use
> `util::ascii_*`. `SDL_isspace` is not an alternative: SDL forwards it to
> `::isspace` whenever `HAVE_CTYPE_H` is set, which is every target here. Full
> reasoning in
> [planning/2026-07-25-cxx17-modernization § Decisions](../planning/2026-07-25-cxx17-modernization/README.md).

### 1a. No iostreams in shipped code

`<iostream>`, `<fstream>`, `<sstream>` and `<iomanip>` are not to be included by
anything that ships. They cost far more than they look like they do, and the cost
lands on the most constrained target.

Measured on armv7, statically linked at `-Os`:

| Program | Stripped size |
|---|---|
| `<cstdio>` only, including `%f` conversions | 366,948 |
| + iostreams (one `std::cerr <<`) | 963,240 |
| + fmt 12.2.0 instead (header-only) | 901,576 |

So iostreams add **596 KB**, roughly 1.6× the entire `<cstdio>`-only C++ runtime
floor. The real saving is larger than that in practice: removing them from
`agnus/util/logging.hpp` took the armv7 `agnus-probe` from 3,014,624 to 2,148,792
bytes — **865 KB, 28%** — because the locale transliteration tables and the C++
demangler went with them.

`util::logging` is printf-style for this reason. Format strings are still checked
at compile time, because each function carries
`__attribute__((format(printf, 1, 2)))` and the build enables `-Wformat=2`.

Two related findings worth not re-deriving:

- **`std::print` is not an option.** It is C++23 and needs GCC 14; `std::format`
  needs GCC 13. The *host* GCC 12.2 has neither header, so this is not merely a
  GCC 8.3 limitation.
- **fmt is not the escape either.** As the reference implementation of both, it
  looks like the obvious modern answer, but measured above it costs 522 KB over
  plain `printf` and is only ~60 KB better than the iostreams it would replace —
  it reaches the same glibc locale and demangler machinery through its exception
  and RTTI paths. `-fno-exceptions` recovered about 4 KB. That is fmt's default
  configuration, not a tuned one.

### 2. The glibc forward-compatibility trap

This is the single most common way handheld builds fail, and it fails at
*runtime*, not build time.

Debian 12 has glibc 2.36. If you cross-compile with Debian's
`arm-linux-gnueabihf-g++`, the resulting binary carries `GLIBC_2.36` symbol
requirements. Copy it to a handheld running an older glibc and you get:

```
./mygame: /lib/libc.so.6: version `GLIBC_2.36' not found
```

Debian 12's cross-GCC is therefore **compile-check only**. It is genuinely useful
for that — catching `-Werror` breakage and ABI mistakes fast without spinning a
container — but never ship its output. **The `h700-sysroot` route is not an
exception to that** ([§ 2a](#2a-the-h700-route-a-glibc-231-sysroot-and-an-sdl2-that-brings-its-own-backends)):
it does not use Debian 12's compiler at all. It compiles with **Debian 11's own
GCC 10 cross toolchain** against Debian 11's arm64 libraries, inside a container
this repository defines (`devices/docker/h700.Dockerfile`, apt pinned to one snapshot),
so the glibc it asks for is 2.31 and not 2.36. That route is a decision of the
h700 work, and the rule it meets was **ratified by the operator on 2027-01-01**
in the short form of CLAUDE.md constraint 2, decision `dq-2aa6fea6e494`
(relayed by the coordinator, message `c-a88e245af875`; **relayed**, not seen by
this document's author). CLAUDE.md now says the constraint is the glibc floor of
the oldest firmware targeted, and that Debian 12's cross-GCC is the
compile-check tool. The route's glibc ceiling is now a result as far as a
container goes: on 2026-12-30 the operator's third run built the image,
compiled and linked with the real GCC 10.2.1 against bullseye's glibc 2.31, and
`glibc_floor` measured the highest `GLIBC_` at 2.29
(`cmd-20261230T215317Z-a581cb18fc00`). Nothing has run on a device.

To find a device's actual glibc, on the device:

```sh
ldd --version | head -1
# or, if ldd is a busybox stub:
strings /lib/libc.so.6 | grep -oE 'GLIBC_2\.[0-9]+' | sort -Vu | tail -1
```

**Miyoo Mini Plus (OnionOS): at least 2.28, exact version not recorded.** That
is a floor proven by a load, not a reading of the device's libc. The `orchard`
in `pkg/wreel-0.2.0-onion.tar.gz` (GCC 8.3, 2,287,508 bytes) requires
`GLIBC_2.28` — `readelf -V` lists it in `.gnu.version_r`, and `fcntl64` is a
non-weak undefined symbol at that version — and the same-sized binary loaded and
exited 0 on the device on 2026-10-06 (root `stdout.log`, untracked;
[results.md § 2026-10-06](../planning/2026-07-25-target-validation/results.md#2026-10-06--orchard-first-run-on-the-device)).
The 2.28 figure is also the toolchain sysroot's glibc
([results.md § step 3](../planning/2026-07-25-target-validation/results.md#2026-07-27--step-3-gcc-83-compiles-this-codebase-after-one-fix)),
so binaries from that container cannot exceed it. No device output of either
command above is recorded, and stock firmware has not been checked separately.

Shippable device binaries come from a container whose compiler and libc are old
enough for the oldest firmware targeted, and pass a ceiling test where one
exists: for the Miyoo Mini that is the device SDK container, for `h700` the
container of § 2a. Static-linking `libstdc++` and `libgcc`
(`-static-libstdc++ -static-libgcc`) removes the *C++* runtime half of the
problem but not the libc half.

**Where each target stands against that rule.** The ratified text asks every
shippable build to come from a container whose compiler and libc are old enough
and to pass a ceiling test where one exists. It asks **a new shippable target**
for a container pinned as `h700`'s is and a ceiling test where one can be
written. The targets differ in how far they meet that:

- `h700` (`devices/docker/h700.Dockerfile`, `scripts/h700-docker.sh`): pinned (base image
  by digest, apt by one `snapshot.debian.org` state, CMake and patchelf by
  SHA-256), **compiler-guarded** (a shippable h700 configure refuses GCC 11 or
  newer) and **ceiling-tested** (`glibc_floor`, ceiling 2.31, label `shippable`).
- `miyoomini` (`devices/docker/miyoomini.Dockerfile`, GCC 8.3 against glibc 2.28): **not
  pinned**. Its base image is built locally from an unpinned `git clone` of
  `union-miyoomini-toolchain`, and its CMake, Ninja and patchelf are fixed by
  version but downloaded with no checksum. It has **no** automated glibc ceiling
  test. One binary from it loaded on a device.
- `rk3326`: **not shippable, and the build does not say so.** It is outside the
  validated build scope, yet `aarch64-handheld.cmake`'s "Device sysroot" mode
  still labels the build shippable (no `-compile-check` in the bundle name,
  "SHIPPABLE" in that file) and takes whatever `aarch64-linux-gnu-g++` is on
  `PATH`, by default Debian 12's GCC 12, with no compiler guard and no
  `glibc_floor`. Do not trust that label: a sysroot bundle for `rk3326` is
  compile-check until it gets a pinned container and a ceiling test, as `h700`
  has.

> **The Miyoo Mini has its own reference document.** Everything learned about
> that platform from running on it — the vendor SDL2 forks and what they can and
> cannot do, the presentation pipeline, the firmware's audio and input
> behaviour, the measured costs, and the alternatives that were considered and
> rejected — is in [MIYOO-MINI.md](MIYOO-MINI.md), with sources. The two
> constraints below are the ones that change decisions elsewhere in this file.

### 2a. The H700 route: a glibc 2.31 sysroot, and an SDL2 that brings its own backends

Decided 2026-12-30 in
[planning/2026-12-29-h700-handheld](../planning/2026-12-29-h700-handheld/README.md)
(decisions 1 and 2), where the reasoning is. Decision 1 was revised twice the
same day: from the host's GCC 12 to bullseye's GCC 10, and then from a custom
sysroot downloader to a pinned bullseye container (below). This is the record of
what was chosen and pinned, and of what was and was not verified. The shippable build
is the `h700-sysroot` preset, run by `scripts/h700-docker.sh` inside the
container `devices/docker/h700.Dockerfile` defines; its commands are in
[DEVELOPMENT.md § Anbernic H700](DEVELOPMENT.md#anbernic-h700). **The operator ran that
script three times on 2026-12-30, and the third exited 0**
(`cmd-20261230T191916Z-1bb290c75d4f`, exit 128: the container's git found the
linked worktree's gitfile, fixed by `a36c2a1`; `cmd-20261230T213248Z-e238a7a5ab13`,
exit 1: configure passed and 674 of 675 build steps completed, the one failure
`tests/test_json.cc`, three `-Werror=unused-result`, D46, fixed by `038d5f4`;
`cmd-20261230T215317Z-a581cb18fc00`, exit 0 in 59.8 s). So the image, the build
in it, `ctest` (33/33 under qemu with Debian 11's arm64 libc) and the bundle have
run, in the image. **Nothing has run on a device**, the wrapper's Ctrl-C has not
been exercised against a real Docker CLI, the survey has not run against the
shippable bundle. **A fourth run, the operator's final gate on 2027-01-01**
(`cmd-20270101T150443Z-98fd45d521aa`, on `2c15cf2`, docs-only over `038d5f4`),
also exited 0, but compiled nothing (ninja had no work): it re-ran `ctest`
(33/33, `glibc_floor` included) and re-bundled, so it adds no compile evidence
beyond run 3's. Its command also ran `miyoomini`: see [below](#the-miyoomini-gate-2027-01-01).

**The floor is glibc 2.31.** The figures below are **relayed** from web research
done on 2026-12-29 and are unverified on a device. The stock figures disagree:
one secondary (S) snippet gives glibc 2.35 and SDL 2.0.12, and the Grout pull
request (run on V1.2.4) gives SDL 2.28.5 on a Debian bookworm base.

| Firmware | Userland | glibc | SDL2 | Video path |
|---|---|---|---|---|
| Stock Anbernic | aarch64 from V1.1.4-240626 (Plus, 2024, H), V1.0.5-240625 (SP), V1.0.5-240729 (RG28XX), not researched for the RG40XX; older firmware versions 32-bit | at least 2.35 either way: Ubuntu 22.04 on V1.1.4 (S) / Debian bookworm on V1.2.4 (Grout PR) | 2.0.12 (S) / 2.28.5 (Grout PR) | vendor 4.9 kernel, Mali blob, fbdev |
| muOS (Supernova 2612) | aarch64 | not found | not found | `mali` fbdev SDL driver; KMSDRM "not available" |
| Knulli | aarch64 | ~2.43 (buildroot HEAD; release pin unverified) | 2.32.10 with `--enable-video-mali` | Mali fbdev |
| ROCKNIX (`next`) | aarch64 | 2.44 | 2.32.10, KMSDRM + Wayland | mainline, Panfrost or Mali, Wayland compositor |
| PortMaster (runtime layer) | — | documents 2.31 as the floor ports should target | per port | — |

2.31 is below every figure found, and it is the floor PortMaster asks ports to
target. It is also Debian 11's glibc, which is why the sysroot is bullseye's;
Debian 12's 2.36 is the trap in [§ 2](#2-the-glibc-forward-compatibility-trap).

**The route.** Bullseye's own **GCC 10 aarch64 cross toolchain**, still with
`-static-libstdc++ -static-libgcc`, in a **pinned Debian 11 (bullseye) container**.
The compiler is `g++-aarch64-linux-gnu` 4:10.2.1 from bullseye's apt; the
"sysroot" is the container's own root directory (`AGNUS_SYSROOT=/`), where
`libc6:arm64`, `libc6-dev:arm64` and the arm64 `-dev` packages of the libraries
SDL2 loads at run time are installed beside the amd64 ones by Debian multiarch.
It provides glibc, the kernel headers, and the headers, `.pc` files and `.so`
symlinks of KMSDRM, EGL/GLES, ALSA, PulseAudio, udev, Wayland and xkbcommon. It
does **not** provide SDL2 (built from the pinned source), the Mali userspace, or
a copy of the firmware; `wayland-scanner` runs from the host side of the
container (`libwayland-bin`). It is not a device image because that would tie the
build to one firmware release.

**The decision, and what it replaced** (revised 2026-12-30). The route was first
a custom downloader: `scripts/h700-sysroot-fetch.sh` fetched the sysroot and the
compiler `.deb`s from `snapshot.debian.org`, verified them with `gpgv` and
SHA-256 and locked them, and `scripts/h700-sysroot.sh` unpacked and relocated
them into the cache. **The operator refused that downloader** (decision
`dq-34cdbe5e32e4`, raised in the coordinator's session; relayed, not seen here)
and chose Docker, and the repository already uses Docker for `miyoomini`
([devices/docker/miyoomini.Dockerfile](../devices/docker/miyoomini.Dockerfile)). The scripts, the
package lists and the locks are gone. The compiler stays bullseye's GCC 10 and the
floor stays glibc 2.31; what changed is where they come from. Rejected, one line
each:

- **The custom downloader**: refused by the operator, and it left the compiler's
  relocation to scripts that had only ever run against a fixture, where apt
  installs bullseye's packages as they are.
- **Plain apt in a private configuration on the dev box** (a second sources list
  and state directory aimed at the snapshot): puts the host's apt, dpkg and
  multiarch state in the build, so the result depends on the machine, where a
  container is the same for everyone. Not tried.
- **mmdebstrap**: builds the bullseye arm64 root only, so the compiler and the
  host tools still need somewhere to live, and `command -v mmdebstrap` found
  nothing on the dev box (**run**, 2026-12-30). Not tried.

The operator was offered all three as one question: plain apt (recommended by
the lead), mmdebstrap, or a Docker image. They chose Docker, noting that the
repository already relies on it for `miyoomini` (relayed). So what is the
operator's is the choice of Docker and that observation. The
refusal of the downloader is theirs too (above). Everything else in this list,
including each one-line reason for rejecting an alternative, is this record's own,
written when the route changed.

**The pins, and why each** (CLAUDE.md asks that each say why). Read from the
files, not run:

| Pin | Value | Why |
|---|---|---|
| Base image | `debian:bullseye-20240904@sha256:8ccc486c29a3ad02ad5af7f1156e2152dff3ba5634eec9be375269ef123457d8` (the multi-arch index digest) | The dated tag, not the moving `bullseye`: Docker's Debian images are built by debuerreotype, which runs `full-upgrade` before export (read), so a 2026 `bullseye` already holds security versions newer than the apt snapshot below (for example perl 5.32.1-4+deb11u4, 2024-10-21, against the snapshot's deb11u3, and libc6 2.31-13+deb11u12 and later against deb11u11). apt does not downgrade, and `libc6:arm64`, being `Multi-Arch: same`, must equal the image's `libc6:amd64`, so that base would fail `apt-get install`. The dated tag was pushed 2024-09-04, before the snapshot. The digest is Docker Hub's tag API, `hub.docker.com/v2/repositories/library/debian/tags/bullseye-20240904`, `"digest"` and `tag_last_pushed` 2024-09-04T23:25:57Z, read raw on 2026-12-30 (**read**); it equals the one a reviewer got through a summariser. The version dates for perl and glibc are **relayed** from snapshot.debian.org. A wrong digit fails at `FROM`, not silently |
| Archive state | apt's only sources are the three suites the base image's own `sources.list` names, each at `20240915T000000Z`, each `[check-valid-until=no]`: `snapshot.debian.org/archive/debian/` `bullseye main` and `bullseye-updates main`, and `snapshot.debian.org/archive/debian-security/` `bullseye-security main` | Reproducibility: a rebuild resolves the same package versions. All three suites, because the image holds packages from all three, and apt cannot install a package whose dependency (`perl-base (= ...)`, or the `Multi-Arch: same` `libc6`) is at a version the sources do not offer. The date is on or after the base image's build (2024-09-04), and after bullseye's last point release, 11.11 (the `bullseye` `Release` at that timestamp reads `Version: 11.11`, `Date: Sat, 31 Aug 2024`, read through WebFetch by two agents earlier the same day). The `bullseye-security` and `bullseye-updates` `Release` files at that timestamp exist, dated 2024-09-14 (**read**, raw, 2026-12-30), and the security archive has a `main/` directory (its `Release` says `Components: updates/main`, and `updates` there is a link to `.`; the usual `bullseye-security main` line is the one used). Glibc stays 2.31 and GCC 10.x in all three: bullseye never leaves 2.31 and 10.2.1, and the image's last step still fails the build otherwise. `check-valid-until=no` because a snapshot's `Release` expired long ago; http transport because the base image has no CA certificates yet, so what vouches for the packages is the signed `Release`, checked by apt against the base image's keyring. **It verified: run 1's `docker build` succeeded** |
| Compiler | bullseye's `gcc-aarch64-linux-gnu`, `g++-aarch64-linux-gnu` and `binutils-aarch64-linux-gnu`, 4:10.2.1 | Bullseye's own GCC 10, whose runtime was built against glibc 2.31. The image's last step fails the build unless `g++` reports 10.x |
| glibc | `libc6:arm64` and `libc6-dev:arm64`, required to be 2.31-* | The floor. The same step fails the build otherwise, and `ctest`'s `glibc_floor` measures the result |
| CMake | 3.31.6, Kitware's x86_64 release binary, SHA-256 `5a1133ff103c71eb5120e2cc3de922733e7d8a26a98ae716397e8676adb367bf` | The presets need 3.21 and bullseye has 3.18. The release binary is what `devices/docker/miyoomini.Dockerfile` takes too. The digest is from Kitware's `cmake-3.31.6-SHA-256.txt`, compared against the raw bytes of that file (**run**) |
| patchelf | 0.19.1, x86_64 release, SHA-256 `a6818fef80128fb354423234ecacdcca3e993913d774e5d8346bc63f70fed4cf` | `bundle-portmaster` uses it to drop unused `NEEDED` entries and clear RUNPATH, and skips both without it. The release publishes no checksum file; this is the digest GitHub's API records for the asset, relayed through WebFetch's summariser (**relayed**). A mismatch fails `sha256sum -c` in the build |
| Ninja | bullseye's `ninja-build` 1.10.1, from apt | Ninja publishes no checksum for its release binaries, and apt's signed index is a stronger check than none. CMake 3.31 needs 1.10 |
| Git | bullseye's 2.30.2 | Two things. It ignores the `GIT_CONFIG_COUNT`/`KEY`/`VALUE` variables `cmake/Dependencies.cmake` uses to point FetchContent at the read-only dependency cache: they are in git 2.31's `git-config` documentation and not in 2.30.2's (**read**, both raw). And it refuses the file transport for submodules: Debian's `1:2.30.2-1+deb11u1` onward backports CVE-2022-39253 (the Debian security tracker's bullseye row, **read**), whose patch removes `file` from the always-allowed transports (the patch's `transport.c` hunk, **read**), so `protocol.file.allow` defaults to `user`, and `git submodule` sets `GIT_PROTOCOL_FROM_USER=0` (v2.30.2's `git-submodule.sh`, **read**). FreeType (under SDL2_ttf) and libxmp (under SDL2_mixer) are submodules cloned from `file:///cache`. The container script therefore writes `url.insteadOf` for the cache, `protocol.file.allow always` and `safe.directory '*'` into its own global git config, and the `Dependencies.cmake` pair for `protocol.file.allow` does nothing under 2.30. **Run 2's configure cloned the dependencies from `/cache` under 2.30 (relayed)** |

Not a pin: no ccache is installed in the image (`HOME` is `/tmp` there and nothing
requires it).

**Why GCC 10 and not Debian 12's GCC 12**, which the route first used (evidence
run by the lead, 2026-12-30): `aarch64-linux-gnu-nm` on GCC 12's cross runtime
shows `libgcc_eh.a(unwind-dw2-fde-dip.o)` needing `_dl_find_object`
(`GLIBC_2.35`), and `libstdc++.a` needing `__libc_single_threaded` (29 members,
`GLIBC_2.32`) and `arc4random` (`GLIBC_2.36`). A static link carries them in, so
the floor cannot be met. A reviewer read in GCC 12's `unwind-dw2-fde-dip.c` (GCC
PR 104207 and 100140) that if `_dl_find_object` fails `_Unwind_Find_FDE` returns
NULL with no fallback, so a stub would make every `throw` call `std::terminate`,
and this tree throws (`posix::wrap()`); that is read, not run. Shims were
rejected: they fix the symptom, and the unwinder one is delicate. Bullseye's
GCC 10 runtime was built against glibc 2.31, and GCC 10 is above the GCC 8.3
floor, so C++17 is unaffected. **The cost:** the compile-check presets keep
GCC 12, so compile-check and shippable no longer share a compiler and a
`-Werror` warning can differ between them, as it can for `miyoomini`'s GCC 8.3;
the shippable build is what catches it. **Shown 2026-12-30** (the operator's third
run): GCC 10.2.1's runtime, linked statically, and the bundled `libSDL2` ask for
at most `GLIBC_2.29` (`sprites`: `GLIBC_2.17`),
under the floor of 2.31.

**GCC 10 is enforced, not left to the preset.** A shippable h700 build is made
only through bullseye's GCC 10, and **the `h700-sysroot` preset is the documented
route to it.** Because `cmake --preset h700 -DAGNUS_SYSROOT=...` is also
labelled shippable by the build (a sysroot sets the label) and would otherwise
have found Debian's GCC 12 on `PATH`, `devices/toolchains/h700.cmake` and
`cmake/ProjectOptions.cmake` apply the rule to every h700 configure that has a
sysroot, whichever way it was reached:

- whenever `AGNUS_SYSROOT` is set on h700, not only under
  `AGNUS_SYSROOT_REQUIRED`, `AGNUS_TOOLCHAIN_PREFIX` must be set and
  `<prefix>gcc` must exist, else the configure stops with a message naming
  `scripts/h700-docker.sh`. There is no default path: the image sets
  `AGNUS_H700_TOOLCHAIN=/usr/bin/aarch64-linux-gnu-` and the preset reads it;
- the prefix must be an **absolute** path, since a relative one such as
  `aarch64-linux-gnu-` is looked up on `PATH`, where GCC 12 is; a relative prefix
  is a configure error;
- after `project()`, a shippable h700 build (`AGNUS_BUILD_IS_SHIPPABLE`) stops
  with a one-line reason if `CMAKE_C_COMPILER_VERSION` or
  `CMAKE_CXX_COMPILER_VERSION` is **11 or higher**.

The effect on anyone who used the bare route: `--preset h700 -DAGNUS_SYSROOT=...`
with no `-DAGNUS_TOOLCHAIN_PREFIX=<absolute prefix>` now fails at configure where
it used to build with GCC 12 and label the zip shippable. `rk3326` is not
affected: all of it is gated on `AGNUS_TARGET_ID` being `h700`, and its
compile-check configure log was checked. **What was run**: the failure paths, and
the success path against a wrapper that makes the host's GCC 12 report 10.2.0 to
CMake's compiler-id probe; the version guard's positive path rests on that
wrapper alone **in the tree that wrote it**; bullseye's real GCC 10.2.1 then passed
it at the configure of the operator's runs 2 and 3 (2026-12-30). The guard tests the compiler's reported version, not the
glibc it will need: `glibc_floor` is still what measures that.

**What only the operator's run could settle**, as written before it, and what it
showed (2026-12-30; each item is answered by runs 1 to 3 above):

- that apt resolves the arm64 `-dev` set beside the amd64 packages at the
  snapshot (the `Multi-Arch` fields were read from Debian sources, not the full
  dependency closure), and that the snapshot's `Release` verifies against the
  base image's keyring;
- the two `sha256sum -c` lines and the final version-check step of the Dockerfile;
- that bullseye's pkg-config 0.29.2 prints what the `/` confinement check expects
  (a `libdrm` `libdir` of `/usr/lib/aarch64-linux-gnu`), that CMake under
  `--sysroot=/` finds every SDL2 backend, and that the backend check passes;
- that GCC 10 links with its `libc6-dev-arm64-cross` libraries first and still
  meets `glibc_floor` (2.31);
- that qemu 5.2 runs the 31 tests with `-L /` (it ran 33: 100% passed);
- that git 2.30 clones from the `file://` cache (configure passed in run 2);
- the evidence block's values: compiler 10.2.1, highest `GLIBC_` 2.29 for
  `coppers`, `orchard`, `wreel-probe` and the bundled `libSDL2-2.0.so.0` and 2.17
  for `sprites`, `NEEDED` `libSDL2-2.0.so.0` (bundled), `libm`, `libc`, and
  `libdl` and `libpthread` for SDL, and, for run 3 only, zip
  `pkg/wreel-0.2.0-h700-portmaster.zip`, SHA-256
  `3fcf950c56d300e161bedd32297fa024ddc8ab0eb7e3b64e8bcdc163d634f168`.

**The zip's hash belongs to the run that built it.** The zip is not byte-stable
across runs: run 3 (`cmd-20261230T215317Z-a581cb18fc00`, on `038d5f4`) gave
`3fcf950c…f168` and the final run (`cmd-20270101T150443Z-98fd45d521aa`, on
`2c15cf2`) gave
`0408d64c8c13d041b36b5b6717bc3ef9cfbd71b778cbe3bc01271d93f54ec396`, with the same
binaries and the same `GLIBC_` figures. Entry mtimes are the likely cause; that
was **not established**. A zip is verified against the hash printed by the run
that built **that** zip, never against one quoted in a document; the last
`sha256sum` line in that run's log is the one for the file it left in `pkg/`.
The bundle's contents are the comparison that survives a rebuild (`unzip -l`,
`readelf -V` on each binary), not the archive's hash.

**Known, harmless log warnings** (runs 2 and 3): CMake's "Compatibility with CMake
< 3.10 will be removed from a future version of CMake" from SDL2's
`CMakeLists.txt` and from the FreeType that SDL2_ttf vendors, both upstream's
`cmake_minimum_required`; and, in run 2's build, `wayland-scanner` DTD warnings on
SDL's `wayland.xml` at `type="destructor"`, because bullseye's 1.18.0 scanner
predates that attribute. Neither fails a build or changes a test (the scanner's
are relayed from run 2's record: run 3 was incremental and its log has none).

**SDL2: the pinned 2.32.10, shared, with its backends loaded at run time.** In
sysroot mode only, SDL2 is built `SHARED` with KMSDRM, Wayland, ALSA and
PulseAudio on and each `SDL_*_SHARED` on, libudev on (SDL 2.32 always `dlopen`s
it) and OpenGL ES on; X11, desktop OpenGL, JACK, sndio, PipeWire, ESD, aRts, NAS,
D-Bus, IBus, libdecor and libsamplerate are forced **off**, so the feature set
cannot vary with what a sysroot happens to hold. PipeWire is off only because
nobody asked for it; ROCKNIX may want it, and it would need `libpipewire-dev` in
the sysroot. The configure **fails** if SDL's generated `SDL_config.h.intermediate`
lacks any requested backend (SDL itself downgrades a missing one to a warning),
if a `*_DYNAMIC` define is not a versioned soname (`lib...so.N`, since a firmware
may have only `libasound.so.2`), and if `pkg-config` is not confined to the
sysroot. The binaries carry no
build-tree RUNPATH (`CMAKE_SKIP_RPATH`), so the bundle finds its SDL2 through
`LD_LIBRARY_PATH`, and ctest sets that itself.

Shared rather than static so that one binary serves both kinds of firmware: the
BSP-kernel ones (stock, muOS, Knulli), whose Mali fbdev video driver exists only
in their patched SDL2, and ROCKNIX, whose mainline kernel upstream SDL2 should
drive (inferred, not tried). The launcher defaults to the **firmware's**
`libSDL2-2.0.so.0` and falls back to the bundled copy
([H700.md § 5](H700.md#5-switching-sdl)). The cost is that the programs and
their statically linked satellites are built against 2.32 headers, so a
firmware SDL2 older than the newest function called fails to resolve it. The
input route is not one of the places this can bite: every SDL symbol `libagnus_rig.a`
references is documented as available since SDL 2.0.10 or earlier (the newest
are `SDL_LoadFile`, 2.0.10, and `SDL_GameControllerMappingForDeviceIndex`,
2.0.9), because the GUID's CRC and version are decoded locally in
`rig::decode_guid` rather than with `SDL_GetJoystickGUIDInfo`, which is SDL 2.26.
That was checked by reading the `\since` tags of the 2.32.10 headers, **not** by
compiling against 2.0.x headers, which are not in the tree. The shipped code as
a whole does need more than that. **Measured 2026-12-30** on the gate's `h700`
build (`nm` for the undefined `SDL_*` symbols, then the `\since` tags and the
dynapi order of the 2.32.10 sources): `SDL_SetTextureScaleMode` in `gfx` sets a
floor of **SDL 2.0.12**, and with SDL2_image's SVG loader linked (it is, in
`coppers`, `orchard`, `sprites` and `wreel-probe`), `SDL_roundf` (from
`IMG_svg.c`) raises it to exactly **2.0.16**. The method (run): `nm -u` over every
shipped archive (`lib/lib*.a` other than `libSDL2.a`, `libSDL2main.a` and doctest)
and every object file outside `_deps` and `tests/`, then the `\since` tags. The four
programs all contain `IMG_LoadSVG_RW` and `SDL_roundf` (`nm`, run); those binaries
link SDL statically, so that shows only that the SVG loader is linked in, and a
shared-SDL build would show the undefined reference (the shared build in the image exists since 2026-12-30; `nm` on it has not been run). The figure is SDL2_image's own guard,
`#if !SDL_VERSION_ATLEAST(2, 0, 16)` in `src/IMG_svg.c` (release-2.8.12), with
the comment "SDL_roundf() is available starting with 2.0.16". Stock's SDL is
reported as **2.0.12** (one unverifiable secondary snippet) and as **2.28.5** (the
Grout pull request, run on V1.2.4); the sources disagree and neither is picked.
Either is at least 2.0.12. With 2.28.5 every symbol we call resolves. With 2.0.12
the firmware's SDL lacks `SDL_roundf`, and the prediction for each of the four
programs is an `undefined symbol: SDL_roundf` line in the launcher's trace
(`--- library resolution ---`). The program then runs on, because the launcher
runs it with lazy binding ([H700.md § 5](H700.md#5-switching-sdl)), and fails only
if an SVG is decoded; the tree ships no `.svg`. It stops at start only with
`LD_BIND_NOW=1`. The lazy-binding half: for the compile-check binaries (`readelf -d`:
`FLAGS_1: PIE`, no `BIND_NOW`, run), which link SDL statically, and, since
2026-12-30, for the four shipped executables of the operator's third Docker run
(the same `readelf -d` from the host, relayed: `FLAGS_1` is `PIE` only, no
`BIND_NOW`, no `FLAGS NOW`). Whether the launcher's environment sets
`LD_BIND_NOW` for a real run is read (it does not) and not run. Turning `SDL2IMAGE_SVG` off would
lower the floor to 2.0.12; that is an engine change and is not proposed
([planning](../planning/2026-12-29-h700-handheld/README.md)). Only a
Mali-patched SDL2 is reported to draw on the stock kernel (relayed: upstream has
no Mali fbdev driver), so the bundled copy is not expected to draw there and the
firmware's SDL is the only candidate. Stock has no PortMaster (relayed:
PortMaster supports these models only on Knulli, muOS and ROCKNIX), but a launch
path without it is reported: a `.sh` at the top level of `Roms/APPS/` on the TF1
card's FAT partition is listed under App Center > APPS and run as root, with the
payload in a sibling folder. That is relayed (Grout's stock launcher and its pull
request, run on an RG35XX Plus on V1.2.4-260522), rated about 85% for the RG35XX
family and about 65% for the RG28XX, and **untested on a device**; the bundle
ships a survey launcher to measure it
([H700.md](H700.md#start-here-model-firmware-version-copy-survey-demos)). The
operator chose stock as the first target (decision `dq-68a6097fa864`), to probe
its failures and compatibility, so the first run
measures and is not expected to make every demo work.

**Expected to fail, or to need a decision, at the first real build**, from the
people who wrote it, as written before the first run; the outcome of each is in
**Outcome** at its end, from the operator's three runs of 2026-12-30 (the
records, read by the lead; the third run's log read by the builder):

- `docker build` itself: apt resolving the host tools (the second `RUN`, which
  installs git and so perl) and then `libc6:arm64` and the arm64 `-dev` set
  beside amd64 (the third) at the snapshot, either with apt's own message; the
  `Release` files verifying under the base image's keyring; and the two
  `sha256sum -c` lines. **Outcome:** `docker build` succeeded in run 1, so the
  apt resolution, the `Release` verification and both `sha256sum -c` lines
  passed, and the final step's version checks printed GCC 10.2.1, cmake 3.31.6,
  ninja 1.10.1, patchelf 0.19.1, qemu 5.2.0, git 2.30.2, wayland-scanner 1.18.0
  and `libc6:arm64` 2.31-13+deb11u11.
- `libffi`: `wayland-client.pc` names it in `Requires.private`, and `pkg-config`
  fails the whole lookup without `libffi.pc`. `libffi-dev:arm64` is installed
  for that; the image's last step runs `pkg-config --modversion` over the SDL
  backends' libraries and fails the build if one does not answer. **Outcome:**
  every module resolved in run 1.
- The `/` sysroot: Debian's cross GCC searches `<sysroot>/usr/include/aarch64-linux-gnu`
  and `<sysroot>/usr/lib/aarch64-linux-gnu`, and with `--sysroot=/` also its own
  `/usr/aarch64-linux-gnu/include` first (the last was probed on the host's GCC
  12, **run**). So the **cross libc6-dev headers come first**; whether GCC 10's
  link still meets `glibc_floor` is the open question. **Outcome:** it does:
  `glibc_floor` passed in run 3.
- A version need above 2.31 in the GCC 10 runtime, which the decision rules out
  by construction but nobody had measured. `glibc_floor` (below) finds it.
  **Outcome:** none; the highest is `GLIBC_2.29`.
- A `-Werror` warning from GCC 10 that GCC 12 did not raise, or the reverse. The
  wrapper builds with ninja's `-k 0`, so one run lists every such error and not
  only the first. **Outcome:** one, found by run 2: `tests/test_json.cc` discarded
  `nlohmann::json::parse()`'s `warn_unused_result` value three times, which GCC 10
  reports as `-Werror=unused-result` and GCC 12 does not (D46, fixed by
  `038d5f4`). It was the only failure of 675 steps. **Basis for "no other GCC 10
warning":** run 2 compiled 674 of the 675 steps and its only diagnostics were
those three `test_json` errors (read by a reviewer from run 2's full log; that log is not among
the copies kept for the final gate, so it is **relayed** here); run 3
rebuilt `test_json` alone, with 0 warnings; the final run compiled nothing. So
no single run compiled all 675 steps without error.
- The CA bundle, which is bullseye's `ca-certificates` as the snapshot has it
  (the base image has none; the Dockerfile installs it), from 2021, against
  github.com's current certificate chain at the CMake and patchelf downloads.
  `wget -nv` names a TLS failure in the log; `--no-check-certificate` was left out on
  purpose. The SHA-256 lines would catch a wrong file, not a refused connection.
  **Outcome:** no failure. The CMake and patchelf downloads completed in run 1
  (the image built), so the 2021 bundle accepted github.com's chain then.
- glibc 2.31 keeps `libpthread` and `libdl` separate; every build so far used
  2.36, which merged them and hides any missing `-pthread` or `-ldl`.
  **Outcome:** nothing missing: the build linked, and `NEEDED` lists `libdl` and
  `libpthread` for the bundled SDL only.
- SDL generates its Wayland protocol code with the container's `wayland-scanner`
  (bullseye's `libwayland-bin`) and compiles it against bullseye's
  `libwayland-dev`, both built from one source package, so the 1.21-against-1.18
  mismatch the earlier arrangement (host scanner, bullseye headers) risked
  should not arise. **Outcome:** it did not arise: SDL built. The scanner did print
  DTD warnings (below).

**The check.** [`scripts/check-glibc-floor.sh`](../scripts/check-glibc-floor.sh)
reads each ELF's version needs (`.gnu.version_r`, what the loader will demand)
and fails above `--max` (default 2.31). It runs `readelf` under `LC_ALL=C` and
**fails closed**: a binary that needs `libc.so.6` but yields no `GLIBC_` version
exits 2 ("could not read version needs") rather than reporting `ok`, and a
failing `readelf` exits 2 naming the file. In sysroot mode it is the ctest test
`glibc_floor` (label `shippable`), run on every executable and on `libSDL2`; it
is a test, so a build that has not run `ctest` has not run it. Its own tests are
[`scripts/test-check-glibc-floor.sh`](../scripts/test-check-glibc-floor.sh)
(10 cases with a stand-in `readelf`, 8 of which fail against the previous
script), registered as ctest `glibc_floor_script` in sysroot builds only. The
check was exercised on binaries it is *expected* to reject (GLIBC_2.34 to
2.36), and then, on 2026-12-30, **passed on a real 2.31 link**: the image's `ctest`
ran `glibc_floor` and `glibc_floor_script` (both passed) on every shipped
executable and on `libSDL2` (highest `GLIBC_2.29`).

**The compile-check build says nothing about this.** Its configure has no
`PKG_CONFIG_LIBDIR`, so the host's x86 `pkg-config` puts `-isystem /usr/include`
into SDL's aarch64 configure: KMSDRM comes out ON from host headers while ALSA
and libudev come out OFF for want of arm64 libraries. The compile-check SDL
feature set is therefore not representative of the shippable one, in either
direction. It was left as it was and is recorded as D36 in
[defects.md](../planning/2026-07-25-cxx17-modernization/defects.md).

### 3a. On the Miyoo Mini, no texture may be larger than the panel

Measured on hardware 2026-07-27, not inferred. The device's `SDL_Renderer`
reports a **maximum texture size of 640x480** — the panel exactly. Every desktop
driver in this matrix allows 16384, so nothing in the tree had ever come near it.

This is a design constraint, not a curiosity, and it is invisible everywhere else:

- Any atlas, tilemap page or pre-rendered background wider than 640 or taller
  than 480 **cannot be uploaded on this target**. `data/glyphs-16x16.png` is
  320x48 and safe; a 1024-wide sheet would fail.
- A single line of rasterised text can exceed it. `coppers`' HUD did, at ~735px,
  and failed to upload on all 2437 frames of the first device run (D23).
- `SDL_CreateTexture` fails with `Texture dimensions are limited to 640x480`
  rather than degrading, so the symptom is a missing element rather than a
  scaled one.

The related trap is the Mini Flip, and the shape of it was **corrected 2026-07-31**
by reading the driver source rather than a view of it. This section used to say
the geometry is compiled in "with no runtime override", in the `mmiyoo` driver —
wrong on both counts. The shipped driver is `mini`, and it *does* detect the Flip:

```c
if (strstr(buf, "752")) { FB_W = 752; FB_H = 560; ... }   /* SDL_video_mini.c */
```

**What does not follow is the texture cap.** `max_texture_width/height` are
literals of 640 and 480 in `SDL_render_mini.c`, unrelated to `FB_W`/`FB_H`. So on
a Flip this binary drives the 752×560 panel and then refuses to create any
texture wider than 640 — a full-screen `Layer` is impossible, and the failure is
`SDL_CreateTexture` returning an error rather than anything visibly geometric.

The conclusion is unchanged and firmer: **the Flip needs a patched build**, not
merely a differently-configured one. Note also 752, not the 750 this document
carried — the number comes from the driver's own detection. See
[MIYOO-MINI.md § 4.1](MIYOO-MINI.md) and
[planning/2026-07-31-miyoo-sdl2-fork](../planning/2026-07-31-miyoo-sdl2-fork/).

### 3. Miyoo Mini has no GPU

The SSD202D is two Cortex-A7 cores and **no 3D block**. There is no OpenGL, no
GLES, no EGL. Everything is CPU blitting through `SDL_Renderer`, which the vendor
fork routes to its own `MI_GFX` layer.

There *is* a 2D block, and it is better than this project uses. `MI_GFX` does
scaled and rotated blits, rectangle fills, colour-keying and alpha blending in
hardware — the SDL2 port exposes one full-screen copy and stubs the rest, which
is a fact about the port. See [MIYOO-MINI.md § 4.6](MIYOO-MINI.md). "No GPU"
means no programmable 3D pipeline, not no acceleration.

Consequences:

- `gfx::renderer` is not a fallback here, it is the **only** renderer that
  runs, so it has to be good enough to be the baseline
  everywhere. `AGNUS_ENABLE_GLES2` is rejected outright on this target.
- `AGNUS_ENABLE_GLES2` is **rejected** here rather than silently downgraded, and
  `AGNUS_BUILD_DEMOS` turns itself off because `skratch`, `metaballs` and `marchingcubes` need that renderer. The
  2016 fixed-function code that could never compile for this target is gone
  entirely.
- RAM is **128 MB total**, shared with the OS. Asset budgets are tight and
  unbounded caches are not an option.

## Modules

Dependencies run one way. `agnus::rig` is the newest and the one whose boundary is
easiest to get wrong:

| Module | For | Links SDL? |
|---|---|---|
| `posix` | typed errno exceptions | no |
| `util` | tokenizers, number conversion, logging, file I/O, XML | **no, deliberately** |
| `rig` | what a realtime program needs from its surroundings: asset and preference paths, frame timing, input mapping | yes |
| `audio` | sound and music over SDL2_mixer | yes, and hides it |
| `gfx` | `renderer` always, `gles2` where there is a GPU | yes |
| `loaders` | the parsers: animations, OBJ, Sparrow, TMX; each fills a `gfx` type | through `gfx` |
| `loaders_image` | image decoding over SDL2_image; needs no `gfx` | yes, and hides SDL2_image |
| `game` | entity store, collision, camera, level spawn tables; one game's own rules stay in its executable | through `gfx`, which is in its interface |

**Why `rig` exists rather than putting this in `util`.** `util` is generic to any
application on any platform and links no SDL. Asset resolution wants
`SDL_GetBasePath()` and frame pacing wants a sleep, so putting either there would
have put the tokenizer and number tests downstream of a windowing toolkit for the
sake of two functions. The split is by what code is *for*, not by how generic it
looks: `rig` is realtime-application services, and its charter — including what
does **not** belong in it — is stated in [engine/rig/CMakeLists.txt](../engine/rig/CMakeLists.txt),
because a name that broad invites a dumping ground.

`agnus::app` sits above `rig` and `gfx`: the scaffolding a demo's `main()`
repeats (command-line values, the log session, the exception guard, frame
figures, the event pump). `app/gles2` is the harness for the GLES2 demos, a
separate library so that `app` itself builds on targets without `gfx::gles2`.

### Repository layout and the name `agnus`

Two decisions taken together on 2027-01-02, reasoning in
[planning/2027-01-02-restructure-agnus/](../planning/2027-01-02-restructure-agnus/).

- **The engine is named `agnus`** (dq-3af3d9fce1ca), replacing its former name:
  namespace `agnus::`, targets `agnus_<mod>` with aliases `agnus::<mod>`, options and cache
  variables `AGNUS_*`, `agnus-probe`. Git history keeps the old name. The
  dependency cache's default directory follows the variable
  (`AGNUS_DEP_CACHE`), with no fallback to the old directory name.
- **The tree is split along its seams**: `engine/` (one static library per
  module, each exporting only its own headers from
  `engine/<mod>/include/agnus/<mod>/`), `demos/games/` and `demos/visuals/`
  (each demo with its tests), and `devices/` (toolchains, Docker files,
  packaging, the Miyoo Mini SDL2 drivers, `agnus-probe`, diag). `data/`, `cmake/`,
  `scripts/`, `docs/`, `planning/` and the engine tests stay at the top level.
- **`data/` stays one asset root** rather than moving next to each demo: the
  assets are shared between demos and engine tests, the generators in `tools/`
  write only into `data/`, and a per-demo split would change the asset lookup of
  every program. A demo's asset manifest lives in its own `CMakeLists.txt`.
- **The loaders split is by dependency, not into util-only parsers.** The parsers
  fill `gfx` value types, so `agnus::loaders` links `agnus::gfx`; the image loader
  needs SDL2_image and no `gfx`, so it is `agnus::loaders_image`. Making the
  parsers util-only would be a `gfx` data-model change, left as separate work.
- **The package is opt-in**: `find_package(agnus)` works against an install made
  with `AGNUS_INSTALL_PACKAGE=ON`. Its archives are `libagnus_<mod>.a`, because a
  bare `libutil.a` would clash with glibc's `libutil` in a shared `lib/`.

## Graphics renderers

**Renderers are capabilities, not alternatives.** There is no
`-DAGNUS_GFX_BACKEND=<name>` any more: it selected one of two mutually exclusive
implementations of one interface, which was the right model while both were ways
to put pixels on the same screen. The two that survive are not interchangeable, so
a build compiles both and each executable chooses. Full reasoning in
[planning/2026-07-26-gfx-renderer-and-gles2](../planning/2026-07-26-gfx-renderer-and-gles2/).

| Renderer | Built | API | Draws | Status |
|---|---|---|---|---|
| `gfx::renderer` | **always** | `SDL_Renderer` | textures, atlases, tilemaps, text — the game | **implemented** — the baseline |
| `gfx::gles2` | `AGNUS_ENABLE_GLES2` | GLES 2.0 context we own | anything a shader can express; 3D | **implemented**, and `skratch`, `metaballs` and `marchingcubes` render through it. Never run on a device |
| `gl33` | — | GL 3.3 core | — | only if Steam needs something `gles2` cannot give. A GPU marching-cubes demo that would reopen this is planned, not decided: [planning/2026-11-30-modern-gl-demo](../planning/2026-11-30-modern-gl-demo/README.md) |

A window is driven by one renderer or the other. `SDL_Renderer` owns its window's
GL context internally, and mixing our own GL calls into it is possible in
SDL ≥ 2.0.10 but not worth the state-restoration discipline.

### `gfx::renderer`'s driver is not always software

This is the point the old `software` name obscured, and why the namespace was
renamed. SDL picks a **render driver** underneath `SDL_Renderer`:

| Target | Driver | Consequence |
|---|---|---|
| Miyoo Mini | `Miyoo Mini` by default; `software` when forced | no GPU either way. The default reports itself accelerated but is an `MI_GFX` copy with most of the render API stubbed ([MIYOO-MINI.md § 5](MIYOO-MINI.md)); `software` is two Cortex-A7 cores doing the blitting, and is what `orchard` ships on |
| RK3326, H700 | `opengles2` | **hardware accelerated**, same source |
| desktop | `opengl` | whatever Mesa offers |

So the 2D game path is GPU-accelerated on the Mali handhelds without a line of GL
in this project. `gfx::renderer::Driver` selects among `PreferAccelerated` (the
default), `Accelerated` and `Software`; `Context::driver_name()` and
`accelerated()` report what SDL actually gave, and `tests/test_renderer.cc`
asserts the resolution rather than trusting the log line.

`PreferAccelerated` degrades to software rather than failing, for the same reason
`audio::Device` tolerates a missing audio device: a firmware with broken vendor
blobs should still boot into a playable game.

**`AGNUS_TARGET_HAS_GPU` means device capability and nothing else.** It is consumed
by [Dependencies.cmake](../cmake/Dependencies.cmake) to decide whether SDL2 is
built with GL/GLES/EGL at all, so using it to record which *renderer* is ready
silently disables the accelerated driver — which is exactly what had happened to
`rk3326` and `h700` (D18). Renderer readiness is `AGNUS_ENABLE_GLES2`.

**The 2016 backend was not ported forward, and could not have been.** GL 3.3 core
removed the entire fixed-function pipeline it was built on, so `skratch` was
rewritten against `gfx::gles2` rather than migrated: explicit matrices instead of
`glRotatef` on a driver-side stack, `glm::perspective` instead of `gluPerspective`,
shaders instead of immediate-mode state. It is kept deliberately as the worked
example of that difference. A `gl33` renderer, if Steam ever needs something
`gles2` cannot give, would be a rewrite for the same reason.

### What actually gets built

The gates are in [engine/gfx/CMakeLists.txt](../engine/gfx/CMakeLists.txt), and they reach
further than `gfx` itself:

| | always | `+ AGNUS_ENABLE_GLES2` |
|---|---|---|
| `gfx` | `animation.cc`, `atlas.cc`, `tilemap.cc`, `system.cc`, `renderer/` | plus `gles2/` |
| `loaders` | `animations.cc`, `obj.cc`, `sparrow.cc`, `tmx.cc` | — |
| `loaders_image` | `image.cc` | — |
| `rig` | `assets.cc`, `input.cc`, `mappings.cc`, `timing.cc` | — |
| `skratch`, `metaballs` and `marchingcubes` demos | **not built** | built |
| `agnus-probe` | built | built |
| engine tests (a demo's tests follow the demo) | built | built |

`skratch`, `metaballs` and `marchingcubes` are the only things here that need `gles2`. Until
2026-07-27 `skratch`'s requirement was expressed as `WREEL_BUILD_DEMOS=OFF` — which switched off *all*
demos on exactly the targets where a `gfx::renderer` demo is most wanted. The
requirement now sits on `AGNUS_BUILD_SKRATCH`, and `AGNUS_BUILD_DEMOS` is the
umbrella. `metaballs` and `marchingcubes` have their own `AGNUS_BUILD_METABALLS`
and `AGNUS_BUILD_MARCHINGCUBES` with the same condition, separate variables so
that any of the three can be given a stricter one later (a minimum GLES version,
say) without the others following it.

Nothing in `loaders` is gated any more. `obj.cc` used to be, because it filled a
`gfx::ObjModel` holding `GLuint` buffer handles — a text parser that transitively
included `SDL_opengl.h`. It produces `gfx::Mesh` now, so it builds and is tested on
every target including the GPU-less one.

`skratch`, `metaballs` and `marchingcubes` need `gfx::gles2`, so the configure step disables them on a
target without a GPU rather than failing.

## Audio

Audio is a **base requirement**: `agnus::audio` is built unconditionally on every
target, and there is no option to disable it. What varies is the codec set and the
mixer profile.

### The cost model, which is easy to get backwards

Two independent things, often conflated:

| | Controlled by | Costs |
|---|---|---|
| **Codec set** | `AGNUS_AUDIO_CODECS` | **binary size only** |
| **Mixer profile** | `AGNUS_AUDIO_RATE` / `_BUFFER` / `_CHANNELS` / `_VOICES` | **per-frame CPU** |

SDL2_mixer picks a decoder from the file's contents at load time, so a decoder
that never sees a matching file never executes. A FLAC-capable build does not slow
down a game that only plays WAV. Per-frame cost comes from mixing work — rate,
channel count, voice count — which happens in every audio callback regardless of
what is playing.

Measured, `agnus-probe` Release on x86_64:

| Tier | Binary | `libSDL2_mixer.a` | Adds |
|---|---|---|---|
| `minimal` | 2.95 MB | 208 KB | — |
| `standard` | 3.05 MB | 319 KB | Ogg Vorbis |
| `full` | 3.23 MB | 552 KB | + MP3, FLAC |

**`full` costs ~282 KB over `minimal` and zero per-frame CPU.** On a 128 MB device
that is negligible, which is why a FLAC/MP3-capable audio-player build is
essentially free — it is one flag, not a fork.

### Codec tiers

Every decoder here is header-only or vendored, so **no tier adds an external
dependency**: `stb_vorbis`, `minimp3`, `dr_flac`, and libxmp which SDL2_mixer
vendors itself.

| Tier | Formats | Default for |
|---|---|---|
| `minimal` | WAV, MOD/XM/IT/S3M | — |
| `standard` | + Ogg Vorbis | handheld targets |
| `full` | + MP3, FLAC | desktop, Steam |

```sh
# A FLAC-capable player build for a handheld:
cmake --preset miyoomini -DAGNUS_AUDIO_CODECS=full
```

**Deliberately excluded:** Opus and WavPack (need libogg and friends — real
external dependencies), GME, and MIDI. Ask `audio::compiled_codecs()` at runtime
rather than assuming; `agnus-probe` prints it.

> **`SDL2MIXER_MIDI` is not the project's MIDI goal.** It means *playing* MIDI
> files through a synthesiser — FluidSynth or Timidity, plus a soundfont of tens
> of megabytes. The secondary goal is MIDI *input* from a hardware controller via
> RtMidi, a different subsystem entirely. `SDL2MIXER_MIDI` is `OFF`.

### Mixer profile

| | Desktop / Steam | Handhelds |
|---|---|---|
| Sample rate | 44100 Hz | 22050 Hz |
| Buffer | 1024 samples (~23 ms) | 2048 samples (~93 ms) |
| Channels | 2 | 2 |
| Voices | 16 | 8 |

22050 Hz halves mixing work and is ample for tracker music. Smaller buffers
underrun on two Cortex-A7 cores that are also software-rasterising.

### Prefer tracker formats for music

On handhelds, `.mod` / `.xm` / `.it` / `.s3m` are the right default: a song is
tens of kilobytes rather than megabytes, and playback is sample mixing rather than
transform decoding.

One caveat worth recording, because it is a natural assumption. libxmp can report
tracker row/pattern/tick, which would give sample-accurate visual sync — but
**SDL2_mixer does not expose it.** `Mix_GetMusicPosition()` returns seconds only.
Row-level sync would mean driving libxmp directly and bypassing the mixer, noted
as an option in
[planning/2026-07-25-midi-live-visuals](../planning/2026-07-25-midi-live-visuals/).

### No device is not an error

Some handheld firmwares expose no audio output at all. `audio::Device` reports
`available() == false` and `Sound`/`Music` become no-ops rather than throwing, so
a game stays playable in silence instead of refusing to start. A program that
constructs no `Device` never initialises the audio subsystem and pays nothing.

## Pinned dependencies

Fetched and built from source per target, so every target gets identical
library versions. Tags verified upstream.

| Dependency | Pin | Notes |
|---|---|---|
| SDL2 | `release-2.32.10` | SDL2, not SDL3 — SDL2 is what every handheld firmware ships. Static (`SDL2::SDL2-static`) except on `miyoomini` and in `h700-sysroot` mode, where it is shared ([§ 2a](#2a-the-h700-route-a-glibc-231-sysroot-and-an-sdl2-that-brings-its-own-backends)) |
| SDL2_image | `release-2.8.12` | **not** vendored — decodes PNG/JPEG via bundled `stb_image`, so needs no libpng/libjpeg anywhere |
| SDL2_ttf | `release-2.24.0` | vendored FreeType on **every** target; HarfBuzz off |
| SDL2_mixer | `release-2.8.2` | codec set per `AGNUS_AUDIO_CODECS`; vendored libxmp, no external deps |
| nlohmann/json | `v3.12.0` | JSON config and data; replaces RapidJSON |
| pugixml | `v1.16` | Sparrow texture atlases and Tiled TMX maps |
| glm | `1.0.3` | vector and matrix maths; replaces `include/math/vector.hpp`. Debian 12 ships `0.9.9.8` |
| doctest | `v2.5.3` | test framework; single header, no per-target build |

Three things about this that are easy to get wrong, and are settled here:

- **The satellites link static everywhere; SDL2 itself is a per-target choice.**
  `BUILD_SHARED_LIBS=OFF` is forced before the SDL satellites are populated. Left
  to their defaults they build shared and link `SDL2::SDL2` while a static build
  links `SDL2::SDL2-static`, which CMake rejects at generate time as a
  `COMPATIBLE_INTERFACE_BOOL` conflict on `SDL2_SHARED`. Static builds also
  rename the targets to `SDL2_ttf::SDL2_ttf-static` and
  `SDL2_image::SDL2_image-static`, so [Dependencies.cmake](../cmake/Dependencies.cmake)
  resolves the names rather than hard-coding them.

  **`AGNUS_SDL2_LINKAGE`** (added 2026-08-01) carries the SDL2 half, and the two
  values are not the same kind of decision:

  | | | |
  |---|---|---|
  | four targets | `STATIC` | a **preference**. One binary is easier to put in a Steam depot or on an SD card, and it keeps us off whatever library set a firmware ships while we hold a glibc floor |
  | `miyoomini` | `SHARED`, forced | an **obligation**. The SSD202D drivers grafted into that build carry steward-fu's LGPL-2.1 header, and the licence requires that a user can relink against a modified copy. It does not relax because packaging tooling improves |
  | `h700-sysroot` | `SHARED`, forced | a **requirement of the route**, not of a licence: one binary has to reach both firmware families, so the loader, not the build, chooses between the firmware's SDL2 and the bundled one |

  The satellites are unaffected either way: SDL2_image, SDL2_ttf and SDL2_mixer
  are zlib-licensed and consume the SDL2 API rather than the display, so none of
  that reasoning reaches them. They link SDL2 `PRIVATE` and behind
  `$<BUILD_INTERFACE:>`, and a static satellite asserts nothing about SDL2's
  linkage — which is what lets one vary under the other.
- **FreeType is vendored on all targets, not just cross builds.** There is no
  `stb` fallback for font rasterising, so keying vendoring on
  `CMAKE_CROSSCOMPILING` would make desktop builds require `libfreetype-dev` and
  every device sysroot carry a matching FreeType — defeating the point of pinning.
  `GIT_SUBMODULES` is narrowed to `external/freetype` so SDL2_ttf's ~30 MB
  HarfBuzz submodule is never cloned.
- **CMake 4.x needs a policy floor for dependencies.** CMake 4.0 removed support
  for `cmake_minimum_required(VERSION < 3.5)`, and SDL2_ttf's bundled FreeType
  still declares one. `CMAKE_POLICY_VERSION_MINIMUM` is set to 3.5 for dependency
  builds only. Debian 12's CMake 3.25 never hits this; newer hosts do.

### JSON: why nlohmann/json

RapidJSON is out. Its only tag is `v1.1.0` from **2016**, and upstream has been
dormant since **February 2025**. The original build made this worse by pulling
`master` *unpinned* from `miloyip/rapidjson`, an org that has since moved to
`Tencent/rapidjson`.

nlohmann/json was chosen on support breadth, which is the metric that matters for
a dependency this project will lean on for years:

| | Stars | Last push | Compiler matrix | Debian |
|---|---|---|---|---|
| **nlohmann/json** | 50k | active | **GCC 4.8 – 14.2**, documented | `nlohmann-json3-dev` |
| yyjson | 3.8k | active | — | none |
| picojson | 1.2k | 2024-07 | — | none |

It is the only candidate whose published support matrix explicitly spans this
project's **GCC 8.3 floor** (see
[§ C++17 is the ceiling](#1-c17-is-the-ceiling-and-gcc-83-sets-it)), and being
packaged as `nlohmann-json3-dev` on bookworm means host builds can skip the
fetch entirely.

**Comments in config files.** JSON has none, which is normally a real problem for
hand-edited settings. nlohmann/json sidesteps it — since 3.9.0, `parse()` takes
an `ignore_comments` flag:

```cpp
auto cfg = nlohmann::json::parse(text, nullptr, true, /*ignore_comments=*/true);
```

That removed the main reason to add a second config format (TOML) alongside
JSON, so the project stays on one format and one library.

**Rejected, and why:**

| Candidate | Reason |
|---|---|
| glaze | requires **C++23** / GCC 13+ — unreachable on the GCC 8.3 floor |
| simdjson | compiles fine, wrong shape: its SIMD advantage doesn't exist on armv7 Cortex-A7, and it is tuned for multi-megabyte documents, not 45-byte config |
| Boost.JSON | standalone mode removed in Boost 1.81; pulling Boost onto a 128 MB device is against the grain |
| cJSON / jsoncpp | viable but no advantage over the above |

**Wrap it, don't spread it.** JSON access goes behind a `util::json` facade
rather than letting `nlohmann::json` into module signatures — the same pattern
[`util::File`](../engine/util/include/agnus/util/file.hpp) uses over POSIX `open`/`read` and
[`posix::wrap`](../engine/posix/include/agnus/posix/errors.hpp) uses over `errno`. That keeps a
future swap contained and matches how the rest of the tree is built.

**What this unlocks.** JSON remains the format for configuration and for the MIDI
controller mapping files.

> **Superseded, 2026-07-25.** This section used to argue that converting the
> Sparrow atlases to JSON would revive `engine/loaders/sparrow.cc` "without needing an
> XML parser at all, avoiding a second dependency decision". That is no longer the
> direction: XML is supported natively and JSON support is unaffected. See
> *XML: why pugixml* below.

### XML: why pugixml

Two asset formats in the 2D pipeline are XML and are not ours to redefine:
**Sparrow texture atlases** (what TexturePacker and ShoeBox export, and what
`data/jetpackdude.xml` already is) and **Tiled TMX** maps. Supporting them as
authored means reading XML rather than asking artists to convert on the way in.

[engine/loaders/sparrow.cc](../engine/loaders/sparrow.cc) reads them through
`util::xml`.

**Why not hand-roll it.** Sparrow's subset is trivially regular — a tag name and
quoted attributes — and could be read in under 200 lines over the existing
tokenizers. TMX is not: external `.tsx` tileset references, object layers,
properties, and multiple layer-data encodings. Hand-rolling that is a parser
project with a long tail of malformed-input handling, and it would be ours to
maintain.

**Why pugixml over tinyxml2.** Both are MIT, both clear the GCC 8.3 floor, both
cross-compile with no further dependencies. Static footprint was measured on
armv7 rather than assumed, with iostreams already linked as they are here:

| | armv7 marginal cost |
|---|---|
| tinyxml2 11.0.0 | 16,488 bytes |
| pugixml v1.16 (`PUGIXML_NO_XPATH`) | 40,968 bytes |

24 KB apart on a 128 MB device, so size does not decide it. pugixml wins on
ergonomics: its range-based `doc.child("TextureAtlas").children("SubTexture")`
composes with range-`for` and the standard algorithms, which is the style this
codebase already leans into, and its named-child ranges read better than
`FirstChildElement`/`NextSiblingElement` walks. XPath is compiled out
(`PUGIXML_NO_XPATH`); nothing here needs it, and `PUGIXML_INSTALL` is forced
`OFF` because pugixml's install rules default on, unlike nlohmann/json's, and
would otherwise put its headers in this project's bundles.

**Wrapped, like JSON.** Access goes behind the
[`util::xml`](../engine/util/include/agnus/util/xml.hpp) facade for the same reason
`nlohmann::json` does — see *Wrap it, don't spread it*. `pugi::xml_node` does not
belong in a `loaders::` signature. Containment is verified rather than intended:
`engine/util/xml.cc` is the only translation unit compiled with pugixml's include path,
which is asserted by pugixml being a `PRIVATE` link dependency of `agnus_util`.
The header names `pugi` exactly once, forward-declaring `xml_node_struct` so a
`Node` can hold the internal handle without pulling in `pugixml.hpp`.

**One thing the facade does *not* re-export**, found while implementing it: the
attribute accessors' documented contract is wrong. `as_int(def)` says it returns
the default "if conversion did not succeed or attribute is empty", but measured
against v1.16 the default applies only when the attribute is **absent** — a
present but non-numeric value yields `0`, and `"12px"` yields `12`. For an asset
that is the worst possible answer, because a broken dimension becomes a
plausible-looking sprite. `util::xml` therefore converts through
[`util::from_string`](../engine/util/include/agnus/util/number.hpp), so malformed and absent both
mean "fallback", and offers `require_attribute_*` forms that throw instead.
Recorded as part of D17.

**One TMX constraint worth knowing before authoring maps.** Tiled can write tile
layer data as XML, CSV, or base64 with optional gzip/zlib/zstd compression. This
project reads **CSV**, which is a documented user-selectable option in Tiled.
Supporting base64+zlib would need a base64 decoder and zlib — and while zlib
symbols do appear in the linked binary transitively through SDL_image, no zlib
target or header is exposed to the project, so it would mean declaring another
dependency. Save maps as CSV.

### Testing: why doctest

All three serious candidates clear the GCC 8.3 floor, so compatibility didn't
decide it — **shape** did.

| | Stars | Latest | Std | Shape |
|---|---|---|---|---|
| **doctest** | 6.8k | `v2.5.3` (2026-07) | C++11 | **single header, 9.1k lines** |
| Catch2 | 21.3k | `v3.15.2` (2026-07) | C++14 | compiled static lib |
| googletest | 38.9k | `v1.17.0` (2025-04) | C++17 | compiled static lib |

Catch2 v3 and googletest are **compiled libraries**, so each would have to be
built for all five targets, inside each toolchain container — including the
Debian 10 Miyoo image. doctest is a header that works unchanged everywhere, and
it is the fastest of the three to compile, which compounds across five build
trees.

`boost-ext/ut` and `snitch` both require **C++20** — unreachable on GCC 8.3.

Debian packages `doctest-dev` (2.4.9), which lags `v2.5.3`; the pin above is
fetched so all targets agree.

**Where the test surface actually is.** This matters more than the framework
choice: [util/string.hpp](../engine/util/include/agnus/util/string.hpp) is 688 lines of
tokenizers, escape handling, and line iteration — the most intricate code in the
repo, one fifth of the entire codebase, and the piece that *must* change (its
`std::ptr_fun` usage is removed in C++17). Refactoring it without tests is how
the OBJ loader breaks silently, because
[loaders/obj.cc](../engine/loaders/obj.cc) is its only consumer.

Test priority, in order:

1. `agnus/util/string.hpp` tokenizers — **before** the `ptr_fun` removal, not after
2. OBJ parsing against the existing `data/*.obj` fixtures
3. `util::File` POSIX/Win32 backends
4. `posix::wrap` errno → exception dispatch
5. the `util::json` facade

Two conventions from the original build are kept: tests run with the
**repository root** as working directory so `data/` fixture paths resolve, and
each test is registered individually with CTest. Cross-built test binaries run
directly on the dev box via `qemu-user-static` — see
[DEVELOPMENT.md](DEVELOPMENT.md#cross--cross-compilers).

### `agnus-probe`: the device capability tool

`project1/` — a "Lesson 0" SDL/GLEW smoke test — is replaced by `devices/probe/`,
building **`agnus-probe`**.

The original was abandoned tutorial scaffolding rather than unfinished work: it
calls `SDL_GL_SetAttribute` for the GL context version *after*
`SDL_GL_CreateContext`, where it has no effect, and it renders nothing.

`agnus-probe` reports what the current device actually offers:

- SDL video and audio drivers available
- `SDL_Renderer` backends, and which is selected
- GL / GLES version and vendor, where a GL context is possible at all
- display modes and refresh rates
- attached gamepads and their axis/button counts

This exists because bringing up five device classes otherwise means guessing.
SSH into an Anbernic, run `agnus-probe`, and the firmware tells you what it has
instead of you inferring it from a crash. It also keeps the two-executable
output shape of the original tree: one demo, one tool.

### Why source builds instead of `libsdl2-dev`

Cross-compiling is the whole point. There is no `libsdl2-dev:armhf` that matches
a Miyoo Mini's glibc and video backend, so the SDL2 that ships on the device
would have to be matched by hand per firmware. Building pinned SDL2 sources per
target with the target's own toolchain gives one reproducible answer for all
five presets.

The escape hatch is `-DAGNUS_USE_SYSTEM_SDL2=ON`, for the case where a device's
firmware ships a *patched* SDL2 that upstream cannot replace — which is exactly
the Miyoo Mini situation if you target stock firmware rather than KMSDRM.

Note that "system SDL2" cannot mean "found in the sysroot" on that target. The
union toolchain predates any SDL2 on this platform and carries **SDL 1.2 only**,
so `find_package(SDL2)` under `CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY` finds
nothing. It means headers we supply plus the device's runtime copy, which is what
`AGNUS_SDL2_ROOT` exists for.

### The Miyoo Mini exception, which is not hypothetical — 2026-07-27

`AGNUS_USE_SYSTEM_SDL2=ON` is **mandatory** on `miyoomini`, not a contingency. The
pinned upstream SDL2 has no video driver that can reach that panel, and this is
checkable without a device:

```console
$ grep -E "define SDL_VIDEO_DRIVER_" \
    build/miyoomini/_deps/sdl2-build/include-config-release/SDL2/SDL_config.h
#define SDL_VIDEO_DRIVER_DUMMY 1
#define SDL_VIDEO_DRIVER_OFFSCREEN 1
#define SDL_VIDEO_DRIVER_WAYLAND 1
```

Nor is it a detection failure to be fixed by turning something on. **SDL2 has no
framebuffer backend at all** — SDL 1.2's `fbcon` has no SDL2 successor, and the
2.32 tree's `src/video/` offers `kmsdrm`, `x11`, `wayland`, `vivante`,
`raspberry`, `directfb` and nothing that fits. The SSD202D exposes SigmaStar's
`MI_GFX` and a framebuffer, and no DRM device. Audio is the same story: the same
config has no ALSA, only `OSS`, `PULSEAUDIO`, `SNDIO`, `DISK` and `DUMMY`.

What runs there is an SDL2 ported to the vendor APIs, driving `libmi_gfx` and
`libmi_ao`.

> **Revised 2026-08-01: we build that SDL2 now.** This section used to say the
> project vendors steward-fu's prebuilt binary. It vendors his ~1,290 lines of
> *driver source* instead, compiled into the same pinned upstream SDL2 every
> other target gets — 2.32.10, not the prebuilt's 2.0.20.
>
> `AGNUS_MINI_SDL2` is defaulted ON by the miyoomini toolchain file. It grafts
> `src/{video,render,audio}/mini` into the FetchContent'd tree and applies a
> 42-line additive patch registering them. Provenance and the complete list of
> our modifications are in
> [devices/platform/miyoomini/sdl2/PROVENANCE.md](../devices/platform/miyoomini/sdl2/PROVENANCE.md);
> the decision is § 5 of
> [planning/2026-07-31-miyoo-sdl2-fork](../planning/2026-07-31-miyoo-sdl2-fork/),
> and it passed its device gate — `coppers` ran 859 frames at 59.7 fps against
> it, indistinguishable from the prebuilt.
>
> What that changes, beyond provenance:
>
> - **The bundle's `lib/` is one file.** No `libEGL.so` of unknown licence, no
>   21.8 MB `libGLESv2.so`, no `libjson-c.so.5` of unidentifiable version — the
>   first two because the driver's GL path is not compiled, the third because
>   the audio driver no longer reads a firmware config file. 8.8 MiB staged
>   becomes 4.7 MB.
> - **The headers match the library.** The old arrangement compiled against
>   headers of unrecorded provenance and linked a 2.0.20 runtime, verifying only
>   that the symbols resolved.
> - **`AGNUS_USE_SYSTEM_SDL2` is the escape hatch now**, not the route. It stays
>   for a firmware whose SDL2 genuinely cannot be replaced.
>
> The table below still describes the two prebuilts, and is why we do not borrow
> the firmware's own copy.

The reasoning against borrowing is unchanged and is in decision 3 of
[planning/2026-07-27-onion-bundle](../planning/2026-07-27-onion-bundle/):
OnionOS's `parasyte` copy has a Mesa EGL that drags in gbm, glapi, X11, xcb and
libdrm plus its own loader and libc.

| | Vendored `prebuilt/640x480/` | Onion's `parasyte` |
|---|---|---|
| Video driver | **`mini`** | `mmiyoo` |
| Render driver | **`Miyoo Mini`** | `software`, plus its own |
| In this project | shipped | not used |

Both are SDL 2.0.20 and both are steward-fu's work, from two different source
trees. **The names are not interchangeable** — an earlier version of this section
described the shipped library as registering `mmiyoo`, which is the other one, and
setting `SDL_VIDEODRIVER` to it cost a device run. `launch.sh` now names neither.

Three consequences worth knowing before building against it:

- **The render driver reports as `Miyoo Mini (accelerated)`** on a device with no
  GPU, so a driver name is not evidence of a GPU. What it accelerates is a
  full-screen blit through `MI_GFX`, and it exposes almost nothing else — see
  [MIYOO-MINI.md § 4.3](MIYOO-MINI.md) and defect D25. **Note the verb:** the
  blitter itself also fills, blends, colour-keys, mirrors and rotates, and the
  port plumbs none of that through. Corrected 2026-07-31 from "implements almost
  nothing else", which attributed the port's omissions to the hardware;
  [MIYOO-MINI.md § 4.6](MIYOO-MINI.md) is the API as the vendor SDK declares it.
- **Only the core SDL2 goes shared.** SDL2_image, SDL2_ttf and SDL2_mixer stay
  pinned and statically linked, because they consume the SDL2 API rather than the
  display. All 107 SDL symbols they import exist in that 2.0.20 runtime, as do
  all 87 this codebase calls — checked by comparing the dynamic symbol table
  against `nm -u` on the static archives, not assumed.
- **The shipped copy is modified.** One unused `DT_NEEDED` is removed at bundle
  time, dropping 21.8 MB of SwiftShader the library references no symbol from.
  Declared in [THIRD-PARTY.md](../THIRD-PARTY.md), because an LGPL binary we alter
  may not be altered silently.

Note also that `SDL_KMSDRM ON` in [Dependencies.cmake](../cmake/Dependencies.cmake)
produces no KMSDRM driver in the cross build, because libdrm and gbm are absent
from that environment and the probe fails silently. Moot on this device, which has
no DRM node — but a flag whose failure is invisible is worth knowing about.

Full reasoning, and the bundle that carries the shared object, in
[planning/2026-07-27-onion-bundle](../planning/2026-07-27-onion-bundle/).

## See also

- [DEVELOPMENT.md](DEVELOPMENT.md) — host setup, toolchain install, build commands
- [MIYOO-MINI.md](MIYOO-MINI.md) — that platform in detail: what its SDL2 can and
  cannot do, and what was measured on the hardware
- [../THIRD-PARTY.md](../THIRD-PARTY.md) — shipped binaries we did not build,
  their pins and their licences
- [../data/PROVENANCE.md](../data/PROVENANCE.md) — where the assets came from
- [../README.md](../README.md) — project overview
