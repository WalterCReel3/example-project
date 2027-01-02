#!/bin/sh
#
# Runs a generated PortMaster launcher
# (devices/packaging/templates/portmaster/launch.sh.in) against a stand-in
# program and a stand-in PortMaster, and checks what the program is handed and
# what log.txt says. No device, no qemu, no build of the program: only the
# configure that generates the launcher.
#
#   scripts/test-portmaster-launcher.sh <build>/portmaster-gen/coppers/Coppers.sh
#
# LAUNCH_SHELL picks the shell that runs the launcher (default sh); run it with
# dash, bash and busybox sh where they exist.
#
# The stand-in control.txt is bash and models the published one: it exports
# SDL_GAMECONTROLLERCONFIG_FILE, fills sdl_controllerconfig, and never sets
# SDL_GAMECONTROLLERCONFIG (PortMaster-GUI, PortMaster/control.txt).

set -u

launcher=${1:?usage: test-portmaster-launcher.sh <generated launcher>}
shell=${LAUNCH_SHELL:-sh}
failures=0

fail() {
    echo "FAIL: $*" >&2
    failures=$((failures + 1))
}

# The folder and binary names are the template's, read back from the script.
script_name=$(basename "$launcher")
folder=$(sed -n 's|^GAMEDIR="[$]here/\(.*\)"$|\1|p' "$launcher")
binary=$(sed -n 's|^BIN=\./\(.*\)$|\1|p' "$launcher")
envname=$(sed -n 's|.*[$]{\([A-Z]*\)_ARGS-.*|\1|p' "$launcher" | head -n 1)
if [ -z "$folder" ] || [ -z "$binary" ] || [ -z "$envname" ]; then
    echo "cannot read the folder, binary and variable names out of $launcher" >&2
    exit 2
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/agnus-launcher-test.XXXXXX") || exit 2
trap 'rm -rf "$work"' EXIT

# The stand-in program. It is a static binary because the launcher asks the
# loader for the program's libraries with LD_TRACE_LOADED_OBJECTS=1, and the
# loader of any dynamic program, a script's interpreter included, would answer
# that instead of the stand-in. A static binary ignores it and so prints
# FAKE_TRACE as the loader's answer; run normally it records what it was given.
cat >"$work/fake.c" <<'EOF'
#include <stdio.h>
#include <stdlib.h>

static const char* show(const char* name)
{
    const char* value = getenv(name);
    return value ? value : "<unset>";
}

int main(int argc, char** argv)
{
    if (getenv("LD_TRACE_LOADED_OBJECTS")) {
        const char* trace = getenv("FAKE_TRACE");
        if (trace) {
            puts(trace);
        }
        return 0;
    }
    FILE* out = fopen("run.out", "w");
    if (!out) {
        return 1;
    }
    fputs("ARGS=[", out);
    for (int i = 1; i < argc; ++i) {
        fprintf(out, i > 1 ? " %s" : "%s", argv[i]);
    }
    fprintf(out, "]\nFILE=[%s]\nCFG=[%s]\n",
            show("SDL_GAMECONTROLLERCONFIG_FILE"),
            show("SDL_GAMECONTROLLERCONFIG"));
    return fclose(out) != 0;
}
EOF
if ! "${CC:-cc}" -static -o "$work/fake" "$work/fake.c" 2>/dev/null; then
    echo "SKIP: no C compiler that can link statically (set CC)" >&2
    exit 77
fi

# A fresh ports/ tree with the launcher and a stand-in program. FAKE_TRACE is
# what the stand-in prints when the launcher asks the loader for its libraries.
fresh() {
    ports=$work/ports
    rm -rf "$ports" "${work:?}/pm" "${work:?}/home"
    mkdir -p "$ports/$folder" "$work/pm" "$work/home"
    cp "$launcher" "$ports/$script_name"
    cp "$work/fake" "$ports/$folder/$binary"
    log=$ports/$folder/log.txt
    out=$ports/$folder/run.out
}

