# Defect inventory

Found while reading the 2016 sources and writing `tests/test_string.cc`. Each is
real and reachable; none is currently asserted against, because several are
undefined behaviour rather than merely surprising output.

Severity: **UB** = undefined behaviour, **WRONG** = defined but incorrect,
**HYGIENE** = correct today, fragile tomorrow.

D10 and D11 were added 2026-07-25 while researching the character-classification
replacement, D12 and D13 while clearing warnings from the same files, and D14–D16
while replacing the logger. D3's resolution changed at the same time. D6 carried a
factual error and **D4 turned out not to be a defect at all** — both corrected in
place. Everything else is as originally written, apart from the fixes recorded in
the entries themselves: D5, D6, D11, D13, D26, D29 and D34 on 2026-11-25, and D19
on 2026-11-30. D36 to D46 were added 2026-12-30 by the h700 work: D36 is open;
D37 and D38 to D45 were found in new code before it first ran or shipped
(D38 to D42 by the branch's review and D43 to D45 by its second review, which
read and ran nothing, each then confirmed by the builder who fixed it) and are
fixed. D46 was found by the operator's second Docker run (GCC 10.2.1). D47 was added
2027-01-01, from a reviewer's reading confirmed by running CMake, and is open; the
same day's `miyoomini` run under qemu through `ctest` is recorded in D33 and D35.
D48 was added 2027-01-02, from a reviewer's reading of the shader demos' shared
base class, and is fixed.

---

## D1 — `line_iterator` copy constructor initialises one member of five

**UB.** `include/util/string.hpp`

```cpp
line_iterator(const line_iterator & rh)
    : _stride(rh._stride)
{
}
```

`_valid`, `_cur`, `_end` and `_stop_sequence` are left uninitialised. Any copy of
a `line_iterator` is a garbage object. Reading `_valid` — which `operator==` does
on every comparison — is UB.

Not currently triggered by `loaders/obj.cc`, which only copy-constructs the end
sentinel via the default constructor. It *is* triggered by D2.

`operator=` has the same shape of bug: it assigns four of the five members,
omitting `_stop_sequence`. Harmless where it is used, but assigning between two
iterators with different stop sequences would produce a mixed object.

**Fixed** 2026-07-25 by deleting both hand-rolled functions rather than repairing
them. The members are a `StringType`, a `bool`, two iterators and a pair of them —
nothing owns a resource, so the implicitly generated copy, move and destroy are
correct and complete. Rule of zero.

`tests/test_string.cc` covers it with `"a copied line_iterator carries its whole
state"` and `"line_iterator assignment carries its whole state"`, both of which
iterate the copy through to the end — that is what actually exercises `_cur`,
`_end`, `_valid` and `_stop_sequence` rather than just the stride.

---

## D2 — `line_iterator::operator++(int)` returns a reference to a local

**UB.** `include/util/string.hpp`

```cpp
line_iterator& operator++(int)
{
    line_iterator tmp(*this);
    _next();
    return tmp;          // dangling
}
```

Two defects stacked: `tmp` is built with the broken copy constructor from D1, and
then a reference to it is returned after it goes out of scope. Post-increment
cannot be used at all.

`loaders/obj.cc` uses pre-increment, which is why this has never fired.

**Fixed** 2026-07-25: returns by value, which is correct now that D1 has given the
type a working copy constructor. Kept rather than deleted — it is the standard
iterator idiom and it costs nothing once the copy is sound.

Covered by `"post-increment returns the previous position by value"`, which also
advances the returned object afterwards to confirm it outlives the expression.

---

## D3 — `escaped_find::escaped_character_` is never initialised

**UB.** `include/util/string.hpp`

```cpp
escaped_find(const EqualityComparable &quote_marker,
             const EqualityComparable &escape)
    : quote_marker_(quote_marker),
      escape_(escape) {}          // escaped_character_ not in the list
```

The first `operator()` call reads an indeterminate `bool`. If it happens to be
truthy, the first character is silently treated as escaped.

`escaped_find` appears to be unused — the tokenizer calls the free function
`find_escaped` instead. Confirm that, and delete it rather than fixing it.

**Confirmed unused** (2026-07-25): no consumer anywhere in the tree; the only
other mention is a comment in `tests/test_string.cc:281`.

**Fix:** initialise to `false`. *Resolution changed* — the original proposal was
to delete it, but the decision recorded in [README.md](README.md) is to modernize
the unreachable parts of `string.hpp` rather than remove them, so it stays with
`escaped_character_(false)` added to the member initialiser list.

---

## D4 — ~~a blank line silently truncates `line_iterator`~~ NOT A DEFECT

**Withdrawn 2026-07-25 — misdiagnosis.** `include/util/string.hpp`, `_next()`

The original claim was that this line treats a blank line as end-of-stream, so an
OBJ file with a blank line between its vertex and face blocks would load only the
vertices:

```cpp
if (_stride.first == _stride.second) {
    *this = line_iterator();      // becomes the end sentinel
}
```

**It does not.** The stride is `[_cur, pos)`, and it is empty only when
`pos == _cur`. When the stop sequence is found *at* `_cur` — which is exactly what
a blank line means — `pos` becomes `_cur + _stop_sequence.size()`, so the stride
is the non-empty one-character `"\n"`. An empty stride therefore arises **only**
when `_cur == _end`, which is genuine exhaustion. The condition is the correct
termination test, if oddly spelled.

Verified two ways:

- Direct iteration over `"a\n\nb\n"` yields three strides — `"a\n"`, `"\n"`,
  `"b\n"`. Also checked: consecutive blanks, leading blank, trailing blank,
  no trailing newline, empty input, and a lone newline. All correct.
- End-to-end through the loader. A copy of `data/ico.obj` with a blank line
  inserted between `s off` and the first `f` — the precise scenario claimed to
  truncate — parses to **42 vertices / 240 indices**, identical to the original.

`tests/test_string.cc` now asserts the real behaviour exactly, in
`"blank lines are yielded and do not terminate iteration"`. The previous version
of that test carried the wrong claim in its comment and asserted only
`lines.size() >= 1`, which passed either way and so never contradicted it.

**No fix required.** The knock-on corrections — the risk note in
[README.md](README.md) and the Landmines entry in the repository's `CLAUDE.md` —
have been made.

Worth noting what the real defect in this area is: `operator=` assigns four of the
five members, omitting `_stop_sequence`. Harmless where it is used (`_next()`
assigns a default-constructed sentinel, after which the stop sequence is never
read again) but it is the same class of bug as D1.

---

## D5 — `using namespace std;` inside `namespace util`

**HYGIENE.** `include/util/string.hpp:24`

In a header, so every translation unit that includes it drags all of `std` into
`util`. This makes `util::copy`, `util::find_if` and friends resolve, invites
ambiguity with anything the project later names the same, and is why the ctype
predicates can be written as bare `ptr_fun` without qualification.

**Fix:** remove it and qualify explicitly. Mechanical but touches most of the
file.

**Fixed** 2026-11-25. The namespace-scope `using namespace std;` is gone, along
with the two function-local ones in `whitespace_tokenizer` and
`quoted_whitespace_tokenizer` and the ones in `wctomb_insert_iterator::operator=`,
`to_string` and `to_wstring`, and every standard name in the header is now spelled
`std::`. Nothing outside the header needed to change: its only includers are
`tests/test_string.cc`, `tests/test_ascii.cc` and `loaders/obj.cc`. Two commented-out
blocks (`contains_key`, `contains_value`) still mention `using namespace std;`;
they are dead code and were left as they were.

Ran on `desktop-software`: a full rebuild with zero warnings under
`WREEL_WERROR`, and `test_string` at 22/22 cases, 83 assertions. **Not run:** the
`desktop-debug` build (`skratch` includes nothing from this header, but the preset
was not built) and the GCC 8.3 `miyoomini` build.

---

## D6 — reserved identifiers as include guards

**HYGIENE.** Tree-wide.

Guards of the form `__UTIL_STR_HPP__`, `__GFX_OBJ_HPP__`, `__NOCOPY_H__`.
Identifiers containing a double underscore, or beginning with an underscore
followed by a capital, are reserved to the implementation in every scope. Working
in practice; formally UB.

Surveyed 2026-07-25 — 28 headers, three groups:

| Style | Count | Where |
|---|---|---|
| Reserved `__NAME__` | 20 | the 2016 sources |
| `WREEL_<PATH>_HPP` | 6 | `audio/`, `gfx/software/`, `util/format.hpp` |
| `#pragma once` | 2 | `util/ascii.hpp`, `util/format.hpp` |

**Correction:** this entry originally claimed `#pragma once` was "already used by
the new `include/gfx/software/` headers". It was not — those use
`WREEL_GFX_SOFTWARE_CONTEXT_HPP` and `WREEL_GFX_SOFTWARE_SYSTEM_HPP`. No header
in the tree used `#pragma once` when this was written.

**Fix:** `#pragma once`, opportunistically as files are touched. Settled in
favour of the modern spelling over matching the `WREEL_*` guards the other
authored headers happen to use.

**Partly resolved by attrition** rather than by a sweep. Counted again 2026-07-26:
**11 reserved-name guards remain of the original 20.** Seven headers were deleted
outright by the renderer rework — `gfx/context.hpp`, `gfx/obj.hpp`,
`gfx/system.hpp`, `gfx/utils.hpp`, `gfx/primitives.hpp`, `math/vector.hpp` and
`skratch/globals.hpp` — and `gfx/types.hpp`, `gfx/spritesheet.hpp` and
`loaders/obj.hpp` were rewritten with `#pragma once` as they were touched.

Both wrong-module guards this entry called out went with the deletions:
`gfx/context.hpp` declared `__GFX_VIEW_HPP__` and `gfx/primitives.hpp` declared
`__MATH_PRIMITIVES_HPP`.

What is left, all in files nothing has needed to touch yet:

```
include/loaders/image.hpp        include/util/filetypes.hpp
include/loaders/sparrow.hpp      include/util/io.hpp
include/posix/errors.hpp         include/util/mswin/fileimpl.hpp
include/util/deleter.hpp         include/util/nocopy.hpp
include/util/file.hpp            include/util/posix/fileimpl.hpp
include/util/string.hpp
```

Two of those are D13's colliding pair — `util/posix/fileimpl.hpp` and
`util/mswin/fileimpl.hpp` both declare `__UTIL_FILEIMPL_HPP__` — so converting
them fixes that entry as well. `loaders/sparrow.hpp` is due a rewrite anyway when
`load_sparrow` is revived. Every header authored since the survey uses
`#pragma once`.

**Fixed** 2026-11-25. Surveyed again over every tracked header, whatever its guard
was spelled: the 11 above had become **10**, because `loaders/sparrow.hpp` had
already been rewritten with `#pragma once` when `load_sparrow` was revived, and
the survey found **one the list never had**, `skratch/input.hpp`
(`__WREEL_INPUTS_H__`), which sits outside `include/`. All 11 are now
`#pragma once`: the 10 above less `sparrow.hpp`, plus `skratch/input.hpp`. The
guard `#ifndef`/`#define` and its matching `#endif` were removed and nothing else
in any of them changed, so **no authored header with a reserved-name guard
remains.** The `WREEL_AUDIO_*_HPP` guards on `audio/device.hpp`, `music.hpp` and
`sound.hpp` are not reserved identifiers and were left. Four headers under
`platform/miyoomini/sdl2/src/` (`SDL_audio_mini.h`, `SDL_event_mini.h`,
`SDL_fb_mini.h`, `SDL_video_mini.h`) also use `__NAME__` guards; they are the
Miyoo SDL fork's code rather than this project's headers and were not touched.

Ran on `desktop-software`: a full rebuild with zero warnings under `WREEL_WERROR`
and `ctest`; `skratch/input.hpp` is not part of that build, so it was only
syntax-checked on its own with `-fsyntax-only -Wall -Wextra`. **Not run:** the
`desktop-debug` build that compiles `skratch`, and the GCC 8.3 build.

Three of the 2016 guards are also simply wrong about their own file, which is
worth fixing in the same pass: `gfx/context.hpp` declares `__GFX_VIEW_HPP__`
(leftover from a rename) and `gfx/primitives.hpp` declares
`__MATH_PRIMITIVES_HPP` (wrong module).

---

## D13 — both `fileimpl.hpp` headers declare the same include guard

**WRONG.** `include/util/posix/fileimpl.hpp`, `include/util/mswin/fileimpl.hpp`

Both open with:

```cpp
#ifndef __UTIL_FILEIMPL_HPP__
#define __UTIL_FILEIMPL_HPP__
```

The only pair of colliding guards in the tree. Harmless today purely because
`include/util/file.hpp` selects one or the other by `#ifdef` and never includes
both — the compile-time backend selection described in
[docs/TARGETS.md](../../docs/TARGETS.md) is what keeps it safe.

It is a trap rather than a live bug: anything that includes both — a test
exercising both backends' shared surface, or a future `#include` added for an
unrelated reason — silently gets an empty second header and then fails with
confusing "incomplete type" errors far from the cause, rather than a redefinition
error at the include.

**Fix:** distinct names, or `#pragma once` per D6, which removes the class of
problem entirely.

**Fixed** 2026-11-25 by the D6 conversion: both headers are `#pragma once` now.
Only the POSIX one compiles on the dev box, so the case this entry describes —
both included into one translation unit — was not tried.

---

## D7 — `Vector3::operator+` and `operator*` mutate and return a reference

**WRONG.** `include/math/vector.hpp`

```cpp
Vector3& operator+(const Vector3 & rh)
{
    x += rh.x;  // ...
    return *this;
}
```

These are spelled as arithmetic operators but behave as compound assignment.
`a + b` modifies `a`. `auto c = a + b;` copies the mutated `a`. Chained
expressions do something nobody intends.

Not currently exercised — `skratch` assigns components directly rather than using
the operators.

**Fixed** 2026-07-26 **by deletion.** `include/math/vector.hpp` is gone and glm
`1.0.3` is pinned in its place, so the operators are not repaired — they no longer
exist. The alternative was writing `operator+`/`operator+=` correctly plus
`operator-`, `dot`, `cross`, `length`, `normalize` and a `Matrix4`, and the tests
to trust all of it.

It cost five lines outside the OBJ loader, because every consumer —
`gfx/obj.hpp`, `gfx/utils.hpp`, `gfx/types.hpp`, `skratch/application.cc` — was
already a file the renderer rework deleted or rewrote. Reasoning for taking a
vendor type into module signatures is in
[2026-07-26-gfx-renderer-and-gles2](../2026-07-26-gfx-renderer-and-gles2/) and
docs/TARGETS.md.

---

## D8 — `gfx::System` leaves a dangling singleton pointer

**WRONG.** `gfx/system.cc`, `include/gfx/system.hpp`

`System::get_instance()` heap-allocates on first call and stores it in the static
`_instance`. `Application::~Application()` then calls `delete _system`. The
destructor does set `_instance = NULL`, so a second `get_instance()` would
allocate afresh — but ownership is split between a static factory and an unrelated
class's destructor, which is why the ordering works only by accident.

The new `gfx::software::System` (`include/gfx/software/system.hpp`) deliberately
does not do this: it is a plain object with explicit ownership.

**Fixed** 2026-07-26 **by deletion**, as predicted. `gfx/system.cc` and its static
`_instance` are gone with the rest of the 2016 backend.

There is a `gfx::System` again, and it is a different thing: RAII over
SDL_Init/TTF_Init/IMG_Init with no singleton, no factory and no context ownership.
The old one also heap-allocated contexts into a vector and deleted them in its
destructor — a raw owning pointer plus a lifetime split across two classes. A
context is now owned by whatever created it, which for `skratch` is a
`unique_ptr` member.

Note that `gfx::renderer::System` briefly carried the same context-owning vector
before being promoted to the renderer-neutral `gfx::System`; nothing ever called its
`create_context`, so it went with the promotion.

---

## D9 — `gfx::Context` computes window flags and then discards them

**WRONG.** `gfx/context.cc`

```cpp
Uint32 flags = SDL_WINDOW_OPENGL;
if (fullscreen) {
    flags |= SDL_WINDOW_FULLSCREEN;
    SDL_ShowCursor(SDL_DISABLE);
    SDL_SetRelativeMouseMode(SDL_TRUE);
}
// ...
_sdl_window = SDL_CreateWindow(
    title.c_str(), SDL_WINDOWPOS_UNDEFINED, SDL_WINDOWPOS_UNDEFINED,
    dm.w, dm.h, SDL_WINDOW_OPENGL | SDL_WINDOW_FULLSCREEN);   // flags unused
```

`flags` is built up and never passed. The window is **always** fullscreen
regardless of the `fullscreen` argument, so there is no way to run `skratch`
windowed — which makes the demo needlessly hostile to debug, since it grabs the
display and hides the cursor on every run.

Two further problems in the same call:

- `SDL_WINDOW_FULLSCREEN` requests a real display mode change rather than
  `SDL_WINDOW_FULLSCREEN_DESKTOP`, which takes the panel's native mode. On a
  handheld the requested mode may not exist; on Wayland a mode change is not the
  native concept. `gfx::software::Context` already uses `_DESKTOP` for this reason.
- The side effects (`SDL_ShowCursor`, `SDL_SetRelativeMouseMode`) *do* respect the
  parameter, so passing `fullscreen=false` yields a fullscreen window with a
  visible, ungrabbed cursor — the worst of both.

**Fixed** 2026-07-25. `flags` is passed, and `SDL_WINDOW_FULLSCREEN_DESKTOP`
replaces `SDL_WINDOW_FULLSCREEN`.

