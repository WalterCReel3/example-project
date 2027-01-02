#!/bin/sh
#
# Runs the generated survey launcher
# (devices/packaging/templates/portmaster/survey.sh.in) against the generated
# program launchers and stand-in programs: one that exits 0 and writes a
# screenshot, one that crashes, one that hangs (and ignores TERM). Each also
# writes the program's own log, as the real ones do. No device, no qemu, no
# build of the programs: only the configure that generates the scripts.
#
#   scripts/test-portmaster-survey.sh <build>/portmaster-gen
#
# LAUNCH_SHELL picks the shell that runs the survey and, through
# AGNUS_SURVEY_SHELL, every launcher (default sh); run it with dash, bash and a
# busybox wrapper where they exist. Each run covers six situations: GNU's
# timeout(1), busybox's, none, one without -k (which the survey does not use),
# no readlink either, and SIGTERM ignored on entry (the last three use the
# background watchdog).

set -u

gen=${1:?usage: test-portmaster-survey.sh <build>/portmaster-gen}
shell=${LAUNCH_SHELL:-sh}
failures=0

fail() {
    echo "FAIL: $*" >&2
    failures=$((failures + 1))
}

survey_src=$(find "$gen/survey" -name '*.sh' 2>/dev/null | head -n 1)
if [ -z "$survey_src" ]; then
    echo "no survey launcher under $gen/survey" >&2
    exit 2
fi
survey_name=$(basename "$survey_src")
survey_folder=$(sed -n 's|^survey_folder=||p' "$survey_src")
if [ -z "$survey_folder" ]; then
    echo "cannot read the survey folder name out of $survey_src" >&2
    exit 2
fi
# folder|launcher pairs, read back from the table the template carries.
programs=$(sed -n "/^survey_table='/,/'\$/p" "$survey_src" |
    sed -e "s/^survey_table='//" -e "s/'\$//")
if [ -z "$programs" ]; then
    echo "no program table in $survey_src" >&2
    exit 2
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/agnus-survey-test.XXXXXX") || exit 2
# Outside $work, because the before and after listings are of $work.
keep=$(mktemp -d "${TMPDIR:-/tmp}/agnus-survey-keep.XXXXXX") || exit 2
trap 'rm -rf "$work" "$keep"' EXIT
mkdir -p "$work/tmp" "$work/home" "$work/pm"

# shellcheck disable=SC3045
ulimit -c 0 2>/dev/null

# The stand-in program, static for the reason test-portmaster-launcher.sh gives.
# What it does is in ./stub-mode (ok, crash, hang, hang-ignore-term, early,
# chatty, layer, layer-stdout); every run appends what it was given to ./args.out; --screenshot <path>
# writes a file. early exits 3 before it writes a program log, as a failure to
# load or to reach main() does; chatty prints 400 lines first, so the launcher's
# log.txt is cut by the survey before the fold of the program log; layer logs
# coppers' read-back failure and otherwise behaves as ok; layer-stdout prints that
# failure to stdout, as coppers does if its own log could not be opened, and
# writes no program log.
cat >"$work/fake.c" <<'EOF'
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

/* $XDG_DATA_HOME/agnus/<name>/<name>.log, <name> being argv[0] without the
   directory and the .aarch64 suffix: where the real programs log. */
static void program_log(const char* argv0, const char* mode)
{
    const char* xdg = getenv("XDG_DATA_HOME");
    const char* base = strrchr(argv0, '/');
    base = base ? base + 1 : argv0;
    char name[128];
    snprintf(name, sizeof name, "%s", base);
    char* dot = strstr(name, ".aarch64");
    if (!xdg || !dot) {
        return;
    }
    *dot = '\0';
    char path[1024];
    snprintf(path, sizeof path, "%s/agnus/%s/%s.log", xdg, name, name);
    for (char* slash = strchr(path + 1, '/'); slash;
         slash = strchr(slash + 1, '/')) {
        *slash = '\0';
        mkdir(path, 0755);
        *slash = '/';
    }
    FILE* f = fopen(path, "w");
    if (f) {
        fprintf(f, "stub program log: %s ran\n", name);
        if (strcmp(mode, "layer") == 0) {
            fputs("[W] screenshot: renderer read-back failed, "
                  "saving the layer instead\n", f);
        }
        fclose(f);
    }
}

