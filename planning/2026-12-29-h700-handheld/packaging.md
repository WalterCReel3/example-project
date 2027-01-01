# Anbernic H700 packaging: the PortMaster-layout bundle

**Status:** `in-progress` — the build, the layout and the launchers work under
qemu in compile-check mode. Nothing here has been on a card or a device.
**Written:** 2026-12-30

Part of [the h700 work](README.md). Implemented in
[cmake/Packaging.cmake](../../cmake/Packaging.cmake) (`_wreel_add_portmaster_bundle`),
[cmake/PortMasterLicenses.cmake](../../cmake/PortMasterLicenses.cmake) and
[cmake/templates/portmaster/](../../cmake/templates/portmaster/).

```sh
cmake --preset h700 -DWREEL_TARGET_FIRMWARE=portmaster
cmake --build build/h700 --target bundle-portmaster
# -> pkg/wreel-<ver>-h700-portmaster-compile-check.zip
#    pkg/wreel-<ver>-h700-portmaster.zip when WREEL_BUILD_IS_SHIPPABLE is ON
```

The shippable zip comes from the `h700-sysroot` preset inside the Docker image,
and `scripts/h700-docker.sh` runs it there, passing the same
`-DWREEL_TARGET_FIRMWARE=portmaster` to the configure (the preset does not set
it, and without it there is no `bundle-portmaster` target).
**Run in the image on 2026-12-30** (the operator's third run, exit 0: the zip
`pkg/wreel-0.2.0-h700-portmaster.zip` built, `ctest` 33/33 under qemu with Debian
11's arm64 libc; never on a device;
[the record](README.md#the-operators-three-docker-runs-2026-12-30), [DEVELOPMENT.md § Anbernic H700](../../docs/DEVELOPMENT.md#anbernic-h700)).

## Decisions

Each is how to do already-approved work and can be undone.

### 1. One layout for every firmware: the PortMaster port

```text
ports/
  0-WREEL-Survey.sh           the survey: system facts, then each program, logged to wreel-survey/
  Coppers.sh                  launcher, one per program, at the ports root
  coppers/
    coppers.aarch64           stripped binary
    libs.aarch64/libSDL2-2.0.so.0   only when SDL2 is built shared
    data/                     the program's WREEL_BUNDLE_ASSETS, nothing else
    licenses/                 licence texts; NOTICES.txt is the index
    CREDITS.txt  README.txt
```

muOS (through PortMaster), Knulli, ROCKNIX and the stock-mod firmwares are
reported to read ports from this shape (relayed from web research on
2026-12-29, **not checked against a card**). Unmodified stock Anbernic firmware,
the first device target (README decision 3), is reported to list a `.sh` at the
top level of `Roms/APPS/` with its payload in a sibling folder, which is this
shape with the contents of `ports/` copied into `Roms/APPS/` (relayed from web
research on 2026-12-30, **not tried on a device**); the bundle's
`0-WREEL-Survey.sh` sits beside the launchers for that run. The layout keeps the
build firmware-neutral (README decision 3) at the cost of whatever each
firmware's native app menu would have given. Programs: coppers, orchard, sprites, wreel-probe. Not
`wreel-diag` (probe covers the same ground on these devices), and not
metaballs or marchingcubes (no asset lists, and the gles2 path has never run on
a device).

The zip says `-compile-check` in its name unless `WREEL_BUILD_IS_SHIPPABLE` is
ON, because a compile-check binary needs GLIBC_2.36. `README.txt` in each folder
repeats it, and says to rebuild with the `h700-sysroot` preset (not with a bare
`-DWREEL_SYSROOT=...`, which the configure now holds to the same GCC 10 rule:
[TARGETS.md § 2a](../../docs/TARGETS.md#2a-the-h700-route-a-glibc-231-sysroot-and-an-sdl2-that-brings-its-own-backends)).

### 2. SDL2 is chosen at launch, not at build

The launcher defaults to the firmware's `libSDL2-2.0.so.0` and falls back to
`libs.aarch64/` when the loader trace shows none. `WREEL_SDL=bundled` forces the
bundled copy, set in `local.env` beside the program or in the environment
(`local.env` wins). A statically linked build ignores the setting and logs that.
The loader trace, not a directory search, decides, because it reports what would
actually load.

### 3. PortMaster controls are read through bash, not sourced

`control.txt` is bash. `/bin/sh` on these firmwares is not known to be, and a
syntax error in a sourced file kills a POSIX shell. The launcher therefore
sources it in a `bash` child, calls `get_controls`, and takes back only the
**path** in `SDL_GAMECONTROLLERCONFIG_FILE`. That is what upstream's
`control.txt` exports (`/tmp/gamecontrollerdb.txt`, built for the device in
hand); it never sets `SDL_GAMECONTROLLERCONFIG`, and the first version of this
launcher, which took that variable back, passed nothing while logging that it
had. The path is passed rather than `sdl_controllerconfig` (the same database as
text) because one environment string is capped at 128 KiB on Linux, a longer one
makes `execve` fail, and as `SDL_GAMECONTROLLERCONFIG` it would outrank the
bundle's file. Each outcome has its own log line: the file's path with its size
and line count and `from get_controls`; no `control.txt`; no `bash`;
`get_controls` set nothing; a named file that is missing or empty (not
exported); `local.env` set its own `SDL_GAMECONTROLLERCONFIG_FILE` (kept); and
an `SDL_GAMECONTROLLERCONFIG` already in the environment, with its length.

SDL 2.32.10 applies the `_FILE` at `API` priority, the same as `rig`'s bundle
file, so a pad PortMaster's database covers is already a controller when `rig`
runs and the bundle's `data/gamecontrollerdb.txt` is not looked up for it. To
override PortMaster, set `SDL_GAMECONTROLLERCONFIG="<line>"` in `local.env`
(`USER` priority) **with the GUID exactly as `wreel-probe` prints it, CRC
included**: SDL prefers a mapping whose `crc:` matches the pad over one with no
CRC whatever the priority, and a CRC-less `USER` line does not overwrite a
CRC-bearing line already loaded from the file (SDL 2.32.10,
`SDL_PrivateMatchControllerMappingForGUID` and `SDL_PrivateAddMappingForGUID`).
A line with bytes 2-3 zeroed, which is how to write a *bundle* line for every
firmware, is the wrong form for an override. The launcher's log line says the
variable "takes priority over a file line with the same GUID, CRC included"
(it used to say "over any file", which was false in that case), and the bundle's
`README.txt` has a Controllers section saying the same. Whether PortMaster's
own lines carry CRCs is not known (H700.md § 8, question 28). Folders tried, in order: `$WREEL_PORTMASTER_DIR`,
`/opt/system/Tools/PortMaster`, `/opt/tools/PortMaster`, `/roms/ports/PortMaster`,
`${XDG_DATA_HOME:-~/.local/share}/PortMaster`. No PortMaster code is copied;
no `gptokeyb`. Sourcing `control.txt` is also what makes PortMaster write
`/tmp/gamecontrollerdb.txt` and run `chmod 666 /dev/tty0 /dev/tty1 /dev/uinput`
through `$ESUDO` (read from upstream's `control.txt`, not run): they are
PortMaster's writes, not ours.

### 3a. The launcher's own robustness

- **Arguments are not forwarded.** A frontend that hands a port script
  something (a ROM path, say) would otherwise stop a demo, which exits 2 on an
  argument it does not know. The launcher logs `arguments received (N,
  ignored): ...`. No firmware source that passes arguments to port scripts was
  found, and none that relies on it; the Batocera and muOS sources tried
  returned 404, so that is an absence of evidence. Whether any firmware does is
  a device question (H700.md § 8, question 25).
- **`local.env` is read with carriage returns and a UTF-8 byte order mark
  stripped**, from a temporary copy (`.local.env.lf`, removed afterwards;
  `local.env` is never modified) and the log names which it found. Without the
  first, a file saved with Windows line endings turned `PROBE_ARGS="--input 30"`
  into `30` plus a CR; without the second, older Notepad's EF BB BF made line 1 a
  command rather than an assignment and the first setting was silently lost.
- **Failures before `log.txt` exists leave a note**: `<folder>-launcher-error.txt`
  beside the script, else in `/tmp`, naming the script, its resolved path, the
  cwd and `uname`, for an unfindable script folder, a missing program folder and
  an unwritable `log.txt`. `$0` is resolved with `readlink -f` where it exists,
  so a symlink to the script works from another cwd. **A note beside the script
  is removed by the next launch that gets as far as opening `log.txt`**, and the
  log says it did (or that it could not); a stale one otherwise read as the
  current failure. The `/tmp` fallback copy is not removed (it is written only
  when the script's folder cannot be, and does not outlive a reboot), and the
  bundle's `README.txt` names the note and both places.
- **The loader trace runs with `LD_BIND_NOW=1 LD_WARN=1`**, which is what `ldd -r`
  sets, so an unresolvable symbol prints `undefined symbol: NAME`; `LD_BIND_NOW`
  alone prints nothing extra. The trace is cut at 60 lines with a note. An empty
  trace is described as either SDL2 linked into the program or a binary that
  could not execute at all, unless the trace lists a libc. Checked under glibc
  2.36 and qemu only.

### 4. State stays in the bundle

`HOME` and `XDG_DATA_HOME` point into the folder, so the program's own log
(`.local/share/wreel/<name>/<name>.log`) is folded into `log.txt` and nothing
lands in the firmware's home. `WREEL_DATA_DIR` is not set: `rig::asset_path()`
finds `data/` beside the executable and logs which rule it used.

### 5. Orchard does not default to `--software`

The Onion bundle forces it for the Miyoo Mini's render driver. On the H700's
Mali the accelerated renderer is the point, so the default is `--verbose` only,
and the README names `ORCHARD_ARGS="--software --verbose"` as the first thing
to try if the picture is wrong.

### 6. Licences

Every bundle carries every licence, whichever program uses what. Whole
`LICENSE` files are copied from the pinned source trees FetchContent holds;
licences embedded in single headers (stb, miniz, nanosvg, qoi, tiny_jpeg,
stb_vorbis, SDL's libm/malloc/qsort, nlohmann's two) are copied between literal
markers, and a marker that has moved fails the configure. `CREDITS.txt` per
program is hand-written from `data/PROVENANCE.md`, and the configure fails if a
file in the program's `WREEL_BUNDLE_ASSETS` is not named in it.

## Open licence items (recorded, not decided)

- **malmen / `emerald-droplets.xm`.** The credit is in orchard's `CREDITS.txt` and
  in the module's instrument names. PROVENANCE records the licence as "copyleft,
  artist attribution required" with no licence text, and says whether a credit
  file meets the requirement is undecided. It still is.
- **Coppers ships assets of unknown licence**: `glyphs-16x16.png` (PROVENANCE:
  "not shippable as it stands"), `Speedy.fon`, and the three `.mod` files. The
  bundle says so in its `CREDITS.txt` and calls itself personal-use. Orchard
  also carries `Speedy.fon`.
- **The repository has no LICENSE file** for the project's own code; the bundles
  say that none is stated.
- **libstdc++/libgcc** are linked statically under the GCC Runtime Library
  Exception. No text is shipped for them; NOTICES.txt says so.

## Run, 2026-12-30 (compile-check, GCC 12.2, host `qemu-aarch64-static -L /usr/aarch64-linux-gnu`)

- `bundle-portmaster` builds a 184-file, 16 MB zip; the four launchers pass
  `sh -n`, `dash -n` and `shellcheck -s sh`.
- Each launcher runs its staged binary under qemu with `SDL_VIDEODRIVER=dummy`
  through `WREEL_EXEC_PREFIX`: coppers, orchard and sprites write a screenshot
  and exit 0; wreel-probe prints its report into `log.txt`.
- A stub `control.txt` (bash syntax) modelled on upstream's, which exports
  `SDL_GAMECONTROLLERCONFIG_FILE`, fills `sdl_controllerconfig` and leaves
  `SDL_GAMECONTROLLERCONFIG` unset, handed the path through the child
  (`scripts/test-portmaster-launcher.sh`, run by hand against a generated
  launcher and not part of ctest, passes for the four launchers under `dash` and
  `bash`, and for two of them under busybox `ash`); `WREEL_SDL=bundled` with no
  bundled library logged and fell back. The earlier launcher failed 17 of its
  checks.
- With `-DWREEL_SDL2_LINKAGE=SHARED`: `libs.aarch64/libSDL2-2.0.so.0` is staged
  stripped, the staged binaries' build RUNPATH is removed, and the launcher
  logged the fallback to the bundled copy, then the firmware copy when one was on
  `LD_LIBRARY_PATH`, then ran with the bundled one forced.
- The Onion bundle's generated `launch.sh` and `config.json` files and its
  `bundle-onion` build command are byte-identical before and after the
  change (path-normalised). It was **not built**: the Miyoo Mini SDL2 fork needs
  the device SDK's `mi_sys.h`, which is not on this host.

## Licences added after the reviews

The first review found SDL's `src/video/yuv2rgb/LICENSE` (BSD-3, Adrien Descamps)
missing; it is compiled into every SDL build that is not `SDL_LEAN_AND_MEAN`.
It is now staged (`SDL2-yuv2rgb-LICENSE.txt`) and named in `NOTICES.txt`, with
libxmp's `src/loaders/prowizard/LICENSE.txt` (MIT; SDL_mixer builds libxmp with
prowizard disabled, staged anyway under the superset rule) and the `<copyright>`
blocks of all 16 of SDL's `wayland-protocols/*.xml`, copied verbatim
(`SDL2-wayland-protocols-notices.txt`; whether the generated tables need them is
the operator's call, README open question 12). A configure-time sweep
(`_wreel_licence_sweep` in `cmake/PortMasterLicenses.cmake`) fails on any
`LICENSE*`, `LICENCE*` or `COPYING*` file under a compiled SDL, SDL_image,
SDL_ttf (FreeType), SDL_mixer (libxmp), nlohmann_json, pugixml or glm tree that
is neither staged nor on an exemption list with its reason written beside it.
Tested passing, and failing with a staging line removed. The probe's bundle text
(`README.txt`, `CREDITS.txt`, the `EXTRA` text) no longer says it takes no
arguments or opens no files.

The second review (a non-writer, by reading) showed that sweep checked less than
its comment claimed: **it looked only at files named like a licence, and three
notices live in source files**, and it could pass having checked nothing, because
its exclusion regex ran on absolute paths (a checkout or build directory under a
`test` or `tests` parent filtered every file away). Each finding was confirmed in
the survey's source trees by the builder who fixed it. Now staged:

- SDL's `src/events/imKStoUCS.c` (MIT/X11; Jamey Sharp, Josh Triplett, Red Hat,
  Oracle), compiled with the Wayland driver, which is on in both h700 modes
  (`SDL2-imKStoUCS-notice.txt`, an excerpt; the header repeats it);
- libxmp's `docs/CREDITS`, **whole** (`libxmp-CREDITS.txt`): it carries the MIT
  text of `src/miniz_tinfl.c` (RAD Game Tools, Valve, Geldreich, Tenacious
  Software; in libxmp's base source list, called by the MUSE loader), and the
  notices of its `vorbis.c` and `mkstemp.c`;
- SDL2_image's `IMG_gif.c` XPaint notice (HPND-style; Koblas, Martinsen;
  `XPaint-gif-notice.txt`). **GIF stays on**, the lead's choice: no binary
  change, and nothing in `data/` is a `.gif`, so switching it off remains
  possible as a separate decision;
- FreeType's `src/base/fthash.c` and libxmp's `loaders/lzw.c` and
  `loaders/xmf_load.c`, found by the new sweep below (excerpts).

`hidapi`'s exemption reason was false ("SDL2-LICENSE.txt states the choice": it
does not, and hidapi's own file lists three licences without choosing). The
comment is corrected and `NOTICES.txt` says hidapi is taken under its BSD-style
licence (`SDL2-hidapi-LICENSE-bsd.txt`).

**A second sweep**, `_wreel_notice_sweep`, reads the C, C++, assembler and XML
sources of SDL2, SDL2_image, SDL2_ttf, SDL2_mixer, nlohmann_json, pugixml and
glm for notice phrases (case- and whitespace-insensitive: "permission is hereby
granted", "redistribution and use in source", "permission to use copy modify",
"is freely granted", "free and unencumbered", "hereby granted", "hereby placed
in the public domain"). A file passes only if it is staged or named as covered by
a staged text; or contains a **holder string**; or matches an **exempt
path regex** with the reason written beside it. Both sweeps now filter on paths
relative to the root, and both fail when they examined nothing. Run: the driver
over the survey's `_deps` passes (about 2.6 s); un-staging `imKStoUCS`, the CREDITS
cover or the XPaint excerpt each fails the configure naming the file; the same tree
reached through a path containing `/tests/` passes, and fails when one is
un-staged; an empty root fails with "checked nothing"; a real `h700` configure
with `-DWREEL_TARGET_FIRMWARE=portmaster` passed and `bundle-portmaster` built
(464 steps) into a compile-check zip holding the new files.

**What that sweep is not.** A heuristic. Which files are compiled is decided by
hand-written exempt regexes with reasons (arm blitters, x11, sun audio, libxmp
depackers, prowizard and bitrot, FreeType's md5, ft-hb and tools), checked against
one survey's `build.ninja` and SDL's and FreeType's cache values and not computed
from the build, so a pin bump that moves a file is caught only if the file falls
outside them. libxmp's files pass on the holder string "Claudio Matsuoka" and
pugixml's on "Arseny Kapoulkine": a file that copies that string without carrying
the notice would pass. Excerpt markers are exact text, so a reworded pin fails the
configure, which is intended. The sweeps are not ctest tests; they run at
configure. **Not checked:** whether `--gc-sections` keeps the `imKStoUCS` and
`tinfl` objects in a linked binary (`nm` on the h700 image's build, which the
operator's runs left in `.cache/h700-docker/build`; not yet run); the notices are
carried regardless.

## Not run

- Anything on a device or an SD card; any real firmware's PortMaster; whether
  those firmwares read this layout; whether a firmware's `/bin/sh` runs the
  launcher; whether `get_controls` behaves as the stub does.
- The shippable bundle's launchers and the survey against it (the bundle was built
  and its binaries' glibc floor checked in the image, 2026-12-30: highest
  `GLIBC_2.29`; neither launcher nor survey was run against it).
- Zip permissions surviving a copy to FAT or exFAT; the launcher `chmod +x`s the
  binary as a precaution.