# Runs the launcher from an unrelated directory, as a frontend would.
launch() {
    (
        cd "$work/home" &&
        HOME=$work/home FAKE_TRACE='	libc.so.6 => /lib/libc.so.6 (0x0)' \
        AGNUS_PORTMASTER_DIR=$work/pm \
        env -u SDL_GAMECONTROLLERCONFIG -u SDL_GAMECONTROLLERCONFIG_FILE \
            "$@"
    )
}

want() { # <file> <fixed string> <what>
    grep -F -e "$2" "$1" >/dev/null 2>&1 || fail "$3: '$2' not in $1"
}
refuse() { # <file> <fixed string> <what>
    if grep -F -e "$2" "$1" >/dev/null 2>&1; then
        fail "$3: '$2' is in $1"
    fi
}

# --- the mapping comes from SDL_GAMECONTROLLERCONFIG_FILE, which control.txt sets
fresh
printf '03000000deadbeef0000000000000000,Stub Pad,a:b0,b:b1,platform:Linux,\n' \
    >"$work/gamecontrollerdb.txt"
cat >"$work/pm/control.txt" <<EOF
get_controls() {
    export SDL_GAMECONTROLLERCONFIG_FILE="$work/gamecontrollerdb.txt"
    sdl_controllerconfig="\$(< "\${SDL_GAMECONTROLLERCONFIG_FILE}")"
}
export SDL_GAMECONTROLLERCONFIG_FILE="$work/pm/not-the-device-file.txt"
EOF
launch "$shell" "$ports/$script_name"
want "$out" "FILE=[$work/gamecontrollerdb.txt]" "file hint reaches the program"
want "$out" "CFG=[<unset>]" "no SDL_GAMECONTROLLERCONFIG is invented"
want "$log" "SDL_GAMECONTROLLERCONFIG_FILE=$work/gamecontrollerdb.txt (" "log names the file"
refuse "$log" "set by get_controls" "old claim"

# --- control.txt that leaves nothing: the log says so and nothing is exported
fresh
echo 'get_controls() { :; }' >"$work/pm/control.txt"
launch "$shell" "$ports/$script_name"
want "$out" "FILE=[<unset>]" "nothing exported"
want "$log" "get_controls did not set SDL_GAMECONTROLLERCONFIG_FILE" "log says nothing was set"

# --- a path to a file that is not there is not exported
fresh
echo 'get_controls() { export SDL_GAMECONTROLLERCONFIG_FILE=/nonexistent/db.txt; }' \
    >"$work/pm/control.txt"
launch "$shell" "$ports/$script_name"
want "$out" "FILE=[<unset>]" "missing file not exported"
want "$log" "missing or empty; not used" "log says it was refused"

# --- local.env's own choice is kept, CRLF and all
fresh
echo 'get_controls() { export SDL_GAMECONTROLLERCONFIG_FILE="'"$work"'/gamecontrollerdb.txt"; }' \
    >"$work/pm/control.txt"
printf 'SDL_GAMECONTROLLERCONFIG_FILE=/mine/db.txt\r\n%s_ARGS="--a 30"\r\n' \
    "$envname" >"$ports/$folder/local.env"
launch "$shell" "$ports/$script_name"
want "$out" "FILE=[/mine/db.txt]" "local.env's file kept over PortMaster's"
want "$log" "local.env sets it to /mine/db.txt, which is kept" "log says so"
want "$log" "CRLF line endings" "log notes the CRLF"
[ -f "$ports/$folder/.local.env.lf" ] && fail "temporary copy of local.env left behind"
want "$out" "ARGS=[--a 30]" "CRLF stripped from a value"

# --- a UTF-8 byte order mark is removed too, alone and with CRLF
fresh
echo 'get_controls() { :; }' >"$work/pm/control.txt"
printf '\357\273\277%s_ARGS="--bom 7"\n' "$envname" >"$ports/$folder/local.env"
launch "$shell" "$ports/$script_name"
want "$out" "ARGS=[--bom 7]" "first setting survives a byte order mark"
want "$log" "local.env has a UTF-8 byte order mark; reading it with them removed" \
    "log notes the byte order mark"