int main(int argc, char** argv)
{
    if (getenv("LD_TRACE_LOADED_OBJECTS")) {
        puts("\tlibc.so.6 => /lib/libc.so.6 (0x0)");
        return 0;
    }
    char mode[64] = "ok";
    FILE* m = fopen("stub-mode", "r");
    if (m) {
        if (fscanf(m, "%63s", mode) != 1) {
            strcpy(mode, "ok");
        }
        fclose(m);
    }
    if (strcmp(mode, "early") == 0) {
        return 3;
    }
    if (strcmp(mode, "layer-stdout") == 0) {
        puts("[W] screenshot: renderer read-back failed, "
             "saving the layer instead");
        fflush(stdout);
    } else {
        program_log(argv[0], mode);
    }
    if (strcmp(mode, "chatty") == 0) {
        for (int i = 0; i < 400; ++i) {
            printf("chatty line %d\n", i);
        }
        fflush(stdout);
    }
    const char* sdl = getenv("AGNUS_SDL");
    FILE* a = fopen("args.out", "a");
    if (a) {
        fprintf(a, "AGNUS_SDL=%s ARGS=[", sdl ? sdl : "<unset>");
        for (int i = 1; i < argc; ++i) {
            fprintf(a, i > 1 ? " %s" : "%s", argv[i]);
        }
        fputs("]\n", a);
        fclose(a);
    }
    if (strcmp(mode, "crash") == 0) {
        abort();
    }
    if (strncmp(mode, "hang", 4) == 0) {
        if (strcmp(mode, "hang-ignore-term") == 0) {
            signal(SIGTERM, SIG_IGN);
        }
        for (;;) {
            pause();
        }
    }
    for (int i = 1; i + 1 < argc; ++i) {
        if (strcmp(argv[i], "--screenshot") == 0) {
            FILE* out = fopen(argv[i + 1], "w");
            if (!out) {
                return 1;
            }
            fputs("BM", out);
            for (int n = 0; n < 2000; ++n) {
                fputc(n & 0xff, out);
            }
            fclose(out);
        }
    }
    return 0;
}
EOF
if ! "${CC:-cc}" -static -o "$work/fake" "$work/fake.c" 2>/dev/null; then
    echo "SKIP: no C compiler that can link statically (set CC)" >&2
    exit 77
fi

# The timeout(1) situations, as PATH directories. "none" is every tool but
# timeout; "busybox" is those plus busybox's, which signals only the launcher
# shell and so leaves the program running; "gnu" is the host's PATH; "plain" has
# a timeout without -s and -k; "noreadlink" has neither timeout nor readlink;
# "ign" is "none" with SIGTERM ignored on entry.
mkdir -p "$work/path-none" "$work/path-busybox" "$work/path-plain" "$work/path-noreadlink" "$work/path-cpfail"
for dir in /usr/bin /bin /usr/sbin /sbin; do
    for tool in "$dir"/*; do
        name=${tool##*/}
        [ "$name" = timeout ] && continue
        [ -e "$work/path-none/$name" ] || ln -s "$tool" "$work/path-none/$name" 2>/dev/null
    done
