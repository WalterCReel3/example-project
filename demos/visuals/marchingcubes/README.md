# marchingcubes

Eight metaballs drifting through a cube of space, their surface extracted on the
CPU every frame by marching cubes and drawn through `gfx::gles2`, with a camera
circling them and `data/emerald-droplets.xm` playing. A separate demo from
[metaballs](../metaballs/README.md), which does the same field in two dimensions
in one fragment shader. Desktop only: it needs GLES 2, which the Miyoo Mini does
not have, so `AGNUS_BUILD_MARCHINGCUBES` follows `AGNUS_BUILD_SKRATCH` and is off
wherever `AGNUS_ENABLE_GLES2` is off.

```sh
cmake --preset desktop-debug
cmake --build --preset desktop-debug
./build/desktop-debug/bin/marchingcubes                # fullscreen, with music
./build/desktop-debug/bin/marchingcubes --windowed
```

## Controls

| Key | |
|---|---|
| `1` `2` `3` | select a shader |
| Space (or pad A) | next shader |
| Esc (or pad Start) | quit |

## How a frame is made

GLES 2 has no geometry or compute stage, so the triangles come from the CPU:

1. **Field.** Each ball contributes `(1 - (d/R)^2)^3` inside its radius `R` and
   exactly nothing outside. The balls are added into a grid of 33^3 samples
   (32^3 cubes over a 3.4-unit box), each ball visiting only the samples within
   its radius.
2. **Surface.** Every cube is looked up by which corners are at least the
   threshold, 0.3, and emits triangles whose vertices are linearly interpolated
   along the crossed edges.
3. **Normals.** Each vertex takes the normal of the field's analytic gradient at
   its position rather than of its face, which is what makes merging blobs look
   smooth on a grid this coarse.
4. **Draw.** The unindexed triangles go to the GPU through
   `gfx::gles2::TriangleStream`, one `glBufferData` each for positions and
   normals, and one `glDrawArrays`. With no indexes there is no 16-bit limit to
   work around, and about four thousand triangles is small enough that sharing
   vertices would save little.

The surface is two-sided and not culled: the camera is always outside every
body, so back faces fail the depth test. The box is sized so no ball can reach
its boundary, which is what keeps every surface closed.

The 256-entry case table is generated at start-up rather than typed in, by
cutting the inside off each cube face and joining the cuts into loops (the rule
and its reasoning are at `build_cases()` in `mc.cc`). A face with four crossings
always separates its inside corners, whichever cube is asking, so two cubes
sharing a face always agree. `tests/test_marchingcubes.cc` (in this directory) checks that for
random fields, and that the extracted mesh is closed, wound outwards, and
matches the field.

### Cost

At 32^3, about 3 900 triangles a frame (up to about 4 800 over a long run),
extraction takes **about 1.5 ms** a frame and the upload 0.04 ms. That is a
**relayed** figure, from the demo's builder, on a `desktop-release` (`-O2`) build
on a busy 16-core x86-64 host; it has not been reproduced. The only independent
measurement is at `-O0` (`desktop-debug`), where extraction took a mean of
15.98 ms (worst 28.59 ms) and the upload 0.05 ms at 32^3. The other grid sizes
are the builder's too, same build and conditions:

| `--cells` | triangles | extraction, mean |
|---|---|---|
| 24 | 2 200 | 0.9 ms |
| 32 | 3 900 | 1.5 ms |
| 48 | 8 800 | 3.3 ms |
| 64 | 15 700 | 5.9 ms |

32 is the default because it is the largest that stays inside a 3 ms budget with
room to spare. 48 looks smoother at the silhouettes and costs more than the
budget. Every run logs its own mean and worst figures at exit.

## Shaders

All three colour a position, a normal and a direction to the eye; none depends
on the geometry beyond that.

1. **lava** — wrapped Lambert lighting on a dark red surface, bands of heat that
   drift up through it, a hot specular and a rim light that flares on the pulse.
2. **chrome** — the normal reflecting a procedural world: a sky warming towards
   the horizon, a checkered floor and a sun that circles.
3. **neon** — no lighting. The view angle picks a colour from a cycling palette,
   thin contour lines climb the surface, and distance fades into the background.

Ball radii swell by up to 5 per cent once every eight tracker rows. The module's
header gives speed 4 and 161 BPM and its pattern data has no tempo change, so a
row is 62.1 ms; the phase comes from `audio::Music::position()`, which is seconds
and nothing finer. The eight-row period is chosen by eye, not detected from the
music. With `--mute`, or if the mixer reports no position, the frame clock stands
in.

## Options

| Option | |
|---|---|
| `--windowed` | a window instead of fullscreen |
| `--variant <1-3>` | start on this shader |
| `--cells <n>` | grid cubes per side, 8 to 128; default 32 |
| `--mute` | open no audio device at all |
| `--fps <n>` | frame cap; default 60, 0 uncapped |
| `--seconds <n>` | exit after n seconds |
| `--screenshot <path.bmp>` | run for `--seconds` (two frames if omitted), save the last frame, exit |

`--screenshot` is always windowed. It needs a GL context but not a display: with
no display SDL falls back to its offscreen driver, which renders through EGL
(Mesa's llvmpipe on a dev box). To check every shader without looking at a
screen, at a moment when the balls have merged:

```sh
for v in 1 2 3; do
    SDL_VIDEODRIVER=offscreen ./build/desktop-debug/bin/marchingcubes \
        --variant $v --seconds 12 --screenshot /tmp/marchingcubes-$v.bmp --mute
done
```

The log goes to `rig::pref_path("marchingcubes")`, or stderr if there is none.
It ends with the frame count and extraction timings.

## Attribution

The module is **"emerald droplets" by malmen**, released with the requirement
that the artist is credited. The credit is drawn at the bottom of the screen,
set in the window title, and logged at start-up, for as long as the music plays.
`--mute` plays nothing and so shows no credit. Provenance and licence:
[data/PROVENANCE.md](../../../data/PROVENANCE.md).

## Tests

`tests/test_marchingcubes.cc` is mostly arithmetic on a grid. It checks the case
table, that neighbouring cubes agree on every face they share for thousands of
random fields (including samples exactly on the threshold), that one ball gives a
sphere at the radius its field implies with outward normals and the right area,
that two balls merging stay closed, finite and of sane size, that the scene the
demo runs does the same for every frame of a long run, and that an empty or full
field has no surface. It also compiles and links every shader and draws a ball
with each. The `TriangleStream` cases are in `tests/test_gles2.cc` at the repository root. The cases
that need a GLES2 context open the offscreen driver themselves and return
without asserting, with a `SKIPPED` line on stderr, if there is none.