Two supporting changes, both about making the windowed path *work* rather than
making it the default:

- Windowed runs get three quarters of the desktop, centred, since passing `flags`
  alone would still have produced a desktop-sized window. Safe because `set_3d()`
  takes the viewport and aspect from `SDL_GetWindowSize` *after* creation, so any
  size is handled.
- `System::create_context()` gained a `fullscreen` parameter, defaulting to `true`
  to match `Context`, so a windowed context is reachable without editing either
  default.

**Fullscreen remains the default, deliberately.** An earlier pass here flipped it
to windowed on the grounds that the demo was hostile to debug. That was the wrong
call: this is a game and demoscene codebase, where taking over the display is the
intended presentation, not a misfeature. The defect was that the `fullscreen`
parameter did nothing — not that its default was wrong.

`docs/DEVELOPMENT.md § Running the skratch demo` updated: it previously said there
was no windowed mode without a code change, which is no longer true.

Left alone deliberately: the five `-Wold-style-cast` in this file. It is in the
deferred set per [README.md](README.md), and D9 is a functional fix, not a
cosmetic one.

---

## D10 — the ctype predicates are UB on the dev box and locale-dependent everywhere

**UB.** `include/util/string.hpp:26-38`

```cpp
static pointer_to_unary_function<int, int> is_space = ptr_fun(::isspace);
```

Three separate problems in one line, found while researching the replacement.

**The `char` → `int` conversion is UB for high bytes, but only on some targets.**
C99 7.4p1 permits only values representable as `unsigned char`, or `EOF`. Measured
signedness across the matrix:

```
g++ (x86-64)              char is SIGNED
aarch64-linux-gnu-g++     char is UNSIGNED
arm-linux-gnueabihf-g++   char is UNSIGNED
```

So for an asset byte ≥ 0x80 the dev box passes a negative `int` — UB — while both
ARM targets pass 128–255, which is defined but consults the locale table. The same
OBJ byte therefore takes a different path on the dev box than on every shipping
target. `token_break` reaches this on every non-quote character of every token
`loaders/obj.cc` parses.

**The locale dependency is latent, not dormant.** Nothing in the tree calls
`setlocale`, so everything currently runs in the `"C"` locale and these behave as
ASCII. But `util::to_wstring` / `util::to_string` are built on `mbsrtowcs` /
`wcrtomb`, which do nothing useful until someone calls
`setlocale(LC_CTYPE, "")`. Whoever makes the wide-char path work will silently
change what the OBJ tokenizer considers whitespace — glibc's ISO-8859-1 tables
classify 0xA0, a non-breaking space, as space.

**Thirteen mutable namespace-scope `static`s in a header.** Internal linkage, so
one copy per translation unit, and they are non-`const` so nothing stops a
consumer reassigning `util::is_space`.

**Fix:** `include/util/ascii.hpp`, per the decision recorded in
[README.md](README.md). Note that `SDL_isspace` is *not* a shortcut — SDL gates
two implementations on `HAVE_CTYPE_H`, which is `1` on both `desktop-software` and
the armv7 `miyoomini` build, so it forwards to `::isspace` and inherits all of the
above.

---

## D11 — `mbtowc_iterator` is declared but not implemented

**HYGIENE.** `include/util/string.hpp:407`

```cpp
class mbtowc_iterator
{
protected:
    string::iterator i_;
public:
    typedef input_iterator_tag  iterator_category;
    // ... four more typedefs
    explicit mbtowc_iterator() {}
};
```

It advertises itself as an input iterator through the five iterator typedefs and
then provides no `operator*`, `operator++` or `operator==`. Any attempt to use it
as one fails to compile. It is the counterpart to `wctomb_insert_iterator`, which
*is* implemented, so this looks like abandoned work rather than a deliberate stub.

Compiles today only because nothing instantiates it, and because `string::iterator`
resolves through the `using namespace std;` of D5.

Kept rather than deleted per the decision in [README.md](README.md), so it needs
`std::string::iterator` spelled explicitly once D5 is fixed. Worth a comment
saying it is incomplete, since the typedefs currently imply otherwise.

**Fix:** qualify `std::string::iterator`; document it as unimplemented. Implement
or delete when something actually needs a multibyte-to-wide input iterator.

**Fixed** 2026-11-25 as the entry says, and no further: the member is
`std::string::iterator`, `iterator_category` is `std::input_iterator_tag`, and a
comment above the class states that it is a declaration only, with no `operator*`,
`operator++` or `operator==`. The class is still unimplemented and still kept.
Built with D5 (same file); see there for what was run.

---

## D12 — `to_wstring`'s error check is unreachable, and the error path is UB

**UB.** `include/util/string.hpp`, `util::to_wstring`

```cpp
size_t n = ::mbsrtowcs(0, &base, 0, &ps) + 1;
if (n == (size_t)-1) {
    throw runtime_error("Invalid multi-byte sequence");
}
vector<wstring::value_type> buffer(n);
::mbsrtowcs(&(*buffer.begin()), &base, n, &ps);
return wstring(buffer.begin(), buffer.end() - 1);
```

`mbsrtowcs(3)` reports failure by returning `(size_t)-1`, but the `+ 1` is
applied first, so on failure `n` is `0` and the comparison against `(size_t)-1`
can never be true. The throw is dead code.

An invalid multi-byte sequence therefore falls straight through to `buffer(0)`,
after which `&(*buffer.begin())` dereferences the end iterator of an empty vector
and `buffer.end() - 1` is out of range. Both are undefined.

Same shape as the `util::format` defect already listed as fixed below: an error
path that nobody exercised, wrong in a way that only fires when something else
has already gone wrong.

Not currently reachable, because nothing calls `to_wstring` — but it is kept per
the decision in [README.md](README.md), so it is worth being correct.

**Fixed** 2026-07-25: check the raw return value before adding the terminator
slot. Found while clearing `-Wold-style-cast` from the same two lines.

---

## D14 — `posix::FileImpl::seek` ignores its offset

**WRONG.** `util/posix/fileimpl.cc`

```cpp
off_t FileImpl::seek(off_t offset, Whence whence)
{
    off_t res = posix::wrap(::lseek(_fd, 0, make_posix_whence(whence)));
    return res;   // ^ passes 0, not offset
}
```

`offset` is accepted and discarded; `lseek` always gets `0`. So
`file.seek(5, SeekSet)` seeks to the start, and `file.seek(2, SeekCur)` is a
no-op that reports the current position — which looks like success.

The `mswin` backend does it correctly (`SetFilePointer(_handle, offset, ...)`), so
the two compile-time backends of the same interface disagree. That is the worst
shape for this kind of bug: it cannot be caught by swapping backends, because only
one is ever compiled.

Invisible until now because **every caller passes 0** — `util::read_all` uses
`seek(0, SeekEnd)` and `seek(0, SeekSet)`, and all three `seek` assertions in
`tests/test_file.cc` used offset 0. A test suite that exercises a parameter only
at its identity value cannot detect the parameter being ignored.

Found by `-Wunused-parameter`, which is the concrete argument for the `-Werror`
gate: the compiler pointed straight at it, and the warning had been sitting in the
build output unread.

**Fixed** 2026-07-25: pass `offset`. `tests/test_file.cc` gains
`"seek honours a non-zero offset"`, covering `SeekSet`, `SeekCur` and a negative
`SeekEnd`.

---

## D15 — `loaders::load_image` leaks the source surface on conversion failure

**WRONG.** `loaders/image.cc`

```cpp
SDL_Surface* image = SDL_ConvertSurfaceFormat(original, ...);
if (image == NULL) {
    util::logging.error() << "ERROR: Couldn't convert image ";
    throw runtime_error("Couldn't convert image");   // `original` never freed
}
SDL_FreeSurface(original);
```

`original` is freed on the success path only. If `SDL_ConvertSurfaceFormat` fails,
the function throws and the source surface leaks — a whole decoded image, which on
a 128 MB device is not a rounding error.

The same block also discarded the reason for both failures: the log line was a
bare `"ERROR: Couldn't load image "` with no `IMG_GetError()`, and the exception
message carried no detail either, so an asset problem produced no diagnosable
output at all.

**Fixed** 2026-07-25 while migrating this file off stream logging: free `original`
before throwing, and include `IMG_GetError()` / `SDL_GetError()` in both messages.

---

## D16 — `gfx/utils.cc` had a dead `using util::logging;`

**HYGIENE.** `gfx/utils.cc`

The file pulled in `util/logging.hpp` and hoisted `util::logging` into namespace
scope without ever logging anything. Harmless in itself, but it made the file a
consumer of the logging header — and therefore of iostreams — for no reason, which
is exactly the sort of accidental dependency that made the iostream cost in
[docs/TARGETS.md § 1a](../../docs/TARGETS.md) so widespread.

`include/util/string.hpp` had the same problem: it included `util/logging.hpp` and
never used it, so every consumer of the tokenizers — including `loaders/obj.cc`
and the test suite — inherited iostreams from a string header.

**Fixed** 2026-07-25: both includes removed, along with the dead
using-declaration.

---

## D17 — `long_of_string`'s error check can never fire

**WRONG.** `include/util/string.hpp`

```cpp
long int long_of_string(const string &s)
{
    char *end;
    long int result = strtol(s.c_str(), &end, 10);
    if (end == 0) {
        throw domain_error("Invalid integer representation");
    }
    return result;
}
```

`strtol(3)` sets `end` to the first unconverted character, so it is null only if
the input pointer was — which `c_str()` never is. The throw is unreachable, and
the function has no way to report failure:

| Input | Returns | Should |
|---|---|---|
| `"abc"` | `0` | throw |
| `"12px"` | `12` | throw |
| `""` | `0` | throw |
| `" 12"` | `12` | throw (leading whitespace) |
| `"99999999999999999999"` | `LONG_MAX`, `errno == ERANGE` unchecked | throw |