done
cp -P "$work"/path-none/* "$work/path-busybox/" 2>/dev/null
cp -P "$work"/path-none/* "$work/path-plain/" 2>/dev/null
cp -P "$work"/path-none/* "$work/path-noreadlink/" 2>/dev/null
rm -f "$work/path-noreadlink/readlink"
# "cpfail" is "none" with a cp(1) that fails for a destination named *.program.log.
cp -P "$work"/path-none/* "$work/path-cpfail/" 2>/dev/null
rm -f "$work/path-cpfail/cp"
sed "s|@REAL_CP@|$(command -v cp)|" >"$work/path-cpfail/cp" <<'EOF'
#!/bin/sh
for last; do :; done
case $last in
    *.program.log) echo "cp: cannot create $last: simulated" >&2; exit 1 ;;
esac
exec @REAL_CP@ "$@"
EOF
chmod +x "$work/path-cpfail/cp"
# A timeout(1) that takes `secs cmd` and nothing else: no -s, no -k, and so no
# KILL. The survey must not use it.
cat >"$work/path-plain/timeout" <<'EOF'
#!/bin/sh
case $1 in
    -*) echo "timeout: unrecognized option '$1'" >&2; exit 125 ;;
esac
shift
exec "$@"
EOF
chmod +x "$work/path-plain/timeout"
have_gnu_timeout=no
have_busybox_timeout=no
if command -v timeout >/dev/null 2>&1 &&
   timeout -s TERM -k 1 5 true 2>/dev/null; then
    have_gnu_timeout=yes
fi
if command -v busybox >/dev/null 2>&1 &&
   busybox timeout -s TERM -k 1 5 true 2>/dev/null; then
    ln -s "$(command -v busybox)" "$work/path-busybox/timeout"
    have_busybox_timeout=yes
fi

# A fresh ports/ tree: the generated launchers, the survey, and a stand-in in
# every program folder. $1 is the survey script's name in it.
fresh() {
    ports=$work/ports
    rm -rf "$ports" "${work:?}/home" "${work:?}/tmp"
    mkdir -p "$ports" "$work/home" "$work/tmp"
    survey=$ports/${1:-$survey_name}
    cp "$survey_src" "$survey"
    for line in $programs; do
        folder=${line%%|*}
        rest=${line#*|}
        script=${rest%%|*}
        mkdir -p "$ports/$folder"
        cp "$gen/$folder/$script" "$ports/$script"
        cp "$work/fake" "$ports/$folder/$folder.aarch64"
        echo ok >"$ports/$folder/stub-mode"
    done
}

mode_of() { # <folder> <mode>
    echo "$2" >"$ports/$1/stub-mode"
}

# Runs the survey as a frontend would: from an unrelated directory, stdout and
# stderr to /dev/null. $1 selects the timeout situation.
run_survey() {
    tm=$1
    shift
    case $tm in
        gnu) pathvar=$PATH ;;
        busybox) pathvar=$work/path-busybox ;;
        none | ign) pathvar=$work/path-none ;;
        plain) pathvar=$work/path-plain ;;
        noreadlink) pathvar=$work/path-noreadlink ;;
        cpfail) pathvar=$work/path-cpfail ;;
    esac
    (
        # A menu that starts the script with SIGTERM ignored: a shell cannot
        # trap or reset it, and the program and the launcher inherit it.
        if [ "$tm" = ign ]; then
            trap '' TERM
        fi
        cd "$work/home" &&
        env HOME="$work/home" TMPDIR="$work/tmp" PATH="$pathvar" \
            AGNUS_SURVEY_LIMIT=2 AGNUS_SURVEY_SECONDS=1 \
            AGNUS_SURVEY_SHELL="$shell" AGNUS_PORTMASTER_DIR="$work/pm" \
            "$@" "$shell" "$survey" >/dev/null 2>&1
    )
}

snapshot() {
    {
        find "$work" -print
        find "$work" -type f -exec cksum {} +
    } 2>/dev/null | sort
}

want() { # <file> <fixed string> <what>
    grep -F -e "$2" "$1" >/dev/null 2>&1 || fail "$3: '$2' not in $1"
}
refuse() { # <file> <fixed string> <what>
    if grep -F -e "$2" "$1" >/dev/null 2>&1; then
        fail "$3: '$2' is in $1"
    fi
}

# One summary row: <program> <sdl> <mode>, printed whole.
row() {
    awk -v p="$1" -v s="$2" -v m="$3" '
        /=== summary ===/ { in_summary = 1; next }
        in_summary && $1 == p && $2 == s && $3 == m { print; exit }' \
        "$ports/$survey_folder/survey.txt"
}
col() { # <n> <row text>
    col_n=$1
    shift
    printf '%s\n' "$*" | awk -v n="$col_n" '{ print $n }'
}

check_row() { # <program> <sdl> <mode> <exit> <timed out>
    r=$(row "$1" "$2" "$3")
    if [ -z "$r" ]; then
        fail "$tm: no summary row for $1 $2 $3"
        return
    fi
    [ "$(col 4 "$r")" = "$4" ] || fail "$tm: $1 $2 $3 exit is '$(col 4 "$r")', wanted $4"
    [ "$(col 5 "$r")" = "$5" ] || fail "$tm: $1 $2 $3 timed-out is '$(col 5 "$r")', wanted $5"
}

# Nothing may be left running in a program folder once the survey is over.
check_no_orphans() {
    sleep 1
    for proc in /proc/[0-9]*; do
        cwd=$(readlink "$proc/cwd" 2>/dev/null)
        case $cwd in
            "$ports"/*) fail "$tm: pid ${proc#/proc/} left running in $cwd" ;;
        esac
    done
}

# The script itself uses no scratch file: an here-document is a file in /tmp under
# an old bash, and mktemp is one by name.
if grep -v '^[[:space:]]*#' "$survey_src" | grep -e '<<' -e 'mktemp' >/dev/null 2>&1; then
    fail "the survey script has a here-document or mktemp, which can write to /tmp"
fi

# --- the survey, six situations -----------------------------------------------
startdir=$(cd "$work/home" && pwd)
for tm in gnu busybox none plain noreadlink ign; do
    case $tm in
        gnu) [ "$have_gnu_timeout" = yes ] || { echo "skip $tm: no GNU timeout"; continue; } ;;
        busybox) [ "$have_busybox_timeout" = yes ] || { echo "skip $tm: no busybox timeout"; continue; } ;;
        # Only real if the shell itself does not supply readlink: a busybox built
        # to prefer its applets finds one with no readlink on PATH, and the
        # ls -ld branch would then go unexercised and the case pass for nothing.
        noreadlink)
            if PATH=$work/path-noreadlink "$shell" -c 'command -v readlink' >/dev/null 2>&1; then
                echo "skip $tm: $shell finds readlink without one on PATH"
                continue
            fi
            ;;
    esac

    # exit 0 with a screenshot, a crash, and a hang that ignores TERM
    fresh
    mode_of orchard crash
    mode_of sprites hang-ignore-term
    mode_of coppers layer
    printf 'SPRITES_ARGS="--mine"\nAGNUS_SDL=firmware\n' >"$ports/sprites/local.env"
    # A local.env that sets neither variable the survey sets, in the ways a
    # careless grep would count: a comment, a longer name, a prefix, an
    # unrelated setting.
    printf '# AGNUS_SDL=bundled\nORCHARD_ARGS_NOT=1\nMY_AGNUS_SDL=x\nSDL_AUDIODRIVER=dummy\n' >"$ports/orchard/local.env"
    before=$keep/before.txt
    after=$keep/after.txt
    snapshot >"$before"
    started=$(date +%s)
    run_survey "$tm"
    took=$(($(date +%s) - started))
    snapshot >"$after"
    txt=$ports/$survey_folder/survey.txt
    if [ ! -f "$txt" ]; then
        fail "$tm: no survey.txt"
        continue
    fi

    # facts, shell only
    want "$txt" "date" "$tm: facts"
    want "$txt" "--- uname -a ---" "$tm: uname"
    want "$txt" "ELF class of /bin/sh" "$tm: ELF class"
    want "$txt" "--- /etc/os-release ---" "$tm: os-release"
    want "$txt" "/proc/bus/input/devices" "$tm: input devices"
    want "$txt" "/sys/class/graphics/fb0/virtual_size" "$tm: fb0 size"
    want "$txt" "--- /proc/mounts ---" "$tm: mounts"
    case $tm in
        gnu | busybox) refuse "$txt" "timeout: none" "$tm: wrongly sees no timeout" ;;
        *) want "$txt" "timeout: none" "$tm: uses the watchdog, not a timeout without -k" ;;
    esac
    want "$txt" "cwd at start: $startdir" "$tm: the menu's directory"
    [ ! -f "$ports/$survey_folder/survey.prev.txt" ] || fail "$tm: a first run left a survey.prev.txt"

    # what it says it writes, and how each run ends
    want "$txt" "Written: $survey_folder/ beside the script" "$tm: header names what it writes"
    want "$txt" "Nothing else: the firmware's files and settings are only read" "$tm: header says nothing else"
    want "$txt" "every program run has a hard limit of 2s" "$tm: header names the limit"
    want "$txt" "(--seconds 1)" "$tm: header names the live-run length"
    want "$txt" "Escape, or a window-close / SDL_QUIT" "$tm: header names Escape"
    want "$txt" "or Start (the pad's START button, or the Return key)" "$tm: header names Start"
    want "$txt" "Start+Select is not a combination of" "$tm: header does not promise Start+Select"
    refuse "$txt" "Not Start+Select" "$tm: header's old Start+Select wording"
    want "$txt" "No quit control was added" "$tm: header says none was added"
    want "$txt" "needs no quit button" "$tm: header covers agnus-probe"
    want "$txt" "coppers still reads input every frame" "$tm: header says coppers' screenshot run polls input"
    refuse "$txt" "they poll no input" "$tm: header's old screenshot wording"
    want "$txt" "Press no buttons" "$tm: header says to press no buttons in a screenshot run"
    want "$txt" "joystick button 7 as Start, a guess" "$tm: header names the unmapped-pad fallback"
    want "$txt" "sends KILL to every process whose working directory" "$tm: header says what ends a run"
    want "$txt" "Whether anything reached" "$tm: summary does not call a screenshot a working run"
    refuse "$txt" "a run that worked" "$tm: summary's old wording"

    # the programs that behave
    check_row coppers firmware screenshot 0 no
    check_row coppers bundled screenshot 0 no
    check_row coppers firmware live 0 no
    check_row coppers bundled live 0 no
    check_row agnus-probe firmware probe 0 no
    check_row agnus-probe bundled probe 0 no
    bytes=$(col 6 "$(row coppers firmware screenshot)")
    [ "${bytes:-0}" -ge 1000 ] 2>/dev/null || fail "$tm: coppers screenshot is '$bytes' bytes"
    [ -f "$ports/$survey_folder/coppers-firmware.bmp" ] || fail "$tm: no screenshot file"
    [ -f "$ports/$survey_folder/coppers-bundled.bmp" ] || fail "$tm: no bundled screenshot file"

    # the crash is recorded and the survey goes on
    r=$(row orchard firmware screenshot)
    if [ -z "$r" ] || [ "$(col 4 "$r")" = 0 ] || [ "$(col 5 "$r")" != no ]; then
        fail "$tm: orchard crash row is '$r'"
    fi
    [ "$(col 6 "$r")" = 0 ] || fail "$tm: a crashed screenshot run reports '$(col 6 "$r")' bytes"
    r=$(row orchard bundled live)
    if [ -z "$r" ] || [ "$(col 4 "$r")" = 0 ]; then
        fail "$tm: orchard bundled live row is '$r'"
    fi

    # the hang is killed by the limit, and does not stop the survey
    for sdl in firmware bundled; do
        for m in screenshot live; do
            r=$(row sprites "$sdl" "$m")
            if [ -z "$r" ] || [ "$(col 5 "$r")" != yes ] || [ "$(col 4 "$r")" = 0 ]; then
                fail "$tm: sprites $sdl $m is '$r', wanted a timed-out non-zero exit"
            fi
        done
    done
    [ "$took" -lt 120 ] || fail "$tm: the survey took ${took}s"
    # The sweep found the hung program with no readlink, through ls -ld.
    if [ "$tm" = noreadlink ]; then
        want "$txt" "killing pid" "$tm: the sweep found nothing through ls -ld"
    fi
    check_no_orphans

    # what each program was handed
    want "$ports/sprites/args.out" "AGNUS_SDL=firmware ARGS=[--mine]" "$tm: local.env's arguments win"
    refuse "$ports/sprites/args.out" "--seconds" "$tm: survey arguments beat local.env"
    want "$ports/orchard/args.out" "AGNUS_SDL=bundled ARGS=[--verbose --frames 30 --screenshot ../$survey_folder/orchard-bundled.bmp]" \
        "$tm: bundled screenshot arguments"
    want "$ports/orchard/args.out" "AGNUS_SDL=firmware ARGS=[--verbose --seconds 1]" \
        "$tm: live arguments"
    want "$ports/agnus-probe/args.out" "AGNUS_SDL=bundled ARGS=[]" "$tm: probe is run bare"

    # logs and notes
    want "$ports/$survey_folder/coppers-firmware-screenshot.log" "=== Coppers launch ===" \
        "$tm: copy of log.txt"
    r=$(row sprites firmware screenshot)
    case $r in
        *"local.env sets AGNUS_SDL"*"local.env sets SPRITES_ARGS"*) ;;
        *) fail "$tm: local.env's two settings are not both named: '$r'" ;;
    esac
    for m in screenshot live; do
        r=$(row orchard firmware "$m")
        case $r in
            *"local.env sets"*) fail "$tm: a local.env that sets neither is reported: '$r'" ;;
        esac
    done
    r=$(row coppers firmware screenshot)
    case $r in
        *"local.env"*) fail "$tm: no local.env, yet one is reported: '$r'" ;;
    esac
    # coppers' screenshot is its own layer when the renderer cannot read back
    case $r in
        *"screenshot is the program's own layer"*) ;;
        *) fail "$tm: coppers' read-back fallback is not in the note column: '$r'" ;;
    esac
    r=$(row orchard firmware screenshot)
    case $r in
        *"own layer"*) fail "$tm: a program that did not fall back is said to have: '$r'" ;;
    esac

    # a program's own log is copied after each run, including one that was cut
    # off before its launcher could fold the log into log.txt
    want "$ports/$survey_folder/coppers-firmware-screenshot.program.log" "stub program log: coppers ran" \
        "$tm: copy of the program's log"
    want "$ports/$survey_folder/sprites-firmware-screenshot.program.log" "stub program log: sprites ran" \
        "$tm: the program log of a run cut off at the limit"
    want "$ports/$survey_folder/orchard-bundled-live.program.log" "stub program log: orchard ran" \
        "$tm: the program log of a crashed run"
    want "$txt" "(not in log.txt: the launcher did not get to fold it in)" "$tm: survey.txt shows an unfolded program log"
    want "$txt" "(already in log.txt above)" "$tm: survey.txt does not repeat a folded program log"
    [ ! -e "$ports/$survey_folder/agnus-probe-firmware-probe.program.log" ] ||
        fail "$tm: a program log was copied for the probe, which has none"
    want "$txt" "SDL2 linked in" "$tm: static SDL2 noted"

    # nothing outside the survey folder and the programs' own folders changed
    changed=$(diff "$before" "$after" | sed -n 's/^[<>] //p' | sed 's/^[0-9]* [0-9]* //' | sort -u)
    stray=$(printf '%s\n' "$changed" | grep -v -e '^$' \
        -e "^$ports/$survey_folder\$" -e "^$ports/$survey_folder/" \
        -e "^$ports/[^/]*/log.txt\$" -e "^$ports/[^/]*/args.out\$" -e "^$ports/[^/]*/run.out\$" \
        -e "^$ports/[^/]*/\.local\$" -e "^$ports/[^/]*/\.local/")
    [ -z "$stray" ] || fail "$tm: the survey changed files outside its folder: $stray"
    [ ! -e "$ports/$survey_folder/.results" ] || fail "$tm: scratch file .results left behind"
    [ ! -e "$ports/$survey_folder/.table" ] || fail "$tm: scratch file .table left behind"
