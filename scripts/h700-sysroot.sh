#!/usr/bin/env bash
# Build the Debian 11 (bullseye) arm64 sysroot the shippable h700 build links
# against, in steps that are deliberately separate:
#
#   h700-sysroot-fetch.sh     the ONLY step that needs the network, and a
#                             self-contained script an operator can read whole.
#                             `h700-sysroot.sh fetch ARGS` just runs it.
#   h700-sysroot.sh resolve   offline: what an edited package list resolves to
#                             against the index fetch cached, which dependencies
#                             are unmet, and the URL and SHA256 of each .deb
#                             still to download (it runs fetch --offline).
#   h700-sysroot.sh assemble  offline: unpack, make symlinks sysroot-relative,
#                             check the linker scripts, and prove that the
#                             cross compiler links and runs against the result.
#
# Why bullseye: its glibc, 2.31, is the floor PortMaster documents. A binary
# linked against Debian 12's 2.36 asks the loader for GLIBC_2.36 symbols and
# will not start on a firmware with an older libc. So both halves of the build
# come from bullseye, fetched from one pinned snapshot:
#
#   sysroot    arm64: glibc, the kernel headers, and the headers, .pc files and
#              .so symlinks of the libraries SDL2 dlopen()s. SDL2 itself is
#              built from the pinned source. (h700-sysroot.packages)
#   toolchain  amd64: bullseye's own GCC 10 aarch64 cross compiler, whose
#              static libstdc++ and libgcc were built against glibc 2.31. Debian
#              12's GCC 12 runtime references glibc 2.35/2.36 symbols that no
#              static link removes. (h700-toolchain.packages) The assembler and
#              linker are the host's binutils.
#
# Each package list has its own lock; fetch checks every byte (see its header)
# and assemble re-checks each .deb against the lock before unpacking it.
#
# Layout, DEST defaulting to ${WREEL_SYSROOT_CACHE:-~/.cache/wreel-sysroot}:
#
#   DEST/h700-bullseye/debs/*.deb
#   DEST/h700-bullseye/index/         InRelease, Packages.* as verified
#   DEST/h700-bullseye/h700-bullseye.lock   what the sysroot fetch resolved
#   DEST/h700-bullseye/h700-toolchain.lock  what the toolchain fetch resolved
#   DEST/h700-bullseye/sysroot/       assemble's output; -DWREEL_SYSROOT=...
#   DEST/h700-bullseye/toolchain/     assemble's output; the compiler is
#                                     toolchain/usr/bin/aarch64-linux-gnu-g++, so
#                                     -DWREEL_TOOLCHAIN_PREFIX=toolchain/usr/bin/aarch64-linux-gnu-

set -euo pipefail
# Locks are written under C collation (the fetch script's); read them under it.
export LC_ALL=C

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# Only the tests change this; a real build is always bullseye.
suite=${WREEL_SYSROOT_SUITE:-bullseye}
default_packages=$here/h700-sysroot.packages
default_lock=$here/h700-sysroot.lock
default_tc_packages=$here/h700-toolchain.packages
default_tc_lock=$here/h700-toolchain.lock

usage()
{
    cat <<EOF
usage: ${0##*/} fetch    ARGS...   runs h700-sysroot-fetch.sh ARGS...
       ${0##*/} resolve  ARGS...   runs h700-sysroot-fetch.sh --offline ARGS...
       ${0##*/} assemble [--dest DIR] [--packages FILE] [--lock FILE]
                         [--toolchain-packages FILE] [--toolchain-lock FILE]
                         [--no-lock] [--no-verify]

  --dest DIR      cache root. Default: \$WREEL_SYSROOT_CACHE, else
                  \${XDG_CACHE_HOME:-\$HOME/.cache}/wreel-sysroot
  --packages FILE package list. Default: h700-sysroot.packages beside this script
  --lock FILE     pinned versions and SHA256s. Default: h700-sysroot.lock beside
                  this script, if it exists, else the lock the last fetch wrote
  --toolchain-packages FILE, --toolchain-lock FILE
                  the same for the toolchain (h700-toolchain.packages, .lock)
  --no-lock       use the locks the last fetches wrote, not the committed ones
  --no-verify     skip the compile/link/qemu proof

assemble needs dpkg-deb and the host's aarch64-linux-gnu-as and -ld
(binutils-aarch64-linux-gnu); qemu-aarch64-static is used if present. Both
fetches (h700-sysroot-fetch.sh, once per package list) come first.
EOF
}

die()  { echo "error: $*" >&2; exit 1; }
note() { echo "$*"; }
need()
{
    local t
    for t in "$@"; do
        command -v "$t" >/dev/null 2>&1 || die "$t not found on PATH"
    done
}

# --- arguments ----------------------------------------------------------------

cmd=${1:-}
case $cmd in
    fetch)    shift; exec "$here/h700-sysroot-fetch.sh" "$@" ;;
    resolve)  shift; exec "$here/h700-sysroot-fetch.sh" --offline "$@" ;;
    assemble) shift ;;
    -h|--help|help) usage; exit 0 ;;
    *)        usage >&2; exit 2 ;;
