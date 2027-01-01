#!/usr/bin/env bash
# Tests for check-glibc-floor.sh, against a stand-in readelf that prints what
# the real one prints, so the cases do not depend on what the host's binutils
# or locale happen to produce.
#
#   test-check-glibc-floor.sh
#
# Exit status: 0 every case passed, 1 at least one failed.

set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
script=$here/check-glibc-floor.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

failed=0

# expect NAME WANT_STATUS WANT_OUTPUT_REGEX -- ARGS...
expect()
{
    local name=$1 want=$2 pattern=$3 got out
    shift 4
    got=0
    out=$("$@" 2>&1) || got=$?
    if [[ $got -ne $want ]] || ! grep -Eq -- "$pattern" <<<"$out"; then
        printf 'FAIL %s: status %s (want %s), output:\n%s\n' \
            "$name" "$got" "$want" "$out"
        failed=1
    else
        printf 'ok   %s\n' "$name"
    fi
}

# What readelf prints for -d and -V, per fixture: the file's name selects.
cat >"$work/readelf" <<'SH'
#!/usr/bin/env bash
# Translated when the locale is not C, as the real one is: a script that does
# not pin the locale will not find these headings.
mode=$1; file=${@: -1}; name=${file##*/}
if [[ ${LC_ALL:-} != C ]]; then
    case $mode in
        -V) echo "Section de version : necessaire ... Nom : GLIBC_2.36"; exit 0 ;;
        -d) echo "Bibliotheque partagee : [libc.so.6]"; exit 0 ;;
    esac
fi
needs_dir=${FIXTURES:?}
case $mode in
    -V) [[ $name == broken ]] && exit 1; cat "$needs_dir/$name.V" ;;
    -d) [[ $name == broken ]] && exit 1; cat "$needs_dir/$name.d" ;;
esac
SH
chmod +x "$work/readelf"

fixtures=$work/fixtures
mkdir "$fixtures"

# fixture NAME NEEDED_LIBS... : the version-needs table lists whatever is in
# $fixtures/NAME.versions, one GLIBC_x.y per line.
fixture()
{
    local name=$1; shift
    printf '\177ELF\2\1\1\0 not a real ELF, only its magic is read\n' >"$work/$name"
    {
        echo "Dynamic section at offset 0x1000 contains ${#} entries:"
        local lib
        for lib; do
            echo " 0x0000000000000001 (NEEDED)             Shared library: [$lib]"
        done
    } >"$fixtures/$name.d"
    {
        echo
        if [[ -s $fixtures/$name.versions ]]; then
            echo "Version needs section '.gnu.version_r' contains 1 entry:"
            echo " Addr: 0x0000000000000400  Offset: 0x000400  Link: 6 (.dynstr)"
            echo "  000000: Version: 1  File: libc.so.6  Cnt: 1"
            while read -r v; do
                echo "  0x0010:   Name: $v  Flags: none  Version: 2"
            done <"$fixtures/$name.versions"
        else
            echo "No version information found in this file."
        fi
    } >"$fixtures/$name.V"
}

printf 'GLIBC_2.17\nGLIBC_2.31\n' >"$fixtures/ok31.versions"
fixture ok31 libc.so.6
printf 'GLIBC_2.17\nGLIBC_2.36\n' >"$fixtures/new36.versions"
fixture new36 libc.so.6
: >"$fixtures/unparsed.versions"
fixture unparsed libc.so.6 libm.so.6
: >"$fixtures/static.versions"
fixture static
printf 'GLIBC_2.2.5\n' >"$fixtures/withsdl.versions"
fixture withsdl libc.so.6 libSDL2-2.0.so.0
printf '\177ELF' >"$work/broken"

# shellcheck disable=SC2317  # called through expect
run() { FIXTURES=$fixtures WREEL_TOOLCHAIN_PREFIX="$work/" "$script" "$@"; }

expect 'a binary at the floor passes' 0 'GLIBC_2\.31 <= 2\.31 ok' -- \
    run "$work/ok31"
expect 'a 2.36 binary fails the 2.31 floor' 1 'GLIBC_2\.36 > 2\.31 FAIL' -- \
    run "$work/new36"
expect 'a 2.36 binary passes a 2.36 floor' 0 'GLIBC_2\.36 <= 2\.36 ok' -- \
    run --max 2.36 "$work/new36"
expect 'a static binary reports none and passes' 0 'GLIBC none .* ok' -- \
    run "$work/static"
expect 'libc.so.6 NEEDED with nothing parsed is not a pass' 2 \
    'could not read version needs' -- run "$work/unparsed"
expect 'the unreadable file is named' 2 'unparsed' -- run "$work/unparsed"
expect 'a readelf that fails is named' 2 'broken: .*failed' -- \
    run "$work/broken"
expect 'a translated locale does not hide a 2.36 binary' 1 'FAIL' -- \
    env LC_ALL=fr_FR.UTF-8 LANG=fr_FR.UTF-8 FIXTURES="$fixtures" \
        WREEL_TOOLCHAIN_PREFIX="$work/" "$script" "$work/new36"
expect 'non-glibc NEEDED entries are listed' 0 'also NEEDED.*libSDL2' -- \
    run "$work/withsdl"
expect 'a non-ELF file is refused' 2 'not an ELF' -- run "$here/$(basename "$0")"

exit "$failed"