done

# --- a re-run, and a bundle missing a program, under a name with spaces ----------
# Run one: every program there. Run two: sprites gone, orchard exiting before it
# writes a program log, coppers filling log.txt past the survey's 300 lines. What
# the first run left under the names the second would use must not survive it.
fresh "0 AGNUS Survey.sh"
tm=none
run_survey none
cp "$ports/$survey_folder/survey.txt" "$keep/first-run.txt" 2>/dev/null
sv=$ports/$survey_folder
for stale in sprites-firmware-screenshot.log sprites-firmware-screenshot.program.log \
    sprites-bundled-live.program.log sprites-firmware.bmp \
    orchard-firmware-screenshot.program.log orchard-bundled-live.program.log \
    orchard-firmware.bmp; do
    [ -f "$sv/$stale" ] || fail "re-run set-up: the first run left no $stale"
done
rm -rf "${ports:?}/sprites" "${ports:?}/Sprites.sh"
mode_of orchard early
mode_of coppers chatty
snapshot >"$keep/before.txt"
run_survey none
snapshot >"$keep/after.txt"
txt=$ports/$survey_folder/survey.txt
# A re-run keeps the run before it, once.
if [ ! -f "$sv/survey.prev.txt" ] ||
   ! cmp -s "$keep/first-run.txt" "$sv/survey.prev.txt"; then
    fail "a re-run did not keep the previous survey.txt as survey.prev.txt"
