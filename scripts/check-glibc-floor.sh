#!/usr/bin/env bash
# Report the highest GLIBC_x.y symbol version each ELF file needs, and fail if
# any of them is above the floor.
#
#   check-glibc-floor.sh [--max 2.31] FILE...
#
# The floor defaults to 2.31, the glibc of the Debian 11 sysroot the shippable
# h700 build links against (devices/docker/h700.Dockerfile), and PortMaster's
# documented minimum. A binary needing GLIBC_2.32 or later will not load on a
# firmware whose libc is older:
#
#   ./game: /lib/libc.so.6: version `GLIBC_2.36' not found
#
# What is read is the version-needs table (.gnu.version_r), i.e. what the
# dynamic loader will demand, not the symbols the file merely contains. A
# statically linked executable has no such table and reports "none".
#
# Also listed, as information and never as a failure, are the NEEDED entries
# that are not glibc's own: a handheld firmware has no obligation to ship
# libstdc++.so.6 or libgcc_s.so.1 at the version GCC 12 emitted.
#
# Exit status: 0 every file is at or below the floor, 1 at least one is above
# it, 2 the arguments or a file are unusable, or readelf's output could not be
# read (a dynamically linked glibc binary that needs no GLIBC_ version at all
# does not exist, so that result is a parse failure and never a pass).

set -euo pipefail

# readelf's headings are translatable and are matched below as English.
export LC_ALL=C

usage()
{
    cat <<EOF
usage: ${0##*/} [--max X.Y] FILE...

  --max X.Y   highest GLIBC version allowed. Default: 2.31
EOF
}

max=2.31
files=()

while (($#)); do
    case $1 in
        --max)     max=${2:?--max needs a version}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        --)        shift; files+=("$@"); break ;;
        -*)        echo "error: unknown option $1" >&2; usage >&2; exit 2 ;;
        *)         files+=("$1"); shift ;;
    esac
done

((${#files[@]})) || { usage >&2; exit 2; }
[[ $max =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] ||
    { echo "error: --max wants a version like 2.31, not '$max'" >&2; exit 2; }

readelf=${AGNUS_TOOLCHAIN_PREFIX:-aarch64-linux-gnu-}readelf
command -v "$readelf" >/dev/null 2>&1 || readelf=readelf
command -v "$readelf" >/dev/null 2>&1 ||
    { echo "error: no readelf on PATH (apt install binutils-aarch64-linux-gnu)" >&2; exit 2; }

# a >= b under version ordering
version_gt()
{
    [[ $1 != "$2" && $(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1) == "$1" ]]
}

status=0

for f in "${files[@]}"; do
    [[ -f $f ]] || { echo "error: $f: not a file" >&2; exit 2; }

    # Compared as bytes: the magic is not valid in any locale.
    magic=$(LC_ALL=C head -c 4 -- "$f" | od -An -c | tr -d ' ')
    [[ $magic == '177ELF' ]] || { echo "error: $f: not an ELF file" >&2; exit 2; }

    # "Version needs section" entries carry "Name: GLIBC_2.34"; the version
    # definition section of a shared object carries the same word, and is not
    # what the loader demands, so it is skipped.
    vtable=$("$readelf" -V -- "$f") ||
        { echo "error: $f: $readelf -V failed" >&2; exit 2; }
    dtable=$("$readelf" -d -- "$f") ||
        { echo "error: $f: $readelf -d failed" >&2; exit 2; }

    versions=$(awk '
        /^Version needs section/      { on = 1; next }
        /^Version (definition|symbols) section/ { on = 0; next }
        on && /Name: GLIBC_[0-9]/ {
            for (i = 1; i <= NF; i++)
                if ($i ~ /^GLIBC_[0-9]/) print substr($i, 7)
        }' <<<"$vtable" | sort -uV)

    highest=
    [[ -z $versions ]] || highest=$(tail -n 1 <<<"$versions")

    linked=$(sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' <<<"$dtable")

    # A dynamic glibc binary always needs a versioned symbol (__libc_start_main
    # at the least), so libc.so.6 with no version parsed means the table was not
    # understood, not that the binary is clean.
    if [[ -z $versions ]] && grep -qx 'libc\.so\.6' <<<"$linked"; then
        echo "error: $f: could not read version needs (libc.so.6 is NEEDED," \
             "but no GLIBC_ version was parsed)" >&2
        exit 2
    fi

    needed=$(grep -Ev '^(libc\.so\.6|libm\.so\.6|libdl\.so\.2|libpthread\.so\.0|librt\.so\.1|ld-linux-aarch64\.so\.1)$' <<<"$linked" || true)

    if [[ -z $highest ]]; then
        printf '%s: GLIBC none (no versioned glibc symbols needed) ok\n' "$f"
    elif version_gt "$highest" "$max"; then
        printf '%s: GLIBC_%s > %s FAIL\n' "$f" "$highest" "$max"
        status=1
        # Which versions are in play helps find the offending call.
        printf '    needs: GLIBC_%s\n' "${versions//$'\n'/ GLIBC_}"
    else
        printf '%s: GLIBC_%s <= %s ok\n' "$f" "$highest" "$max"
    fi

    if [[ -n $needed ]]; then
        printf '    note: also NEEDED, which the firmware must provide: %s\n' \
            "$(tr '\n' ' ' <<<"$needed")"
    fi
done

exit "$status"