esac

dest=${WREEL_SYSROOT_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/wreel-sysroot}
packages_file=$default_packages
tc_packages_file=$default_tc_packages
lock_file=
tc_lock_file=
no_lock=0
verify=1

while (($#)); do
    case $1 in
        --dest)     dest=${2:?--dest needs a directory}; shift 2 ;;
        --packages) packages_file=${2:?--packages needs a file}; shift 2 ;;
        --lock)     lock_file=${2:?--lock needs a file}; shift 2 ;;
        --toolchain-packages) tc_packages_file=${2:?needs a file}; shift 2 ;;
        --toolchain-lock)     tc_lock_file=${2:?needs a file}; shift 2 ;;
        --no-lock)  no_lock=1; shift ;;
        --no-verify) verify=0; shift ;;
        -h|--help)  usage; exit 0 ;;
        *)          usage >&2; exit 2 ;;
    esac
done

root=$dest/h700-bullseye
debs=$root/debs
resolved_lock=$root/h700-bullseye.lock
resolved_tc_lock=$root/h700-toolchain.lock
sysroot=$root/sysroot
toolchain=$root/toolchain

snapshot_of()
{
    [[ -r $1 ]] || die "cannot read $1"
    awk '$1 == "snapshot" { print $2; exit }' "$1"
}
snapshot=$(snapshot_of "$packages_file")
[[ $snapshot =~ ^[0-9]{8}T[0-9]{6}Z$ ]] ||
    die "$packages_file: needs a 'snapshot YYYYMMDDTHHMMSSZ' line"
[[ $(snapshot_of "$tc_packages_file") == "$snapshot" ]] ||
    die "$tc_packages_file names another snapshot than $(basename "$packages_file")"

# pick_lock GIVEN COMMITTED RESOLVED
pick_lock()
{
    if ((no_lock)); then echo "$3"
    elif [[ -n $1 ]]; then echo "$1"
    elif [[ -f $2 ]]; then echo "$2"
    else echo "$3"; fi
}

work=
cleanup()
{
    if [[ -n $work && -d $work ]]; then
        rm -rf -- "$work"
    fi
}
trap cleanup EXIT

sha256_of() { sha256sum -- "$1" | cut -d' ' -f1; }

# --- assemble ------------------------------------------------------------------

