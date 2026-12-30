# Per-device input bindings in `rig`

**Status:** `in-progress` — for `h700`, since 2026-12-30: the mapping mechanism
is built and tested against a synthetic device, and every GUID and mapping
entry is device-gated (see the [follow-up](#follow-up-2026-12-30-the-mapping-route-for-h700)).
It was `blocked` from 2026-10-16 to then, for the two reasons in decision 4.
**Written:** 2026-09-01
**Target scope:** on 2026-10-16 the build was narrowed to **desktop and
`miyoomini`**, which decided which half of this document was live. Decision 1 —
an SDL mapping string keyed on a joystick GUID — serves `rk3326` and `h700`, so
it served no target being built. The two that were built reach the binding row by
other means: on the Miyoo the pad *is* the keyboard and the route is the keysym
table in `from_key`; on desktop it is the keyboard, or a controller SDL already
has a mapping for in its own database. Neither presents a GUID this project
would key a table on. The `rk3326` and `h700` presets remained in the tree and
cross-compiled — what had narrowed was what is being built and validated, not
what exists. **2026-12-30: `h700` re-entered the scope**
([planning/2026-12-29-h700-handheld](../2026-12-29-h700-handheld/README.md)), so
decision 1 is live for it; `rk3326` is still out
**Blocked by:** nothing in the repository for the mechanism, which exists. The
**table** is blocked on `h700` hardware: the alias table for a device is keyed on
what that device reports, and no Anbernic pad has ever been enumerated by this
project. Per the standing arrangement, device runs are the user's. Handling axis
input was on the task list, needed no hardware, and is done
**Serves:** [game-layer-and-demo](../2026-08-10-game-layer-and-demo/) decision 14,
which pushes this row out of `game/` and onto `rig`;
[target-validation](../2026-07-25-target-validation/) § 4, which owns collecting
the enumeration this depends on

> **What this document is and is not.** It is a decision record for what to do
> with a device's enumeration once we have one. It is **not** the place the
> enumeration gets collected. **This snapshot supersedes nothing.**

## Scope: which document owns what, since four now touch one question

Checked line by line on 2026-09-01, because "what does the gamepad enumerate as"
is already claimed as a deliverable in three places and a fourth claimant with no
stated relationship to the others would leave the question tracked everywhere and
owned nowhere.

| Document | What it claims | Relationship |
|---|---|---|
| [target-validation](../2026-07-25-target-validation/) § 4 "On-device" | lists "what the gamepad enumerates as, which `skratch/input.cc`'s hard-coded Xbox 360 axis mapping certainly gets wrong" as one of four on-device deliverables | **owns collection.** This document depends on it. Device runs are recorded in its `results.md`, and that stays true |
| [planning/README.md](../README.md), the open-questions list | "**What the pad enumerates as** […] which `rig::Pad` now logs in full" | the index's restatement of the row above. Not a separate owner |
| [coppers-cracktro](../2026-07-26-coppers-cracktro/) | that its warning line, naming the device, its GUID and its counts, "**is** the target-validation deliverable" | **owns the instrument**, and the claim holds — see below. Not superseded |
| this document | what to *do* with the answer: mapping string vs. keysym table, where it ships, who calls it before `Pad` is constructed | **new and previously unowned.** A decision, not a collection step |

So the split is: target-validation collects, `coppers` instruments, this decides.
Nothing above is withdrawn or replaced, and the Blocked-by line names the real
dependency rather than duplicating someone else's deliverable.

## Motivation

The architecture call, from the user, on 2026-09-01: **nothing specific to a game
belongs in the shared library layer.** `rig` knows the inputs. The binding layer
is a shorthand for different *devices* that alias — maybe even 1:1 — to the
specific inputs available on that device. An Anbernic H700 may map a LEFT
differently than a Miyoo, and a Miyoo differently from a TrimUI. The game supplies
what the input *means*; it does not supply what the hardware *is*.

That is device normalisation. It is `rig`'s job, and
[game-layer-and-demo](../2026-08-10-game-layer-and-demo/) decision 14 records the
consequence for the game layer. This document records the `rig` side.

`include/rig/input.hpp` already states the same job in its own words:

> Named actions rather than scancodes and axis indices, because the same demo
> runs on a dev box with a keyboard and on a handheld whose pad nobody has
> enumerated yet.

So the charter is not in dispute and never was. What is at issue is that the
charter is only *half* discharged, and the half that is missing is exactly the
handhelds this project ships to.

## What exists today

Read from `include/rig/input.hpp`, `rig/input.cc` and `probe/main.cc` on
2026-09-01. Nothing in this section was built or run.

`rig::Button` is the canonical named-switch vocabulary — `Up`, `Down`, `Left`,
`Right`, `A`, `B`, `X`, `Y`, `L`, `R`, `Start`, `Select`, plus `Count`. Every
input path funnels into it through `Pad::set()`, and `Pad::mapped()` reports which
path won.

`rig::Pad` takes three paths in preference order:

| | Path | State |
|---|---|---|
| 1 | `SDL_GameController`, when SDL recognises the device — `from_controller` | works; the aliasing is SDL's own database, not ours |
| 2 | raw `SDL_Joystick` otherwise, buttons by index and dpad from hat 0 — `from_joystick_index` | **a guess**, says so in the log, never seen a device |
| 3 | the keyboard, always, in parallel — `from_key` | works, and carries one real device alias — see below |

### The device-alias row is not unstarted

**A device alias already exists in `rig`, for one device, and it is read from the
vendor's own keymap rather than guessed.** On the Miyoo Mini the pad *is* the
keyboard: the vendor
SDL2 video driver reads `/dev/input` and translates Linux `KEY_*` codes straight
to keysyms, so no joystick is ever enumerated — the demo logs "no pad attached,
keyboard only" on a handheld covered in buttons. The second keysym group in
`from_key` is Onion's own
[`src/common/system/keymap_sw.h`](https://github.com/OnionUI/Onion/blob/main/src/common/system/keymap_sw.h)
(A=`SPACE`, B=`LCTRL`, X=`LSHIFT`, Y=`LALT`, L1=`e`, R1=`t`, L2=`TAB`,
R2=`BACKSPACE`, Select=`RCTRL`, Start=`RETURN`), and the comment above it records
the device run that motivated it:
the first run took the D-pad and Escape and ignored every face button, because
arrows and Escape happened to coincide and nothing else did.

**How much of that group has been exercised since is two bindings of seven,
both on OnionOS.** `LSHIFT` reached `Button::X` on 2026-08-02 (`coppers`, whose
layer height changes on X and nothing else). `SPACE` reached `Button::A` in
`orchard`'s first device run: the root `stdout.log` has 36
`input: key Space (sym 0x20, scancode 44) -> a` lines and `Jump pressed x36`
([results.md](../2026-07-25-target-validation/results.md) § 2026-10-06).
`LCTRL` and `LALT` have not been recorded working on either firmware. `e`, `t`
and `RCTRL` still have no consumer in the tree, but `rig::Pad` now logs every
keydown at debug level with the `rig::Button` it mapped to, and the Onion bundle
runs `orchard` with `--verbose`, so a press is visible in the log without one.
No run on stock firmware records which controls were pressed at all.
Per-binding state, with what each rests on, in
[docs/MIYOO-MINI.md § 6.3](../../docs/MIYOO-MINI.md).

So the correct framing is not "device aliasing is missing". It is: **device
aliasing is done for one device in one key space, and absent in the other.**

### Two key spaces, and only one of them is in the current target scope

**The keysym space is the one that ships today.** Of the four rows below, the
only one that is a target currently being built is the row with no joystick in
it. The mapping-string route of decision 1 applies to the two Mali rows and to
nothing else here, so the live thread is the keysym table — what it covers, what
it does not, and what an error in it costs — and the mapping work is the part
held until its targets are built again.

| Target | What SDL enumerates | Alias key space | State |
|---|---|---|---|
| `miyoomini` — Mini, Mini Plus, Mini Flip | **no joystick at all**; the pad arrives as ordinary key events | SDL keysym | **in scope, and written for the D-pad, the face buttons, L1/R1 and Start/Select**, from Onion's `keymap_sw.h`. Two of those bindings have been exercised on hardware, both on OnionOS — `LSHIFT` → X on 2026-08-02 and `SPACE` → A in `orchard`'s first device run — and the rest is the header's word. L2 and R2 have no `rig::Button` to reach — [D31](../2026-07-25-cxx17-modernization/defects.md) |
| `rk3326` — RG351/RG353 | evdev joystick, expected without an SDL mapping | joystick GUID → button index / hat | **out of the current build scope**, and **guessed**, never enumerated |
| `h700` — RG35XX Plus/H/SP, RG40XX | evdev joystick, expected without an SDL mapping | joystick GUID → button index / hat | **out of the current build scope**, and **guessed**, never enumerated |
| TrimUI | — | presumably button indices | **not a configured target** — no preset, no toolchain, no entry in [docs/TARGETS.md](../../docs/TARGETS.md) |

**The Miyoo row is sourced and partly exercised; the two Mali rows are an
expectation.** The Miyoo half rests on Onion's published header, on
`rig/input.cc`'s own documentation, and on device runs that between them confirm
two of its bindings. The claim that
an `h700` or `rk3326` device *does* enumerate an evdev joystick — and so has a
GUID to key on at all — has never been checked on hardware by this project;
neither Mali target has been run on a device in any capacity
([docs/DEVELOPMENT.md § Status](../../docs/DEVELOPMENT.md#status)). It is the
reasonable expectation for a Linux handheld running Knulli or muOS, and it is the
premise the whole mapping-string route rests on. *Check:* the first line of the
first device log — `input: pad 0 …` versus `input: no pad attached, keyboard
only`. If those devices also turn out to present their pad as a keyboard, decision
1 does not apply to them either and this document needs revisiting rather than
extending.

The two key spaces do not interoperate, and the reason is not stylistic. **A GUID
is a property of a joystick.** On the Miyoo there is no joystick to have one, so
neither an SDL mapping string nor any GUID-keyed table this project could write is
capable of naming that device at all. Any design that specifies one mechanism
silently excludes the only device this project has ever run on.

Worth recording precisely, because the obvious explanation is wrong: the
`miyoomini` preset's generated `SDL_config.h` has `SDL_JOYSTICK_LINUX 1` and
`SDL_JOYSTICK_DISABLED` undefined, so SDL's evdev joystick backend **is compiled
in** on that target. The pad does not appear as a joystick because the kernel
input driver presents it as a keyboard, not because support was configured out.
There is no build option to flip.

### `rig` handles no axis input of any kind

*As of 2026-09-01; closed 2026-11-30 for the left stick and raw axes 0 and 1 —
see the task list.* Checked two ways. `grep -i axis` over `rig/` and `include/rig/` returns only two
hits, both in prose comments. `Pad::handle_event` switches on exactly `SDL_QUIT`,
`SDL_KEYDOWN`/`SDL_KEYUP`, `SDL_CONTROLLERBUTTONDOWN`/`UP`,
`SDL_JOYBUTTONDOWN`/`UP` and `SDL_JOYHATMOTION` — and the hat case additionally
requires `event.jhat.hat != 0` to be false, so **hat 0 only**. There is no
`SDL_JOYAXISMOTION` or `SDL_CONTROLLERAXISMOTION` case, and `rig::Button` has no
axis member.

The user's statement of the charter — "rig knows the inputs: keyboard, gamepad,
stick" — is therefore the charter and not the current state. The stick is not
there. This matters beyond analogue sticks; see the Risks section.

### Both instruments now collect the field the remedy needs

The remedy in decision 1 is keyed on the device GUID. Stating precisely which
tools emit it matters, because the loose version of this ("the instrument cannot
collect the field") overstates the blockage and would misroute the task order
below.

**`rig::Pad` does, and always has.** `Pad::open_first_device` logs, for every
attached device:

```
input: pad 0 '<name>' guid <32 hex chars>, sdl mapping <yes|NO>
```

and `coppers` holds a `rig::Pad` as a member — declared in `coppers/demo.hpp`,
constructed in `Demo`'s initialiser list — so **any device run of `coppers`
already emits the GUID of every pad attached to it.** `coppers` ships in the
OnionOS bundle as `App/Coppers/` and its launcher redirects the whole script to a
log on the SD card. `sprites` holds one too. So GUID collection was never blocked
on a code change; it is blocked on hardware, which is a different and less
tractable thing.

[coppers-cracktro](../2026-07-26-coppers-cracktro/)'s claim that "that log line
**is** the target-validation deliverable" is therefore accurate as written, and
this document does not contradict it.

**`wreel-probe` now does too, as of 2026-09-01.** It previously printed the
joystick count, name, `(gamepad mapping present)` or `(raw joystick)` and the
axis/button/hat counts, and no GUID — an inconsistency worth closing, because the
probe is the tool [docs/TARGETS.md](../../docs/TARGETS.md) and target-validation
§ 4 both name as the thing you SSH onto a device and run, and it is the one that
works headless where `coppers` needs a display. `report_input` in `probe/main.cc`
now prints a `guid` line, taken from the device index so it still reports when
`SDL_JoystickOpen` fails. It compiles clean on `desktop-software` and is
committed (`62714da`, PR #18; checked 2026-10-16); **it has not been run on a
device.**

**Neither prints "you just pressed button 3".** Authoring a mapping string needs a
press-to-identify pass, and `Pad::set()` logs nothing. This is the instrumentation
gap that remains, and it is the one that is not three lines.

## Decisions

### 1. The remedy for path 2 is an SDL mapping string, and this is adopted rather than decided

[target-validation/results.md](../2026-07-25-target-validation/results.md),
2026-07-27:

> The fallback's button order is the conventional retro-handheld one and is very
> likely wrong somewhere. It is deliberately not presented as correct […] Once a
> device reports its GUID, the right fix is an `SDL_GameControllerAddMapping`
> string rather than more guessing.

`rig/input.cc` says the same thing to the operator at runtime, in
`Pad::open_first_device`: "Button order is a GUESS; verify on hardware and add a
mapping."

**This snapshot adopts that and is not the first word on it.** The reasoning
holds up on re-reading, and it is stronger than a `rig`-side per-device table:

- A mapping string **promotes a device from path 2 to path 1**. It deletes the
  guess rather than layering a second table over it, so there is one aliasing
  mechanism on that device rather than two disagreeing ones.
- SDL's own controller database is the thing being extended, so the fix is
  correct for every SDL program on that device, not only ours.
- No new `rig` API, no new file format of our own, and `from_joystick_index`
  becomes dead weight for any device we have actually mapped — reachable only for
  devices nobody has enumerated yet, which is exactly what it was written for.

The API is verified, not recalled — see decision 3.

**Which targets it serves, which is narrower than when it was adopted.** A
mapping string is keyed on a joystick GUID, so it can only reach a device that
enumerates a joystick: `rk3326` and `h700`, both outside the current build
scope. It does nothing for the Miyoo, which has no joystick to have a GUID,
and nothing for desktop, where SDL's own database already supplies the mapping
for a controller it recognises. The decision is not withdrawn — it remains the
right remedy for the devices it is for, and it is the reason path 2 gets deleted
rather than papered over — but no target currently being built exercises it.

### 2. The keysym space stays where it is, and is not folded into the mapping route

Because a GUID cannot name the Miyoo (see What exists today), the keysym table in
`from_key` cannot be expressed as a mapping string and must not be moved behind
one. It stays as a compiled-in per-device table in `rig`.

Under the current target scope this is not the exception to decision 1 but the
mechanism carrying every device being built: it is the whole of the Miyoo's
binding route, and desktop reaches `rig::Button` through the same `from_key`
switch. Decision 1 is the one waiting on hardware; this one is already load
bearing.

That leaves `rig` with two aliasing mechanisms rather than one, which is worth
being explicit about rather than discovering later: the shape of the hardware
question is genuinely different in the two cases, and a single mechanism spanning
both would be the same category error
[game-layer-and-demo](../2026-08-10-game-layer-and-demo/) decision 12 objected to
— a rename standing in for an abstraction.

Open: whether the Miyoo keysym table should be *named* as a device alias in the
source rather than sitting as an unlabelled second group in a keyboard switch. It
is currently discoverable only by reading the comment. That is a legibility
question, not a behaviour one, and it is not urgent.

### 3. The SDL spellings below are read, not recalled

Per [CLAUDE.md](../../CLAUDE.md) — this project has already shipped a wrong
forward declaration written from memory of an older SDL_ttf, and
`include/rig/input.hpp` carries a comment about that trap.

Read on 2026-09-01 from the pinned tree at
`build/desktop-software/_deps/sdl2-src/include/`, confirmed to be **2.32.10** from
`SDL_version.h` (`SDL_MAJOR_VERSION 2`, `SDL_MINOR_VERSION 32`, `SDL_PATCHLEVEL
10`):

| Declaration | Header |
|---|---|
| `int SDL_GameControllerAddMapping(const char* mappingString)` | `SDL_gamecontroller.h` |
| `int SDL_GameControllerAddMappingsFromRW(SDL_RWops* rw, int freerw)` | `SDL_gamecontroller.h` |
| `SDL_GameControllerAddMappingsFromFile(file)` — a **macro** over the above, not a function | `SDL_gamecontroller.h` |
| `char* SDL_GameControllerMappingForGUID(SDL_JoystickGUID guid)` | `SDL_gamecontroller.h` |
| `char* SDL_GameControllerMappingForDeviceIndex(int joystick_index)` | `SDL_gamecontroller.h` |
| `int SDL_GameControllerNumMappings(void)` | `SDL_gamecontroller.h` |
| `SDL_HINT_GAMECONTROLLERCONFIG` → `"SDL_GAMECONTROLLERCONFIG"` | `SDL_hints.h` |
| `SDL_HINT_GAMECONTROLLERCONFIG_FILE` → `"SDL_GAMECONTROLLERCONFIG_FILE"` | `SDL_hints.h` |

The mapping-string format, quoted from `SDL_gamecontroller.h`'s own block comment
so it does not have to be recalled either — `guid,name,mappings`, where a joystick
element is `bX` for button index X, `hX.Y` for hat X with value Y, and `aX` for
axis X, and the controller-side names are `a`, `b`, `x`, `y`, `start`, `back`,
`guide`, `dpup`/`dpdown`/`dpleft`/`dpright`, `leftshoulder`/`rightshoulder`,
`leftstick`/`rightstick`, `leftx`/`lefty`/`rightx`/`righty`,
`lefttrigger`/`righttrigger`. Buttons may be used as an axis and vice versa. The
header's own worked example:

```
03000000341a00003608000000000000,PS3 Controller,a:b1,b:b2,y:b3,x:b0,start:b9,guide:b12,back:b8,dpup:h0.1,dpleft:h0.8,dpdown:h0.4,dpright:h0.2,leftshoulder:b4,rightshoulder:b5,leftstick:b10,rightstick:b11,leftx:a0,lefty:a1,rightx:a2,righty:a3,lefttrigger:b6,righttrigger:b7
```

Two behavioural notes also read from the header rather than assumed:
`AddMappingsFromRW` loads the whole database into memory before processing it,
which the header itself flags for memory-constrained environments — 128 MB
total on the Mini; and a later mapping for a known GUID **overwrites** the one
already loaded.

**Which source wins is answered below, from `SDL_gamecontroller.c`.** What is
still **not** verified and must not be written down as if it were: whether the
grafted SSD202D drivers in `platform/miyoomini/sdl2/` touch any of this. That is
an Open question below.

#### Mapping precedence, read from the pinned source (2026-11-30)

Pin confirmed: `cmake/Dependencies.cmake` sets `WREEL_PIN_SDL2` to
`release-2.32.10`, and `SDL_version.h` in `_deps/sdl2-src` agrees. Everything
below is `src/joystick/SDL_gamecontroller.c` in that tree.

**Precedence is a priority, not a load order.** Every mapping carries an
`SDL_ControllerMappingPriority`, declared in ascending order:
`SDL_CONTROLLER_MAPPING_PRIORITY_DEFAULT`, `..._API`, `..._USER`. When a mapping
arrives for a GUID that already has one, `SDL_PrivateAddMappingForGUID` replaces
it only `if (pControllerMapping->priority <= priority)` — the same or higher —
and otherwise frees the new string and leaves the old one. In that case the
caller learns nothing: `SDL_PrivateGameControllerAddMapping` returns `0` for
"existing", the same value as a successful overwrite.

Who supplies what priority, all on the path `SDL_JoystickInit` →
`SDL_GameControllerInitMappings`, in this order:

| Order | Source | Where | Priority |
|---|---|---|---|
| 1 | SDL's built-in database (`s_ControllerMappings`) | `SDL_GameControllerInitMappings` | `DEFAULT` |
| 2 | the file named by `SDL_GAMECONTROLLERCONFIG_FILE` | `SDL_GetControllerMappingFilePath`, then `SDL_GameControllerAddMappingsFromFile` | **`API`** — `AddMappingsFromRW` calls the public `SDL_GameControllerAddMapping` per line |
| 3 | the `SDL_GAMECONTROLLERCONFIG` hint, newline separated | `SDL_GameControllerLoadHints` | `USER` |
| later | any `SDL_GameControllerAddMapping` / `AddMappingsFromFile` call | `SDL_GameControllerAddMapping` | `API` |

Consequences, each a direct reading of the `<=` test:

- **`SDL_GAMECONTROLLERCONFIG` beats everything**, including an
  `SDL_GameControllerAddMapping` call made afterwards. That later call returns
  `0` and changes nothing. (*Corrected 2026-12-30:* for the same GUID **and the
  same CRC**. The `<=` test compares priorities of entries SDL treats as the same
  mapping, and a mapping with a CRC is a different entry from one without; see
  the follow-up's precedence bullet.)
- **The config file and `SDL_GameControllerAddMapping` are the same priority**,
  so the later one wins: the file loads at init, so an `AddMapping` made once
  SDL is up overwrites it. The header's "a later mapping overwrites" is true
  only within one priority.
- **Both beat the built-in database whatever the order.** An `AddMapping`
  made *before* init still survives `InitMappings`, because the built-in `DEFAULT`
  entry is then the one that fails the `<=` test.
- The hint is read once, in `SDL_JoystickInit`; setting it after the subsystem
  is up does nothing. `SDL_GAMECONTROLLERCONFIG` exported from a launcher script
  is therefore always early enough; `SDL_SetHint` in code has to precede the
  first `SDL_InitSubSystem` that brings joysticks up.

**Recommendation.** Ship a compiled-in string through
`SDL_GameControllerAddMapping`, called before the first `rig::Pad` is
constructed, and leave `SDL_GAMECONTROLLERCONFIG` unused by the code: it is the
field override for free, because `USER` beats our `API` string with no rebuild.
Do not ship the string through the config-file hint as well — the two are the
same priority and which one is live would depend on call order. Add the string
only when `SDL_IsGameController` is false for the device, so a later SDL that
recognises it keeps its own entry; see Risks, where the old "load order decides"
reasoning is corrected. Not run: this is a reading of the source, and no
experiment with a real or synthetic GUID has confirmed any row above.

### 4. Deferred, for two independent reasons

Neither reason alone would be decisive; both hold.

**It cannot be done from this machine.** The table for a device is keyed on what
that device reports, and no Anbernic or TrimUI pad has ever been enumerated here.
Anything written before those logs arrive is a second guess stacked on the first,
which is the failure `from_joystick_index` is already in. `Pad` logs the GUID for
precisely this reason.

**Scope.** [game-layer-and-demo](../2026-08-10-game-layer-and-demo/) decision 13
already ruled that "pulling a `rig/` API change into a `game/` scope cleanup is
creep by this project's own standard". The cleanup got larger; the standard did
not change.

The target scope in the header sharpens the first reason rather than adding a
third: the devices whose enumeration is missing are also the devices not
currently being built for, so there is no target in scope whose behaviour the
mapping work would change. Same hardware, reached from the build scope instead
of from this machine's limits.

### 5. `rig::Pad` needs `released()` before any consumer can bind one verb to two buttons

This was first argued in
[game-layer-and-demo](../2026-08-10-game-layer-and-demo/) decision 13, where the
scope was a `game/` class and this was the `rig` change being kept out of it.
That scope is gone and this is a `rig` finding, so it is carried here in full
rather than left as a pointer. It is **not re-argued and not re-checked** — the
reasoning below is decision 13's, and its conclusion is inherited rather than
independently established.

**The finding.** `pressed` carries information only about buttons that are
currently down. A button released this frame reads `down=false, pressed=false`,
which is indistinguishable from one that has been up for a minute. So a verb's
previous-frame state is not reconstructible from the current frame, and
stateless multi-bind edge detection is **impossible** under the `Source` concept
as documented. That is a hole in the interface's information content, not a
missing predicate.

**The counterexample, which is the load-bearing part.** The plausible predicate
`(any bound button pressed) && !(any bound button down-but-not-pressed)`
survives casual inspection and is wrong. Bind one verb to `A` and `Up`. Hold `A`
on frame *f-1*. On frame *f*, release `A` and press `Up`. The verb was down in
both frames, so no edge is owed — but that predicate reports one. A spurious
edge is exactly the one-shot cue retrigger that the "use `pressed()`, not
`down()`" rule exists to prevent, so the failure is silent and lands in audio
and animation rather than in a crash.

**The remedy.** Widen `rig::Pad` with `released()`, after which
`was_down(b) = (down(b) && !pressed(b)) || released(b)` and the consumer stays
stateless. The alternative — one previous-frame bit per verb plus a mandatory
per-frame tick in the consumer — buys the same thing by giving the binding layer
a lifecycle, which is the shape decision 12 objected to.

**The cost, as checked there.** `rig::Pad` keeps `_down[]` and `_pressed[]` and
no previous-frame array; edges are recorded at the transition in `Pad::set()`,
the single funnel for all three input paths. `_released` is the exact mirror of
`_pressed` — `if (!is_down && _down[index])` — plus a `memset` in
`begin_frame()` and an accessor. Purely additive, so nothing using `rig::Pad`
today breaks, and `down`/`pressed`/`released` is the standard triple, so it
completes an existing idiom rather than inventing generality.

Deferred when written, but not for the reason the mapping work was: nothing in
the tree bound a verb to anything yet, so there was no consumer to break. No
device log would change that. Implemented 2026-11-30 as described, with no
consumer yet.

## Tasks

**The dependency chain, which has one fewer link than it first appears.** The
obvious reading is that the probe must report GUIDs before GUIDs can be collected
before mapping strings can be written. The middle link does not hold: `coppers`
already logs the GUID of every attached pad on any device run (see "Both
instruments now collect the field the remedy needs" above), so collection is
gated on **hardware only**. The real chain
is:

```
hardware run (user)  ->  GUIDs in results.md  ->  mapping strings  ->  shipping route
                              ^
   probe GUID fix ------------+   done; improved the instrument, gated nothing
   press-to-identify ---------+   needed to author a NON-trivial mapping
```

The one item that needed no hardware has been done, and it was a quality fix
rather than the head of a chain. What waits on a device is the **mapping-string
chain** the diagram draws: the GUIDs, the strings keyed on them, and the route
that ships them. The last two items on the list below sit outside that chain and
are **deferred rather than blocked** — `released()` waits on a consumer that
wants multi-bind, and handling axis input needs no hardware at all.

Axis input is implementable today, and under the current target scope its value
is narrower than it first looked. That judgement was formed with an H700 in
view. The Miyoo cannot benefit at all: its pad is the keyboard, and a keyboard
has no axis to report. That leaves desktop, where an analogue stick needs it and
where a pad reporting its dpad on axes rather than on hat 0 would need it too —
so the Risks case below is not exclusively a handheld one. It is still a real
gap in the charter and still needs no hardware. What it no longer is, with the
device it was argued from out of scope, is obviously ahead of the mapping work
in value.

- [x] **Print the GUID from `wreel-probe`.** Done 2026-09-01, in the working
      tree. `report_input` in `probe/main.cc` now emits a `guid` line via
      `SDL_JoystickGetGUIDString(SDL_JoystickGetDeviceGUID(i), …)`, the spelling
      `Pad::open_first_device` already used, read from the device index so it
      survives a failed `SDL_JoystickOpen`. Closes an inconsistency between the
      two instruments; it did **not** unblock anything below it and should not be
      recorded as if it did. Compiles on `desktop-software`; not run on a device
      — see Verification state.
- [ ] **Decide where a press-to-identify pass lives.** Authoring a mapping string
      needs "you just pressed button 3", and nothing prints it. Two candidates,
      and the second is cheaper than it looks: a `--input` mode on `wreel-probe`,
      or SDL's own upstream `controllermap`, whose source **is** in the pinned
      tree at `_deps/sdl2-src/test/controllermap.c` with its two BMP assets. It is
      not currently built — `cmake/Dependencies.cmake` sets `SDL_TEST OFF ... FORCE`
      — and it wants a window and a framebuffer, which on the Miyoo is the thing
      that has historically been hard. Designable without hardware, useless
      without it.
- [ ] **Collect GUIDs and button/hat/axis reports from an `h700` and an `rk3326`
      device.** **The head of the chain, and it needs no code change first** —
      running `coppers` on the device is sufficient today, because it constructs a
      `rig::Pad` and the launcher already redirects its output to a log. User-run;
      logs come back to the repository root and are recorded in
      [target-validation/results.md](../2026-07-25-target-validation/results.md),
      which owns that record. Neither Mali target has ever been run on hardware
      at all ([docs/DEVELOPMENT.md § Status](../../docs/DEVELOPMENT.md#status)),
      so this is a first device run and not only an input question.
- [ ] **Write the mapping strings.** One per device GUID, format per decision 3.
      Blocked on the two above.
- [x] **Decide how a mapping ships and who installs it.** Decided and built
      2026-12-30, in the follow-up below: a per-target compiled-in table and a
      bundle `gamecontrollerdb.txt`, offered (bundle first) to a pad SDL has no
      mapping for, at each `Pad`'s construction; PortMaster's
      `SDL_GAMECONTROLLERCONFIG_FILE` is at the same `API` priority and so is
      not overridden by either, and only `SDL_GAMECONTROLLERCONFIG` in
      `local.env` outranks it, with the GUID's CRC as the probe printed it (a
      CRC-less line loses to a CRC-bearing one). Original entry. Candidates, all
      spellings verified in decision 3, none of them chosen: a compiled-in string
      passed to `SDL_GameControllerAddMapping`; a text file beside the bundle
      loaded through `SDL_GameControllerAddMappingsFromFile` and located with
      `rig::asset_path()`; or `SDL_GAMECONTROLLERCONFIG` exported from the
      launcher script. The first needs no asset and cannot go missing; the last
      needs no rebuild to fix a device in the field. **Ordering constraint,
      independent of which is chosen:** `Pad::open_first_device` evaluates
      `SDL_IsGameController(0)` in `Pad`'s constructor, so a mapping added after a
      `Pad` exists does not affect that `Pad`. Whichever route wins has to run
      before construction.
- [x] **Handle axis input.** Done 2026-11-30: `Pad::handle_event` takes
      `SDL_CONTROLLERAXISMOTION` (left stick) and `SDL_JOYAXISMOTION` (raw axes 0
      and 1, when no controller is open) into Left/Right/Up/Down through
      `Pad::set_axis`, past `rig::axis_dead_zone` (8000 of 32767, strict).
      Covered by `tests/test_rig_input.cc` under synthetic events; **no real
      stick or dpad-on-axis pad has been tried**. Not handled: hat 1 and up,
      axes 2 and up (so a dpad on axes 6/7 is still dead), the right stick and
      triggers, and hysteresis. Original entry: no `SDL_JOYAXISMOTION` or
      `SDL_CONTROLLERAXISMOTION` case existed. Needed for analogue sticks, and needed for the dpad-on-an-axis
      case in Risks, which no per-device button table can fix. Independent of the
      mapping work. Under the current target scope what it buys on a target being
      built is a desktop analogue stick: the dpad-on-an-axis case belongs to
      `rk3326` and `h700`, so it is not the near-term argument it reads as.
- [x] **Add `released()` to `rig::Pad`.** Done 2026-11-30, ahead of a consumer
      that wants multi-bind, as decision 5 specified: `_released[]` set in
      `Pad::set()` on a down-to-up transition, cleared in `begin_frame()`.
      Covered by `tests/test_rig_input.cc`.

## Follow-up, 2026-12-30: the mapping route for `h700`

Recorded from the h700 input task's account; read from SDL 2.32.10's source in
the offline cache, and run only against SDL's **virtual joystick**: no real pad
has been enumerated.

**What was found.**

- **SDL already builds a GameController mapping for an evdev device by itself,
  if the device reports `BTN_SOUTH` (`BTN_GAMEPAD`, 0x130).**
  `LINUX_JoystickGetGamepadMapping` (`SDL_sysjoystick.c`) returns false without
  it, and past that gate maps from the device's own key codes; the result is
  installed at `DEFAULT` priority by `SDL_PrivateGetControllerMapping`. So an
  H700 pad whose driver reports `BTN_SOUTH` **needs no entry**, and the device
  check is only "does `SDL_IsGameController` return true and do the buttons
  land".
- **Upstream of that, a node counts as a joystick in SDL's fallback enumeration
  only with `ABS_X` and `ABS_Y` plus a button or a further axis**
  (`SDL_EVDEV_GuessDeviceClass`). A `gpio-keys`-only node, which the mainline
  device tree is reported to use, is not a joystick: its buttons would arrive as
  keyboard events, no GUID mapping applies, and the remedy would be a keysym
  table as on the Miyoo (new behaviour, not written). With udev enumeration the
  class comes from `ID_INPUT_JOYSTICK`; which the shipped H700 SDL2 uses is not
  established. This is the premise the whole route rests on, still untested.
- **Precedence, as decision 3 recorded, with one correction.**
  `SDL_GAMECONTROLLERCONFIG` (the text, `USER` priority) outranks everything.
  `SDL_GAMECONTROLLERCONFIG_FILE` is **not** at that level: SDL 2.32.10 loads it
  with `SDL_GameControllerAddMappingsFromFile` and so at `API` priority, the
  same as `SDL_GameControllerAddMapping`, which is what `rig` calls for the
  bundle's file and the table (read from `SDL_gamecontroller.c`:
  `SDL_GameControllerInitMappings` against `SDL_GameControllerLoadHints`).
  Below those come SDL's built-in database and the automatic mapping. **A
  priority is not all SDL looks at, though** (second review, 2026-12-30, read and
  then shown differentially against SDL's virtual joystick): a mapping whose
  `crc:` matches the device's name is returned at once, a CRC-less mapping is only
  the fallback, and a CRC-less `USER` line does not overwrite a CRC-bearing `API`
  line already held (`SDL_PrivateMatchControllerMappingForGUID`,
  `SDL_PrivateAddMappingForGUID`). So `SDL_GAMECONTROLLERCONFIG` outranks a file
  line for the same GUID **and CRC**, and a CRC-less override loses to a
  CRC-bearing file line whatever the priority; an override must carry the GUID as
  `wreel-probe` prints it. The practical consequence: a pad that a `SDL_GAMECONTROLLERCONFIG_FILE` covers
  (PortMaster's `/tmp/gamecontrollerdb.txt`, say) is already a controller when
  `rig` runs, so the bundle's `data/gamecontrollerdb.txt` is never looked up for
  it. Only `SDL_GAMECONTROLLERCONFIG` in the environment (in `local.env`)
  overrides it.
- **Matching is not "ignore the CRC".** This section first said SDL ignores the
  CRC in bytes 2 and 3 of a Linux GUID and that `rig` does the same; that was
  wrong. SDL stores a mapping whose GUID carries a CRC with the CRC cleared and
  a `crc:` field added, matches it only to a device whose name has that CRC, and
  ignores the version (bytes 12-13) on a second pass when the device has a
  vendor and a product (`SDL_PrivateAddMappingForGUID`,
  `SDL_PrivateMatchControllerMappingForGUID` and
  `SDL_PrivateGetControllerMappingForGUID`). `rig` now matches the same way
  (see below).
- **No licence-compatible public source for any H700 mapping was found**
  (relayed: SDL_GameControllerDB is zlib and has no entry), so no mapping is
  confirmed.

**What was built** (`rig/mappings`, `rig/mappings/<target>.cc`): for each
attached joystick, if SDL already has a mapping, log which route; otherwise offer
candidates, the bundle's `gamecontrollerdb.txt` first and then the target's
table, **until `SDL_IsGameController` is true** (an `AddMapping` that returns 0
for a false `hint:`, or that SDL stores for a different device, does not end the
search), logging each one offered; otherwise log that no route has one.
Candidates match as SDL matches (above): a CRC in the line must equal the
device's, the version is compared first and then ignored when vendor and product
are non-zero. The CRC and version are read from the GUID by a local decode
(`rig::decode_guid`), not by `SDL_GetJoystickGUIDInfo`. **Among several lines for
one pad `rig` chooses as SDL does**: a source's lines are reduced to what SDL
would hold after adding them in order (the later of the same GUID and CRC
replaces the earlier, except SDL's own quirk when a CRC-less line for that GUID
comes first), and are offered CRC-bearing before CRC-less and exact version
before version-ignored; each replacement or shadowed line is logged. For a pad SDL
already maps, **the route label comes from SDL's own mapping**
(`SDL_GameControllerMappingForDeviceIndex`, GUID and `crc:` dropped) compared with
the lines of `SDL_GAMECONTROLLERCONFIG`, so it does not name the hint when SDL is
using a CRC-bearing database or file line instead. A line whose `platform:` field names another platform is skipped,
as SDL's own file loader skips it. **A line with no `platform:` field is kept
and offered**, although SDL's loader drops such a line: the interface in
`include/rig/mappings.hpp` always said entries need not carry one, and the
lead's decision (2026-12-30) was to keep that. The consequence is that a
platform-less line works in the bundle's file but would not in a
`SDL_GAMECONTROLLERCONFIG_FILE`. A leading UTF-8 byte order mark and indentation
are tolerated, and a line with a comma but no 32-digit GUID is logged and
skipped. The bundle file is parsed by `rig`, not loaded with
`SDL_GameControllerAddMappingsFromFile`, because that call would overwrite
`SDL_GAMECONTROLLERCONFIG_FILE` at the same priority and a bundle file must lose
to a field override. The file is read through `rig::optional_asset_path()`, which
resolves the same root as `rig::asset_path()` but does not log the "falling back
to ./data/" warning, since this file is optional. **It runs on every `Pad`
construction**, before the pad is opened, not once per process: SDL frees the
mappings it was given when the joystick subsystem quits, so a `Pad` built after
a full quit would otherwise go raw. It is idempotent, because a device that
already has a mapping is skipped. The table is `none.cc` on every target and
`h700.cc`, empty, for `h700`; the link-time choice replaces an `#ifdef`.
Evidence to ask a device for, in every demo log:
`input: pad N '<name>' guid <g>: mapping from <route>`. `wreel-probe --input`
prints what a mapping string is written from. Run against SDL's virtual
joystick only (`tests/test_rig_mappings.cc`, 27 cases, 2744 assertions; the CRC,
version, keep-offering, platform and BOM behaviours and the duplicate ordering,
replace-in-place, local decode, route comparison and SDL-quirk behaviours each
mutation-checked; the local decode compared with `SDL_GetJoystickGUIDInfo`, and
the duplicate choice compared with real SDL 2.32.10 over 8 orderings); never
against a real evdev device.

**What a device must confirm** is [docs/H700.md § 8](../../docs/H700.md#8-the-device-gated-questions),
questions 12 to 21, per firmware and per model.

## Risks

**A dpad reported on an axis has no Left/Right at all, and no binding table fixes
it.** `Pad::handle_event` takes the dpad from `SDL_JOYHATMOTION` on hat 0 only.
A device that reports its dpad as two axes — common enough on cheap pads — raises
`SDL_JOYAXISMOTION`, which `rig` does not handle, so the events never arrive and
there is nothing for any index table to remap. This is the concrete failure the
"an H700 may map LEFT differently than a Miyoo" example was reaching for, and it
is why the axis task above is not merely a stick feature. Under the current
target scope it applies to `rk3326` and `h700`, which are not being built, and to
any pad on a dev box that reports its dpad this way; the Miyoo is excluded
outright, since a keyboard has no axis to report a dpad on. A mapping string
*does* cover it (`dpup:a1` and similar are legal), which is a further point for
decision 1 over a `rig`-side index table.

**Hat 0 only.** A device with its dpad on hat 1 is silently dead in the same way,
for a smaller reason. Unverified whether any target does this.

**The Miyoo keysym table is mostly unexercised, and it is the whole input path.**
It is sourced from Onion's `keymap_sw.h`, and the mechanism is the kernel input
driver rather than Onion — the same binary with the same bindings compiled in ran
on stock firmware as well. But of the seven bindings it adds, two have been seen
to work on a device (X and A, both on OnionOS) and five have not, and no run on
either firmware records a press of B or Y; [docs/MIYOO-MINI.md § 6.3](../../docs/MIYOO-MINI.md) has the
per-binding state. If a row is wrong there is no fallback path — the keyboard
*is* the pad, so a wrong keysym table means an uncontrollable device rather than
a degraded one. Cheap to close, and it needs a person with the device rather than
any code: press each control once on each firmware and keep the log.

**A device-specific mapping we author can go stale.** SDL's own database gains
entries upstream, and a pinned SDL that later recognises a device would find our
mapping overriding its own. Corrected 2026-11-30 against `SDL_gamecontroller.c`: what decides who wins is
the priority, not the load order — a mapping we add with
`SDL_GameControllerAddMapping` (`API`) overrides SDL's built-in entry
(`DEFAULT`) always, and is overridden only by `SDL_GAMECONTROLLERCONFIG`
(`USER`). So a mapping of ours would keep overriding a better upstream one for
as long as it stays in the tree, which is why the recommendation in decision 3 is
to add it only when `SDL_IsGameController` is false for the device.

**Adding a mapping makes `mapped()` report `true` where it used to report
`false`.** That is the intent, but `Pad::mapped()` is currently also the thing
that suppresses double-handling of `SDL_JOYBUTTONDOWN` alongside
`SDL_CONTROLLERBUTTONDOWN`, and it feeds `description()`, which reaches the
scrolling message in the demos. The behaviour change is correct and the reporting
change is cosmetic, but both should be looked at rather than assumed harmless.

**TrimUI is named in the motivating call and is not a target.** There is no
preset, no toolchain entry and no row in [docs/TARGETS.md](../../docs/TARGETS.md).
Designing the mechanism around three device families when two are configured is
fine; committing to ship a third is not, and nothing here does.

## Open questions

Each with the check that would answer it, so it does not have to be re-derived.

- **Which shipping route for a mapping?** Compiled-in string, sidecar file via
  `SDL_GameControllerAddMappingsFromFile` and `rig::asset_path()`, or
  `SDL_GAMECONTROLLERCONFIG` in the launcher. **Precedence answered 2026-11-30**
  (decision 3, "Mapping precedence"): a priority, `USER` hint over `API` calls
  and file over the `DEFAULT` database. The recommendation there is the
  compiled-in string; the choice itself waits on a device to have a string for.
- **Does the vendored Miyoo SDL2 change any of this?** *Partially checked:* the
  `miyoomini` preset's generated `SDL_config.h` has `SDL_JOYSTICK_LINUX 1`, so the
  evdev backend is compiled in and the absent joystick is a device fact rather
  than a build-configuration one. *Not checked:* whether the grafted SSD202D
  video/render/audio drivers in `platform/miyoomini/sdl2/` touch the event source
  in a way that matters. See
  [miyoo-sdl2-fork](../2026-07-31-miyoo-sdl2-fork/) and
  [platform/miyoomini/sdl2/PROVENANCE.md](../../platform/miyoomini/sdl2/PROVENANCE.md).
- **Which of the Miyoo bindings actually work?** Five of the seven added from
  `keymap_sw.h` have never been seen to do anything on a device — X and A have,
  on OnionOS only — and this is the only target being built where a wrong
  binding is unrecoverable. *Check:* press each control once on each firmware in
  the bundled `orchard`, which runs with `--verbose`, and keep the log.
  `rig::Pad` logs every keydown at debug level as
  `input: key <name> (sym …, scancode …) -> <button>` or `-> unmapped`, so every
  row answers for itself, including L1, R1 and Select, which still have no
  consumer in the tree. Start versus the Menu key is the one an exit line alone
  does not attribute; the per-key line does.
- **Is the Miyoo keysym table identical on the Mini Plus and the Mini Flip?** All
  three are the same SSD202D with different panels
  ([docs/TARGETS.md](../../docs/TARGETS.md)), so the same kernel input driver is
  likely, but "likely" is what this project's Status discipline exists to refuse.
  *Check:* run the bundle on a Plus or a Flip and read the log.
- **Should the Miyoo alias be named as one in the source?** Decision 2 leaves this
  open. It is currently the second group of a `switch` in `from_key`, identified
  only by a comment.
- **What to do about `TAB`, which the two keysym groups disagree on.** The
  desktop group binds it to Select; Onion's `keymap_sw.h` binds it to L2, and
  `rig::Button` has no L2 to route it to — so on a Miyoo an L2 press reads as
  Select. Recorded with its full reasoning as
  [D31](../2026-07-25-cxx17-modernization/defects.md); the three candidate
  remedies are there and none is picked. It sits here because two of the three
  change `rig`'s vocabulary, which is this document's row. *Check:* it is latent
  only while `Button::Select` has no reader — grep for it before assuming the
  cost is still zero. Onion's R2, `BACKSPACE`, is unbound in `from_key` and is
  the same gap without the collision.
  **The target scope changes what this costs, not what it is.** The Miyoo is one
  of the two targets currently built and the one with recorded device runs, so
  the collision sits on a shipping route rather than a prospective one. It is
  still latent: the only `rig::Button` values any consumer reads are `Start`,
  `Left`, `Right`, `A`, `B`, `X` and `Y`, in `coppers::Demo::handle_events`, in
  `sprites::Demo::update` and `sprites::Demo::run`, and in `orchard`'s verb table
  (`orchard/verbs.cc`: Left, Right, A, Start), and none of them is `Select`. It goes live the first time a menu or a demo binds Select. D31 keeps
  the defect and its candidate remedies; nothing is picked here.
- ~~**Does upstream's `controllermap` utility build from the pinned tree?**~~
  **Checked 2026-09-01: the source is there and the build is off.**
  `_deps/sdl2-src/test/controllermap.c` exists, alongside `controllermap.bmp` and
  `controllermap_back.bmp`; `cmake/Dependencies.cmake` sets `SDL_TEST OFF ... FORCE`
  in both places it configures SDL, and no test binary is present in
  `_deps/sdl2-build/`. So it is an option rather than a dead end, at the cost of
  turning that flag on for one preset and shipping two BMPs. What is still
  unchecked is whether it runs usefully on a handheld panel at all — it draws a
  controller diagram and asks you to press each control, which assumes a display
  this project has had to fight for. Left open for whoever takes the task.
- **Is `from_joystick_index` worth keeping once real mappings exist?** It stays
  useful for a device nobody has enumerated, which is what it was written for.
  Not a question to answer before there is at least one real mapping to compare
  it against.

## Verification state

The analysis here is read-derived, on 2026-09-01, from: `include/rig/input.hpp`,
`rig/input.cc`, `probe/main.cc`,
`coppers/demo.hpp` and `coppers/demo.cc`, `sprites/demo.hpp`,
[planning/README.md](../README.md) and
[coppers-cracktro](../2026-07-26-coppers-cracktro/),
`build/desktop-software/_deps/sdl2-src/include/SDL_gamecontroller.h`,
`SDL_hints.h` and `SDL_version.h`,
`build/miyoomini/_deps/sdl2-build/include-config-release/SDL2/SDL_config.h`,
`cmake/Dependencies.cmake`, a directory listing of
`build/desktop-software/_deps/sdl2-src/test/`,
[docs/MIYOO-MINI.md](../../docs/MIYOO-MINI.md),
[docs/TARGETS.md](../../docs/TARGETS.md),
[docs/DEVELOPMENT.md § Status](../../docs/DEVELOPMENT.md#status),
[target-validation](../2026-07-25-target-validation/) and its `results.md`, and
[game-layer-and-demo](../2026-08-10-game-layer-and-demo/) decisions 12 and 13.

**No pad has ever been enumerated on a handheld by this project.** The Miyoo Mini
keysym path has run on devices and two of its device-specific bindings are
confirmed there (`LSHIFT` → X 2026-08-02, `SPACE` → A in `orchard`'s first
device run, both OnionOS); the raw joystick path has never seen a device and its button
order remains the guess it says it is.

The per-binding reading above is from `rig/input.cc`'s `from_key`,
`coppers::Demo::handle_events` and `Demo::set_layer_height`, and the returned
device logs for the runs
[results.md](../2026-07-25-target-validation/results.md) records on 2026-08-02.
`Button::X` is the only `rig::Button` whose effect is distinguishable in a log
without a `util::log_info` of its own: it changes the layer size, and
`set_layer_height` is reachable at runtime from nothing else. The `SPACE` → A
row rests on the root `stdout.log`, `orchard`'s first device run (results.md
§ 2026-10-06), read on 2026-10-16: its per-key debug lines resolve `Space` to
`a` 36 times, `Right` 25, `Left` 13 and `Up` 2, and nothing logged `unmapped`.

**2026-11-30:** `Pad::released()` and the axis handling (left stick, raw axes 0
and 1) were added to `rig/input.cc` and are covered by `tests/test_rig_input.cc`:
9 cases, 61 assertions, driven by synthetic `SDL_Event`s fed to `handle_event`,
passing on `desktop-software` at zero warnings under `WREEL_WERROR`, 27/27 in
ctest. The cases skip themselves if a pad is attached. **No real stick or pad has
produced these events**, `miyoomini` and GCC 8.3 were not built, and the mapping
precedence above is read, not run.

The one code change referenced above — the `guid` line in `probe/main.cc` —
compiles clean on `desktop-software` with `WREEL_WERROR` on, and that is the
whole of what is established about it. **It has never been executed**, on a
device or anywhere else, so the line it prints has never actually been seen. No
other preset was configured or built, and nothing this document says about
`rig`'s runtime behaviour has been tested.

## References

- [game-layer-and-demo](../2026-08-10-game-layer-and-demo/) — decision 14 for the
  architecture call that sends this row to `rig`, decision 12 for why a
  middle-layer class in `game/` was the wrong shape, decision 13 for the
  `released()` analysis relocated above
- [target-validation](../2026-07-25-target-validation/) — § 4 owns collecting the
  device enumeration; [results.md](../2026-07-25-target-validation/results.md)
  2026-07-27 is where the mapping-string remedy was first recorded
- [docs/MIYOO-MINI.md § 6.3](../../docs/MIYOO-MINI.md) — "The pad is a keyboard",
  and the `keymap_sw.h` table
- [miyoo-sdl2-fork](../2026-07-31-miyoo-sdl2-fork/) — what this project's own
  SDL2 for that device is, and what was grafted into it
- [OnionUI/Onion `src/common/system/keymap_sw.h`](https://github.com/OnionUI/Onion/blob/main/src/common/system/keymap_sw.h)
  — the source of the Miyoo keysym bindings
- SDL 2.32.10 `SDL_gamecontroller.h` and `SDL_hints.h`, in the pinned tree under
  `build/*/_deps/sdl2-src/include/` — the authority for every spelling in
  decision 3