The same shape as [D12](#d12--to_wstrings-error-check-is-unreachable-and-the-error-path-is-ub) and the `util::format` defect: an error path that
nobody exercised, wrong in a way that only fires once something else has already
gone wrong. `0` is also a legitimate value, so a caller cannot distinguish
failure by inspecting the result.

Found 2026-07-26 while looking for the right home for the strict conversion
`util::xml` needs — this is the utility that should already have been it.

Unreachable today: no consumers anywhere in the tree, which is why it has never
been noticed. It is kept and fixed rather than deleted, per the decision in
[README.md](README.md).

**Fixed** 2026-07-26 by reimplementing it on the new `util::from_string` in
`include/util/number.hpp`, so there is one strict conversion rather than two
spellings of it.

This is a **behaviour change**, unlike the rest of this inventory — the four
rows above now throw where they previously returned a plausible-looking number.
Safe only because the function has no callers; had it any, this would need to be
a separate decision rather than a fix.

Worth noting what the same read turned up in the vendor library, since it is the
identical mistake one layer down: **pugixml's `as_int(def)` does not honour its
own documented contract.** The header says it returns the default "if conversion
did not succeed or attribute is empty", but measured against v1.16 the default
applies only when the attribute is *absent* — a present but non-numeric value
yields `0`, and `"12px"` yields `12`. `util::xml`'s defaulted accessors therefore
route through `util::from_string` rather than re-exporting that behaviour, so
malformed and absent both mean "fallback". Asserted in `tests/test_xml.cc`.

---

## D18 — both Mali handhelds are built as though they had no GPU

**WRONG.** `cmake/toolchains/aarch64-handheld.cmake:29`

```cmake
# Mali GPUs: GLES 2.0 / 3.x is available. The gles2 backend is not written yet,
# so these presets currently build with the software backend; the flag records
# device capability, not backend readiness.
set(WREEL_TARGET_HAS_GPU OFF)
```

The comment states the intent precisely and the code does the opposite: the flag
is set from backend readiness, which is the one thing it says it does not record.

It matters because `WREEL_TARGET_HAS_GPU` is not confined to backend selection.
[`cmake/Dependencies.cmake`](../../cmake/Dependencies.cmake) consumes it to decide
whether SDL2 is built with GL, GLES and EGL at all, so a flag meant to say "which
of our backends is ready" silently configures the *dependency*. Read out of each
preset's generated `SDL_config.h` on 2026-07-26:

| Preset | `OPENGL` | `OPENGL_ES2` | `OPENGL_EGL` | `RENDER_OGL_ES2` |
|---|---|---|---|---|
| `desktop-software` | off | off | off | off |
| `desktop-debug` | on | on | on | on |
| `rk3326` | off | off | off | off |
| `h700` | off | off | off | off |
| `miyoomini` | off | off | off | off |

`miyoomini` and `desktop-software` are correct. `rk3326` and `h700` are not: SDL's
`GLES2_RenderDriver` is compiled out, so even the accelerated 2D path that needs
no code of ours is unavailable on both Mali devices. The build succeeds and
produces a CPU-blitting binary for hardware with a GPU, with no diagnostic.

Invisible because nothing has run on the devices and because the software driver
is a correct fallback — the failure mode is a performance one, on the targets
whose fill rate is already the main risk in
[software-2d-sprites-tiling](../2026-07-25-software-2d-sprites-tiling/).

**Fixed** 2026-07-26: the flag is set from device capability, per its own comment,
and renderer *readiness* is gated separately by `WREEL_ENABLE_GLES2` —
[2026-07-26-gfx-renderer-and-gles2](../2026-07-26-gfx-renderer-and-gles2/)
decision 1. All five presets now report the intended GL support:
`rk3326`/`h700` on, `miyoomini`/`desktop-software` off, and both aarch64 presets
still pass 8/8 under qemu.

A second defect in the same area, found by the fix not taking effect at first:
`Dependencies.cmake` forced `SDL_OPENGL`/`SDL_OPENGLES` **off** for a GPU-less
target but left the GPU case at whatever the cache already held. So a build
directory configured while a target was believed to have no GPU kept GL disabled
after that belief was corrected — the flag changed and nothing happened. Both
directions are now forced, so a reconfigure does not depend on cache history.

Expected to be needed and was not: `libgles-dev:arm64`. The GLES/EGL headers are
architecture-independent and already installed for the host, and SDL `dlopen`s
`libEGL.so`/`libGLESv2.so` rather than linking them — every cross-built binary
still lists only `libm.so.6` and `libc.so.6` as `NEEDED`. No bootstrap change.

---

## Already fixed

| | Where | What |
|---|---|---|
| `util::format` | `include/util/format.hpp` | Reused a consumed `va_list` (UB), never called `va_end`, and sized the buffer one byte short so every message lost its last character. On the error path of both `FileImpl` backends. |
| `if(GCC)` | `CMakeLists.txt` | Tested an undefined variable, so `-Wall -Werror` was never applied. Replaced by the `wreel::warnings` interface target. |
| `TTF_Font` tag | `include/gfx/software/context.hpp` | Forward declaration used `_TTF_Font`; SDL_ttf 2.24 uses `TTF_Font`. Hard error in any TU including both. |

## D19 — `WREEL_WERROR=ON` took effect in no existing build directory

**WRONG.** [`cmake/ProjectOptions.cmake`](../../cmake/ProjectOptions.cmake)

```cmake
option(WREEL_WERROR "Treat warnings as errors" ON)
```

The default was flipped from `OFF` to `ON` on 2026-07-26 when the 2016 sources were
deleted, and `docs/DEVELOPMENT.md` records it as on. It was not on anywhere.

`option()` does not overwrite an existing cache entry. Every build directory
configured before the flip keeps the value it was first given, so changing the
default reaches a fresh clone and nothing else. Read out of the caches on
2026-07-27, after a reconfigure of all five:

| Preset | `WREEL_WERROR` in cache |
|---|---|
| `desktop-debug` | `OFF` |
| `desktop-software` | `OFF` |
| `miyoomini` | `OFF` |
| `rk3326` | `OFF` |
| `h700` | `OFF` |

So for a day the gate the tree relies on was off in every directory anyone builds
in, while the configure summary printed `warnings as errors . OFF` and nobody read
it as a contradiction of the documented default.

**This is D18's twin, and the renderer snapshot already wrote the lesson down**:
"only forcing the OFF case meant an existing build directory kept GL disabled
after the flag was corrected — the flag would change and nothing would happen".
The same trap, one option over. A changed default is not a changed setting.

Harmless in outcome, this time: rebuilding all five presets with
`-DWREEL_WERROR=ON` produced **zero warnings and 12/12 tests** everywhere, so the
tree really was as clean as claimed. The defect is that this was not *verified* by
the builds that claimed to verify it — every "zero warnings under `-Werror`" line
in the status table was produced by a build with `-Werror` off.

**Fixed** 2026-11-30 by setting `WREEL_WERROR` to `ON` in the `base` configure
preset in [`CMakePresets.json`](../../CMakePresets.json), which every preset
inherits. A preset's `cacheVariables` are applied on every `cmake --preset`, so
the value reaches a build directory configured long ago, and a `-D` on the command
line still beats it. Of the three remedies:

- **`FORCE` in `ProjectOptions.cmake`: rejected.** It would reach every directory,
  including ones configured without a preset, but it also overrides an explicit
  `-DWREEL_WERROR=OFF`, so the opt-out the default exists alongside would stop
  working. `Dependencies.cmake` forces the SDL GL flags because those are derived
  from device capability and nobody is meant to set them; this one is a
  developer's setting, which is the difference between the two cases.
- **The preset: taken.** The documented ways in are presets (`CLAUDE.md`,
  `docs/DEVELOPMENT.md`), the setting is in the file that already names each
  configuration, and nothing about `option()` changes.
- **Leave it: rejected.** It is the state that hid the defect for a day.

The `option()` default stays `ON` so that a configure with no preset, a fresh
clone included, behaves the same way. The one remaining gap is a directory
configured by hand, without a preset, with `-DWREEL_WERROR=OFF`: it stays `OFF`
until someone says otherwise, which is what an explicit setting should do.
Likewise `cmake --preset X -DWREEL_WERROR=OFF` holds until the next plain
`cmake --preset X`, which puts it back to `ON`; that is intended, so an opt-out
has to be repeated rather than forgotten.

Reproduced and checked 2026-11-30 on `desktop-software`, configure only, in
scratch directories outside the tree, with the dependency sources supplied
through `FETCHCONTENT_SOURCE_DIR_*`:

| Step | Cache `WREEL_WERROR` | `-Werror` in `build.ninja` |
|---|---|---|
| configure with `-DWREEL_WERROR=OFF` | `OFF` | 0 |
| plain `cmake <dir>` afterwards (default is `ON`) | `OFF`, summary says `OFF` | 0 |
| `cmake --preset desktop-software -B <dir>` on that directory | `ON` | 84 |
| the same with `-DWREEL_WERROR=OFF` added | `OFF` | 0 |
| `cmake --preset desktop-debug` into a fresh directory | `ON` | not counted |

The second row is the defect, the third is the fix and the fourth is the opt-out
surviving it. Not run: the cross presets (`steam`, `miyoomini`, `rk3326`, `h700`),
which need toolchains this sandbox lacks. They inherit `base` and so receive the
same variable, but no run of theirs shows it, and no build was done on any preset
for this change. The general question the entry ends on, which options are
settings and which are defaults, is not answered by this: only this one option was
looked at.

## D20 — `~Music` halted whichever track was playing, not its own

**WRONG.** `audio/music.cc`

```cpp
Music::~Music()
{
    if (_music) {
        // Halting first avoids freeing a track the mixer callback is reading.
        if (Mix_PlayingMusic()) {
            Mix_HaltMusic();
        }
        Mix_FreeMusic(_music);
    }
}
```

`Mix_PlayingMusic()` answers "is **any** music playing". SDL_mixer has a single
music channel and exposes no way to ask which `Mix_Music` currently owns it, so
this condition is not about `_music` at all. Destroying any `Music` therefore
stopped whatever track was current.

Invisible for as long as one `Music` existed at a time, which was the whole life
of the class until `coppers::Playlist` became its first two-track consumer.
Changing track constructs the successor, plays it, and then releases the
predecessor — deliberately in that order, so that a failed load leaves the
current track playing instead of dropping into silence. The predecessor's
destructor then halted the successor a fraction of a second after it started.

**Reported from use, not found by the tests.** `test_playlist` covered exactly
this sequence and passed, because it asserted that `current()` returned the new
filename. It did: the bookkeeping was correct and the mixer was silent. A test
that checks the record of what happened rather than what happened is worth very
little, and this is the cleanest example of it in the tree.

**Fixed** 2026-07-27 by deleting the halt outright. `Mix_FreeMusic` already does
the right thing and does it better — from `music.c` in the pinned SDL2_mixer
2.8.2:

```c
Mix_LockAudio();
if (music == music_playing) {
    ...
    music_internal_halt();
}
Mix_UnlockAudio();
```

It compares against its own `music_playing` pointer, which is the comparison we
could not make from outside, and it does so under the audio lock — so the race
the original comment was guarding against was already handled, and handled more
correctly than by our unlocked check.

Regression tests added in both places, and both were confirmed to fail against
the old destructor before the fix was kept: `test_audio` holds two `Music`
objects and asserts the survivor is still playing after the other is released,
and `test_playlist` now asserts `playing()` at every step rather than only the
track name.

## D21 — `POSIX_ERROR_DECL` ends in a semicolon, and GCC 8.3 rejects all 53 uses

**HYGIENE**, in the sense that it compiles everywhere the tree had been compiled —
and a hard build failure on the only compiler that ships on a device.
[`include/posix/errors.hpp:10`](../../include/posix/errors.hpp)

```cpp
#define POSIX_ERROR_DECL(EID,ENAME,EBASE) \
class ENAME : public EBASE { \
  ...
};                          // <- this one

POSIX_ERROR_DECL(EPERM, operation_not_permitted, std::exception);
                                                                ^  and this one
```

The macro already terminates its own class definition, so every use site's
semicolon is a second, empty declaration at namespace scope. C++11 made that
legal, and GCC 12 accepts it silently under `-Wpedantic`. **GCC 8.3 does not**:

```
include/posix/errors.hpp:18:64: error: extra ';' [-Werror=pedantic]
```

53 of them — one per errno — and since `errors.hpp` is included by everything
downstream of `wreel::posix`, that is the whole tree.

**Found 2026-07-27, on the first build this codebase has ever had with the device
toolchain**, inside `union-miyoomini-toolchain`. It is the entire delta between
GCC 12.2 and GCC 8.3 on this tree: 53 errors, one cause, zero warnings otherwise.
Everything the target-validation snapshot predicted would bite — `nlohmann/json`
3.12, doctest's fast-assert macros, `inline constexpr` callables in
`util/ascii.hpp`, `std::from_chars` for integers, `if constexpr` in
`util/number.hpp`, `decltype(&::glFoo)` — compiled without complaint.

**The general lesson is about the verification, not the semicolon.** The status
table said "zero warnings on all five presets" and it was true; the `miyoomini`
preset had only ever been built with Debian's armhf cross-GCC 12.2 in
compile-check mode, which is a different compiler from the one that preset
exists to represent. A preset can be green and still have never run the toolchain
it is named after. This is D19's shape again — the check that was believed to be
running was running against something else.

**Fixed** 2026-07-27 by dropping the trailing semicolon from the macro, which is
the standard idiom and makes each use site exactly one declaration.

Two things in this header were **not** fixed, deliberately, because they are
separate changes that want their own commits: the include guard
`__POSIX_ERRORS_HPP__` and the function `__dispatch_exception` are both reserved
identifiers (leading double underscore), and `CLAUDE.md` prefers `#pragma once`
over guards in any case.

## D22 — `SDL_GetRendererOutputSize` returns 0x0 on the Miyoo Mini, unchecked

**WRONG**, and it is the reason the first device run drew nothing.
`gfx/renderer/context.cc`

```cpp
SDL_GetRendererOutputSize(_renderer, &_width, &_height);
```

The return value is discarded. On every desktop driver that call fills in a real
size, so nothing ever exercised the other path. The Miyoo Mini's SDL2 — a vendor
fork whose video driver talks to MI_GFX — **reports success and writes 0x0**.

`_width` and `_height` are initialised to 0 in the constructor, so the failure
left them at zero and everything downstream degraded quietly and plausibly:

```
[I] renderer context 0x0 via Miyoo Mini (accelerated)
[I] layer: 1x1
[I] coppers: window 0x0, layer 1x1, driver Miyoo Mini (accelerated)
```

`Demo::set_layer_height` clamps its layer to at least 1x1, which is exactly the
kind of defensive clamp that turns a detectable error into a working program that
does nothing. Audio played, input responded, and the panel stayed black — the
three symptoms pointing at three different subsystems, none of them the culprit.

**Fixed** 2026-07-27 by asking every question SDL can answer — renderer output,
window size, current display mode, then the size the caller requested — taking
the first usable one, and throwing if none of them gives a size. A renderer with
an unknown output size is not a renderer, and continuing was worse than failing.

**All four are probed and logged even after one succeeds**, at the reviewer's
suggestion, because the comparison between devices is the useful part. The dev
box reports:

```
[I] output size: renderer 640x480 (reported success)
[I] output size: window 640x480
[I] output size: display 0 mode 1024x768 @ 60 Hz
[I] output size: requested 640x480
```

which also shows why the order matters: in a window, the display mode is the
desktop's and would be the wrong answer.

## D23 — the HUD rasterises wider than the Miyoo Mini's maximum texture

**WRONG.** `coppers/demo.cc`

The device's renderer reports a maximum texture size of **640x480** — the panel,
exactly. Every desktop driver in the matrix allows 16384, so nothing had ever
approached the limit. The HUD was one line:

```
%.1f fps  plot %.2f  blit %.2f  present %.2f  scroll %s %.0f us  %dx%d->%dx%d  %s  %s%s
```

which rasterises to roughly 735px in `Speedy.fon` at 10pt — measured after the
split as 301px plus 434px. Over the limit, so the upload failed **every frame**:

```
2437 Texture dimensions are limited to 640x480
2437 [E] draw_surface: could not upload texture: Texture dimensions are limited to 640x480
```

2437 frames, 2437 identical pairs of lines, and no HUD. Note that the demo was
otherwise fine — this was on top of D22, and would have hidden the HUD even once
the output size was correct.

**Fixed** 2026-07-27 by splitting the HUD into two lines, and by logging the
measured widths once per run so the next reader does not have to trust that the
split was wide enough:

```
[I] hud: line widths 301px and 434px, output 640px wide
```

**The general constraint is bigger than the HUD and belongs in docs/TARGETS.md:**
on this device *no texture may exceed the panel*. That applies to any future
atlas, tilemap page or pre-rendered background, and it is invisible on every
other target. `data/glyphs-16x16.png` is 320x48 and safe; a 1024-wide atlas would
not be.

## D24 — `FULLSCREEN_DESKTOP` against a driver with no desktop mode gives a 0x0 window

**WRONG**, and the root cause D22 was masking. `gfx/renderer/context.cc`

`Context` asked for `SDL_WINDOW_FULLSCREEN_DESKTOP` unconditionally, which sizes
the window from the display's *desktop mode*. The Miyoo Mini's driver never sets
one — from its `Mini_VideoInit`:

```c
SDL_VideoDisplay display = {0};        /* desktop_mode and current_mode zeroed */
... SDL_AddDisplayMode(&display, &mode) x10 ...
SDL_AddVideoDisplay(&display, SDL_FALSE);
```

Ten modes are added to the list and none is ever made the desktop mode. So the
window is 0x0, and the driver's presentation callback does:

```c
SDL_Rect srt = { 0, 0, vid_win->w, vid_win->h };   /* 0x0 */
GFX_Copy(gfx.tmp.virAddr, srt, drt, ...);          /* copies nothing, no error */
```

A zero-area blit to the panel, sixty times a second, reporting success. The
symptom was a black screen with working audio and input, and — after D22 was
fixed and the layer was correctly sized — a black screen with 1297 rendered
frames and no errors at all.

**Fixed** 2026-07-27 with a three-rung ladder, because the two fullscreen flags
fail differently here and the difference is the fix:

1. `FULLSCREEN_DESKTOP` where the driver reports a usable desktop mode.
2. Otherwise plain `FULLSCREEN`, which sizes from the closest *listed* mode —
   and this driver lists 640x480, with a `SetDisplayMode` that returns success
   without doing anything. Exclusive fullscreen works where the desktop variant
   cannot.
3. Otherwise a window of the requested size. Not a degraded mode on such
   hardware: that driver has no window manager and scales whatever the window
   holds to the whole framebuffer, so a "windowed" surface is presented exactly
   as a fullscreen one. Last because everywhere else the distinction is real.

Which rung was taken is logged.

## D25 — the Miyoo Mini's render backend implements almost nothing

**Not our defect**, recorded because it constrains what `gfx::renderer` may do on
this target and it is invisible from any other one.

> **Reclassified 2026-07-31 — and not the hardware's defect either.** This entry
> was written on the understanding that the backend implements one operation
> because `MI_GFX` offers one operation. Reading the vendor SDK in the toolchain
> sysroot shows that is wrong: `libmi_gfx.so` exports nine entry points including
> `MI_GFX_QuickFill`, a hardware rectangle fill, and `MI_GFX_Opt_t` carries
> `eRotate`, `eMirror`, a clip rect, colour-keying and eleven DirectFB blend
> operands — all **per call**. The shipped `libSDL2-2.0.so.0` imports four
> symbols: `Open`, `Close`, `BitBlit`, `WaitAllDone`.
>
> So `Mini_QueueFillRects` returning `0` is an omission, and the hardcoded
> `E_MI_GFX_ROTATE_180` below is a constant in a 371-line source file rather than
> a property of the blitter. The only stub that is certainly not an omission is
> `QueueGeometry`: there is no triangle primitive. `RenderReadPixels` is
> unresolved rather than impossible — GFX cannot read a surface back, but the
> port's textures are `SDL_calloc`'d CPU buffers and the framebuffer is
> `MI_SYS_Mmap`-able, and the shipped library already imports `MI_SYS_Mmap`.
>
> The consequences listed below still hold **for the binary we ship**, which is
> what matters to `gfx::renderer` today. What changes is that they are fixable
> rather than permanent — see
> [docs/MIYOO-MINI.md § 4.6](../../docs/MIYOO-MINI.md) for the API and
> [2026-07-31-miyoo-sdl2-fork](../2026-07-31-miyoo-sdl2-fork/) for what fixing
> them would cost.
>
> One thing this does **not** settle: whether the fixed 180° rotation is a bug or
> is correct compensation for a panel mounted inverted. `coppers`' full-screen
> content is horizontal bars and looks identical either way, so no run taken so
> far distinguishes them.

> **Settled 2026-08-01, on the device: the rotation is correct compensation.**
>
> `wreel-diag` drew four coloured quadrants full-screen and read `/dev/fb0` back:
> the framebuffer holds the image rotated 180°. That alone is still ambiguous —
> a rotated framebuffer displays upright on an inverted panel — so it was settled
> by looking at the panel. `coppers`' HUD text reads left-to-right from the top
> left. **The panel is mounted inverted and `E_MI_GFX_ROTATE_180` compensates for
> it.**
>
> So the rotation is not the defect, and removing it would break the one path
> that works today. That reverses the reading of this entry's `GFX_Copy` snippet
> below, and it is the mistake
> [miyoo-sdl2-fork § 6](../2026-07-31-miyoo-sdl2-fork/) called the most expensive
> one available here.
>
> **The placement is the defect, and it is one line.** For the viewer to see
> content at `dstrect` on an inverted panel, the framebuffer rect must be
> mirrored in *both* axes. The driver mirrors x and not y:
>
> ```c
> dst.x = (vid_win->w - (dstrect->x + dstrect->w)) * scale;   /* correct */
> dst.y = dstrect->y * scale;                                 /* missing the same */
> ```
>
> Full-screen, `dst.x` is 0 and `dst.y` is 0 and the omission is invisible —
> which is exactly why `coppers` has always looked right. Every sub-rectangle
> destination lands vertically mirrored. The fix is to mirror `dst.y` the same
> way, not to remove the x mirror.
>
> **Measured the same day.** A 160×120 block asked for at y=60 on a 480-tall
> panel landed at y=300 — `480 − 60 − 120` — with x correct. So the two halves of
> "rotated and displaced" split cleanly: the rotation is right and the
> displacement is one missing mirror.

The `mini` render backend in the device's SDL2 — the driver that reports itself
as `Miyoo Mini (accelerated)` — implements exactly one drawing operation:

| Entry point | Implementation |
|---|---|
| `Mini_QueueCopy` | the only one that draws |
| `Mini_QueueFillRects` | `return 0` — no-op |
| `Mini_QueueDrawPoints` | `return 0` — no-op |
| `Mini_QueueGeometry` | `return 0` — no-op |
| `Mini_QueueCopyEx` | `return 0` — no-op, so rotation and flip silently do nothing |
| `Mini_RenderReadPixels` | `SDL_Unsupported()` |
| `max_texture_width/height` | 640 / 480 |

And the one that does draw is not neutral:

```c
dst.x = (vid_win->w - (dstrect->x + dstrect->w)) * scale;   /* x mirrored */
dst.y = dstrect->y * scale;                                 /* y not */
GFX_Copy(pixels, src, dst, pitch, 0, E_MI_GFX_ROTATE_180);  /* always rotated */
```

Every `SDL_RenderCopy` is rotated 180 degrees with its x placement mirrored. A
**full-screen** copy survives that — `dst.x` works out to 0 and a rotated field
of horizontal bars looks like a field of horizontal bars, which is why `coppers`
showed its copper bars correctly. Every **sub-rectangle** copy does not: each
glyph and the HUD are individually rotated and displaced, which on a device
reads as "the text is broken".

Consequences for this project, in order of how much they cost:

- **`Texture` plus a source rect — the whole of `Context::draw()` — is unusable
  on this target.** Stage 2 of the coppers snapshot concluded the Miyoo Mini
  should plot text by hand because it is 4.3x faster. It turns out to be a
  correctness requirement, not a performance preference.
- **`software-2d-sprites-tiling` is affected directly.** `Atlas`,
  `AnimatedSprite` and `TileMap` are all source-rect blits by definition. On this
  device they must be composited into a locked layer instead, or the module needs
  a CPU path.
- **`save_screenshot()` cannot work here.** `SDL_RenderReadPixels` is
  unsupported, so the check target-validation relies on for headless verification
  fails on the one device it was added for. The layer's pixels are ours before
  they are uploaded, so a CPU-side fallback is possible and is the obvious fix.
- **`SDL_RenderFillRect` does nothing**, so anything that clears or fills by
  rectangle is a silent no-op.

### D25 — read-back, mitigated 2026-07-28

`save_screenshot()` still cannot work through that renderer, and nothing we do
makes `SDL_RenderReadPixels` supported. What changed is that a screenshot no
longer depends on it.

`gfx::renderer::Layer` gained `set_readback(true)`, which plots into a buffer the
Layer owns and uploads it on unlock instead of writing straight into SDL's
staging memory. That is not merely a convenience: **a locked texture is
write-only by contract**, so reading back what was just plotted is undefined even
where it appears to work. Owning the buffer is what makes the frame readable at
all.

`coppers --screenshot` now enables it, tries the renderer first, and falls back
to `Layer::save_bmp()`. The two images differ and the code says so: the fallback
is the layer as plotted, before scaling to the window and without anything drawn
over it through the renderer — which on that device is nothing that works anyway.

Off by default, because it costs a full-frame copy per lock and a timed run must
not pay for it. The screenshot path changing the numbers the demo exists to
produce would be the same class of error as the batching one in stage 1.

Covered by three cases in `tests/test_renderer.cc`, including a two-tone image
whose halves would show a stride error as a diagonal. Tested on the dev box
deliberately: on any machine a developer owns, the renderer answers and the
fallback never runs, so it is exactly the kind of path that rots unobserved.

### D25 — ~~resolved as architectural~~, 2026-07-28, overturned 2026-08-02

The open question was whether this backend could be sidestepped by selecting
SDL's own software renderer, which is compiled into the same library. It cannot.
Selecting it works; presenting does not:

```c
int Mini_UpdateWindowFramebuffer(_THIS, SDL_Window *window, const SDL_Rect *rects, int numrects)
{
    return 0;
}
```

SDL's software renderer composites into a window surface and presents with
`SDL_UpdateWindowSurface`, which routes there. On the device: 965 correct frames,
a **4 microsecond** present, and a black panel. Numbers in
[target-validation/results.md](../2026-07-25-target-validation/results.md).

So the constraints above are not a driver-selection footnote, they are the
target. On the Miyoo Mini the only route to the panel is `Mini_QueueCopy`, and
the only shape that survives it is a single full-screen copy. Everything drawn
must be composited into one streaming texture first — which is what
`gfx::renderer::Layer` is, and what `--cpu-scroller` already does.

> **Reopened 2026-08-01, because the premise changed.** This conclusion was
> correct for a library we did not build. Since that date the SSD202D drivers are
> compiled from source in this tree
> ([platform/miyoomini/sdl2/](../../platform/miyoomini/sdl2/)), so
> `Mini_UpdateWindowFramebuffer` returning `0` is a function we own rather than a
> property of the target.
>
> Implementing it is roughly ten lines — `GFX_Copy` the window surface, then
> `GFX_Flip` — and it makes **SDL's own software renderer work on this device**.
> That renderer is the reference implementation of the contract this whole entry
> is about: correct sub-rectangles, blend modes, colour modulation, fills and
> render-to-texture, at CPU cost this project already pays for `Layer`.
>
> That reframes the fork snapshot's tier 2. Six items plumbing `MI_GFX` state
> through the `mini` render backend buy what one function buys through SDL's own,
> with `MI_GFX` still carrying the full-screen blit that `coppers` actually uses.
> The measurement above — 965 correct frames, a 4 µs present, a black panel —
> says every part of that path already works except the present.

> **Done and measured 2026-08-02.** `Mini_UpdateWindowFramebuffer` stages the
> window surface through `GFX_Copy` and flips. **SDL's own software renderer
> works on this device**, and the claim above is now a measurement rather than a
> prediction:
>
> - `coppers` with `SDL_RENDER_DRIVER=software`: **2612 frames at 59.7 fps**,
>   present **9.487 ms** against the 4 µs of the `return 0` it replaces, and the
>   panel upright with its text legible. The demo drew its HUD through per-glyph
>   sub-rectangle copies — an atlas in all but name — without the `_layer_only`
>   workaround, because the driver name no longer matches.
> - `wreel-diag` on the same path: **every conformance check OK**, including the
>   five that read IGNORED under the `mini` backend.
>
> One caveat on that second line, because it will otherwise be quoted as more
> than it is. Under the software renderer the tool reads back through
> `SDL_RenderReadPixels`, not `/dev/fb0` — so those verdicts measure what SDL
> composited into the window surface, not what reached the panel. The panel
> evidence is the present cost and the demo run, not the table.
>
> **So the choice below is now a real choice**, which is what the fork snapshot's
> stage 2 has to decide: `Layer` on five targets, tier 2 in the `mini` backend on
> one, or SDL's software renderer on this one for free.
>
> **Worked through 2026-08-05** in
> [miyoo-sdl2-fork § 8.6](../2026-07-31-miyoo-sdl2-fork/), and one of those three
> turned out not to be an option at all: blending in `Layer` does not make the
> *texture* path work, so it cannot retire a workaround that exists to avoid
> that path. It is still wanted by the sprites module, for its own reasons.
>
> Two corrections to the bullets below fell out of the same reading. `coppers`'
> HUD needs a CPU path **because blending is a no-op**, not because
> sub-rectangles are wrong — `draw_hud()` passes a null source rect, so items 2
> and 3 never touched it, and items 1 and 20 have fixed what did. And
> `software-2d-sprites-tiling` can assume `Context::draw()` after all, on the
> software renderer, which is where § 8.6 recommends it be written.

What that makes true elsewhere in the tree:

- ~~**`coppers`' HUD needs a CPU path.**~~ **Withdrawn 2026-08-08.** The pin in
  decision 2 of its snapshot — HUD on the texture path, so the instrument does
  not move with the thing being measured — holds on this device again now that
  the backend blends. `Demo::_layer_only`, the CPU HUD it selected, and the
  layer-compositing helper written for it are all removed.
- ~~**`--cpu-scroller` is not a comparison option here, it is the only correct
  one.**~~ **Withdrawn 2026-08-08.** The texture path drew wrong because source
  rectangles were broken; items 2 and 3 fixed that. It remains the only path
  *built* for this target, which is a build option rather than a correctness
  claim.
- ~~**`software-2d-sprites-tiling` cannot assume `Context::draw()`.**~~
  **It can, as of 2026-08-08.** `Atlas`, `AnimatedSprite` and `TileMap` are
  source-rect blits by definition, and this backend now honours a source rect in
  both axes, takes the format from the texture, blends, and modulates — items 2,
  3, 10 and 11, verified on the device. Compositing into a layer remains a
  performance choice rather than a correctness requirement.
- **`Layer::set_readback()` is not a nicety.** It is the only way to capture a
  frame on the one device where a screenshot is the only way to see the output.

## D26 — the audio failure that matters most describes itself as `()`

**MINOR — diagnostics.** `audio/device.cc`

On the Miyoo Mini the vendor audio driver fails without calling `SDL_SetError`,
so `Mix_GetError()` returns the empty string and the warning reads:

```
[W] audio: Mix_OpenAudio failed (); continuing without sound
```

The parenthesis is not a formatting slip, it is the whole of what SDL knows. The
actual description of the failure goes straight to stdout from the vendor layer,
outside the logger entirely:

```
[MI ERR ]: MI_AO_SetPubAttr[3364]: Dev0 failed to set pub attr!!! error number:0xa0052009!!!
```

Found 2026-07-30 on stock firmware, where MI_AO is contended and no
`stop_audioserver.sh` exists to release it. The same call fails the same way on
OnionOS without the remedy script.

This is a real cost rather than an untidiness: `audio::Device` is deliberately
non-fatal, so a bad `Mix_OpenAudio` is meant to be diagnosed from the log rather
than from a crash — and on the one platform where it fails, the log says nothing.
A reader who has only `coppers.log` cannot tell contention from a missing codec
from a bad sample rate.

Worth fixing by saying so explicitly when SDL has no error to give, and pointing
at where the real one went. Not by inventing a cause: the empty string is
accurate, it is just useless on its own.

**Not fixed.** Recorded 2026-07-30. Two things depend on the fix being honest
about scope — `launch.sh` capturing stdout is what preserved the evidence here
and must stay, and the stock MI_AO owner is still unidentified, so a future
reader hitting this warning needs to be sent somewhere useful rather than
reassured.

**Fixed** 2026-11-25, the warning only. `audio/device.cc` now passes both error
strings through `error_text()`, which returns SDL's text when there is some and
otherwise `SDL reported no error text; a vendor driver may have written the
reason to stdout`, so the line reads `audio: Mix_OpenAudio failed (SDL reported no
error text; a vendor driver may have written the reason to stdout); continuing
without sound`. The wording says "may" and names neither MI_AO nor a cause, since
the stock owner is still unidentified. The two failure paths log and return
exactly as before. Nothing changes in the vendor layer or in `launch.sh`.

Ran on `desktop-software`: a build with zero warnings and `test_audio`. **Not
run:** the empty-string branch. No test forces an open failure, and the desktop
dummy driver does not fail; it needs the Miyoo Mini, or a fault-injecting
`Mix_GetError`, to see the new line.

## D27 — the Miyoo Mini's SDL2 renders textures from a pointer it does not own

**Not our defect**, but it fires on our code path, and unlike D25 it is a
memory-safety bug rather than a missing feature.

> **Withdrawn 2026-08-02 — fixed, and verified on hardware.** The premise that
> made this "not fixable from this side" was that the library was somebody
> else's binary. Since 2026-08-01 these drivers are compiled from source in this
> tree, so the `memcpy` this entry called for is a change we can make, and it is
> made: `Mini_UpdateTexture` copies into the `t->data` the driver already
> allocates. `wreel-diag` on the device took `SDL_UpdateTexture copies` from
> WRONG to OK in the same run, with no other verdict moving.
>
> **`Context::draw_surface()` is usable on this target.** The mitigations below
> — avoid `SDL_CreateTextureFromSurface`, or re-upload every frame — are no
> longer needed and should not be designed around.
>
> The rest of the entry is kept as written. ~~The two sub-rectangle bugs at the
> bottom are **not** fixed, and the 100-entry table is still unbounded;~~ they
> were recorded here rather than as separate entries and they outlive the defect
> they were filed under. Fixes are scoped as items 2, 3 and 6 in
> [2026-07-31-miyoo-sdl2-fork](../2026-07-31-miyoo-sdl2-fork/). **Items 2 and 3,
> the two sub-rectangle bugs, landed 2026-08-08; the 100-entry table (item 6) is
> still unbounded.**

Found 2026-07-31 by reading `steward-fu/sdl2` from a local checkout — the first
time the port's source had been read rather than viewed.
`sdl2/src/render/mini/SDL_render_mini.c:121`:

```c
static int Mini_UpdateTexture(SDL_Renderer *renderer, SDL_Texture *texture,
                              const SDL_Rect *rect, const void *pixels, int pitch)
{
    update_texture(texture, texture, pixels, pitch);   /* stores the pointer */
    return 0;
}
```

`update_texture` records `pixels` in a 100-entry table and returns. **Nothing is
copied.** `Mini_QueueCopy` later retrieves that pointer with `get_pixels()` and
hands it to `GFX_Copy`, which `memcpy`s from it into MMA memory at draw time.

The driver does allocate its own buffer — `t->data` in `Mini_CreateTexture` — but
only the lock/unlock path ever registers it. `Mini_UnlockTexture` calls
`Mini_UpdateTexture(..., t->data, t->pitch)`, so a locked texture is safe.

**`SDL_CreateTextureFromSurface` is not**, and its worse path is the one this
project takes. Traced through SDL 2.0.20's own `src/render/SDL_render.c`, since
the mechanism matters more than the conclusion:

```c
    /* format matches the renderer's */
    SDL_UpdateTexture(texture, NULL, surface->pixels, surface->pitch);

    /* format does not match — the else branch */
    temp = SDL_ConvertSurface(surface, dst_fmt, 0);
    SDL_UpdateTexture(texture, NULL, temp->pixels, temp->pitch);
    SDL_FreeSurface(temp);                      /* freed here, before returning */
```

`SDL_UpdateTexture` reaches the driver directly — `texture->native` is only set
when the driver cannot handle the format, and the format was chosen *from*
`renderer->info.texture_formats`, so it is null and the call lands in
`Mini_UpdateTexture` unmodified.

On the matching path the pointer dangles when the caller frees its surface. **On
the converting path it dangles before `SDL_CreateTextureFromSurface` returns**,
because `temp` is freed inside the function. And the converting path is not the
exotic one here: the `mini` driver advertises exactly two formats, `RGB565` and
`ARGB8888`, while `loaders::load_image` converts everything to `ABGR8888`. Any
surface that is not already one of those two is a guaranteed use-after-free.

That is `gfx::renderer::Context::draw_surface()`, which is how text and every
surface-derived texture reach the screen on this target.

Consequences, in the order they matter:

- **`draw_surface()` is a use-after-free on this target.** ~~It has not visibly
  failed on device across ~2400 frames of the first runs, which is what reading
  recently-freed heap normally looks like rather than evidence that it is fine.~~
  **Confirmed on hardware 2026-08-01, twice, and it is not benign.**

  First by accident: `wreel-diag`'s texture helper built its pixels in a local
  `std::vector`, uploaded, and returned — leaving the driver holding a pointer
  into freed heap. The first check that actually drew took a **SIGSEGV**, in
  `GFX_Copy`'s `memcpy` out of the 480 KB the driver no longer owned. So the
  failure mode is a crash, not a smear.

  Then deliberately, without touching freed memory. Upload a green buffer,
  overwrite it in place with red, do *not* upload again, draw. A conforming
  driver shows green; this one showed **red**:

  ```
  SDL_UpdateTexture copies  WRONG  the driver kept the caller's pointer and
                                   read it at draw time
  ```

  That is the whole defect, proven directly rather than inferred from the
  source, and it is the check that guards the fix.
- **`Layer` is unaffected**, because it locks and unlocks. That is now a
  correctness reason to prefer the layer path here, not only the D25 one.
- **The table is 100 entries with no overflow handling.** `update_texture`
  returns `-1` when full and the caller ignores it, so the 101st live texture is
  never registered, `get_pixels` returns `NULL`, and `Mini_QueueCopy` returns 0
  without drawing. A silent missing sprite rather than an error.

Two further bugs in the same path, recorded here rather than as separate entries
because they share a cause — nobody has exercised a sub-rectangle blit:

- `GFX_Copy` stages `srt.h * pitch` bytes from the **start** of the texture and
  then tells the blitter to read from row `srt.y`, so the last `srt.y` rows are
  whatever the staging buffer held before.
- the pixel format is inferred as `(pitch / srt.w) == 2 ? RGB565 : ARGB8888`,
  using the **sub-rectangle's** width against the **whole texture's** pitch, so
  any sub-rect narrower than its texture is misidentified.

~~Together with D25's fixed rotation, that is three independent reasons an atlas
blit cannot be correct on this device.~~ **Two, as of 2026-08-02, and both are on
the source side.** The rotation was never one of them — it compensates for a
panel mounted inverted, established by looking at the screen on 2026-08-01 — and
the destination-placement bug it did conceal is fixed (item 20). ~~What remains is
the pair above: the staging copy ignoring `srt.y`, and the format inferred from
`pitch / srt.w`. Until those land,
[software-2d-sprites-tiling](../2026-07-25-software-2d-sprites-tiling/) must
still composite into a layer here rather than calling `Context::draw()` with a
source rect.~~ **The pair above is fixed as of 2026-08-08** (items 2 and 3 of the
fork snapshot). In `GFX_Copy` the staging copy now starts at `src_rt.y * pitch`,
the blitter reads from row 0 of what was staged, and `Mini_QueueCopy` passes
`texture->format` with the surface width taken from `pitch` rather than from the
rect. That is read from the tree; the on-device verification is the fork
snapshot's and D25's account, not something re-run here. A source rect is
therefore usable on this backend, as D25 records for
`software-2d-sprites-tiling`. The 100-entry table above is what remains open from
this entry.

---

## D28 — `Entities::draw` truncates world coordinates instead of flooring

**WRONG.** `game/entities.cc`

The blit converted each entity's position to pixels with a plain cast:

```cpp
entity.sprite.draw(context, static_cast<int>(entity.x) - camera_x,
                   static_cast<int>(entity.y) - camera_y, entity.scale);
```

A conversion from `double` to `int` rounds **toward zero**, not down. That makes
the world-to-pixel mapping non-monotonic across the origin: every value in the
open interval `(-1, 1)` — two full units of travel — lands in the same pixel
column, while every other column spans exactly one unit. An entity easing left
across zero therefore holds still for twice as long as it does anywhere else and
then jumps two columns at once. Both axes had it, independently.

Nothing about it is visible with a positive camera and a positive world origin,
which is why it survived: it only fires where a coordinate is actually negative,
and the demo content so far has not put one there.

**Confirmed by measurement, not by reading.** The pixel-readback cases in
`tests/test_entities.cc` blit a 1×1 white atlas frame and find the lit column
through `SDL_RenderReadPixels`. Against the truncating code they failed 6
assertions across 3 cases, with the values truncation predicts — `-0.5` and
`0.5` both landing in column 32, and `right - left == 0` where one pixel of
separation was expected.

**Fixed** 2026-08-29: both axes go through a file-local `to_pixel()` applying
`std::floor`. One function rather than two conversions in place, so a later
change cannot correct one axis and leave the other — which the failing cases
showed is the shape this defect takes. `test_entities` is 22 cases / 126
assertions green on `desktop-software` and `desktop-debug`.

The unrepresentable cases are unchanged and still unguarded: a coordinate
outside `int`'s range, **or one that is not a number**, is undefined on
conversion whether it is floored first or not. `std::floor` is the identity on
both — NaN floors to NaN, an infinity floors to itself — so neither is filtered
before the cast, and `update()` reaches an infinity in a single tick from an
infinite `velocity_x`.

NaN is worth naming separately rather than folding into "out of range", because
it is not out of range in the sense a bound check tests: every comparison
against NaN is false, so the obvious guard — reject when `world < lo || world >
hi` — passes NaN straight through to the cast it was written to prevent. A
guard has to test for it on its own.

Nothing at this scale produces any of them, and picking a coordinate bound, and
choosing between clamping and throwing, remains a separate decision from fixing
the rounding.

---

## D29 — `read_object_layer` drops `gid`, so a tile object's `y` is its bottom edge and `game::Level` reads it as its top

**WRONG — latent.** `loaders/tmx.cc`, `include/gfx/tilemap.hpp`

Tiled measures a *tile object* — an object placed from a tileset, which carries a
`gid` attribute and draws that tile's image — from a different corner than it
measures a point or a rectangle. From the upstream TMX reference, on `<object>`:

> When the object has a `gid` set, then it is represented by the image of the
> tile with that global ID. The image alignment currently depends on the map
> orientation. In orthogonal orientation it's aligned to the bottom-left while in
> isometric it's aligned to the bottom-center.

Verified 2026-08-30 against `doc.mapeditor.org/en/stable/reference/tmx-map-format/`,
which serves Tiled 1.12.2, by two independent fetches of the live page — not
recalled. The sentence is current, not superseded.

It is, however, no longer the whole rule. Tiled 1.4 added `objectalignment` to
`<tileset>`, values `unspecified | topleft | top | topright | left | center |
right | bottomleft | bottom | bottomright`, and the reference says of the
default: "The default value is `unspecified`, for compatibility reasons. When
unspecified, tile objects use `bottomleft` in orthogonal mode and `bottom` in
isometric mode." So bottom-left is the default for orthogonal maps and the only
case a map that never sets the attribute can produce — but a tileset *may*
declare any of the other nine, and a fix that assumes bottom-left is assuming the
default rather than reading it.

`read_object_layer` in `loaders/tmx.cc` reads six attributes:

```cpp
object.id = node_object.attribute_int("id", 0);
object.name = node_object.attribute("name", "");
object.type = node_object.attribute("type", "");
object.x = node_object.attribute_double("x", 0.0);
object.y = node_object.attribute_double("y", 0.0);
object.width = node_object.attribute_double("width", 0.0);
object.height = node_object.attribute_double("height", 0.0);
```

`gid` is not among them, and `gfx::MapObject` has no member to hold it — the
distinction is discarded at the struct, not merely unread at the parse. The
comment above those members states the convention the rest of the tree then
relies on, and it is true of exactly the two object kinds it names:

```cpp
// Pixels. Tiled measures a point or rectangle object from the map origin.
```

`game::Level`'s constructor checks each spawn with

```cpp
span_inside(object.y, object.height, pixel_height())
```

and `span_inside(lo, extent, limit)` requires `lo >= 0` and `lo + extent <=
limit` — that is, it reads `y` as the **top** edge of a downward-growing span.
For a tile object `y` is the bottom edge, so the loader hands `Level` a number in
one convention and `Level` interprets it in another, with nothing in between that
could notice.

Two consequences, both worked against the code as it stands:

1. **Loud, and pointing at the wrong thing.** A 16×16 tile object resting on the
   floor of a 64×48 level is written `y="48" height="16"`. `span_inside(48, 16,
   48)` computes `48 + 16 = 64 <= 48` → false, and the constructor throws
   `spawn ... is outside the 64x48 pixel level` for an object the author can see
   sitting inside the map. The message is accurate about what it measured and
   useless about what is wrong.

2. **Silent, and worse.** One near the top, `y="16" height="16"`, actually
   occupies `[0, 16)`. `span_inside(16, 16, 48)` computes `32 <= 48` → true. It
   passes, and the entity is placed 16 pixels — one tile — below where the author
   put it. This is the failure mode the spawn bounds check exists to prevent,
   arriving *through* the check.

**Reachability: latent, verified rather than assumed.** The only `.tmx` in the
tree is `data/sunnyland.tmx`, generated by `tools/make_tilemap.py`, and its
object layer is

```xml
<object id="1" name="spawn" type="point" x="64" y="480" />
<object id="2" name="goal" type="point" x="928" y="480" />
```

— no `gid`, no `width`/`height`, so both take `span_inside`'s degenerate branch
and the wrong convention cannot be reached from any in-tree input. `test_tmx.cc`'s
one object-layer case uses the same point objects. Nothing consumes
`Level::spawns()` yet either, so consequence 2 is today a property of the
loader's contract rather than of any code that would mis-draw. It fires the first
time an author opens Tiled and marks a spawn with visible art, which is the
natural way to mark one.

**Still latent as of 2026-10-16, and the reason has changed.** `Level::spawns()`
now has a consumer (`orchard/demo.cc`) and there is a second map,
`data/orchard.tmx`, generated by `tools/make_orchard_level.py`. Its 23 objects
are all rectangles — `x`, `y`, `width`, `height` and no `gid` — which is the
convention `span_inside` assumes, so the wrong reading still cannot be reached
from an in-tree input. What keeps it latent is now the generator's output, not
the absence of a reader.

Recording it as WRONG rather than HYGIENE is deliberate: a tile object is
ordinary, legal TMX that `load_tmx` accepts today without complaint and returns a
wrong number for. The code is not correct-but-fragile; it is incorrect on an
input it already admits, and only the absence of that input in the repository
keeps it from mattering.

**Not fixed.** Recorded 2026-08-30. Which fix is right is a decision about loader
semantics that has not been made, and there are two:

- **A — `load_tmx` normalises.** Read `gid`, and for a non-zero one convert to
  the top-left convention before the object leaves the loader, so `MapObject`
  means one thing everywhere and `Level` needs no change. The cost is that
  "subtract `height`" is only correct for `objectalignment` of `unspecified` or
  `bottomleft`; doing it properly means reading `objectalignment` in
  `read_tileset_body`, carrying it on `TmxTileset`, and resolving the object's
  `gid` to its tileset — cheap here, since `load_tmx` already rejects a map with
  more than one tileset and already follows an external `.tsx`, but it is real
  work and it is the loader silently rewriting authored coordinates. There is
  also a trap in it: a tile object whose `width`/`height` are absent defaults
  both to `0.0`, and subtracting zero would look like it worked.

- **B — `load_tmx` refuses.** Read `gid`, and throw `TmxFormatError` naming the
  object when it is non-zero, in the same shape as the existing refusals of
  infinite maps and multiple tilesets. Small, honest, and it converts a silent
  mis-placement into a message at load time. The cost is that it forbids the
  natural authoring gesture outright: an author who wants art on the spawn marker
  is told no, with no supported way to do it until A is built anyway.

The tradeoff is not really "which is correct" — both are — but **when to spend
the alignment work**. B is a guard that costs almost nothing and can be replaced
by A later without breaking a map that ever loaded, because every map B accepts,
A also accepts identically. A is the end state and does more than is needed for
any map that exists. B first, then A when a level actually wants tile objects, is
the ordering that leaves no window where a coordinate is silently wrong; picking
A now is defensible if tile-object spawns are expected soon enough that shipping
a refusal for them is churn.

Either way `gfx::MapObject`'s comment needs to stop naming only points and
rectangles, and if A is chosen it should say which convention the struct holds
after normalisation.

**Fixed 2026-11-25, by B.** `read_object_layer` reads `gid` and throws
`TmxFormatError` for a tile object, naming the file, the object's id and name and
the gid, and saying to make it a rectangle in Tiled. It reads the attribute as
text and refuses anything that is not a whole zero, rather than going through
`attribute_int`: a flipped tile's gid carries bits above `INT_MAX`, which
`attribute_int` reads as unparseable and so as absent. `gid="0"` and a missing
`gid` load as before. `MapObject`'s comment now says its coordinates are the
top-left corner and that a tile object is rejected, and the `load_tmx` comment in
`loaders/tmx.hpp` says the same. `tests/test_tmx.cc` has a new case for a plain
gid, a flipped gid, `gid="0"` and no gid. `sunnyland.tmx` and `orchard.tmx` have
no `gid` and their cases are unchanged.

A is still the end state, and nothing here prevents it: every map B accepts, A
accepts identically.

Ran on `desktop-software`: a build with zero warnings and `test_tmx` at 26/26
cases. **Not run:** the new case against the old loader, which could not have
thrown, and the GCC 8.3 build.

---

## D30 — `read_layer`'s tile-count check wraps on a 32-bit `size_t`, so an empty layer can declare any size

**WRONG — reachable on `miyoomini` only.** `loaders/tmx.cc`

`read_layer` compared the number of CSV entries it parsed against the layer's
declared cell count, computing that count in `std::size_t`:

```cpp
const std::size_t expected =
    static_cast<std::size_t>(layer.width) * layer.height;
if (layer.tiles.size() != expected) { throw TmxFormatError(...); }
```

`width` and `height` are `int`, and their product does not fit in a 32-bit
`std::size_t`. A layer declaring `width="65536" height="65536"` is exactly 2^32
cells, which is **0** in that type, so `<data encoding="csv"></data>` — zero
entries — compares equal to its declared size and the layer is accepted. Nothing
downstream re-checks it: `load_tmx` never compares a layer's dimensions against
the map's, so `load_tmx` returns normally with a `gfx::TileLayer` declaring a
65536×65536 grid and holding no tiles. `gfx::TileLayer::operator()` is unchecked
`tiles[y * width + x]`, so the first consumer to index by the declared width and
height reads far past the end.

The wrap is not unique to those dimensions — any pair whose product is a multiple
of 2^32 and whose factors clear the other guards does it, `131072x32768` among
them.

**Target-dependent, and this is the whole of its reachability.** It requires a
32-bit `std::size_t`. Per the matrix in [docs/TARGETS.md](../../docs/TARGETS.md),
`miyoomini` (`armv7-a`) is the only such row — `rk3326` and `h700` are `aarch64`
and the desktop and Steam presets are `x86_64`, all with a 64-bit `size_t` where
a product of two `int`s cannot wrap. Recording it as "latent on the handhelds"
would be wrong twice over: it is not latent on the one target it applies to, and
it does not apply to the other two handhelds.

**The `reserve` was not a mitigation.** It was reported as probably unreachable
because `layer.tiles.reserve()` runs first and would likely throw `length_error`.
It does not, and it cannot: `reserve` is called with *the same wrapping
expression*, so on the wrapping input it receives 0 and returns immediately.
`reserve` throws only for products that do **not** wrap and exceed
`vector<int>::max_size()` — measured at 536,870,911 on the armv7 toolchain — which
is a disjoint set of inputs from the ones that trigger this defect.

**Confirmed by running it on the target toolchain, not by reading.** Built with
the `miyoomini` preset (union-miyoomini-toolchain GCC 8.3, `arm-linux-gnueabihf`,
`ELF 32-bit LSB … ARM`) and run under `qemu-arm-static`. Against the unfixed
code, a case feeding the document above through `load_tmx` reported
`CHECK_THROWS_AS(...) did NOT throw at all!` — the malformed layer was accepted.
A parallel probe on the same toolchain printed `sizeof(size_t)=4`,
`(size_t)65536*65536 = 0`, and `reserve() RETURNED, capacity=0`.

**Fixed** 2026-08-30: `expected` is computed as `unsigned long long`, which is at
least 64 bits on every target and so cannot wrap for a product of two `int`s. This
matches the check `game::Level`'s constructor already makes on its collision
layer, so the two do not diverge. The `reserve` above it is deliberately left in
`std::size_t` and carries a comment saying why: reserving a wrapped value costs
only a reallocation, whereas widening it would have the vector throw
`length_error` in place of the `TmxFormatError` that names the real problem.
`test_tmx` is 20 cases / 2410 assertions green on `miyoomini` under `qemu-arm`,
and 26/26 test binaries pass on `desktop-software` and `desktop-debug`.

The regression case in `tests/test_tmx.cc` returns early where
`sizeof(std::size_t) >= sizeof(unsigned long long)`, so it asserts only on
`miyoomini`. That is not a weakened test, it is the defect's actual extent — but
it does mean **the desktop presets cannot detect a regression here**, and a
future change to this check has to be re-run under the cross preset to be
covered. The 64-bit hosts are not merely uninteresting: the same document would
have `reserve` ask for 16 GB before reaching the check, so a runtime skip would
not have been cheap either.

### What this does not cover — an open question about `gfx::TileLayer`, not a defect

Both this check and `game::Level`'s are the *same invariant enforced twice, by
different consumers*. `gfx::TileLayer` documents `tiles.size() == width * height`
in a comment and enforces it nowhere; `operator()` indexes without a bound. Each
caller that cares re-derives the check, which is why this one could be wrong in a
way the neighbouring one was not.

Whether that invariant belongs in `gfx::TileLayer` — a checked accessor, a
validating factory, or leaving it as a documented precondition — is a design
question about `gfx` and has not been decided. Nothing here establishes that the
draw path is broken: `gfx::TileMap` was not audited for this and is not being
claimed as defective. Recorded so the next person to add a third consumer knows
there are already two hand-written copies of the same rule.

---

## D31 — on a Miyoo Mini, pressing L2 reads as `Button::Select`

**WRONG — latent, and reachable on `miyoomini` only.** `rig/input.cc`

`from_key` carries two groups of keysym cases in one `switch`: a desktop layout,
and the Miyoo Mini's, where the pad **is** the keyboard — that device's SDL2
video driver translates Linux `KEY_*` codes straight to keysyms and no joystick
is ever enumerated, so every button arrives as an ordinary key press. The second
group is Onion's `src/common/system/keymap_sw.h`, and it assigns `TAB` to
**L2**:

```
L1 = e          R1 = t          L2 = TAB        R2 = BACKSPACE
SELECT = RCTRL  START = RETURN  MENU = ESCAPE
```

The desktop group independently assigns `TAB` to Select, and both land in the
same case:

```cpp
case SDLK_TAB:
case SDLK_RCTRL:
    return Button::Select;
```

So on that hardware a press of the L2 shoulder produces `Button::Select`. The
four arrow keysyms are in both groups, and past those the two overlap on `TAB`
and `RETURN` — of which `TAB` is the one where they disagree.

**`rig::Button` has no `L2` or `R2`,** so there is no correct destination for
that press to be routed to. This is not a case of the wrong constant being
picked; the vocabulary does not contain the right one. `BACKSPACE`, Onion's R2,
is not in `from_key` at all and is silently dropped, which is the same gap
without the collision on top.

**Latent, and the reason is checkable rather than assumed.** `Button::Select`
has no reader anywhere in the tree: grepping for it finds only the three
`return` statements inside `rig/input.cc`'s own `from_key`, `from_controller`
and `from_joystick_index`. No demo, no test and no game reads it. The first
consumer to do so acquires this behaviour with no code change of its own, which
is the shape that makes it worth recording now rather than when it fires.

**Not confirmed on hardware, and it cannot be from here.** It is derived from
Onion's published keymap and the `switch` above, both read on 2026-09-03. As of
that date the Miyoo keysym group had exactly one binding confirmed on a device
([docs/MIYOO-MINI.md § 6.3](../../docs/MIYOO-MINI.md)), but no device run has
exercised L2 specifically, because nothing on either firmware run read Select.
Unchanged by `orchard`'s device run, recorded in
[target-validation results](../2026-07-25-target-validation/results.md): it
confirmed a second binding, `SPACE` → A, and pressed no `TAB`. As of
2026-10-16 `Button::Select` still has no reader outside `rig/input.cc`.

**Not fixed, because the remedy is a design decision and not a correction.**
Three routes, none of them free:

- Drop `SDLK_TAB` from the desktop group. Cheapest, and it costs desktop users a
  Select key unless another is chosen.
- Add `L2`/`R2` to `rig::Button` and give `TAB` and `BACKSPACE` to them. The
  honest fix, and it widens a `rig` API — which
  [game-layer-and-demo](../2026-08-10-game-layer-and-demo/) decision 13 already
  ruled is creep when pulled into an unrelated cleanup.
- Accept it and document it. Defensible only while Select stays unread.

Tracked as an open question in
[rig-device-bindings](../2026-09-01-rig-device-bindings/), which owns `rig`'s
input decisions. The comment on `from_key` states the collision as it stands so
a reader is not told the two groups agree.

---

## D32 — `pack_atlas.py`'s verify pass compares colour beneath fully transparent pixels

**WRONG — was firing on correct art.** `tools/pack_atlas.py`, `verify()`

The rebuild-and-compare pass restored a trimmed frame's padding on a canvas
filled with transparent black and then compared raw RGBA:

```python
rebuilt = Image.new("RGBA", size, (0, 0, 0, 0))
rebuilt.paste(region, (-attribute("frameX"), -attribute("frameY")))
if rebuilt.size != original.size or rebuilt.tobytes() != original.tobytes():
```

`tobytes()` is all four channels, so the padding was compared against whatever
the source PNG happens to store *underneath* its own alpha-0 pixels. Nothing
observable distinguishes those values — no blend and no nearest-neighbour sample
can produce a visible difference from the colour under a fully transparent pixel
— but the bytes differ, and the comparison was on bytes.

**Latent for as long as one artist supplied every packed asset.** Authoring
tools disagree about what to leave in the matte. Measured on 2026-09-08:
`data/sunny-land/foxy` carries `(0,0,0,0)` under its transparent margins in
**36 of 36** frames, so it satisfied a byte comparison by coincidence and the
pass had never been exercised against anything else. `data/sunny-land/critters`,
copied byte-identically from the same CC0 pack's frog/opossum/eagle/item art,
carries `(255,255,255,0)` in **38 of 38**. Adding it turned the pass red on all
38 frames while the sheet, the document and the trim offsets were all correct.

**The failure mode this creates is the interesting part, and it is not a false
alarm in the ordinary sense.** `verify()` exists to catch a trim offset written
with the wrong sign, which produces a plausible sheet and a document that parses
and shows up only as sprites a few pixels out of place. A check that reports 38
mismatches on correct art teaches the next person to pass `--no-verify`, and
that discards the real check along with the noise. A safety net that always
fires is worse than none, which is why this was worth fixing rather than
recording as a known quirk.

**Fixed** 2026-09-08: a `comparable_bytes` helper zeroes RGB wherever alpha is 0
in both images before comparing. Fully transparent pixels now compare equal
whatever their colour; every pixel with any opacity still compares exactly, so
the check keeps its sharpness. Pure Pillow — `getchannel("A").point()` for the
mask and a masked `paste` — because `tools/.venv` has Pillow and no numpy, and a
tool needing one dependency should not grow a second for this.

**The fix cannot have changed a generated byte, by construction.** `verify()`
only parses, opens, crops and compares; it writes nothing. Confirmed rather than
asserted: re-running the packer over `data/sunny-land/critters` into a scratch
directory produced `critters.png`, `critters.xml` and `critters.anim.xml`
byte-identical to the committed ones (`cmp`, all three), so
`data/PROVENANCE.md`'s regenerating-produces-identical-bytes property is intact
for both atlases.

**Verified in both directions**, since the plausible bad fix here is one that
weakens the comparison until everything passes. `critters` goes 38 mismatches to
0 and `foxy` stays at 0. Against that, every trimmed frame in both atlases was
perturbed in a scratch copy of the XML outside the repository — `frameX` and
`frameY`, each negated and each moved by one pixel — for 292 perturbations, of
which **292 were caught and 0 slipped through**. The remaining 4 were `frameX="0"`,
where negation is not a perturbation at all; the off-by-one on those same frames
is caught. `ctest --preset desktop-software` is 25/25.

---

## D33 — `test_entities` segfaults under `qemu-arm` on the `miyoomini` build

**UB — a null dereference in the grafted `Miyoo Mini` render driver, reached
only when the video driver is not `Mini`. Cause read from a core on 2026-11-30;
see § Core read.** `tests/test_entities.cc`, inside the case at line 774; the
fault itself is in `Mini_QueueCopy` (`platform/miyoomini/sdl2/src/render/mini/SDL_render_mini.c`),
which reads `vid_win->w` with `vid_win` null. Seen only as
`build/miyoomini-83/bin/test_entities` (GCC 8.3, `-DWREEL_TARGET_FIRMWARE=onion`)
under `qemu-arm`. Not seen on any desktop preset, and nothing records the test
binaries being run on the device.

**Reproduced 2026-10-16, by running it.** The current working tree, built
incrementally into `build/miyoomini-83` under GCC 8.3, then run under `qemu-arm`
in the container with the ctest environment (`SDL_VIDEODRIVER=dummy`,
`SDL_AUDIODRIVER=dummy`, `WREEL_DATA_DIR` set). `bin/test_entities -s`:

- **Default render driver: SIGSEGV** in *a negative world x floors to its pixel
  rather than truncating*, `test_entities.cc:774`. `test cases: 25 | 24 passed |
  1 failed | 6 skipped`, `assertions: 121 | 121 passed`, exit 139. The last
  assertion to pass is `test_entities.cc:664`, `REQUIRE( surface != nullptr )` in
  the helper `white_pixel()`. The next assertion, `REQUIRE(entities.draw(...)
  == 1)` at `:710` in `lit_column()`, has no success line, so the fault is
  after `:664` and at or before `entities.draw` returning: `SDL_FillRect`,
  constructing a `gfx::renderer::Texture` from the surface, the `gfx::Atlas`,
  `held_frame()`, `context.clear`, then the draw. `read_framebuffer()` and its
  `SDL_RenderReadPixels` come after `:710` and never ran in this case. It was
  not narrowed further.
- **`SDL_RENDER_DRIVER=software`: 31/31 cases, 199/199 assertions**, exit 0,
  including the 2026-10-09 mirroring case.

The case is not the first to create a `gfx::renderer::Context`. Six earlier
cases do (from line 261), and they all passed in this run, three of them also
building a `Texture(context, 1, 1)`. Three things happen first in this case: it
builds a `Texture` from an `SDL_Surface` (`white_pixel()`, `:668`), it calls
`context.clear`, and it draws an entity that has an atlas (the earlier draw
cases, from `:596`, draw sprites with none). Which of these faults, if any, is
not known. The run left a third core, `qemu_test_entities_20261016-094921_7.core`,
in a scratch directory outside the repository. It has not been analysed or
compared with the two below.

**Earlier evidence.** Two core dumps sit at the repository root, ignored by
`.gitignore`:

| Core | Stamped | From |
|---|---|---|
| `qemu_test_entities_20260921-182002_56.core` | 2026-09-21 18:20 | `build/miyoomini-83/bin/test_entities` |
| `qemu_test_entities_20261006-224814_56.core` | 2026-10-06 22:48 | the same path |

Read from the cores on 2026-10-16 (`file`, and the `NT_PRSTATUS` note parsed
directly): both are **SIGSEGV**, and both stop at the **same `pc`, `0x3fefc4cc`,
with the same `lr`, `0x3fef85c8`**. qemu's cores carry no `NT_FILE` note, so the
address cannot be mapped to a library from the core alone; nobody has opened
either in `gdb` against the binary and the toolchain's sysroot.

The September occurrence is described in the
[orchard handoff](../2026-10-06-orchard-first-device-run/), read out of that
session's transcript rather than its output: the `miyoomini` suite ran 22 of 26
under qemu; `test_entities` segfaulted, reported at `tests/test_entities.cc:774`,
and passed 30/30 with `SDL_RENDER_DRIVER=software`. The other three failures
(`test_audio`, `test_playlist`, `test_renderer`) are the suite's premise on that
target, not this fault. No log of that run is in the tree.

Line 774 is the `TEST_CASE` line of *a negative world x floors to its pixel
rather than truncating*, in both the staged file (30 cases, matching the
handoff's 30/30; committed as `3af0cb9`) and the working tree (31; committed
as `1b811fd`). It is the case the 2026-10-16 run
crashes in.

Nothing records what produced the 2026-10-06 core — which suite run, or whether
it was again 22/26. It is stamped five minutes before
`pkg/wreel-0.2.0-onion.tar.gz` (22:53), the GCC 8.3 bundle that ran on the
device, so it most likely comes from the same container session.

**Core read, 2026-11-30.** A fresh run in the `wreel-miyoomini` container
(operator-run command `cmd-20261201T032858Z-49698c973a3b`: the 2026-10-16
`bin/test_entities` under `qemu-arm`, restricted to this one case) crashed the
default-driver run, `test case CRASHED: SIGSEGV` at `test_entities.cc:774`, exit
139, with `REQUIRE( surface != nullptr )` at `:664` the last assertion to pass.
The same case with `SDL_RENDER_DRIVER=software` passed, 10/10 assertions. The
core it wrote was read by parsing its `NT_PRSTATUS` note and disassembling the
library; no `gdb`.

*Verified (read from the core and the library):*

- Signal 11. `pc = 0x3fefc4cc`, `lr = 0x3fef85c8`, **`r0 = 0`**. The `pc` and
  `lr` are the same two values as in both cores at the repository root, so all
  three crash at one instruction.
- The core's r-x segment at `0x3fe93000` is `0x11c000` long, which is the text
  `LOAD` of `build/miyoomini-83/lib/libSDL2-2.0.so.0.3200.10` (`memsz 0x11b44c`,
  page-rounded). Taking that as the library's base, `pc` is offset `0x694cc`.
  qemu's cores carry no `NT_FILE` note, so the base is matched by size, not read
  from the core.
- Offset `0x694cc` is inside `Mini_QueueCopy` (`0x69430`–`0x69668`, from the
  library's symbol table) and is `ldr r9, [r0, #24]`, directly after
  `ldr r0, [r0]` loads a global through the GOT. The next instruction is
  `ldr sl, [r0, #28]`, and the two results are the divisors of two `__divsi3`
  calls. `SDL_Window` has `w` at offset 24 and `h` at 28 (`SDL_sysvideo.h`), and
  the source's first statements are `FB_W / vid_win->w` and `FB_H / vid_win->h`.
  So the fault is the read of `vid_win->w`, with `vid_win == NULL`.
- `lr` is the return address of `blx r6` in `SDL_RenderCopyF_REAL`, the call of
  `renderer->QueueCopy`.
- `vid_win` is defined at `SDL_video_mini.c:43` and assigned in exactly one place,
  `Mini_CreateWindow` (`:272`), the `Mini` video driver's `CreateSDLWindow` hook.
  `SDL_render_mini.c` only declares it `extern` and reads it, four times, all in
  `Mini_QueueCopy`. `Mini_CreateRenderer` takes a `window` and does not look at
  `vid_win`.

*Inferred, not observed:*

- That `Mini_CreateWindow` never ran in that process. It follows from
  `SDL_VIDEODRIVER=dummy`, whose driver creates the window, and from `r0 = 0`;
  nothing logged a call. This is the handoff's guess, now with the register
  behind it.
- That the library was built from the source now in the tree. It is dated
  2026-09-21 and the two files have no commit after 2026-08-09, and the
  disassembly matches the source's opening statements, but nothing records the
  library's build input.
- That the *default* run reached `Mini_QueueCopy` through `entities.draw` and not
  an earlier call. The lines before it in the case construct a texture and clear;
  `Mini_QueueFillRects` and `Mini_RunCommandQueue` do nothing, so they cannot
  fault. The `lr` says a copy was queued, which `draw` does.

**Reach.** A real `Mini` window always runs `Mini_CreateWindow`, so on the device
`vid_win` is set before a renderer can draw, and no shipped configuration is
known to reach this. Unverified: nothing here ran on the device. The state is not
only `vid_win`. `FB_W`, `FB_H` and `gfx` are set in `Mini_VideoInit` (`:401`–`:419`)
and are also zero under another video driver, and `Mini_RenderPresent` calls
`GFX_Flip` on that unset `gfx`. A null test in `Mini_QueueCopy` alone would
leave `present()` to fault next.

**Remedy, decided 2026-11-30: the test setup, not the driver.** Under an
emulator every suite runs with `SDL_RENDER_DRIVER=software`
(`cmake/Testing.cmake`, recorded in D35). That is the same
setting the run above passed with, and `test_entities` is registered through
`wreel_add_test`, so it needs no change of its own. The suite reads the
rendered pixels back with `SDL_RenderReadPixels`, which the `Mini` driver does
not implement (`Mini_RenderReadPixels` returns `SDL_Unsupported`), so the `Mini`
driver is not what `test_entities` is testing.

**A guard in the grafted driver is the operator's call, not made here.** It
would be a change to the SDL2 that ships on the device, for a path the device
does not take. If wanted, the narrow form is in `Mini_CreateRenderer`: fail with
`SDL_SetError` when `vid_win` is null. `SDL_CreateRenderer` with no named driver
then falls through to the next one (`SDL_render.c`, the loop over
`render_drivers`), which would make the test pass with no environment variable.
A guard in `Mini_QueueCopy` instead is not enough, for the `GFX_Flip` reason
above. The grafted sources are the project's own and unchanged since 2026-08-09.

**Run through `ctest`, 2027-01-01.** The operator's final-gate command
(`cmd-20270101T150443Z-98fd45d521aa`, on `2c15cf2`, relayed from the task and
read against its log, `.cache/lead-notes/miyoomini-gate-log.txt`) built the
`miyoomini` preset under GCC 8.3.0 in the `wreel-miyoomini` image, with the
host's static `qemu-arm-static` mounted at `/usr/bin`. The configure printed
`Tests will run under emulator: /usr/bin/qemu-arm-static;-L;/opt/miyoomini-toolchain/usr/arm-linux-gnueabihf/sysroot`,
and `ctest` reported **100% tests passed, 0 tests failed out of 28**, with
`Test #27: test_entities ... Passed 0.23 sec` among them. The generated
`CTestTestfile.cmake` (`.cache/miyoomini-gate/tests/`, read) has all 28
`add_test` lines running `/usr/bin/qemu-arm-static -L <sysroot> <binary>`, each
with `SDL_RENDER_DRIVER=software` in its environment, so the remedy above was
what `ctest` applied and not a variable exported by hand.

What the log does not show: `ctest` ran without `-V`, so there are no case or
assertion counts, and nothing in it is a run of `test_entities` without the
variable on this build. That the pass is *because of* `software` rests on the
2026-11-30 run, which passed the case with it and crashed without it. The tree
under test is `2c15cf2`, not the 2026-10-16 one.

Earlier container runs of this suite (per the task's brief, relayed) used
`binfmt_misc` with `QEMU_LD_PREFIX` and no `CMAKE_CROSSCOMPILING_EMULATOR`,
which is why the remedy never applied to them (see D35 and D47).

**Status: cause pinned by reading a core; remedy run under `qemu-arm` through
`ctest` on 2027-01-01, passing.** Open only in the sense D35 and D47 name: the
remedy exists only where `CMAKE_CROSSCOMPILING_EMULATOR` is set, and the guard
in the grafted driver remains the operator's call, unmade.

---

## D34 — two test row casts fail `-Wcast-align` under GCC 8.3 armhf, so the tree did not build there

**HYGIENE — but it fails the build.** `tests/test_atlas.cc:489`,
`tests/test_animation.cc:493`

Both read a surface row by casting a byte pointer up to a wider type:

```cpp
std::uint32_t* bottom = reinterpret_cast<std::uint32_t*>(
    static_cast<Uint8*>(argb->pixels) + argb->pitch);            // test_atlas.cc

const std::uint32_t* row = reinterpret_cast<const std::uint32_t*>(
    static_cast<const Uint8*>(argb->pixels) + y * argb->pitch);  // test_animation.cc
```

`cmake/ProjectOptions.cmake` turns on `-Wcast-align`, and `WREEL_WERROR` makes it
an error:

```
tests/test_atlas.cc:489:60: error: cast from 'Uint8*' {aka 'unsigned char*'} to 'uint32_t*' {aka 'unsigned int*'} increases required alignment of target type [-Werror=cast-align]
tests/test_animation.cc:493:70: error: cast from 'const Uint8*' {aka 'const unsigned char*'} to 'const uint32_t*' {aka 'const unsigned int*'} increases required alignment of target type [-Werror=cast-align]
```

**Where it shows up.** Seen 2026-10-16 in `build/miyoomini-83`, the GCC 8.3.0
armhf device toolchain in the `wreel-miyoomini` container, `-DWREEL_TARGET_FIRMWARE=onion`,
incremental build with `-k 0`. These are the only two errors, and nothing in
library or demo code failed. Both desktop presets (x86-64, GCC 12) compile the
same lines clean the same day. Debian's armhf cross build (GCC 12) was not run,
so whether this is specific to GCC 8.3 is not known.

Both lines were added by the 2026-10-09 mirroring work, committed 2026-10-16 as
`1b811fd` (feat(gfx): mirrored sprites, and per-character facing in orchard),
which had not been built under GCC 8.3 before. So `test_atlas` and `test_animation` don't
build for the device target, the qemu suite can't run them, and the handoff's
commit group 7 can't go into a GCC 8.3 bundle as it stands. No shipped code is
affected. Nothing has established whether either cast is ever misaligned at
runtime. The warning is about the type, not about a fault anyone has observed.

**Fixed 2026-11-25; verified under GCC 8.3 for `test_atlas` and `test_animation` only.** Recorded open
2026-10-16, where fixing it was out of scope for the pass that found it. Each
pixel is now copied with `std::memcpy` rather than read through a cast pointer:
`make_strip` in `test_atlas.cc` writes through `Uint8*` row pointers, and
`read_back` in `test_animation.cc` copies each pixel into a local `uint32_t`.
`memcpy` is the fix the warning asks for. It says what the code means, that the
row is bytes which happen to hold pixels, instead of asserting an alignment
nothing here guarantees, and `-Wcast-align` stays on and `WREEL_WERROR` stays on.
Test behaviour is unchanged, and no shipped code is touched.

Ran on `desktop-software`: a full build with zero warnings under `WREEL_WERROR`
(this is GCC 12, which never emitted these errors, so a clean build proves
nothing about them). The two tests were not run unmodified, because this sandbox
has a read-only `/tmp` and both write `/tmp/wreel-test-*.bmp`. They were run as
scratch copies with that path moved, from the source root with
`WREEL_DATA_DIR`, `SDL_VIDEODRIVER=dummy` and `SDL_AUDIODRIVER=dummy` set as
`ctest` sets them: `test_atlas` 20/20 cases, 172 assertions and `test_animation`
31/31 cases, 262 assertions. The rest of `ctest` passes; `test_renderer` also
needs `/tmp` and failed there for the same reason.

**Run under GCC 8.3, 2026-11-25** (operator-run command
`cmd-20261125T200652Z-90db24650172`, in the `wreel-miyoomini` container): a fresh
configure and full build of the `miyoomini` preset into a new directory with
`WREEL_WERROR` on, which built clean (555 steps; the log carries only GCC 7.1
ABI `note:` lines, no errors), then `test_atlas` and `test_animation` under
qemu through `ctest`: 2/2 passed. That run started while the other fixes of the
same day were still going in, so it compiled the tree as it stood then; the
rest of the suite was not run under qemu.

---

## D35 — `test_audio`, `test_playlist` and `test_renderer` assert a target the `miyoomini` build is not

**HYGIENE — test setup, not code.** `tests/test_audio.cc`,
`tests/test_playlist.cc`, `tests/test_renderer.cc`, `cmake/Testing.cmake`

Under `qemu-arm` on the `miyoomini` build these three suites failed on
2026-09 and 2026-10-16 (D33's other premise failures; the run is recorded in
[results.md](../2026-07-25-target-validation/results.md) § 2026-10-16). The code
under test did what it says. The suites assumed two things that hold on every
desktop preset and not there.

**Audio: there is no dummy driver to request.** `cmake/Testing.cmake` has always
set `SDL_AUDIODRIVER=dummy`, so "force the dummy driver" was never missing. The
`miyoomini` SDL2 is built with `SDL_DUMMYAUDIO OFF` (`cmake/Dependencies.cmake`),
so the request names a driver SDL does not have, `SDL_InitSubSystem(SDL_INIT_AUDIO)`
fails with *Audio target 'dummy' not available* (read in `SDL_AudioInit`), and
`audio::Device::available()` is false whatever the environment says. Nothing an
environment variable or a `setenv` can do changes that.

**Render: the "Miyoo Mini" driver wins the selection.** It is listed ahead of
`software`, claims `SDL_RENDERER_ACCELERATED`, and creates under the dummy video
driver. So `PreferAccelerated` has nothing to fall back from and `Accelerated`
has nothing to refuse, which is correct behaviour and not what the three
assertions expected.

**Decision, 2026-11-30 (not fixed in the library, because nothing there is
broken):**

- **Do not enable `SDL_DUMMYAUDIO` for `miyoomini`.** That changes the SDL2 that
  ships and reverses a recorded choice (`Dependencies.cmake`: no silent
  fallbacks). Nobody has weighed it, and the tests do not need it.
- **`test_audio` and `test_playlist` detect the missing driver** with
  `SDL_GetNumAudioDrivers`/`SDL_GetAudioDriver` (`tests/audio_driver.hpp`), which
  needs no initialised subsystem. Where `dummy` is absent the cases that need an
  open device are skipped through `doctest::skip`, so they show as skipped in the
  summary rather than passing, and one case in each suite asserts the contract
  that is left: the `Device` is absent with driver `(none)`, nothing throws,
  `Sound` and `Music` load silently, nothing plays, and `Playlist` reports no
  current track and steps safely. Detection is by capability, not by "is this
  qemu": a device that really had a dummy driver would run the full cases.
- **`test_renderer` pins what it is testing.** `VideoFixture` now unsets
  `SDL_RENDER_DRIVER`, because SDL honours that hint by name without checking
  the requested flags, so with it set `Driver::Accelerated` never throws
  (`SDL_CreateRenderer`, read). Where a render driver named `Miyoo Mini` is
  listed, the three cases assert that `PreferAccelerated` and `Accelerated`
  resolve to it and report `accelerated()`, and that an unconstrained request
  gets it. Elsewhere they assert exactly what they did.
- **Under an emulator, every suite gets `SDL_RENDER_DRIVER=software`**
  (`cmake/Testing.cmake`, when `CMAKE_CROSSCOMPILING_EMULATOR` is set). This is
  the setup D33 needs: `test_entities` segfaults with the default driver and
  passes with `software`. It is not set for a native run, and it covers the
  other suites that build textures, which previously ran on the Mini driver.
  `test_renderer` is the one that clears it. This records the setup; it does
  not settle D33's cause.

**What ran, 2026-11-30, on `desktop-software` (GCC 12), out of tree:** a build
of the five affected suites under `WREEL_WERROR` with no warnings, and
`test_audio`, `test_playlist`, `test_renderer`, `test_atlas` and `test_entities`
5/5 through `ctest`. `test_renderer` also passes with `SDL_RENDER_DRIVER=software`
exported, as the emulator environment now sets it. The silent-contract cases
were run by building `test_audio` and `test_playlist` with
`dummy_audio_compiled()` forced false and `SDL_AUDIODRIVER=dummy_nonexistent`,
which is the condition the `miyoomini` build is in: 4 + 3 cases ran, 6 + 4
skipped, all green. That header edit was reverted.

**Not run, as of 2026-11-30:** anything on the `miyoomini` build. No GCC 8.3
build, no `qemu-arm`, and so none of the following had been seen: that the Mini
driver is listed under that name by the real SDL2 (read from
`SDL_render_mini.c`, `.name = "Miyoo Mini"`, and from the 2026-10-16 failure
messages), that `Accelerated` creates it under the dummy video driver, that
`SDL_RENDER_DRIVER=software` leaves `test_atlas`, `test_animation` and
`test_tmx` green under qemu (they passed without it), and that the extra skipped
cases are the only difference from the 2026-10-16 counts. **2027-01-01 answered
part of that; see the next section.**

**Run under qemu through `ctest`, 2027-01-01.** The same operator command as in
D33 (`cmd-20270101T150443Z-98fd45d521aa`, `2c15cf2`, GCC 8.3.0, the
`wreel-miyoomini` image; relayed from the task, read against its log): the
configure set the emulator, and **28 of 28 passed**. Among them, `test_audio`
(#12), `test_playlist` (#22) and `test_renderer` (#23) passed, the three this
entry is about, and so did `test_atlas` (#24), `test_animation` (#25) and
`test_tmx` (#26), the suites the list above worried `software` might break. The
`CTestTestfile.cmake` carries `SDL_RENDER_DRIVER=software` on all 28 tests. The
log's configure also shows `SDL_DUMMYAUDIO (Wanted: OFF): OFF`, the premise of
the audio half.

*What this supports, and what it does not:*

- **The emulator setup applied, and it is the only reason it did.**
  `cmake/Testing.cmake` sets `SDL_RENDER_DRIVER=software` only when
  `CMAKE_CROSSCOMPILING_EMULATOR` is set. Earlier container runs used `binfmt_misc`
  with `QEMU_LD_PREFIX` and no emulator (per the brief, relayed), so the remedy
  never applied to them, and a build configured without an emulator does not get
  it; see D47 for a way that happens on a host that does have qemu.
- **`test_audio` and `test_playlist` passed; which of their branches ran is not
  in the log.** The cases needing an open device skip where no `dummy` driver is
  compiled in, and `ctest` without `-V` prints neither skips nor counts. The
  `SDL_DUMMYAUDIO OFF` line is why the skip-and-assert-silence branch is the
  expected one.
- **`test_renderer` passed, and the log does not say whether its `Miyoo Mini`
  branches ran.** `VideoFixture` calls `unsetenv("SDL_RENDER_DRIVER")` before
  building `gfx::System` (`tests/test_renderer.cc`), so the `software` value
  `ctest` set in its environment is cleared for this suite, and which branch
  runs is decided by `mini_render_driver_listed()` on the real SDL2 at run time.
  The log holds neither that answer nor a `-V` trace of it. The configure does
  say SDL2 was built "with the Miyoo Mini drivers", so the listed branch is the
  likely one, but that is inferred. The claim "the `Miyoo Mini` branches in
  `test_renderer` have never run anywhere" is therefore not overturned, and not
  confirmed either: a pass is what either branch gives. Showing it needs one run
  of `bin/test_renderer -s` (or `ctest -V`) on the `miyoomini` build.
- **Still not run:** anything on the device, and the counts against 2026-10-16's
  (skipped cases by suite).

---

## D36 — the compile-check configure lets the host's `pkg-config` into SDL2's aarch64 build, so its feature set is not the shippable one

**WRONG — open, and confined to compile-check mode.** `cmake/toolchains/aarch64-handheld.cmake`
(the branch with no `WREEL_SYSROOT`), reaching SDL2's configure through
`cmake/Dependencies.cmake`. No shipped binary is affected, because a compile-check
binary is not shipped (it needs `GLIBC_2.36`).

With no sysroot the toolchain sets neither `PKG_CONFIG_LIBDIR` nor
`PKG_CONFIG_SYSROOT_DIR`, and the `find_*` modes are `BOTH`. SDL2 is built
in-tree by `add_subdirectory`, so its configure runs the **host's x86**
`pkg-config`, which prints `-isystem /usr/include` and
`-isystem /usr/include/libdrm`. What came out in the `h700` configure at
`69cc1a6` (the survey task, run):

- **KMSDRM ON**, from the host's headers rather than any arm64 ones;
- **ALSA OFF**: `Could NOT find ALSA (missing: ALSA_LIBRARY)`, because the header
  is found under the host's `/usr/include` and the arm64 library is not there.
  `wreel-probe`'s `Drivers compiled in` for audio then lists pulseaudio, sndio,
  jack, dsp, disk and dummy, with no `alsa`;
- **libudev OFF** (the string is only a `dlopen` name) and PipeWire OFF.

So the compile-check SDL2 is not representative of a shippable build in either
direction, and "it built" says nothing about which backends a device would get.
Possibly the same class, **not established**: on the `miyoomini` Debian armhf
fallback, `src/core/linux/SDL_ibus.c` fails with `unknown type name
DBusConnection` because ibus is found through the host's `pkg-config` while
`SDL_DBUS` is off. That fallback also fails on `mi_sys.h`, which is the expected
result without the device SDK.

**Confirmed**, by the survey task and then by the shippable-CMake task (both
run): with `PKG_CONFIG_LIBDIR` and `PKG_CONFIG_SYSROOT_DIR` pointed into a
sysroot, every `-isystem` of SDL's configure is under it and no host
`/usr/include` appears; and the compile-check SDL configure summary is
**byte-identical** before and after that change (137 lines, path-normalised), so
the leak is still there.

**Not fixed, deliberately.** The shippable-CMake task was told that the
compile-check configurations for `rk3326` and `h700` must behave exactly as before,
and the fix would change which backends the compile-check SDL has. The sysroot
branch of the same toolchain file is the model for it
(`PKG_CONFIG_LIBDIR`, `PKG_CONFIG_SYSROOT_DIR`, `ONLY` find modes), and its guard,
`_wreel_check_pkg_config_confined`, shows how to test it. What the fix should
point `PKG_CONFIG_LIBDIR` at in compile-check mode, where there is no arm64
`-dev` package set on the host, is the open part.

---

## D37 — the sysroot fetch script would have stopped after the index on `Architecture: all` packages, and its fixture could not show it

**WRONG — in new code, found before its first run, fixed.** `scripts/h700-sysroot-fetch.sh`,
`scripts/test-h700-sysroot.sh`, `scripts/h700-sysroot.packages`

**Retired 2026-12-30:** these files were removed when the shippable h700 route
moved to a Docker container (`docker/h700.Dockerfile`; see
[the h700 snapshot](../2026-12-29-h700-handheld/README.md), decision 1). The entry
stays as the record of the finding, and of how a fixture written to the author's
expectation cannot find a flaw in it.

Debian lists an `Architecture: all` package in **both** `binary-<arch>/Packages`
and `binary-all/Packages`. The first version read `Packages.arm64` and
`Packages.all` and flagged any wanted package seen twice (`DUPLICATE`, `exit 3`).
`wayland-protocols` is wanted and is `Architecture: all`, so the first real run
would have verified the `InRelease`, downloaded and cached both indexes
(7,954,860 and 3,872,364 bytes, by the pinned `Release`) and then died before a
single `.deb`, with "could not resolve the package list". The pinned `Release`
at `20240915T000000Z` carries `No-Support-for-Architecture-all: Packages`, and
also lists `main/binary-all/Packages.xz`.

**Why 54 checks passed anyway:** the fixture's `index_repo()` split the
`arch: all` packages out of its arm64 index, so it never had the shape the real
archive has. A fixture written to the author's expectation cannot find a flaw in
the expectation.

**Found** by the reviewer, by reading the script against the pinned `Release`
(fetched with WebFetch) and the host's apt lists; **confirmed and fixed** by the
fetch-fixes builder, who re-fetched the same `Release`. When `Release` carries
the field, only `binary-arm64` is fetched and read, as apt does; otherwise both
are read and a package in both is accepted only if the stanza is identical, and a
conflicting copy still fails. The fixture now lists `arch: all` in its arm64
index and has `both` and `conflict` modes; a mutation check confirmed the new
tests fail against the old strict check. 78 checks pass, `shellcheck` is clean.
**Still unverified:** that bullseye's `binary-arm64/Packages` really contains the
`arch: all` stanzas (inferred from the `Release` field). If it does not, the
fetch fails loudly with `MISSING` after caching the arm64 index, and
`h700-sysroot.sh resolve` then runs offline.

The same pass found that `scripts/h700-sysroot.packages` had been written
without sight of bullseye's index and would have failed `assemble`: runtime
packages marked absent while a listed `-dev` package symlinks into them
(`libdrm_amdgpu`, `libdrm_nouveau`, `libdrm_radeon`, `libpulse-mainloop-glib`;
the first three and the last confirmed with `dpkg -L` on the host's bookworm
packages, the etnaviv, freedreno and tegra libraries from bullseye's package
pages), and `libffi-dev` missing for `libwayland-dev`
(`wayland-client.pc` has `Requires.private: libffi` on bookworm, and
`pkg-config` fails the whole lookup without `libffi.pc`: seen against a stand-in;
bullseye's `.pc` was not read). The list was corrected. The package facts came
from `packages.debian.org` through WebFetch summaries, so they are read and not
run, and `assemble`'s refusal of a dangling link is the true test.

---

## D38 — the PortMaster launcher passed the program no controller mapping, and logged that it had

**WRONG — in new code, found by review before the bundle first ran, fixed.**
`cmake/templates/portmaster/launch.sh.in`

The launcher sourced PortMaster's `control.txt` in a `bash` child, ran
`get_controls`, and wrote `$SDL_GAMECONTROLLERCONFIG` back. Upstream's
`control.txt` never sets that variable: it exports
`SDL_GAMECONTROLLERCONFIG_FILE` and fills `sdl_controllerconfig`. The child's
`printf "%s\n"` wrote at least one byte whatever the value, so the parent
exported an empty variable and logged "set by get_controls (1 bytes)", and the
`else` branch could never run. On any firmware with upstream PortMaster the
built-in pad's mapping never reached the program and the log said it had. The
bundle's test stub set `SDL_GAMECONTROLLERCONFIG`, which the real file does not,
so the test could not show it; 17 checks of the corrected test fail against the
old launcher.

Fixed by passing back the `SDL_GAMECONTROLLERCONFIG_FILE` path (not the text: an
environment string over 128 KiB makes `execve` fail), writing only a non-empty
value, and a truthful log line for every outcome. The same pass added a log for
failures before `log.txt` exists, CRLF tolerance for `local.env`, and a trace
that runs with `LD_BIND_NOW=1 LD_WARN=1` so a firmware SDL2 missing a symbol is
named. **Unverified:** against any real PortMaster; upstream's `control.txt` was
read through WebFetch summaries, and the muOS and Knulli forks were not read.

---

## D39 — the PortMaster bundle omitted SDL's `yuv2rgb` BSD-3-Clause notice

**WRONG — in new code, found by review before any bundle was shared, fixed.**
`cmake/PortMasterLicenses.cmake`

SDL compiles `src/video/yuv2rgb` (Adrien Descamps, BSD-3-Clause, which asks for
the notice in binary redistributions) whenever it is not built `SDL_LEAN_AND_MEAN`,
and nothing sets that. The licence staging listed the other embedded SDL notices
and not this one, so every h700 bundle redistributed it without its notice. Fixed
by staging it and adding a configure-time sweep that fails on any `LICENSE*`,
`LICENCE*` or `COPYING*` file in a compiled source tree that is neither staged nor
exempted with a reason; the sweep found one more miss at once, libxmp's prowizard
MIT notice (staged, although SDL_mixer builds libxmp without prowizard). The 16
`<copyright>` blocks of SDL's `wayland-protocols/*.xml` are also carried now.
**Not decided:** whether the generated Wayland tables need them, which is a legal
call for the operator.

---

## D40 — `rig`'s mapping match was not SDL's, so a line could be offered wrongly or not at all

**WRONG — in new code, found by review before it ran on a pad, fixed.**
`rig/mappings.cc`

`same_device` cleared the CRC bytes of both GUIDs and compared the rest, version
included, and the comment said SDL does the same. SDL stores a mapping whose GUID
carries a name CRC with the CRC cleared and a `crc:` field, matches it only to a
device whose name has that CRC, and ignores the version when the device has a
vendor and a product. So `rig` was looser on the CRC and stricter on the
version, and it stopped at the first string SDL accepted, which SDL does for a
string stored for another device or one whose `hint:` is false. Two lines for one
vendor and product under different firmware names left the second device raw
(the first line was accepted, bound to another name's CRC, and ended the search);
a version change made a line never offered. The probe's stub carries the CRC, so
people's lines do too. Also corrected: the platform field was ignored, the route
label was wrong for SDL's built-in database, a BOM or indentation silently
dropped a line, and the mappings were applied once per process although SDL frees
them when the joystick subsystem quits. Fixed to match SDL's own rules, keep
offering until `SDL_IsGameController`, and apply on every `Pad`; `test_rig_mappings`
mutation-checks the CRC, version, keep-offering, platform and BOM behaviours. A
line with no `platform:` is still offered, deliberately, although SDL's own file
loader would drop it. Against SDL's virtual joystick only.

---

## D41 — `check-glibc-floor.sh` could report `ok` for a binary it never read

**WRONG — in new code, found by review before it gated anything, fixed.**
`scripts/check-glibc-floor.sh`

It parsed `readelf -V` for its English headings, and readelf's text is
translatable. Under a translated locale with binutils' catalog installed, no
version needs were found and every file printed "GLIBC none ... ok", including one
that needs `GLIBC_2.36`: the gate that exists to stop that would have passed it.
Fixed with `LC_ALL=C`, and by failing closed: a binary that needs `libc.so.6` but
yields no `GLIBC_` version exits 2, and a failing `readelf` exits 2 naming the
file. `scripts/test-check-glibc-floor.sh` (10 cases, with a stand-in `readelf`
that prints translated text unless `LC_ALL=C`) fails 8 of 10 against the previous
script. No real translated catalog was available to try.

---

## D42 — the sysroot toolchain file was re-read by every `try_compile` without the sysroot or the compiler prefix

**WRONG — latent, in new code, found by review, fixed.**
`cmake/toolchains/aarch64-handheld.cmake`

CMake re-reads a toolchain file for each `try_compile`, without the cache.
`WREEL_SYSROOT` and `WREEL_TOOLCHAIN_PREFIX` are cache variables, so the re-read
saw both empty and took the compile-check branch: with a canary, about 230
re-reads all saw empty values. CMake itself carries `CMAKE_SYSROOT` and the first
compiler, which is why the stand-in builds worked. On a host without Debian's
`crossbuild-essential-arm64`, which is exactly where bullseye's GCC 10 is meant to
be used, every `try_compile` would have raised the "cross compiler not found"
`FATAL_ERROR`, every SDL feature check would have come out false, and the
backend check would have blamed the sysroot. Fixed by appending both variables to
`CMAKE_TRY_COMPILE_PLATFORM_VARIABLES` in the sysroot branch: 236 re-reads then saw both and
every `try_compile` used the prefixed compiler with `--sysroot`. Compile-check
mode is unchanged, and an explicit `WREEL_TOOLCHAIN_PREFIX` there still does not
reach `try_compile`. Shown against a stand-in toolchain only.

---

## D43 — the PortMaster bundle shipped compiled-in notices it did not carry, and the sweep that was meant to prevent that could not see them

**WRONG — in new code, found by the second review before any bundle was shared,
fixed.** `cmake/PortMasterLicenses.cmake`

Three licences that sit inside compiled source files were staged nowhere and
named in no index: SDL's `src/events/imKStoUCS.c` (MIT/X11; compiled with the
Wayland driver, which is on in both h700 modes), libxmp's `src/miniz_tinfl.c`
(MIT; in libxmp's base source list and called by its MUSE loader) and SDL2_image's
`src/IMG_gif.c` (XPaint, HPND-style; `SDL2IMAGE_GIF` defaults on). A shippable zip
would have redistributed them without their notices. D39's sweep missed them
because it looked only at files *named* `LICENSE*`, `LICENCE*` or `COPYING*`, and
its comment ("anything licence-shaped in a source tree that is not above is an
error") claimed more. It could also pass having checked nothing: its exclusion
regex ran on absolute paths, so a checkout or build directory under a parent
named `test` or `tests` filtered every file away. A fourth finding of the same
review: the `hidapi` exemption's reason ("SDL2-LICENSE.txt states the choice") was
false, since SDL's file does not mention hidapi and hidapi's lists three licences
without choosing.

Fixed by staging the three (excerpts for `imKStoUCS.c` and `IMG_gif.c`, libxmp's
`docs/CREDITS` whole), adding `_wreel_notice_sweep`, which reads the sources for
notice phrases, and filtering both sweeps on paths relative to the root with a
failure when nothing was examined. The new sweep found **four more** compiled
notices at once, now staged: FreeType's `fthash.c`, libxmp's `lzw.c` and
`xmf_load.c` (excerpts), and libxmp's `vorbis.c` and `mkstemp.c` (covered by
`docs/CREDITS`). hidapi is taken under its BSD-style licence and `NOTICES.txt`
says so. Confirmed by the fixer in the survey's source trees; un-staging each new
text was shown to fail the configure, and a tree under a `/tests/` path was
shown to be checked. The same pass added the launcher's removal of a stale error
note, BOM stripping of `local.env` and the corrected override-priority wording
(see D44). **Not decided:** GIF stays on (the lead's choice; nothing in `data/` is
a GIF). **Not claimed:** the new sweep is a heuristic. "Compiled" is judged by
hand-written exempt regexes with reasons, so a pin bump that moves a file is
caught only outside them, and libxmp's and pugixml's files pass on the holder
strings "Claudio Matsuoka" and "Arseny Kapoulkine". Whether `--gc-sections` keeps
the `imKStoUCS` and `tinfl` objects was not checked (`nm`, after the
operator's run of `scripts/h700-docker.sh`).

---

## D44 — `rig` called an SDL 2.26 function, chose among duplicate lines differently from SDL, and named the wrong route; the override claim was false

**WRONG — in new code, found by the second review before it ran on a pad,
fixed.** `rig/mappings.cc`, `include/rig/mappings.hpp`,
`cmake/templates/portmaster/launch.sh.in`

The fix for D40 made `crc_of` and `uses_version` call `SDL_GetJoystickGUIDInfo`,
which exists only since SDL 2.26.0, in a library every demo on every target
links. On the `miyoomini` escape hatch (`WREEL_USE_SYSTEM_SDL2` against a device
SDL recorded as 2.0.20) the file would not compile under `-Werror` (read from
the headers, not built); on an h700
firmware whose SDL is older than 2.26 (stock is reported to ship 2.0.12) the
symbol would not resolve, and with lazy binding the program would die at the
first `rig::Pad` that had a candidate line. Alongside it: when two lines matched
one pad `rig` offered them in file order, where SDL prefers a CRC-matching
mapping whatever the order and keeps the later of two with the same GUID and CRC,
so the log named one line and SDL applied another; the route label re-derived
the winner from the hint and could name `SDL_GAMECONTROLLERCONFIG` while SDL used
a CRC-bearing database line; and the header and the launcher's log line said the
override "takes priority over any file", which is false for a CRC-less line
against a CRC-bearing one (`SDL_PrivateMatchControllerMappingForGUID` returns a
CRC match at once; `SDL_PrivateAddMappingForGUID` does not let a CRC-less line
replace a CRC-bearing one).

Fixed, and confirmed by the fixer against SDL 2.32.10: the GUID is decoded locally
(`rig::decode_guid`), every SDL symbol `librig.a` references is now documented as
available since SDL 2.0.10 or earlier; duplicate lines are reduced and ordered as
SDL does (including its own quirk when a CRC-less line comes first) and the log
says when one replaces or shadows another; the route comes from
`SDL_GameControllerMappingForDeviceIndex`; the claims in the header, the launcher
and the docs now say an override must carry the GUID as `wreel-probe` prints it,
CRC included. `test_rig_mappings`: 27 cases, 2744 assertions; the local decode is
compared with `SDL_GetJoystickGUIDInfo`, a differential test over 8 orderings of
duplicate lines compares rig with real SDL, and five mutations are caught.
**Not shown:** the SDL 2.0.x floor was checked by `\since` tags, not by compiling
against 2.0.x headers (none are in the tree), `miyoomini` has still not built it
(and `test_rig_mappings` has used `SDL_JoystickAttachVirtualEx`, SDL 2.24, since
the first round), and whether PortMaster's own lines carry CRCs, which decides
how often a CRC-less override loses, is a device question.

---

## D45 — a shippable h700 build could silently use Debian's GCC 12

**WRONG — in new code, found by the second review before any shippable build
ran, fixed.** `cmake/toolchains/h700.cmake`, `cmake/ProjectOptions.cmake`,
`CMakePresets.json`

The decision that shippable means bullseye's GCC 10 (GCC 12's static `libstdc++`
and `libgcc_eh` reference `GLIBC_2.32`, `2.35` and `2.36`) was carried only by
the `h700-sysroot` preset: the default prefix and the existence check applied only
under `WREEL_SYSROOT_REQUIRED`. Three live texts told people to pass
`-DWREEL_SYSROOT=...` to the plain `h700` preset for a shippable build; that
found Debian's GCC 12 on `PATH`, came out `WREEL_BUILD_IS_SHIPPABLE`, and
produced a zip without the `-compile-check` suffix that will not load on glibc
2.31. A relative prefix (`aarch64-linux-gnu-`) skipped the absolute-path check
and did the same. Only the `glibc_floor` ctest caught it, and `bundle-portmaster`
does not depend on ctest.

Fixed, and confirmed by the fixer: on h700 the default prefix and the existence
check apply whenever `WREEL_SYSROOT` is set; a relative prefix is a configure
error; a shippable h700 configure stops after `project()` if the C or C++
compiler is version 11 or higher; the preset description and the compile-check
warning, and the bundle README's status text, point at the `h700-sysroot` preset.
`rk3326` is not affected. Shown with stand-ins: the default prefix picked, a
relative prefix refused, the guard firing on real GCC 12, and compile-check h700,
`rk3326`, `desktop-software` and `desktop-debug` unchanged with zero warnings.
**Not shown:** the guard's positive path was seen only with a wrapper that makes
GCC 12 report 10.2.0; bullseye's real GCC 10 has never been seen by it. A
behaviour change to know about: `cmake --preset h700 -DWREEL_SYSROOT=...` without
an absolute `-DWREEL_TOOLCHAIN_PREFIX=` now fails at configure.

**Amended 2026-12-30, with the Docker route:** the default prefix described above
(the fetched toolchain's) went with the downloader. There is no default now: an
empty prefix is a configure error that names `scripts/h700-docker.sh`, and the
image sets `WREEL_H700_TOOLCHAIN`. The existence check, the absolute-path rule and
the post-`project()` guard are unchanged.

---

## D46 — `test_json` discarded `nlohmann::json::parse`'s `warn_unused_result` value, which GCC 10 reports and GCC 12 does not

**HYGIENE — in a test, found by the h700 Docker build's GCC 10.2.1, fixed.**
`tests/test_json.cc`

`CHECK_THROWS_AS(nlohmann::json::parse("{ not json"), ...)`, `CHECK_NOTHROW(...)`
and a second `CHECK_THROWS_AS(...)` called `parse` for its side effect. nlohmann/json
3.12 declares it `__attribute__((__warn_unused_result__))` (Hedley's
`JSON_HEDLEY_WARN_UNUSED_RESULT`), and doctest expands the expression to a bare
discarded statement (`DOCTEST_CAST_TO_VOID(expr)` is `expr;` unless
`DOCTEST_CONFIG_VOID_CAST_EXPRESSIONS` is set). `-Wunused-result` is on by
default, and under `-Werror` the h700 container's `aarch64-linux-gnu-g++` 10.2.1
stopped at three `-Werror=unused-result` errors in this one object, the only
failing step of 675 ninja build steps.

The desktop and compile-check presets (GCC 12) did not warn on the same lines, and
that is a location effect, not a version difference in the attribute. doctest is an
`-isystem` include. GCC 12 attributes the diagnostic to the macro's own `;` in
`doctest.h` (line 2933), a system header, and suppresses it; with doctest as a plain
`-I` the same GCC 12 reports all three. GCC 10 attributes it to the closing
parenthesis of the call in the test file, which is not suppressed. So the build was
only as clean as the compiler's choice of location; the code did ignore the result.

Fixed by routing the three assertions through a file-local `parse_text()` that
returns the `nlohmann::json` by value; the function carries no attribute, so
discarding its result is not flagged, and what each assertion checks is unchanged.
No `#pragma GCC diagnostic` and no `-Wno-`. Shown (run, 2026-12-30): the old file
gives 3 errors under `g++-12` with doctest as `-I` and under `clang++-14
-Wunused-result`, and the new file gives none under either, nor under the
`-isystem` configuration the presets use. **Then shown by the operator's third Docker
run** (`cmd-20261230T215317Z-a581cb18fc00`, exit 0, 2026-12-30, relayed and read
against its log): bullseye's GCC 10.2.1 compiled and linked the fixed
`test_json` (its two build steps) with 0 warnings, and `test_json` is among the 33
tests that passed under qemu. GCC 10 is not installed on this host. No other
`nodiscard` or `warn_unused_result` declaration exists in the repository, and the
`-k 0` run reported no other failing object.

---

## D47 — `find_program(<var> qemu-arm-static qemu-arm)` reads its second name as a search path, so a host with only the unsuffixed qemu gets no emulator

**WRONG — open, recorded 2027-01-01 and not fixed here.** Found by a reviewer
reading the toolchain files; confirmed by reading CMake's documentation and by
running CMake. `cmake/toolchains/miyoomini.cmake` (`find_program(_wreel_qemu_arm
qemu-arm-static qemu-arm)`, in *Running cross-built tests*) and
`cmake/toolchains/aarch64-handheld.cmake` (`find_program(_wreel_qemu_aarch64
qemu-aarch64-static qemu-aarch64)`, the same block). `rk3326` and `h700` reach the
second through that file; `miyoomini` the first.

**Cause.** `find_program`'s short form is `find_program(<VAR> <name>
[<path>...])`: one name, then search paths (CMake's `find_program` page, read
2027-01-01; the page's search order lists "the paths specified by the PATHS
option or in the short-hand version of the command"). Naming several programs
takes the `NAMES` keyword. So the second argument, `qemu-arm` or `qemu-aarch64`,
was never a fallback name: it is a directory to search, relative, and nothing is
there.

**Consequence.** Only the `-static` name is ever looked for. A host with
only the unsuffixed `qemu-arm` (or `qemu-aarch64`) on `PATH` finds nothing, so `_wreel_qemu_arm` is unset,
`WREEL_TEST_EMULATOR` is never set, and `cmake/Testing.cmake` leaves
`CMAKE_CROSSCOMPILING_EMULATOR` unset. Then `ctest` runs the cross-built binary
directly and depends on `binfmt_misc` with no `-L`, which the toolchain files say
fails where the target's loader is not at its native path (`Could not open
'/lib/ld-linux-aarch64.so.1'`). It also drops the D35 setup: without an emulator
`SDL_RENDER_DRIVER=software` is not set, which is the condition D33's
`test_entities` crash needs on the `miyoomini` build. Nothing is reported about
it; the configure just omits the `Tests will run under emulator:` line.

**Shown (run, 2027-01-01, CMake 3.25.1, `cmake -P` with `PATH` reduced to a
directory holding only executable stand-ins named `qemu-arm` and
`qemu-aarch64`):**

| Call | Result |
|---|---|
| `find_program(V qemu-arm-static qemu-arm)` | `V-NOTFOUND` |
| `find_program(V NAMES qemu-arm-static qemu-arm)` | the stand-in |
| `find_program(V qemu-aarch64-static qemu-aarch64)` | `V-NOTFOUND` |
| `find_program(V NAMES qemu-aarch64-static qemu-aarch64)` | the stand-in |

**Not shown:** a full configure of either toolchain on such a host, and what
`ctest` then does there. **Not affected on this host, and in the 2027-01-01
`miyoomini` run:** both have the `-static` binaries, which the first name finds
(the configure printed `Tests will run under emulator:
/usr/bin/qemu-arm-static;...`), so the defect has not cost a run here.

**Fix, for a follow-up:** the `NAMES` form in both files, keeping the
static-first order:

```cmake
find_program(_wreel_qemu_arm NAMES qemu-arm-static qemu-arm)
find_program(_wreel_qemu_aarch64 NAMES qemu-aarch64-static qemu-aarch64)
```

One thing to decide there: whether a non-static `qemu-arm` is a good enough
emulator for `-L <sysroot>` runs. It reads the same options, and its shared
libraries come from the host. The guess that it is has not been run.

---

## D48 — the GLES2 shader demos destroyed `gfx::System` before their `rig::Pad`

**UB (on a target with a pad attached) — read, not run; fixed.**
`demos/visuals/metaballs/main.cc`, `demos/visuals/marchingcubes/main.cc`, and
now `engine/app/gles2/include/wreel/app/gles2/shader_demo.hpp`

Both demos declared `rig::Pad _pad` before `gfx::System _system`, so the pad was
constructed before `SDL_Init` and destroyed after `SDL_Quit`. `~Pad` calls
`SDL_GameControllerClose` or `SDL_JoystickClose` and then `SDL_QuitSubSystem`,
and `~System` ends in `IMG_Quit`, `TTF_Quit` and `SDL_Quit`. With a pad attached
(the built-in pads on `h700` and `rk3326`) teardown therefore closed a controller
that `SDL_Quit` had already freed: a use-after-free read inside SDL. With no pad
`_controller` and `_joystick` are null and the destructor only quits a
subsystem, which is why a desktop run never showed it. The comment beside the
member said the opposite of what the order did.

It is pre-existing: it was in both demos at the base, and the restructure moved
it into `ShaderDemoBase` unchanged until this fix. `sprites`, `orchard` and
`coppers` declare `_system` first and were not affected; `skratch`'s
`InputManager` opens a joystick and never closes it, so it has no destructor
to run late.

**Fix.** `_system` is declared before `_pad`, so the pad is destroyed first. The
visible change is that the pad's log lines follow the `gfx system initialised`
line instead of preceding it. Not run with a pad attached: no desktop run here
has one, so the fix is confirmed by the destruction order and not by an observed
crash before and after.