fi
if [ -f "$txt" ]; then
    check_row coppers firmware screenshot 0 no
    r=$(row sprites firmware live)
    case $r in
        *skipped*) ;;
        *) fail "a missing program is not recorded as skipped: '$r'" ;;
    esac
    [ ! -e "$ports/sprites-launcher-error.txt" ] || fail "a note was written for a program that is not there"
    # Nothing of the first run is left under a name the second run owns: not for
    # the program that is gone, and not for the one that failed before main().
    for gone in sprites-firmware-screenshot.log sprites-firmware-screenshot.program.log \
        sprites-bundled-live.program.log sprites-firmware.bmp sprites-bundled.bmp \
        orchard-firmware-screenshot.program.log orchard-bundled-live.program.log \
        orchard-firmware.bmp orchard-bundled.bmp; do
        [ ! -e "$sv/$gone" ] || fail "re-run: $gone survives from the first run"
    done
    want "$sv/orchard-firmware-screenshot.log" "--- exited 3 ---" "re-run: this run's log.txt copy"
    refuse "$sv/orchard-firmware-screenshot.log" "stub program log" "re-run: the first run's program log in this run's log.txt copy"
    want "$sv/coppers-firmware-screenshot.program.log" "stub program log: coppers ran" "re-run: this run's program log"
    refuse "$txt" "(already in log.txt above)" "re-run: a program log past the cut of log.txt is said to be above"
    want "$txt" "(in log.txt, past the 300 lines printed above: see the copy)" "re-run: the fold past the cut"
    want "$txt" "... cut at 300 lines; the copy has the rest" "re-run: the cut is announced"
    r=$(row orchard firmware screenshot)
    [ "$(col 4 "$r")" = 3 ] || fail "re-run: orchard exit is '$(col 4 "$r")', wanted 3"
