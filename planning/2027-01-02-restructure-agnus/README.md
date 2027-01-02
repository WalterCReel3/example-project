# Restructure along the natural seams, and rename `wreel` to `agnus`

**Status:** `in-progress` — built on `refactor/agnus-restructure` 2027-01-02;
awaiting review and merge. Planned 2027-01-01 (late).

Scope was approved before this was written: the restructure-in-one-repo plan
(survey on main `69cc1a6`) and the name `agnus` (dq-3af3d9fce1ca). This note
records the layout, the choices the build made where the approved scope left
room or met the tree, and what was verified. Branch
`refactor/agnus-restructure`, based on `04b302e` (tip of PR #24).

## Name clash check (2027-01-01)

No real clash found for `agnus` as a CMake package, C++ namespace, Debian/Ubuntu
package, vcpkg port, Conan recipe or PortMaster port:

- vcpkg: no `ports/agnus` (404); not in `versions/baseline.json`.
- Conan Center: 0 recipes for `agnus`.
- Debian and Ubuntu package-name search, all suites: only `magnus` substrings.
- GitHub repositories: Amiga hardware projects (ReAgnus and similar), two
  TypeScript apps, one 2020 Qt/qmake app `agnus_v1` with no CMake package.
  Amiga emulators (vAmiga, FS-UAE, WinUAE) use Agnus as an internal chip class
  and ship no library or package by that name.
- PortMaster-New `ports/`: nothing between `afternoonstalker` and `air`.
- Soft only: an npm package `agnus` (different ecosystem). PyPI and crates.io: none.
- Not checked: GitHub code search (needs a login), Arch/AUR, Fedora, Homebrew,
  conda-forge, GitLab, Codeberg. Web searches for the name are dominated by Amiga
  hardware pages.

## Layout

```
engine/      posix util rig audio gfx loaders game app      one static lib each
             (loaders is two: parsers and image; app has a gles2 part)
demos/games/    sprites orchard
demos/visuals/  coppers skratch metaballs marchingcubes
devices/     toolchains/ docker/ packaging/ platform/miyoomini/ probe/ diag/
tools/       Python asset generators (already here)
tests/       engine tests and the shared test-support headers
docs/ planning/ data/ cmake/ scripts/   stay at the top level
```

Each module exports only its own headers, from
`engine/<mod>/include/agnus/<mod>/…`. Each demo's tests live in
`demos/<kind>/<demo>/tests/`.

## Decisions taken during the build

Recorded here because the session ran unattended; each is reversible.

1. **`data/` stays one top-level asset root.** The approved scope asked for each
   demo's assets next to it, and for `data/` to stay unless a move is clearly
   better. Staying is clearly better, on the tree's evidence: the assets are
   shared (foxy/tileset/sunnyland.tsx by sprites and orchard, Speedy.fon by five
   programs, emerald-droplets.xm by three), nearly every "demo-only" file is also
   an engine-test fixture (the .mod files, orchard.tmx, sunnyland.tmx,
   critters.xml), and the asset generators in `tools/` write into `data/` and
   refuse to write elsewhere. A per-demo split needs a build-time staging step
   into `bin/data/`, which then overrides the `./data` fallback for every
   executable in `bin/` — a lookup change for every program, for a handful of
   files. What does live next to each demo is its asset manifest
   (`*_BUNDLE_ASSETS` in its CMakeLists.txt), which is what a bundle is built from.
2. **`cmake/` stays**, minus what moved to `devices/`: the toolchains, the
   packaging modules and their templates. Dependencies, options and testing are
   build-wide.
3. **`scripts/` stays.** It is host tooling (bootstrap, dependency cache,
   worktrees) plus the glibc-floor checker that the build runs; the docs name
   these paths throughout, and moving the device ones would split one small
   directory in two for no build benefit.
4. **Engine tests stay in `tests/`**; demo tests move to their demo. The three
   shared helpers (`audio_driver.hpp`, `gles2_fixture.hpp`, `temp_path.hpp`)
   are used by both and become a `test_support` interface target.
5. **Tests that compiled demo sources move to the demo** in every case
   (test_bars, test_glyphs, test_playlist, test_orchard, test_metaballs,
   test_marchingcubes). Each covers logic with one consumer; promoting it to a
   library waits for a second one, as the old test registration already said.
   `marchingcubes/mc.cc` (no GL, no SDL) and `orchard/player.cc` are the two
   candidates if one appears.
6. **The loaders split does not yield util-only parsers.** The approved survey
   said loaders links gfx "only for image loading"; the tree says otherwise.
   The four parsers fill gfx value types — `obj` a `gfx::Mesh`, `sparrow`
   `gfx::AtlasFrame`s, `tmx` `gfx::TileLayer`/`ObjectLayer`, `animations` a
   `gfx::AnimationSet` — and `animations.cc` calls gfx functions. The image
   loader is the reverse: it needs SDL_image and no gfx at all. So the split is
   by what the tree supports: `agnus::loaders` (the four parsers, util + gfx)
   and `agnus::loaders_image` (SDL2 + SDL_image, no gfx). Making the parsers
   util-only means moving gfx's value types below gfx or giving the parsers
   their own types with a conversion in gfx; either is a gfx data-model change,
   left for its own piece of work rather than folded into a restructure.
7. **The offline-cache stamp compares pins independent of the project prefix.**
   `PINS` stores `WREEL_PIN_SDL2=…`; after the rename the build names
   `AGNUS_PIN_SDL2`. Comparing `<dep>=<tag>` with the `<PREFIX>_PIN_` stripped
   keeps existing caches valid after the one-line `mv` documented in
   DEVELOPMENT.md, with no fallback to the old directory name. Landed as its own
   commit before the rename, so the rename stays mechanical.
8. **A demo's tests follow the demo.** They are registered from the demo's
   own directory, so `-DAGNUS_BUILD_DEMOS=OFF` also drops test_bars,
   test_glyphs, test_playlist and test_orchard (29 tests become 25). No preset
   sets that option. This matches how metaballs and marchingcubes were always
   gated.
9. **Installing the package is opt-in.** `AGNUS_INSTALL_PACKAGE`, default OFF,
   turns on the dev component and the pinned dependencies' own install rules,
   which `find_package(agnus)` needs because every dependency is built from a
   pinned source on every target and there is no system package to find.
   With it ON, a plain desktop `cmake --install` carries the dependencies (765
   files instead of 115), so the default leaves the desktop install as it was.
   The `find_package_consumer` test runs only when it is ON. The version check
   is SameMinorVersion while the major version is 0.
10. **Installed archives are `libagnus_<mod>.a`.** A bare `libutil.a` in a
    shared `lib/` collides with glibc's libutil. The imported targets stay
    `agnus::<mod>`.
11. **Build directories.** Verification builds use `-B $TMPDIR/...`; the presets'
   `binaryDir` is unchanged.
12. **The consumer check asserts where each dependency was found, instead of
    hiding the host.** Switching off the system search paths for the consumer
    configure also hid the host's libjpeg (the installed SDL2_image config asks
    for JPEG) and Ninja. So the consumer test instead asserts that each of the
    seven engine dependencies resolved inside the prefix. Known gap: a consumer
    of the installed package needs the host's libjpeg-dev as well as the prefix.
