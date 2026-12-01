# A modern-GL marching cubes demo: compute shader, SSBO, indirect draw

**Status:** `snapshot`
**Written:** 2026-11-30
**Blocked by:** nothing in the tree. The GL level is the operator's to choose —
[open question 1](#open-questions)

## Motivation

The operator asked for a marching cubes demo and got one: `marchingcubes/`, in
flight at the time of writing, extracts the surface **on the CPU** and uploads
triangles through `gfx::gles2`, because GLES 2.0 has no compute or geometry
stage. The operator then asked whether a **modern-GL (desktop OpenGL)** version
is possible, and asked to keep the CPU one straightforward, in the oldskool demo
style. This snapshot answers the first question and leaves the CPU demo alone: it
touches none of `marchingcubes/`, and nothing here depends on how that demo ends
up looking.

Short answer: **yes, and the environment this was written in can run it.** Mesa's
llvmpipe, reached through SDL's offscreen driver, offered every context level
tried below 4.6, and a compute shader that evaluates a ball field, appends
triangles to an SSBO and is drawn with an indirect draw ran there and put pixels
on screen ([§ Measured](#what-was-measured)). What it does **not** answer is
whether the project should grow a second GL surface to support it. That is a
decision the recorded reasoning had already made once.

## This reopens a recorded decision, and that is the operator's call

[docs/TARGETS.md § Graphics renderers](../../docs/TARGETS.md) lists `gl33` as
"only if Steam needs something `gles2` cannot give", and says a `gl33` renderer
"would be a rewrite" of `gfx::gles2` rather than a port.
[graphics-backends § Why `gles2` before `gl33`](../2026-07-25-graphics-backends/README.md#why-gles2-before-gl33)
gives the reason: GLES 2.0 is a near-subset of desktop GL 2.1+, so one shader
dialect serves the dev box and the Mali handhelds, whereas "writing `gl33` first
would produce something that runs on nothing you are targeting except Steam".
`gfx/gles2/context.cc` encodes that: it asks for `SDL_GL_CONTEXT_PROFILE_ES`
2.0 unconditionally and warns when the driver returns anything else.

Engaging with that rather than around it:

- **The reasoning still holds for the devices.** Nothing here changes what the
  handhelds need, and none of this should run there.
- **The trigger condition is not met.** "Steam needs something `gles2` cannot
  give" is about shipping a Steam product, and nobody has said Steam needs
  compute. A demo is a *new* reason to reopen the decision, not the recorded
  one, and this document does not pretend otherwise.
- **The "rewrite, not port" cost argument is weaker for a new demo.** It was
  written about 2016 fixed-function code, where there was something to port.
  What remains expensive is not rewriting; it is carrying two sets of context,
  program and entry-point plumbing in one library. That is the real cost to
  weigh, and [§ Module shape](#module-shape-the-smallest-thing-that-works)
  compares the ways of paying it.
- **There is a third level the recorded reasoning never considered:**
  GLES 3.1, which has compute shaders, SSBOs and indirect draws, and stays inside
  the ES family `gfx::gles2` already is. See [§ Three levels](#three-levels).

Whether to reopen it, at which level, and whether it is worth the second surface
at all, is the operator's decision. Everything below is the information for
taking it, plus a plan that holds whichever way it goes.

## What was measured

All measured 2026-11-30, on this machine: Debian 12, Mesa 22.3.6 (`libgl1-mesa-dri`
22.3.6-1+deb12u2), 16 hardware threads, no display reachable from the sandbox.
The instrument was a **throwaway C++ program kept outside the tree** (under
`$TMPDIR`), linked against the tree's own pinned SDL 2.32.10 static library
(`build/desktop-debug/lib/libSDL2d.a`) and nothing else — no `libGL`, no
`libEGL` at link time, same as `gfx::gles2`. It resolved every GL function with
`SDL_GL_GetProcAddress`. It is not committed; the questions it answered are
cheap to re-ask, and
[task 1](#tasks) turns them into a test so the answer stops depending on this
paragraph.

Everything ran under `SDL_VIDEODRIVER=offscreen`, which is the same driver
`tests/gles2_fixture.hpp` selects and which reaches Mesa through EGL.

### Which contexts SDL gives

| Requested | Got | Notes |
|---|---|---|
| ES 2.0 (what `gfx::gles2` asks for) | `OpenGL ES 3.2 Mesa 22.3.6`, profile mask ES | Mesa hands out the driver's maximum, not what was asked |
| ES 3.1 | `OpenGL ES 3.2 Mesa 22.3.6` | |
| core 3.3 | `4.5 (Core Profile) Mesa 22.3.6`, GLSL 4.50 | **not a 3.3 context** |
| core 4.3 | `4.5 (Core Profile) Mesa 22.3.6`, GLSL 4.50 | |
| core 4.6 | **`SDL_GL_CreateContext` fails**, `EGL_BAD_MATCH` | llvmpipe's ceiling here is 4.5 |
| no attributes | `4.5 (Compatibility Profile)`, profile mask 0x2 | |

`GL_RENDERER` was `llvmpipe (LLVM 15.0.6, 256 bits)` throughout. Limits reported
by the 4.3 context: 1024 compute invocations per group, 65535 work groups per
axis, 128 MiB maximum SSBO block, 80 SSBO bindings.

Two things in that table matter beyond "it works":

- **A 3.3 request returns a 4.5 context.** Code that "targets 3.3" here is not
  checked against 3.3: it can call `glDispatchCompute` and nothing complains. The
  floor can be tested with `MESA_GL_VERSION_OVERRIDE=3.3
  MESA_GLSL_VERSION_OVERRIDE=330`, which was also run: the core 3.3 request
  then returns `3.3 (Core Profile)` / GLSL 3.30, and the core 4.3 and 4.6
  requests both fail with `EGL_BAD_MATCH`, which is the behaviour a real 3.3
  driver would give. That is the instrument for any 3.3 claim.
- **Entry-point resolution cannot detect the level.** In the 3.3-overridden
  context every compute and indirect-draw entry point still resolved to a
  non-null pointer (the probe reports any it cannot find, and reported none).
  `eglinfo` lists `EGL_KHR_get_all_proc_addresses` on this machine, which is why.
  `gfx::gles2::load_api()` treats a null as "the driver reported a GLES2 context
  but does not export the 2.0 core API"; for a higher level that check would
  never fire, so the version has to be asked for and checked explicitly.

### What ran at each level

Each program was timed with `glFinish` around the dispatch (best and mean of 5
after one warm-up). The workload is a **proxy**, not marching cubes: for each
cell it evaluates the 8-ball field at all 8 corners (no sharing between
neighbouring cells, so roughly 8× the work a field-first design would do),
builds the 8-bit cube index, and for a mixed cell emits **one** triangle rather
than looking up a case table. It exercises the pipeline and gives comparable
timings across routes; it does not predict marching cubes' cost.

| Route | Context | Compiled and linked | N=32 | N=64 | N=96 | N=128 |
|---|---|---|---|---|---|---|
| compute → SSBO → `glDrawArraysIndirect` | core 4.3 (got 4.5) | yes | 4.4 ms | 30.2 ms | 84.1 ms | 210.2 ms |
| same shader body, `#version 310 es` | ES 3.1 (got 3.2) | yes | 4.4 ms | 35.0 ms | 107.4 ms | 255.2 ms |
| vertex + geometry shader + transform feedback | core 3.3 (got 4.5) | yes | 9.4 ms | 74.0 ms | 248.4 ms | 594.5 ms |

- **All three routes agree on the answer.** Surface cells × 3 vertices came out
  as 3069, 12306, 27504 and 49056 at N=32/64/96/128 on every route, which is a
  check that the three are computing the same field, not a coincidence of three
  different bugs.
- **The pipeline works end to end.** The 4.3 and ES 3.1 runs each drew the
  compute-written triangles with one indirect draw into a 256×256 framebuffer:
  `glGetError` 0, command vertex count 6906, **4270 of 65536 pixels lit** (both
  runs identical). A black frame would have been the other plausible outcome.
- **Compute beat the geometry shader by 2–2.8× on llvmpipe.** This is a CPU
  rasteriser running both on the same 16 threads; it says the compute route is
  not paying for something obviously silly, and says **nothing** about which a
  GPU prefers. Do not quote it as a GPU result.
- **These numbers are llvmpipe's.** N=64 at 30 ms is a CPU doing GPU work with a
  deliberately wasteful shader. The honest use of them is "interactive at
  roughly N=32 even here, with a field-sharing design a good deal better"; what a
  real GPU does at N=128 is not measured and cannot be from this machine.

### What was not measurable here

- **The X11 and Wayland video drivers.** SDL's config has `SDL_VIDEO_DRIVER_X11`,
  `_WAYLAND` and `SDL_VIDEO_OPENGL_GLX` compiled in, but with
  `SDL_VIDEODRIVER=x11` or `wayland` the program stops at `SDL_Init` ("x11 not
  available") — the sandbox cannot reach the display — and `eglinfo` could not
  initialise its X11, Wayland or GBM platforms (only surfaceless worked). So
  **GLX, the path most real desktops use, was never exercised**; everything above
  is the EGL path.
- **Any real GPU.** NVIDIA, AMD and Intel drivers differ from llvmpipe in GLSL
  strictness, barrier behaviour and workgroup-size sweet spots. None was
  available.
- **The Steam Runtime sniper container**, and the `steam` preset.
- **Anything on a Mali handheld.** `gfx::gles2` itself has never run on one
  ([docs/TARGETS.md](../../docs/TARGETS.md) says so), so a statement about ES 3.1
  there would be a guess on a guess.

## What was read, not run

- `include/gfx/gles2/{api,context,program,mesh_buffer}.hpp` and the matching
  `gfx/gles2/*.cc`; `tests/gles2_fixture.hpp`, `tests/test_gles2.cc`;
  `cmake/ProjectOptions.cmake`, `cmake/Dependencies.cmake`, `gfx/CMakeLists.txt`,
  `tests/CMakeLists.txt`; the toolchain files; `probe/main.cc`.
- `build/desktop-debug/.../SDL_config.h`: SDL here is built with
  `SDL_VIDEO_OPENGL`, `_GLX`, `_EGL` and `_OPENGL_ES2`, because
  `Dependencies.cmake` forces `SDL_OPENGL` and `SDL_OPENGLES` ON whenever
  `WREEL_TARGET_HAS_GPU` is. **So a desktop-GL demo needs no change to how SDL is
  built.**
- The shape of GL itself — what the core profile requires, what std430 does to
  `vec3`, what ES 3.1 does and does not include — is from the specifications as
  remembered, **not re-read for this snapshot**. Each such claim below says
  so, and
  [task 3](#tasks) is where the spec is read before code is written.
  `CLAUDE.md` already says a fresh read beats a recalled one.
- The CPU demo's design is known only from its task statement: 8 balls, a 32³
  starting grid, the 256-case tables, analytic normals, an orbiting camera. Its
  code did not exist in this tree when this was written.

## Three levels

The lead's recommendation was GL 4.3 core with a compute shader, with GL 3.3
core as the wider-hardware alternative. Both are recorded. The measurements add a
third, and the choice between them is not decided by anything in the tree.

| | ES 3.1 (via `gfx::gles2`) | GL 4.3 core | GL 3.3 core |
|---|---|---|---|
| Stages | compute, SSBO, `glDrawArraysIndirect`, memory barriers | the same | vertex + geometry + transform feedback; field in a 3D texture |
| Shader header | `#version 310 es`, precision lines | `#version 430` | `#version 330 core` |
| Ran here | yes, 4.4–255 ms across N=32–128 | yes, 4.4–210 ms | yes, 9.4–594 ms |
| New module needed | **no** — a profile/version argument on the existing `Context` | yes, or a refactor | yes, or a refactor |
| Where it could run | desktop Mesa and, in principle, Mali-G31-class devices; **neither the handhelds nor `gfx::gles2` on them has been run** | desktop and Steam | the widest desktop and Steam hardware |
| Fits the "desktop OpenGL" ask | no — it is ES, not desktop GL | yes | yes |
| Cost to the existing design | smallest | a second GL surface | a second GL surface |

**What the lead's recommendation rests on, and what supports it.** 4.3 over 3.3
is supported by what was measured: one shader replaces a vertex stage, a
geometry stage and a transform-feedback capture, there is no `max_vertices`
output cap to reason about, and the compute route was faster on llvmpipe. It is
also *less to write*, which is the project's own criterion. Against it: 3.3 runs
on older drivers, and **whether Steam needs that is unknown** — nobody has
recorded a hardware floor for the Steam product, and it is open question 4.

**What the ES 3.1 line adds, and the caveat on it.** The compute body, SSBO
layout and indirect-draw command compile and run unchanged under
`#version 310 es` and `#version 430`; the differences were the header, the
precision statements, and `glGetBufferSubData` being absent from ES (the probe
read back with `glMapBufferRange`, which both have). So the shader work is the
same whichever profile; only the context and entry-point plumbing differs. The
catch is that this is an ES demo, so it may not be what "desktop OpenGL"
meant, and it makes the GL-version-on-handhelds question — which
[graphics-backends](../2026-07-25-graphics-backends/README.md#open-questions)
left open and `wreel-probe` on hardware is meant to answer — load-bearing for a
demo that is supposed to be desktop-only. A desktop-only gate is the way to keep
it from being one.

**Recommendation, with its weight stated.** If the operator wants *desktop GL*:
GL 4.3 core, a compute-shader demo, for the reasons above. If the operator wants
the smallest change that gives a GPU-driven demo: ES 3.1 on `gfx::gles2`. I
would not build GL 3.3 first: it needs the larger shader (three stages) and the
same second surface as 4.3, and its only advantage is hardware nobody has said
matters. The case for 3.3 is a stated floor, not a preference.

## Module shape: the smallest thing that works

Real code in front of it. What exists, as read:

- `gfx::gles2::Context` sets the ES 2.0 profile attributes, **16-bit** depth,
  enables depth test and alpha blending, and warns if the profile mask that came
  back is not ES. Its constructor takes `(title, width, height, fullscreen)`;
  there is nowhere to say which profile or version.
- `gfx/gles2/api.hpp` includes `SDL_opengles2.h` with
  `SDL_USE_BUILTIN_OPENGL_DEFINITIONS`, lists 46 entry points in
  `WREEL_GLES2_FUNCTIONS`, and types each as `decltype(&::glFoo)`. `load_api()`
  throws on the **first** missing one, and `Context` calls it unconditionally.
  `api_loaded()` is a single flag.
- `Program` is vertex + fragment only, with `#version 100` baked into its comments
  and `stage_name()` assuming exactly two stages. `MeshBuffer` is
  position + colour + `unsigned short` indices, with the attribute names looked
  up per draw because GLSL ES 1.00 has no layout qualifiers.
- `tests/gles2_fixture.hpp` builds a `gfx::System` and a `Context` under the
  offscreen driver, and **skips with a stated reason** if either throws.

One fact measured while checking the options below: `SDL_opengles2.h` (with the
builtin definitions) and `SDL_opengl.h` with `GL_GLEXT_PROTOTYPES` **compile
together in one translation unit**, in either order (`g++ -fsyntax-only`, no
diagnostics). `decltype(&::glDispatchCompute)` is therefore available in the same
header that already holds the ES 2.0 list, so the prototype-based trick in
`api.hpp` extends to a higher level without a hand-written signature.

| | A. Profile argument on `gles2::Context` | B. New `gfx::gl` module | C. A (ES 3.1 only) |
|---|---|---|---|
| Context | `Context(title, w, h, fullscreen, profile)`; ES 2.0 stays the default | a second `Context`, mostly copied — screenshot, viewport, title, version strings are not profile-specific | the same as A, restricted to ES 3.x |
| Entry points | **tier the list**: the ES 2.0 set stays mandatory; the extra set is loaded only when the requested level needs it. If it were one list, an ES 2.0-only driver would fail `load_api()` | its own list, no ES 2.0 constraint | one extra tier, ES 3.1 |
| `Program` | add a compute-only constructor; the vertex+fragment one is unchanged | a copy, or `Program` generalised and shared | as A |
| Namespace | `gles2` then holds desktop GL, which is the lie `gfx::software` → `gfx::renderer` was renamed to remove | honest | honest — it is all ES |
| Breaks `desktop-software` / `miyoomini` | no, as long as the new code sits behind the same `WREEL_ENABLE_GLES2` gate | no, behind its own gate | no |
| Touches code the CPU demo uses | **yes**, `context.hpp`/`api.hpp`/`program.hpp`, shared with `marchingcubes/` | no | yes, as A |

- **B is the cleaner boundary and the larger bill**, and it is the one the
  recorded reasoning implicitly priced: `gfx::gl` as a sibling to `gfx::gles2`
  and `gfx::renderer`, "each executable picks one". Most of `Context` is not
  profile-specific, so the duplication is real but small (`gfx/gles2/context.cc` is
  217 lines).
- **A is the smallest diff and puts a lie in a namespace**, and it edits
  headers the in-flight CPU demo includes. Risk to a demo that is meant to stay
  as it is.
- **C is A's best case**, and the only one that does not need the operator to
  reopen the `gl33` decision, because it is not `gl33`. It does need the
  operator to accept that the "modern GL" demo is ES 3.1.

**Recommendation:** B if the level is desktop GL (4.3 or 3.3), C if the operator
prefers the smaller change, and **not A with desktop profiles**, because it gives
the name `gles2` something it does not mean and edits shared headers under a demo
that should be left alone. This is a recommendation about shape only; it does not
select the level.

### The wrapper surface the compute demo needs

Small, because the demo is. None of it exists today.

| Piece | Entry points | Note |
|---|---|---|
| Compute program | `glCreateShader(GL_COMPUTE_SHADER)`, existing compile/link/log path, `glDispatchCompute` | `Program` must accept one stage; `ShaderError` and the info-log behaviour carry over unchanged |
| Storage buffer | `glBindBufferBase(GL_SHADER_STORAGE_BUFFER, …)`, `glBufferData`, `glMapBufferRange`/`glUnmapBuffer` for tests, `glClearBufferData` or a small `glBufferSubData` to zero the counter | an RAII `StorageBuffer` in the style of `MeshBuffer`: movable, not copyable |
| Barriers | `glMemoryBarrier` | the wrapper should name the two uses (`SHADER_STORAGE`, then `COMMAND | VERTEX_ATTRIB_ARRAY`) so a call site cannot forget one |
| Indirect draw | `glDrawArraysIndirect`, `GL_DRAW_INDIRECT_BUFFER` | the command struct is `{count, instanceCount, first, baseInstance}`, four `uint`s |
| Vertex array object | `glGenVertexArrays`, `glBindVertexArray` | core profile has no default VAO, so even a draw with no attributes needs one *(read from the spec as remembered, not re-read; the probe bound a VAO on every path and so did not test the alternative)* |
| Version gate | `glGetIntegerv(GL_MAJOR_VERSION/MINOR_VERSION)` | an explicit check, because null-pointer detection does not work ([§ Measured](#which-contexts-sdl-gives)) |

The existing `Program` uniform setters (`mat4`, `int`, `vec4`) cover the demo.
It needs a `float` uniform for time and probably an `ivec3`; both are a few lines.

## CMake gating

The requirement is "desktop only, built where there is a real desktop GL driver".
Read from the tree, **the skratch/metaballs condition is not that**:

- `WREEL_BUILD_SKRATCH` is `WREEL_BUILD_DEMOS AND WREEL_ENABLE_GLES2`, and
  `WREEL_ENABLE_GLES2` defaults from `WREEL_TARGET_HAS_GPU`. `rk3326`, `h700`
  (`aarch64-handheld.cmake`) and `steam` all set it ON. So that condition is
  also true for the Mali handhelds, which expose ES and **not** desktop GL.
  That is correct for skratch and wrong for a desktop-GL demo.
- `WREEL_TARGET_IS_HANDHELD` already separates them: ON in
  `aarch64-handheld.cmake` and `miyoomini.cmake`, OFF in `steam-linux.cmake`,
  and unset (so false) in the desktop presets. The gate is therefore
  `WREEL_BUILD_DEMOS AND WREEL_ENABLE_GLES2 AND NOT WREEL_TARGET_IS_HANDHELD` —
  **no toolchain file changes**. Whether that variable is the right long-term
  carrier for "has desktop GL" is a judgement call; it is the one that is
  already true in every preset.
- If the module is `gfx::gl` (shape B), it wants its own option,
  `WREEL_ENABLE_GL`, empty = auto in the style of `WREEL_ENABLE_GLES2`, and its
  own sources in `gfx/CMakeLists.txt` behind it. The demo gets its own
  `WREEL_BUILD_…` variable for the reason the metaballs one has: either demo can
  be given a stricter condition later without the other following.
- `desktop-software` (`WREEL_TARGET_HAS_GPU=OFF`) and `miyoomini` stay off by
  construction: both leave `WREEL_ENABLE_GLES2` off, and the new condition is a
  conjunction with it.
- **Nothing new is linked.** SDL already has desktop GL and EGL built in on every
  GPU target (above), the probe ran with no GL library on its link line, and
  `api.hpp`'s reasons for not linking one — no `DT_NEEDED` on a GPU library,
  vendor firmwares, cross sysroots — apply to a desktop core profile unchanged.
  At run time SDL loads `libGL`/`libEGL` itself.

## Tests

What the harness gives, **measured**: the offscreen driver yields a working
4.5 core / ES 3.2 context under llvmpipe, and `test_gles2` ran its cases (it did
not skip) on `desktop-debug` here. So the GL tests can assert, here, not merely
compile. The plan:

1. **A context test** — request the chosen level, assert version at least that,
   profile as asked, and skip with a stated reason otherwise. This is the probe
   turned into a test, and is what replaces the measurements in this document.
2. **Shader tests** — the compute program compiles and links; a broken one throws
   `ShaderError` with the log, as `test_gles2` already checks for the vertex path.
3. **A correctness test, the one worth having.** Run the dispatch for a fixed
   field and time, read the counter back, and compare to a **CPU reference** that
   runs the same field and the same case table. The three probe routes agreeing on
   3069/12306/27504/49056 shows this is achievable: the number is cheap to get
   exactly, and a wrong barrier, a wrong table row or an `std430` mismatch
   changes it. Compare vertex positions for a few cells as well.
4. **An indirect-draw test** — draw into the offscreen framebuffer and assert
   lit pixels, as the probe did (4270 of 65536). Not a screenshot comparison;
   a driver's rasteriser will move individual pixels.
5. **A floor test, if 3.3 is chosen**: run the suite under
   `MESA_GL_VERSION_OVERRIDE=3.3 MESA_GLSL_VERSION_OVERRIDE=330`, as measured
   above. Without it, 3.3 is unverifiable here.
6. **A smoke run**: the demo's `--seconds 2 --screenshot` path, as the other
   demos have.

Verifiable **here**: 1–4 and 6, on llvmpipe, including exact counts. Verifiable
**only on a real GPU**: frame time and the grid size the demo can afford,
driver-specific compile warnings, behaviour on NVIDIA/AMD/Intel, the GLX path,
and anything on the Steam Runtime or a handheld.

## The demo

Same shape as `metaballs/` and `marchingcubes/`: a separate executable with the
same flags (`--seconds N`, `--screenshot PATH`, `--mute`, `--fps N`,
`--windowed`), `rig::FrameClock`, `rig` input, and `data/emerald-droplets.xm` by
malmen with the credit on screen, in the window title and in the log. No `.mod`
files. The attribution is a licence requirement ([data/PROVENANCE.md](../../data/PROVENANCE.md)),
so it is part of the task, not decoration.

The shader design, which differs from the proxy that was timed in two ways that
matter:

1. **Field pass.** One compute dispatch writes the field at the `(N+1)³` grid
   points into an SSBO (or an `r32f` image). The proxy evaluated 8 corners per
   cell; this evaluates each point once, an 8× cut in field work that the
   timings above do not benefit from.
2. **Surface pass.** One dispatch per cell reads its 8 field values, forms the
   cube index, and looks up the case. The edge table and the triangle table
   (256 × 16 entries) go in a **read-only SSBO**, not a `const` array in the
   shader — a 4096-element constant array is a compile-time hazard on some
   drivers *(recalled, not measured)*. In std430 an `int[]` is tightly packed;
   in std140 it would be padded to 16 bytes an element, which is the classic
   trap and the reason the table is an SSBO.
3. **Emit.** `atomicAdd` on the counter reserves up to 15 vertices (5 triangles)
   per cell. Each vertex is two `vec4` — position and analytic normal — because
   a `vec3` in std430 takes a 16-byte stride anyway *(from the spec as
   remembered)* and an array of `vec4` makes the layout match on the CPU side.
   Edge interpolation and the normal come from the same field function the
   demo's balls use, evaluated at the vertex, as the CPU demo does.
4. **Finalise.** A one-invocation dispatch clamps the counter to the buffer's
   capacity and writes the `DrawArraysIndirectCommand`. Without it an
   over-full buffer is a draw that reads past its end.
5. **Draw.** One `glDrawArraysIndirect` with the same SSBO bound as a vertex
   buffer, behind a `glMemoryBarrier` with `COMMAND` and `VERTEX_ATTRIB_ARRAY`
   bits. There is no CPU readback in the loop, which is the point of the
   indirect draw: the vertex count never leaves the GPU, so there is no stall.

Camera orbit with elevation bob and glm `look_at`/`perspective`, as the CPU demo.

**Grid size.** The CPU demo starts at 32³. The proxy at that size cost 4.4 ms on
llvmpipe with the wasteful shader. The GPU demo's headline would be a larger
grid (the point of doing this on a GPU); **what size a real GPU affords is not
measured and must be picked by measurement on one**, with the llvmpipe size as the
floor to guarantee headless runs finish. A flag, `--grid N`, makes that
a number the operator can change.

**What it must not claim.** That it is faster than the CPU demo (the CPU demo's
cost was not measured here), or that any figure from llvmpipe predicts a GPU.

## Tasks

Ordered. Nothing is started, and nothing below should start before open
questions 1 and 2 are answered.

- [ ] **1. A context test for the chosen level**, using `tests/gles2_fixture.hpp`'s
      skip-with-reason pattern. Turns this document's measurements into a
      regression test. Verifiable here
- [ ] **2. Module shape, per the answer to question 2**: the context with a
      profile and version, the entry-point tier, the version check. No demo yet.
      Verifiable here, including that `desktop-software` and `miyoomini` configure
      unchanged
- [ ] **3. Read the specification** for the pieces marked "recalled" above
      (core-profile VAO requirement, std430 layout, indirect-command struct,
      ES 3.1's exclusions) and correct this document where it is wrong
- [ ] **4. Compute program support and `StorageBuffer`**, with the barrier
      wrapper and the indirect draw. Tests: counter and vertex readback
- [ ] **5. The field pass and surface pass**, with the CPU-reference test
      (§ Tests, 3). This is where the tables are validated, the same way the CPU
      demo's must be
- [ ] **6. The finalise step and indirect draw**, with the lit-pixels test
- [ ] **7. The demo executable**: camera, shading, music, credit, flags, the
      smoke run
- [ ] **8. Gating**, per § CMake gating, plus a configure check that
      `miyoomini`, `desktop-software`, `rk3326` and `h700` do not build it
- [ ] **9. Measure on a real GPU**, choose the default grid size, record the
      number and which GPU. Only possible off this machine
- [ ] **10. Docs**: `docs/TARGETS.md` (the `gl33` row and § Graphics renderers),
      `docs/DEVELOPMENT.md` § Status, the demo's README, and the PROVENANCE
      "ships in" record for the module

## Risks

- **Mesa's generosity hides level bugs.** A 3.3 request returns 4.5 here, and
  every entry point resolves. A demo that "targets 3.3" would pass every test on
  this machine while using 4.x features. Mitigation: an explicit version check in
  the context, and the override environment variables for any 3.3 claim.
- **llvmpipe speed.** The 128³ proxy took 210 ms. A demo that is smooth on a GPU
  can be a slideshow headless; the default grid must be chosen for a real GPU and
  the headless runs given a small `--grid`.
- **Driver variance.** llvmpipe is lenient in ways NVIDIA's compiler is not and
  strict in others. Compute-shader bugs that need a real driver to show —
  workgroup-size limits, barrier placement — will not appear here.
- **Layout.** `std430` against `std140`, `vec3` padding, `ivec3` uniforms, and
  the indirect command struct are all easy to get wrong in a way that renders
  garbage rather than failing. The CPU-reference test exists for this.
- **Forgotten memory barriers.** Skipping `glMemoryBarrier` between the compute
  write and the indirect draw is undefined and frequently *appears* to work on a
  forgiving driver. Wrap the barriers (§ wrapper surface) so the call site cannot
  omit them, and review that wrapper against the spec.
- **Buffer overflow.** The vertex count is data-dependent. The finalise
  dispatch clamps it; a test that deliberately makes the buffer too small should
  show the clamp working rather than hoping.
- **Editing code the CPU demo includes** (shape A, C). The operator asked that
  the CPU demo stay straightforward. A change to `Context` or `Program` should
  leave it bit-for-bit unchanged and say how that was checked.
- **A second GL surface to maintain** for one demo. The honest cost of reopening
  the `gl33` decision, and the main argument for choosing C or for not doing this.
- **GLX unmeasured.** The path most users' desktops take is not exercised by
  anything here.

## Open questions

1. **Which GL level: ES 3.1, desktop 4.3 core, or desktop 3.3 core?** Not decided
   by the tree. The recommendation is above (4.3 for desktop GL; ES 3.1 for the
   smallest change; 3.3 only if there is a hardware floor), and it is the
   operator's.
2. **Which module shape: a `gfx::gl` sibling, a profile argument on
   `gfx::gles2::Context`, or ES 3.1 inside `gles2`?** Dependent on 1, and
   it is also the question of whether to reopen the `gl33` decision at all.
3. **A second demo, `marchingcubes_gl`, or a mode of `marchingcubes`?** The
   operator asked for the CPU demo to stay as it is, which argues for a separate
   executable, and the two would share a field function only if one is factored
   out of the CPU demo, which this plan does not assume.
4. **Does Steam need this?** The recorded trigger for `gl33` is "if Steam needs
   something `gles2` cannot give". Nobody has said what hardware floor the Steam
   product has. If the answer is "no", this is a demo-only reason and a weaker
   one.
5. **Is a larger grid the point?** The demo's reason to exist is either "GPU
   marching cubes at a grid the CPU cannot do" or "an example of compute in this
   tree". They imply different default sizes and different tests.

## References

- [docs/TARGETS.md § Graphics renderers](../../docs/TARGETS.md) — the `gl33` row
  and the "rewrite, not a port" note
- [2026-07-25-graphics-backends](../2026-07-25-graphics-backends/README.md) —
  *Why `gles2` before `gl33`*, and the open question on GLES 3.x on Mali
- [2026-07-26-gfx-renderer-and-gles2](../2026-07-26-gfx-renderer-and-gles2/README.md) —
  why the renderers coexist rather than being selected
- `include/gfx/gles2/api.hpp`, `context.hpp`, `program.hpp`, `mesh_buffer.hpp` and
  `gfx/gles2/*.cc` — what a second profile would touch
- `cmake/ProjectOptions.cmake` (`WREEL_ENABLE_GLES2`, `WREEL_BUILD_SKRATCH`,
  `WREEL_BUILD_METABALLS`), `cmake/Dependencies.cmake` (SDL GL options) and
  `cmake/toolchains/*.cmake` (`WREEL_TARGET_IS_HANDHELD`)
- `tests/gles2_fixture.hpp` and `tests/test_gles2.cc` — the GL test pattern
- `probe/main.cc`'s `report_one_context` — an existing profile-request helper
  that today asks only for ES 2.0 and the default
- [data/PROVENANCE.md](../../data/PROVENANCE.md) — the malmen module's licence
