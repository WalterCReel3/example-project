# Third-party binaries

Shipped libraries this project did not build, and what is known about their
origin and licensing. Companion to [data/PROVENANCE.md](data/PROVENANCE.md),
which covers assets — a vendored library is not an asset and carries different
obligations, so it gets its own file.

Written 2026-07-30, reconstructing the provenance of a runtime that had been
recorded as "whatever was in that directory". Same rule as the asset file:
**everything gets a row, including the ones where the honest answer is
"unknown".**

> **Superseded for the shipped bundle, 2026-08-01. Nothing in the table below is
> shipped any more.**
>
> This file was written when the Miyoo Mini bundle carried three binaries this
> project did not build. It now carries **none**: `libSDL2-2.0.so.0` is compiled
> from the pinned upstream 2.32.10 with steward-fu's SSD202D drivers grafted in,
> and the other two went with it —
>
> - **`libEGL.so`** was never called on our path (the `Mini_CreateWindow` call
>   was to a same-named *local* function, not the EGL import) and the GL path is
>   not compiled at all now. **The unknown-licence item is closed**, and with it
>   [packaging-distribution](planning/2026-07-25-packaging-distribution/)'s
>   blocker on any channel that counts as distribution.
> - **`libGLESv2.so`** was already removed at bundle time; it is now absent at
>   source.
> - **`libjson-c.so.5`** existed only because the vendor audio driver read
>   `/appconfigs/system.json` to overwrite the system volume on every open. That
>   whole mechanism is gone — the firmware owns that setting.
>
> Confirmed on the device: the loader maps `libSDL2-2.0.so.0` and the firmware's
> `libmi_*`, and nothing else.
>
> **The file is kept, not deleted.** The three binaries are still what
> `AGNUS_ONION_SDL2_RUNTIME` stages if anyone uses that path, the pins are still
> the record of what this project shipped up to 2026-08-01, and the method in
> *How these were identified* is the reusable part. What we build ourselves is
> documented in
> [devices/platform/miyoomini/sdl2/PROVENANCE.md](devices/platform/miyoomini/sdl2/PROVENANCE.md)
> — a different obligation, since that is source we modified rather than a
> binary we redistributed.

## What shipped until 2026-08-01, and only where

One target. Every other preset links everything statically — this is
`miyoomini`'s documented exception, because upstream SDL2 has no video driver
that can reach that panel ([docs/TARGETS.md](docs/TARGETS.md), the Miyoo Mini
exception).

The bundle's `lib/` after `cmake --build --target bundle-onion`, **when built
with `AGNUS_ONION_SDL2_RUNTIME`**. The default path since 2026-08-01 stages one
file we built ourselves and none of these:

