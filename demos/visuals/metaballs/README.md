# metaballs

Eight balls drifting on Lissajous paths, drawn by one full-screen fragment
shader on `gfx::gles2`, with `data/emerald-droplets.xm` playing. Desktop only:
it needs GLES 2, which the Miyoo Mini does not have, so
`AGNUS_BUILD_METABALLS` follows `AGNUS_BUILD_SKRATCH` and is off wherever
`AGNUS_ENABLE_GLES2` is off.

```sh
cmake --preset desktop-debug
cmake --build --preset desktop-debug
./build/desktop-debug/bin/metaballs                # fullscreen, with music
./build/desktop-debug/bin/metaballs --windowed
```

## Controls

| Key | |
|---|---|
| `1` `2` `3` | select a shader |
| Space (or pad A) | next shader |
| Esc (or pad Start) | quit |

## Shaders

All three sum a smooth per-ball field, `(1 - (d/R)^2)^3`, and threshold it into a
surface. The gradient is taken analytically, which gives the surface normal and
a distance estimate for the anti-aliased edge without
`GL_OES_standard_derivatives`.

1. **lava** — Lambert and Blinn lighting on a normal from the field gradient, a
   rim light and a warm halo.
2. **chrome** — the same normal reflecting a procedural environment: a sky, a
   horizon glow and two lights that drift.
3. **neon** — no lighting; the field banded through a cycling colour ramp, a
   bright line on the surface and a halo that bleeds outside it.

Ball radii pulse once every eight tracker rows. The module's header gives speed 4
and 161 BPM and its pattern data has no tempo change, so a row is 62.1 ms; the
phase comes from `audio::Music::position()`, which is seconds and nothing finer.
The eight-row period is chosen by eye, not detected from the music. With `--mute`,
or if the mixer reports no position, the frame clock stands in.

## Options

| Option | |
|---|---|
| `--windowed` | a window instead of fullscreen |
| `--variant <1-3>` | start on this shader |
| `--mute` | open no audio device at all |
| `--fps <n>` | frame cap; default 60, 0 uncapped |
| `--seconds <n>` | exit after n seconds |
| `--screenshot <path.bmp>` | run for `--seconds` (two frames if omitted), save the last frame, exit |

`--screenshot` is always windowed. It needs a GL context but not a display: with
no display SDL falls back to its offscreen driver, which renders through EGL
(Mesa's llvmpipe on a dev box). To check every shader without looking at a
screen:

```sh
for v in 1 2 3; do
    ./build/desktop-debug/bin/metaballs --variant $v --seconds 3 \
        --screenshot /tmp/metaballs-$v.bmp --mute
done
```

The log goes to `rig::pref_path("metaballs")`, or stderr if there is none.

## Attribution

The module is **"emerald droplets" by malmen**, released with the requirement
that the artist is credited. The credit is drawn at the bottom of the screen,
set in the window title, and logged at start-up, for as long as the music plays.
`--mute` plays nothing and so shows no credit. Provenance and licence:
[data/PROVENANCE.md](../../../data/PROVENANCE.md).

## Tests

`tests/test_metaballs.cc` (in this directory) compiles and links every shader in a real GLES2 context
and draws each, checking that a ball changes the pixels at its centre and not in
the corner. `tests/test_gles2.cc` at the repository root covers the `Program` uniform setters it uses.
Both open the offscreen driver themselves and return without asserting, with a
`SKIPPED` line on stderr, if there is no context to be had.