refuse "$log" "CRLF" "log blames line endings that are not there"
[ -f "$ports/$folder/.local.env.lf" ] && fail "temporary copy left behind (BOM)"
fresh
echo 'get_controls() { :; }' >"$work/pm/control.txt"
printf '\357\273\277%s_ARGS="--both 8"\r\nAGNUS_SDL=firmware\r\n' "$envname" \
    >"$ports/$folder/local.env"
launch "$shell" "$ports/$script_name"
want "$out" "ARGS=[--both 8]" "byte order mark and CRLF together"
want "$log" "a UTF-8 byte order mark and CRLF line endings" "log names both"
fresh
echo 'get_controls() { :; }' >"$work/pm/control.txt"
printf '%s_ARGS="--plain 9"\n' "$envname" >"$ports/$folder/local.env"
launch "$shell" "$ports/$script_name"
want "$out" "ARGS=[--plain 9]" "plain local.env read as it is"
refuse "$log" "reading it with them removed" "plain file copied"

# --- the override line's claim is limited to the same GUID, CRC included
fresh
echo 'get_controls() { :; }' >"$work/pm/control.txt"
launch env SDL_GAMECONTROLLERCONFIG=x,y "$shell" "$ports/$script_name"
want "$log" "takes priority over a file line with the same GUID, CRC included" \
    "priority claim is the true one"
refuse "$log" "takes priority over any file" "the false priority claim"

# --- a note from an earlier failed launch is removed once log.txt exists
fresh
echo 'get_controls() { :; }' >"$work/pm/control.txt"
echo old >"$ports/$folder-launcher-error.txt"
launch "$shell" "$ports/$script_name"
[ -f "$ports/$folder-launcher-error.txt" ] && fail "stale launcher-error note left behind"
want "$log" "removed $ports/$folder-launcher-error.txt" "log says the note was removed"
fresh
echo 'get_controls() { :; }' >"$work/pm/control.txt"
launch "$shell" "$ports/$script_name"
refuse "$log" "launcher-error" "log mentions a note that was never there"

# --- arguments handed to the launcher are logged and not forwarded
fresh
echo 'get_controls() { :; }' >"$work/pm/control.txt"
launch "$shell" "$ports/$script_name" /roms/some.zip --frames
want "$log" "arguments received (2, ignored): /roms/some.zip --frames" "log lists them"
refuse "$out" "some.zip" "argument forwarded"

# --- through a symlink, from elsewhere
fresh
mkdir "$work/elsewhere"
ln -s "$ports/$script_name" "$work/elsewhere/$script_name"
launch "$shell" "$work/elsewhere/$script_name"
[ -f "$out" ] || fail "run through a symlink: the program did not run"
want "$log" "resolved=$ports/$script_name" "symlink resolved"

# --- early exits leave a note
fresh
rm -rf "${ports:?}/${folder:?}"
launch "$shell" "$ports/$script_name" 2>/dev/null &&
    fail "a launcher with no folder beside it exited 0"
[ -f "$ports/$folder-launcher-error.txt" ] ||
    fail "no launcher-error note beside the script when the folder is missing"

# --- the trace message tells a missing library from a binary that did not run
fresh
launch env FAKE_TRACE='	libc.so.6 => /lib/libc.so.6 (0x0)' "$shell" "$ports/$script_name"
want "$log" "SDL2 is linked into the program, so there is nothing to select" \
    "static SDL2 message"
fresh
printf '#!/nonexistent/loader\n' >"$ports/$folder/$binary"
launch "$shell" "$ports/$script_name"
want "$log" "could not be executed at all" "unexecutable binary message"
fresh
launch env FAKE_TRACE='	libSDL2-2.0.so.0 => not found' "$shell" "$ports/$script_name"
want "$log" "no libSDL2-2.0.so.0 on this firmware" "missing firmware SDL2 message"

if [ "$failures" -ne 0 ]; then
    echo "$failures check(s) failed ($shell)" >&2
    exit 1
fi
echo "launcher checks passed ($shell)"