| File | Origin | Pin | Licence |
|---|---|---|---|
| `libSDL2-2.0.so.0` | [steward-fu/sdl2](https://github.com/steward-fu/sdl2) `prebuilt/640x480/` | blob `7dba96fb`, path last changed in commit `68ce3172` (2025-12-17) | LGPL-2.1 |
| `libEGL.so` | same repo and path | blob `9b14b5b3`, same commit | **Unknown — see below** |
| `libjson-c.so.5` | [OnionUI/Onion](https://github.com/OnionUI/Onion) — **not** steward-fu | blob `80db6c95`, present since commit `78b3660d` (2023-12-17) | MIT upstream; **version unknown** |

Staged but **removed** by the build before it ships, so it is not in the table
above. The removal needs `AGNUS_ONION_DROP_GLES` ON (the default) and both
`readelf` and `patchelf` found; if either is missing the library ships, and if the
symbol check fails the build stops:

| File | Origin | Why it goes |
|---|---|---|
| `libGLESv2.so` | steward-fu/sdl2 `prebuilt/640x480/`, blob `1d47a720` | 21.8 MB of SwiftShader that `libSDL2` references zero symbols from. See [planning/2026-07-29-gles-free-runtime](planning/2026-07-29-gles-free-runtime/) |

### How these were identified

None of it was recorded when the files were fetched, so it was reconstructed on
2026-07-30 from the bytes. The method is repeatable and worth stating, because
it is what makes the pins above claims rather than guesses:

```console
$ git hash-object libSDL2-2.0.so.0        # the blob SHA GitHub reports for a file
7dba96fb8a011fb4951d605897e256d1c0057d7a
```

Comparing that against the GitHub contents API for a candidate path is an exact
byte-for-byte identity test, and it needs no download. All four files were
matched that way. The two SDL2 builds also carry their author's build path in
undropped debug info, which corroborates it independently:

| Build | `strings` shows | Registers |
|---|---|---|
| steward-fu prebuilt — **what we ship** | `/home/steward/Data/sdl2/sdl2` | video `mini` |
| Onion `parasyte` — not shipped | `/home/steward/Data/mmiyoo/sdl2` | video `mmiyoo` |

Both are steward's work from two different source trees, which is worth knowing:
"it is steward-fu's port" does not by itself identify which binary you have, and
[docs/MIYOO-MINI.md § 3](docs/MIYOO-MINI.md) records that they disagree on
driver names.

## The unknowns, stated plainly

**`libEGL.so`'s licence is not established.** GitHub reports LGPL-2.1 for
`steward-fu/sdl2` as a whole, and that is right for the SDL2 library. It does not
follow for the other binaries in that repository, which are redistributed vendor
and third-party objects rather than SDL2 — `libGLESv2.so` in the same directory
is demonstrably SwiftShader, which is Apache-2.0 upstream and not LGPL at all. So
the repository licence cannot be read across to `libEGL.so`, and its actual terms
are unknown. It is 55 KB, it is stripped, and it carries no licence string.

**`libjson-c.so.5` has no identifiable version.** Fully stripped: no build path,
no compiler string, no `JSON_C_VERSION`. Upstream json-c is MIT, which is the
licence recorded above, but *which* json-c this is cannot be told from the file.

**It also does not come from where the rest of the runtime comes from**, which
was the surprise. `steward-fu/sdl2` does carry a `libjson-c.so.5`, in
`examples/` — and it is a **different file**, 85,936 bytes against our 50,884.
Ours matches a blob that appears in OnionUI/Onion, in the Drastic and PICO-8
packages. So the bundle's `lib/` is assembled from two upstreams, not one.

**There are no tags or releases on `steward-fu/sdl2`**, so a commit SHA is the
only pin available. The commit recorded is the last one to touch
`prebuilt/640x480/`, not the repository head, which is the stable thing to cite:
the head moves for unrelated reasons and the prebuilt does not.

## Obligations

**LGPL-2.1 on `libSDL2-2.0.so.0`** is met the way the licence is designed for:
dynamic linking, attribution here, and the ability to relink against a modified
copy. That last one is a live constraint rather than a formality, and it is the
reason the GL removal is done the way it is —
`scripts/drop-unused-needed.sh` removes an unused `DT_NEEDED` and changes nothing
else, so a user substituting their own build of that library is unobstructed.

**The same obligation now attaches to a library we compile**, and it is met the
same way rather than differently: `AGNUS_SDL2_LINKAGE` forces SHARED on this
target precisely so the relink stays possible, and the source is in the tree
rather than pinned to somebody else's repository. Note where the LGPL comes
from — upstream SDL2 is **zlib**; it is steward-fu's driver files (nine, 1,355
lines as of 2026-10-16) that carry `// LGPL-2.1 License`. So the obligation
follows those files through the rebase, and only replacing them would change it.

**The modification must be declared, and this is the declaration.** The
`libSDL2-2.0.so.0` this project ships is **not** byte-identical to the upstream
blob pinned above: one `DT_NEEDED` entry, `libGLESv2.so`, is removed at bundle
time. Nothing else is touched. The upstream file is recoverable from the pin, and
the transformation is one documented command.

**`libEGL.so` was the open item — closed 2026-08-01, see the banner at the top.**
Shipping a binary of unknown licence is fine for personal hardware and is not
fine for distribution, so it was the thing to settle before any channel that
counts as distribution. Only the `AGNUS_ONION_SDL2_RUNTIME` path still stages it.

> **Corrected 2026-07-31.** This paragraph used to continue: "It is 55 KB and one
> symbol of it is load-bearing — `eglUpdateBufferSettings`, called from
> `Mini_CreateWindow` — so it cannot simply be dropped the way the GL library
> was."
>
> **No symbol of it is load-bearing.** `Mini_CreateWindow` calls
> `glUpdateBufferSettings`, a static function inside the port's own
> `SDL_gles_mini.c` that assigns the callback to a file-scope variable and
> returns. The libEGL import `eglUpdateBufferSettings` — one letter apart — is
> called only from `glCreateContext`, which is reached only through
> `SDL_GL_CreateContext`. Nothing on this target creates a GL context, and
> `gfx::gles2` is not compiled here.
>
> So `libEGL.so` is a `DT_NEEDED` that must be *satisfied* at load time and is
> never *called*. It cannot be removed the way `libGLESv2.so` was — the loader
> resolves `NEEDED` entries whether or not their symbols are used, and unlike
> that case the symbols genuinely are imported — but it can be **replaced**, by
> a stub exporting the eleven EGL entry points, or dropped outright by a source
> build that does not pass `-lEGL`. Read from source in
> [planning/2026-07-31-miyoo-sdl2-fork § 1.7](planning/2026-07-31-miyoo-sdl2-fork/),
> which has the evidence; the unknown-licence blocker is removable without a fork.

## Onion's `parasyte` runtime — identified, deliberately not shipped

Recorded because the two sets are easy to confuse, and a `AGNUS_ONION_SDL2_RUNTIME`
pointed at the wrong one would build a bundle that looks right:

| File | Blob | From |
|---|---|---|
| `libSDL2-2.0.so.0` | `d1d94c82` | `static/build/.tmp_update/lib/parasyte/` in OnionUI/Onion, GPL-3.0 as a repository |
| `libEGL.so.1` | `ea67654c` | same |
| `libGLESv2.so.2` | `e0f2c339` | same |

**None of it is in any bundle.** Decision 3 of
[planning/2026-07-27-onion-bundle](planning/2026-07-27-onion-bundle/) explains
why: its EGL is Mesa and pulls in gbm, glapi, X11, xcb and libdrm plus a matched
loader and libc. Tell them apart by soname — parasyte uses `libEGL.so.1` and
`libGLESv2.so.2`, the vendored set uses `libEGL.so` and `libGLESv2.so` — or by
the blobs above.

## The H700 PortMaster bundle

Added 2026-12-30. A different case from everything above: **nothing in it is a
binary this project did not build.** The programs (`coppers`, `orchard`,
`sprites`, `agnus-probe`) and, when SDL2 is built shared, `libs.aarch64/libSDL2-2.0.so.0`
are compiled from pinned source by `h700-sysroot`, so the obligation is licence
texts and credits for what is compiled in, not provenance for a blob. SDL2 there
is the pinned upstream 2.32.10, **unmodified** and zlib-licensed, unlike the
Miyoo Mini's, which carries LGPL-2.1 drivers. Design:
[planning/2026-12-29-h700-handheld/packaging.md](planning/2026-12-29-h700-handheld/packaging.md).

**What each program folder carries.** Every folder holds the same `licenses/`
superset, copied whole from the pinned source trees, with `licenses/NOTICES.txt`
as the hand-written index (which also carries FreeType's required credit line):

- SDL2, with its `CREDITS` and the notices for the code it embeds (HIDAPI, the
  libm routines, dlmalloc, PDCLib's `qsort`, the `yuv2rgb` conversion code,
  BSD-3-Clause, Adrien Descamps, and `src/events/imKStoUCS.c`, the keysym to
  Unicode table the Wayland driver uses, MIT/X11, Jamey Sharp, Josh Triplett,
  Red Hat and Oracle, as an excerpt of its header; the Wayland driver is on in
  both h700 modes). **HIDAPI is taken under its BSD-style licence**, which
  `NOTICES.txt` says (`SDL2-hidapi-LICENSE-bsd.txt` is staged next to the file
  that lists its three licences; SDL's own `LICENSE.txt` does not choose
  between them, which an earlier comment in the sweep wrongly claimed). And,
  because the shippable `libSDL2` is built
  with `wayland-scanner` output generated from SDL's `wayland-protocols/*.xml`,
  the `<copyright>` blocks of all 16 of those files, verbatim
  (`SDL2-wayland-protocols-notices.txt`). **Whether the generated tables need
  them is a legal call that is the operator's**; they are carried to be safe;
- SDL2_image and what it compiles in (stb_image, miniz, nanosvg, QOI, Tiny JPEG,
  and the GIF loader `IMG_gif.c`, adapted from XPaint, whose HPND-style notice
  (David Koblas, Torsten Martinsen) must appear in all copies and in supporting
  documentation: an excerpt is staged, `XPaint-gif-notice.txt`. **GIF loading
  stays on**, by the lead's choice and so with no binary change; nothing in
  `data/` is a `.gif`, so turning it off is possible and is a separate decision);
- SDL2_ttf and FreeType (the FreeType License, GPLv2, and the BDF, PCF and zlib
  notices, and the MIT notice of `src/base/fthash.c`, Nardelli and NMSU,
  compiled into the base module: an excerpt);
- SDL2_mixer and what it compiles in (libxmp, including its prowizard loader's
  MIT notice, which is staged although SDL_mixer builds libxmp with prowizard
  disabled; minimp3, dr_libs, stb_vorbis). libxmp's `docs/CREDITS` is **staged
  whole**: it is libxmp's own list of the licences of code it embeds, and
  carries the text of `src/miniz_tinfl.c` (MIT; RAD Game Tools, Valve Software,
  Rich Geldreich, Tenacious Software; compiled in the base source list and called
  by the MUSE loader, so linked wherever module music is), libxmp's `vorbis.c`
  and `mkstemp.c`. Two more libxmp loaders by Alice Rowan, `lzw.c` and
  `xmf_load.c`, carry their own MIT copyright lines and are staged as excerpts.
  (SDL2_image's `miniz.h` is a different copy, under the Unlicense, with its own
  file.);
- nlohmann/json and its two embedded notices, pugixml, and glm.

Single-header notices are excerpted between literal markers, and the configure
fails if a marker moves. Two configure-time sweeps then look for what nobody
listed. The first fails on any `LICENSE*`, `LICENCE*` or `COPYING*` file under a
swept source tree (SDL2, SDL_image, SDL_ttf with FreeType, SDL_mixer with libxmp,
nlohmann_json, pugixml, glm) that is neither staged nor on an exemption list with
its reason beside it. The second, which the first could not do, reads the C, C++,
assembler and XML **sources** of those trees for notice phrases ("permission is
hereby granted", "redistribution and use in source", "free and unencumbered" and
others) and fails on a file that carries one and is not staged, not covered by a
staged text, not holding a holder string (libxmp's files pass on "Claudio
Matsuoka", pugixml's on "Arseny Kapoulkine") and not on its own exemption list
with the reason written beside it. **It is a heuristic and says what it cannot
prove:** which files are compiled is decided by hand-written exempt path regexes
with reasons, checked against one survey build and not computed from the build,
so a pin bump that moves a file is caught only if the file falls outside them; a
file that copies a holder string without the notice would pass. It found four
notices beyond the three that review reported (FreeType's `fthash.c`, libxmp's
`lzw.c` and `xmf_load.c`, and `vorbis.c`/`mkstemp.c` through the staged CREDITS),
which is the evidence it is worth running, not that the list is now complete.
Each program also has a `CREDITS.txt`, written from
[data/PROVENANCE.md](data/PROVENANCE.md), covering its data files; the configure
fails if a file in the program's asset list is not named in it.

**What it does not carry.** No text for `libstdc++` and `libgcc`, which are
linked statically under the GCC Runtime Library Exception (the texts ship with
GCC); the C library, which is the firmware's. The index says both. It is also
**not audited exhaustively**: a library may embed small pieces of other code
under notices nobody listed, and the second sweep is a phrase search, not an
audit. Whether the `imKStoUCS` and `tinfl` objects survive linking, and so
whether their notices are strictly required, has not been checked (`nm` on a
h700 image's build, which the operator's runs of `scripts/h700-docker.sh` left in `.cache/h700-docker/build`; not yet run); they are carried regardless.

**Open, and not decided here** (they are also in the
[h700 snapshot](planning/2026-12-29-h700-handheld/README.md#open-questions)):

- **malmen's `emerald-droplets.xm`.** The credit is in orchard's `CREDITS.txt`.
  Whether that meets the module's attribution requirement is the operator's
  decision; the exact licence text is not recorded
  ([data/PROVENANCE.md](data/PROVENANCE.md)).
- **Coppers ships assets of unknown licence:** `glyphs-16x16.png` ("not
  shippable as it stands"), `Speedy.fon` (orchard carries it too) and three
  `.mod` files. **Until the operator decides, treat every H700 zip as
  personal-use.**
- **The repository has no LICENSE file for its own code**, and the bundles say
  so.
- If a `gamecontrollerdb.txt` is ever added to a bundle's assets, it is
  SDL_GameControllerDB (zlib) and its source needs recording; the configure
  fails until the bundle's credits name it.