13. **Dated Status entries take the new name too.** The rename also rewrote the
    names inside `docs/DEVELOPMENT.md` § Status rows dated before this branch.
    Those rows mix a record of past runs with a description of the current
    engine. Restoring the old name row by row would leave two dozen mixed-name
    rows. So the section gets one preface sentence saying entries before
    2027-01-02 ran under the former name. The git history is not rewritten.
14. **The rename moves device logs and saves.** The launchers' `.local/share/`
    paths and the survey folder take the new name, so earlier logs and saves
    are left under the old directory and not read. There is no fallback, as
    with the dependency cache. The migration note says so.

## How the run went

- The host suspended from 00:12 to 07:14 local, so nothing ran in any session
  between commit 2 and commit 3. The cause was the host's power setting, not
  the build.
- 08:00: the lead started commit 5 in a separate local clone, to run it in
  parallel with the commit-3 review fixes, without proposing it first. That was
  outside the brief's one-tree plan. It was folded back at 08:07: the
  cache-stamp commit was cherry-picked onto the branch and the uncommitted
  install work was carried over as a patch. The clone and its branch were
  deleted. The branch's history does not show it.
- About 09:00: the root disk filled. This run's per-task build trees in the
  shared temporary directory were about 30 GB of the usage. They were deleted,
  and from then on each preset had one build directory, reused across commits.

## Commits

The brief's seven-commit shape, with review-fix commits kept separate rather
than squashed (hashes as on the branch before any rebase onto `master`):

1. `5a95d2d` Pure moves (`git mv` plus the path edits needed to build).
2. `202fa7d` Per-module include directories.
3. `cb21d17` The `app` harness and de-duplication; `7fcaefd` its review fixes.
4. `2768d1e` The loaders split; demo tests moved next to their demos.
5. `c6cca89` the prefix-independent cache stamp; `d88a27f` install/export
   (`find_package(agnus)`); `bc84ffa` review fixes for 4 and 5.
6. `6766142` The rename, mechanical, with its script in the commit message.
7. Docs and this note.

Every commit is meant to configure, build and pass ctest on `desktop-software`.
The final check builds each commit separately to confirm it.

## Verification

What the builders ran, each in fresh build directories with the offline
dependency cache (test counts are passes out of registered tests):

| At | `desktop-software` | with `AGNUS_INSTALL_PACKAGE=ON` | `desktop-debug` | `h700` / `rk3326` (host cross-GCC, qemu) |
|---|---|---|---|---|
| base `04b302e` | 28/28 | — | 31/31 | `h700` 31/31; no valid `rk3326` run |
| 1 `5a95d2d` | 28/28 | — | 31/31 | both built (tests not run) |
| 2 `202fa7d` | 28/28 | — | 31/31 | — |
| 3 + fixes `7fcaefd` | 29/29 | — | 32/32 | — |
| 4 `2768d1e` | 29/29 | — | 32/32 | — |
| 5 + fixes `bc84ffa` | 29/29 | 30/30 | 32/32 | — |
| 6 `6766142` | 29/29 | 30/30 | 32/32 | 32/32 / 32/32 |

- The plain desktop install (`AGNUS_INSTALL_PACKAGE` OFF) is 115 files at `bc84ffa`, identical to `7fcaefd`.
- The demos' `--help` output is identical to the base for all six. The `sprites` and `orchard` screenshots are byte-identical to the base.

The final check on the branch tip was done by an agent that wrote none of it.
It is a clean build of both desktop presets from a fresh copy, the package
install, the cross compile-checks, the PortMaster bundle, the old-name grep, the
timestamps, and a build of every commit. Its results, and the container builds
the sandbox cannot run (`miyoomini` under GCC 8.3, the `h700` image route), are
in the pull request's description. They are not repeated here, so that this note
does not have to change after the check.

Not run on this branch: `steam`, any display or device run, the Onion bundle
(reachable only under `miyoomini`).