# Rewrite every absolute symlink under $1 to a relative one that stays inside
# $1. An absolute target is the target's own view of the filesystem; here it
# would point at the host's.
relink()
{
    local stage=$1 link target dir rel fixed=0
    while IFS= read -r -d '' link; do
        target=$(readlink -- "$link")
        [[ $target == /* ]] || continue
        dir=$(dirname -- "$link")
        rel=$(realpath -m -s --relative-to="$dir" -- "$stage$target")
        ln -sfn -- "$rel" "$link"
        fixed=$((fixed + 1))
    done < <(find "$stage" -type l -print0)
    note "  made $fixed absolute symlinks relative"
}

# Every symlink must resolve inside the tree. In a sysroot a dangling one under
# lib/ is fatal: it is how SDL's configure loses libdrm.so and quietly drops a
# driver. With a second argument (the toolchain) dangling ones are only listed:
# the compiler has links to host libraries (libcc1) that are not in the tree.
check_links()
{
    local stage=$1 lenient=${2:-} link resolved fatal=0 warn=0 real
    real=$(realpath -- "$stage")
    while IFS= read -r -d '' link; do
        resolved=$(realpath -m -- "$link")
        if [[ $resolved != "$real"/* ]]; then
            echo "  escapes  ${link#"$stage"/} -> $(readlink -- "$link")" >&2
            fatal=$((fatal + 1))
        elif [[ ! -e $resolved ]]; then
            case ${link#"$stage"/} in
                lib/*|usr/lib/*)
                    if [[ -n $lenient ]]; then
                        echo "  dangling (ignored) ${link#"$stage"/} -> $(readlink -- "$link")"
                        warn=$((warn + 1))
                    else
                        echo "  dangling ${link#"$stage"/} -> $(readlink -- "$link")" >&2
                        fatal=$((fatal + 1))
                    fi ;;
                *)
                    echo "  dangling (ignored) ${link#"$stage"/} -> $(readlink -- "$link")"
                    warn=$((warn + 1)) ;;
            esac
        fi
    done < <(find "$stage" -type l -print0)
    ((fatal == 0)) || die "$fatal symlinks do not resolve inside the tree (listed above)"
    note "  no symlink leaves the tree ($warn dangling ones ignored)"
}

# libc.so and friends are text files. ld reads absolute paths in a script that
# sits inside the sysroot as sysroot-relative ones; this checks that each such
# path exists in the tree, which is what makes that true. check_toolchain
# proves it with the real linker.
check_linker_scripts()
{
    local stage=$1 f p bad=0 n=0 d
    for d in lib/aarch64-linux-gnu usr/lib/aarch64-linux-gnu usr/lib lib; do
        [[ -d $stage/$d ]] || continue
        while IFS= read -r -d '' f; do
            # An ELF or archive is not a script; a script is short plain text.
            [[ $(LC_ALL=C head -c 4 -- "$f" | od -An -c | tr -d ' ') == '177ELF' ]] && continue
            [[ $(wc -c <"$f") -lt 2048 ]] || continue
            grep -q 'GROUP\|INPUT' "$f" || continue
            n=$((n + 1))
            while IFS= read -r p; do
                if [[ -e $stage$p || -L $stage$p ]]; then
                    note "  script  ${f#"$stage"/}: $p ok"
                else
                    echo "  script  ${f#"$stage"/}: $p MISSING" >&2
                    bad=$((bad + 1))
                fi
            done < <(grep -oE '/(usr/)?lib[^ ()]*' "$f")
        done < <(find "$stage/$d" -maxdepth 1 -name '*.so' -type f -print0)
    done
    ((bad == 0)) || die "$bad linker-script paths do not exist in the sysroot"
    ((n > 0)) || die "no linker script found (libc.so); is libc6-dev in the sysroot?"
}

# check_lock LOCK PACKAGES-FILE
check_lock()
{
    [[ -f $1 ]] || die "no lock file $1: run '$here/h700-sysroot-fetch.sh --dest $dest --packages $2' first"
    [[ $(grep -c '^pkg ' "$1") -gt 0 ]] || die "$1 lists no packages"
    [[ $(awk '$1 == "snapshot" { print $2 }' "$1") == "$(snapshot_of "$2")" ]] ||
        die "$1 was resolved for a different snapshot than $(basename "$2") names"
}

# unpack LOCK STAGE MANIFEST CXX: check each .deb against LOCK, unpack it into
# STAGE, list it in MANIFEST. Sets $unpacked.
# A C++ library is refused unless CXX is "yes": the sysroot must not hold one.
unpack()
{
    local lock=$1 stage=$2 manifest=$3 cxx=$4 tag name ver sha fn file
    unpacked=0
    : >"$manifest"
    while read -r tag name ver _ sha _ fn; do
        [[ $tag == pkg ]] || continue
        [[ $cxx == yes || ( $name != libstdc++* && $name != g++* ) ]] ||
            die "$lock names $name; the sysroot must not carry a C++ library"
        file=$debs/${fn##*/}
        [[ -f $file ]] || die "$file missing: fetch again"
        [[ $(sha256_of "$file") == "$sha" ]] ||
            die "$file does not match the SHA256 in $lock"
        dpkg-deb -x "$file" "$stage"
        printf '%s %s %s\n' "$name" "$ver" "$sha" >>"$manifest"
        unpacked=$((unpacked + 1))
    done <"$lock"
    chmod -R u+rwX -- "$stage"
}

# Make the unpacked cross compiler usable where it stands. Debian's drivers find
# their libexec, libraries and C++ headers relative to their own path
# (usr/lib/gcc-cross/aarch64-linux-gnu/N, usr/aarch64-linux-gnu), so the tree
# can be anywhere; two things are not in the packages:
#  - unversioned names, so WREEL_TOOLCHAIN_PREFIX=.../usr/bin/aarch64-linux-gnu-
#    gives aarch64-linux-gnu-gcc, -g++ and -cpp;
#  - the assembler and linker, which come from the host's binutils. Without them
#    in usr/aarch64-linux-gnu/bin the driver falls back to a plain `as` on PATH,
#    the host's own x86 assembler. Absolute links, so check_links ran first.
prepare_toolchain()
{
    local tc=$1 major g t h
    major=$(find "$tc/usr/bin" -name 'aarch64-linux-gnu-gcc-[0-9]*' -printf '%f\n' |
        sed -n 's/^aarch64-linux-gnu-gcc-\([0-9][0-9]*\)$/\1/p' | head -n 1)
    [[ -n $major ]] || die "the toolchain has no usr/bin/aarch64-linux-gnu-gcc-N"
    for g in "$tc"/usr/bin/aarch64-linux-gnu-*-"$major"; do
        ln -sfn -- "$(basename -- "$g")" "${g%-"$major"}"
    done
    mkdir -p -- "$tc/usr/aarch64-linux-gnu/bin"
    for t in as ld ar ranlib nm objcopy objdump readelf strip size strings; do
        h=$(command -v "aarch64-linux-gnu-$t" || true)
        if [[ -z $h ]]; then
            [[ $t != as && $t != ld ]] || die "aarch64-linux-gnu-$t not found (apt install binutils-aarch64-linux-gnu)"
            continue
        fi
        ln -sfn -- "$h" "$tc/usr/aarch64-linux-gnu/bin/$t"
        ln -sfn -- "$h" "$tc/usr/bin/aarch64-linux-gnu-$t"
    done
    tc_major=$major
    note "  GCC $major: aarch64-linux-gnu-{gcc,g++,cpp} named; as, ld and the other binutils from $(dirname -- "$(command -v aarch64-linux-gnu-as)")"
}

# Link and run something against the staged sysroot with the staged compiler.
check_toolchain()
{
    local sr=$1 tc=$2 floor=$3 cc cxx
    local t=$work/proof flags qemu out version
    cc=$tc/usr/bin/aarch64-linux-gnu-gcc
    cxx=$tc/usr/bin/aarch64-linux-gnu-g++
    mkdir -p -- "$t"
    version=$("$cc" -dumpfullversion)
    [[ $version == "$tc_major".* ]] || die "$cc reports GCC $version, not $tc_major"
    note "  compiler $("$cc" --version | head -n 1)"
    flags=(--sysroot="$sr" -mcpu=cortex-a53 -O1 -Wall -Werror -pthread)

    cat >"$t/c.c" <<'CEOF'
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <dlfcn.h>
#include <linux/input.h>
static void* noop(void* p) { return p; }
int main(int argc, char** argv)
{
    pthread_t th;
    pthread_create(&th, 0, noop, 0);
    pthread_join(th, 0);
    void* self = dlopen(0, RTLD_NOW);
    printf("c ok %d %d %d\n", argc > 0, self != 0, (int)sqrt((double)argc + 3.0) + (int)sizeof(struct input_event) * 0);
    (void)argv;
    return 0;
}
CEOF
    cat >"$t/cxx.cc" <<'CEOF'
#include <cstdio>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>
struct Boom : std::runtime_error { using std::runtime_error::runtime_error; };
static int thrower(int n) { if (n > 0) throw Boom("boom"); return n; }
int main(int argc, char**)
{
    auto words = std::make_shared<std::vector<std::string>>();
    words->push_back("c++");
    const auto again = words;
    try {
        thrower(argc);
    } catch (const std::exception& e) {
        again->push_back(std::string("caught ") + e.what());
    }
    std::printf("%s %s %ld\n", words->at(0).c_str(), words->at(1).c_str(), words.use_count());
}
CEOF
    "$cc"  "${flags[@]}" "$t/c.c"    -o "$t/c"   -ldl -lm ||
        die "C program does not link against $sr"
    "$cxx" "${flags[@]}" -static-libstdc++ -static-libgcc "$t/cxx.cc" -o "$t/cxx" ||
        die "C++ program (static libstdc++) does not link against $sr"
    note "  C and C++ (static libstdc++, throw/catch, shared_ptr) link with --sysroot"

    if "$here/check-glibc-floor.sh" --max "$floor" "$t/c" "$t/cxx"; then
        :
    else
        die "linked against this sysroot, a binary still needs GLIBC above $floor"
    fi

    qemu=$(command -v qemu-aarch64-static || command -v qemu-aarch64 || true)
    if [[ -n $qemu ]]; then
        out=$("$qemu" -L "$sr" "$t/c" || true)
        [[ $out == "c ok 1 1 "* ]] ||
            die "C program did not run under qemu -L sysroot (got '$out')"
        out=$("$qemu" -L "$sr" "$t/cxx" || true)
        [[ $out == "c++ caught boom 2" ]] ||
            die "C++ program did not run under qemu -L sysroot (got '$out')"
        note "  both run under $(basename "$qemu") -L sysroot, against the sysroot's own libc"
    else
        note "  qemu-aarch64-static not found: not run"
    fi
}

# replace DIR STAGED: put STAGED at DIR, removing what was there. The path is
# checked, because this deletes it.
replace()
{
    case $1 in
        */h700-bullseye/sysroot|*/h700-bullseye/toolchain) rm -rf -- "$1" ;;
        *) die "refusing to remove $1" ;;
    esac
    mv -- "$2" "$1"
}