else
    fail "no survey.txt from a script whose name has spaces"
fi
changed=$(diff "$keep/before.txt" "$keep/after.txt" | sed -n 's/^[<>] //p' | sed 's/^[0-9]* [0-9]* //' | sort -u |
    grep -v -e '^$' -e "^$ports/$survey_folder" -e "^$ports/[^/]*/log.txt\$" \
        -e "^$ports/[^/]*/args.out\$" -e "^$ports/[^/]*/\.local")
[ -z "$changed" ] || fail "re-run: files changed outside the survey folder: $changed"

# --- a re-run that is cut short: nothing is left of the runs it never reached ----
# Run one: every program there. Run two: TERM sent to the survey once it has
# finished agnus-probe, while coppers (which hangs) holds it. The first run's
# files for orchard and sprites, which run two never gets to, must be gone.
fresh
tm=none
run_survey none
sv=$ports/$survey_folder
for stale in orchard-firmware-screenshot.log orchard-bundled-live.program.log \
    orchard-firmware.bmp sprites-firmware-screenshot.log \
    sprites-bundled-live.program.log sprites-bundled.bmp \
    coppers-bundled-live.log; do
    [ -f "$sv/$stale" ] || fail "cut-short set-up: the first run left no $stale"
done
mode_of coppers hang
# What marks that run two got past agnus-probe must not be run one's.
rm -f "$sv/agnus-probe-bundled-probe.log"
sv_phys=$(cd "$sv" && pwd -P)
run_survey none &
bg=$!
survey_pid=
tries=0
while [ -z "$survey_pid" ] && [ "$tries" -lt 40 ]; do
    sleep 1
    tries=$((tries + 1))
    [ -f "$sv/agnus-probe-bundled-probe.log" ] || continue
    # The survey itself, not a child or the shell that started it: its working
    # directory is the survey folder and its command line names the script. A
    # forked child has a larger pid.
    survey_pid=$(
        for proc in /proc/[0-9]*; do
            [ "$(readlink "$proc/cwd" 2>/dev/null)" = "$sv_phys" ] || continue
            if tr '\0' '\n' <"$proc/cmdline" 2>/dev/null | grep -x -F -e "$survey" >/dev/null 2>&1; then
                echo "${proc#/proc/}"
            fi
        done | sort -n | head -n 1
    )