assemble()
{
    need dpkg-deb find readlink realpath sha256sum awk od
    local lock tc_lock
    lock=$(pick_lock "$lock_file" "$default_lock" "$resolved_lock")
    tc_lock=$(pick_lock "$tc_lock_file" "$default_tc_lock" "$resolved_tc_lock")
    check_lock "$lock" "$packages_file"
    check_lock "$tc_lock" "$tc_packages_file"
    [[ -d $debs ]] || die "no packages at $debs: run '$here/h700-sysroot-fetch.sh --dest $dest' first"

    mkdir -p -- "$root"
    work=$(mktemp -d -- "$root/.work.XXXXXX")
    local stage=$work/sysroot tc=$work/toolchain
    mkdir -p -- "$stage" "$tc"

    note "lock       $lock"
    note "           $tc_lock"
    note "debs       $debs"
    note "sysroot    $sysroot"
    note "toolchain  $toolchain"
    note ""
    note "1. check and unpack"
    unpack "$lock" "$stage" "$work/manifest" no
    glibc=$(awk '$1 == "libc6" { sub(/-.*/, "", $2); print $2 }' "$work/manifest")
    [[ -n $glibc ]] || die "$lock has no libc6, so no glibc version can be stated"
    note "  sysroot: $unpacked packages, glibc $glibc"
    unpack "$tc_lock" "$tc" "$work/tc-manifest" yes
    note "  toolchain: $unpacked packages"

    note ""
    note "2. symlinks"
    note " sysroot"
    relink "$stage"
    check_links "$stage"
    note " toolchain"
    relink "$tc"
    check_links "$tc" lenient

    note ""
    note "3. C++ headers must not be in the sysroot"
    [[ ! -e $stage/usr/include/c++ ]] ||
        die "usr/include/c++ is in the sysroot; it would shadow the compiler's own headers"
    note "  none"

    note ""
    note "4. linker scripts"
    check_linker_scripts "$stage"

    note ""
    note "5. toolchain"
    prepare_toolchain "$tc"

    {
        echo "# h700 sysroot: Debian $suite arm64, snapshot $snapshot"
        echo "# package version sha256"
        cat "$work/manifest"
    } >"$stage/MANIFEST"
    echo "glibc $glibc" >"$stage/GLIBC_VERSION"
    {
        echo "# h700 toolchain: Debian $suite GCC $tc_major cross, snapshot $(snapshot_of "$tc_packages_file")"
        echo "# assembler and linker: the host's $(aarch64-linux-gnu-ld --version | head -n 1)"
        echo "# package version sha256"
        cat "$work/tc-manifest"
    } >"$tc/MANIFEST"

    # Nothing is put in place until the proof has held, so a failure leaves the
    # previous sysroot and toolchain, or none, never a half-checked one.
    if ((verify)); then
        note ""
        note "6. proof: link and run with the toolchain against the sysroot, both as staged"
        check_toolchain "$stage" "$tc" "$glibc"
    else
        note ""
        note "6. proof skipped (--no-verify)"
    fi

    replace "$sysroot" "$stage"
    replace "$toolchain" "$tc"

    note ""
    note "sysroot ready:   $sysroot"
    note "toolchain ready: $toolchain"
    note "use them with:   cmake --preset h700 -DWREEL_SYSROOT=$sysroot -DWREEL_TOOLCHAIN_PREFIX=$toolchain/usr/bin/aarch64-linux-gnu-"
}

"$cmd"