done
if [ -z "$survey_pid" ]; then
    fail "cut short: the survey was not found past agnus-probe"
else
    kill -TERM "$survey_pid" 2>/dev/null
fi
wait "$bg" 2>/dev/null
# The watchdog does not reach a program it never got to wait for.
for proc in /proc/[0-9]*; do
    case $(readlink "$proc/cwd" 2>/dev/null) in
        "$ports"/*) kill -KILL "${proc#/proc/}" 2>/dev/null ;;
    esac
done
txt=$sv/survey.txt
if [ -f "$txt" ]; then
    want "$txt" "=== summary ===" "cut short: the summary is written on an early exit"
    want "$txt" "finished:" "cut short: the survey ended through finish"
    r=$(row agnus-probe bundled probe)
    [ -n "$r" ] || fail "cut short: no agnus-probe row"
    r=$(row orchard firmware screenshot)
    [ -z "$r" ] || fail "cut short: orchard was reached ($r), so the case proves nothing"
else
    fail "cut short: no survey.txt"
fi
for gone in orchard-firmware-screenshot.log orchard-firmware-screenshot.program.log \
    orchard-bundled-live.log orchard-bundled-live.program.log \
    orchard-firmware.bmp orchard-bundled.bmp \
    sprites-firmware-screenshot.log sprites-bundled-live.program.log \
    sprites-firmware.bmp sprites-bundled.bmp \
    coppers-bundled.bmp coppers-bundled-live.log; do
    [ ! -e "$sv/$gone" ] || fail "cut short: $gone survives from the first run"
done
[ -f "$sv/survey.prev.txt" ] || fail "cut short: the first run's survey.txt was not kept"

# --- the note column: each cause is kept; the read-back line is found in log.txt too
# cp(1) fails for every program log copy. coppers prints its read-back failure to
# stdout instead of logging it, so only log.txt has it.
fresh
mode_of coppers layer-stdout
tm=cpfail
run_survey cpfail
txt=$ports/$survey_folder/survey.txt
if [ -f "$txt" ]; then
    want "$txt" "the program's log could not be copied" "cp failure: said in survey.txt"
    r=$(row orchard firmware screenshot)
    case $r in
        *"program log not copied; SDL2 linked in"*) ;;
        *) fail "cp failure: the note was overwritten: '$r'" ;;
    esac
    [ ! -e "$ports/$survey_folder/orchard-firmware-screenshot.program.log" ] ||
        fail "cp failure: a partial copy of the program log was left"
    r=$(row coppers firmware screenshot)
    case $r in
        *"SDL2 linked in"*"screenshot is the program's own layer"*) ;;
        *) fail "read-back failure in log.txt only: not in the note column: '$r'" ;;
    esac
else
    fail "cp failure: no survey.txt"
fi

# --- a script that is not beside a bundle: refused, and nothing is written --------
# A menu that sources the script, or runs a copy of it from somewhere else, gives
# a $0 whose folder holds no launcher.
for odd in "$work/odd/empty" "$work/tmp"; do
    fresh
    mkdir -p "$odd"
    cp "$survey_src" "$odd/$survey_name"
    find "$work" -print 2>/dev/null | sort >"$keep/odd-before.txt"
    if ( cd "$work/home" && AGNUS_SURVEY_SHELL="$shell" "$shell" "$odd/$survey_name" ) 2>"$work/err.txt" >/dev/null; then
        fail "a survey with no launcher beside it exited 0 ($odd)"
    fi
    want "$work/err.txt" "is not the bundle's folder; nothing was written" "no launcher beside it ($odd)"
    find "$work" -print 2>/dev/null | sort >"$keep/odd-after.txt"
    # err.txt is this test's own capture of stderr.
    added=$(diff "$keep/odd-before.txt" "$keep/odd-after.txt" | sed -n 's/^> //p' | grep -v -e "^$work/err.txt\$")
    [ -z "$added" ] || fail "a refused survey wrote something ($odd): $added"
done

# --- a card that cannot be written: one line on stderr, nothing written ----------
if [ "$(id -u)" -ne 0 ]; then
    fresh
    chmod a-w "$ports"
    if ( cd "$work/home" && AGNUS_SURVEY_SHELL="$shell" "$shell" "$survey" ) 2>"$work/err.txt"; then
        fail "a survey that cannot write its folder exited 0"
    fi
    want "$work/err.txt" "cannot write" "read-only card message"
    chmod u+w "$ports"
    [ ! -e "$ports/$survey_folder" ] || fail "read-only card: a folder was made"
fi

if [ "$failures" -ne 0 ]; then
    echo "$failures check(s) failed ($shell)" >&2
    exit 1
fi
echo "survey checks passed ($shell)"
