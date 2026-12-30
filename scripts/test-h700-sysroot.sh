#!/usr/bin/env bash
# Exercise scripts/h700-sysroot-fetch.sh and scripts/h700-sysroot.sh end to end against a throw-away Debian-style
# repository this script builds, so none of it needs the network or a real
# bullseye archive.
#
#   scripts/test-h700-sysroot.sh
#
# Two halves, because they prove different things:
#
#  1. The signature check against the REAL gpgv. The host's apt cache holds a
#     genuine Debian-signed InRelease (bookworm's, which is why the suite is
#     overridden for that half). It must verify under its own archive keys and
#     fail when altered or checked against bullseye's keys.
#  2. Everything after the signature, against a fixture repository: the SHA256
#     chain through Packages and .deb, idempotence, the lock, assemble's
#     symlink and linker-script handling, and linking and (under qemu, if
#     present) running C and C++ against the result. The fixture's InRelease is
#     "signed" for a stand-in gpgv that understands only the fixture's own
#     format, because gpg-agent cannot create its socket in the sandbox this was
#     written in and so no real key could be made. The stand-in is a test
#     double, not evidence about gpgv.
#
# What it cannot prove: anything about the real bullseye packages. The fixture
# borrows the host's cross glibc (Debian 12's 2.36) for libc6, so the floor it
# checks is 2.36, not 2.31. Its "GCC 10" toolchain packages hold the host's
# GCC 12 files in Debian's layout (so the compiler inside is version 12 under
# gcc-10-* package names; assemble reads the version from the tree), which is
# what lets the relocation, the unversioned names and the proof be exercised.
# The other packages are placeholder files.
#
# Needs gpgv, apt-ftparchive, dpkg-deb, xz, aarch64-linux-gnu-gcc and
# /usr/aarch64-linux-gnu; exits 77 (skip) without them.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
script=$here/h700-sysroot.sh
fetch=$here/h700-sysroot-fetch.sh
host_sysroot=/usr/aarch64-linux-gnu
host_gcc=/usr/lib/gcc-cross/aarch64-linux-gnu/12

for t in gpgv apt-ftparchive dpkg-deb xz aarch64-linux-gnu-gcc; do
    command -v "$t" >/dev/null 2>&1 || { echo "skip: $t not found"; exit 77; }
done
[[ -d $host_sysroot/lib && -d $host_gcc ]] || { echo "skip: $host_sysroot or $host_gcc not found"; exit 77; }

tmp=$(mktemp -d -- "${TMPDIR:-/tmp}/h700-sysroot-test.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT

failures=0
pass() { printf 'ok    %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; failures=$((failures + 1)); }

# holds NAME CMD...   lacks NAME CMD...   (CMD's status is the verdict)
holds() { local n=$1; shift; if "$@" 2>/dev/null; then pass "$n"; else fail "$n"; fi; }
lacks() { local n=$1; shift; if "$@" 2>/dev/null; then fail "$n"; else pass "$n"; fi; }
has_work_dir() { compgen -G "$1/.work.*" >/dev/null; }

# expect_ok NAME CMD...   expect_fail NAME PATTERN CMD...
# Both leave the command's output in $tmp/out.
expect_ok()
{
    local name=$1; shift
    if "$@" >"$tmp/out" 2>&1; then pass "$name"; else fail "$name"; sed 's/^/      /' "$tmp/out"; fi
}
expect_fail()
{
    local name=$1 pattern=$2; shift 2
    if "$@" >"$tmp/out" 2>&1; then
        fail "$name (succeeded)"
    elif grep -q -- "$pattern" "$tmp/out"; then
        pass "$name"
    else
        fail "$name (failed, but not with '$pattern')"; sed 's/^/      /' "$tmp/out"
    fi
}

# --- 0. the fetch script is what an operator reads whole -----------------------------

lines=$(wc -l <"$fetch")
chars=$(wc -c <"$fetch")
if ((lines <= 400 && chars <= 16000)); then
    pass "fetch script is within 400 lines and 16000 characters ($lines, $chars)"
else
    fail "fetch script is $lines lines, $chars characters"
fi
lacks "fetch script sources no other script" grep -qE '^[[:space:]]*(source|\.)[[:space:]]' "$fetch"

# --- 1. the real gpgv, on a real Debian signature --------------------------------

real_inrelease=
for f in /var/lib/apt/lists/*.debian.org_debian_dists_bookworm_InRelease; do
    if [[ -f $f ]]; then real_inrelease=$f; break; fi
done
key_dir=/usr/share/keyrings
bookworm_keys=$key_dir/debian-archive-bookworm-automatic.gpg:$key_dir/debian-archive-bookworm-stable.gpg
bullseye_keys=$key_dir/debian-archive-bullseye-automatic.gpg:$key_dir/debian-archive-bullseye-stable.gpg

real_signature()
{
    # $1 keyrings, $2 dest, then fetch options
    local keys=$1
    local dest=$2; shift 2
    env WREEL_SYSROOT_SUITE=bookworm "WREEL_SYSROOT_MIRROR=file://$tmp/real" \
        "WREEL_SYSROOT_KEYRING=$keys" "$fetch" --no-lock \
        --packages "$tmp/real.packages" --dest "$dest" "$@"
}

if [[ -n $real_inrelease && -r $key_dir/debian-archive-bookworm-automatic.gpg &&
      -r $key_dir/debian-archive-bullseye-automatic.gpg ]]; then
    mkdir -p "$tmp/real/dists/bookworm"
    cp "$real_inrelease" "$tmp/real/dists/bookworm/InRelease"
    printf 'snapshot 20240915T000000Z\nlibc6\n' >"$tmp/real.packages"

    # The mirror holds only an InRelease, so a fetch that gets past the
    # signature stops at the missing index.
    expect_fail "real gpgv accepts a genuine Debian signature (stops later, at the index)" \
        "main/binary-arm64/Packages.xz" real_signature "$bookworm_keys" "$tmp/real-ok"
    holds "...and says which key and keyring signed" \
        grep -qE 'signed by key [0-9A-F]{40}, keyring debian-archive-bookworm' "$tmp/out"
    expect_fail "real gpgv rejects it under another release's keys" "signature not verified" \
        real_signature "$bullseye_keys" "$tmp/real-wrongkey"
    mkdir -p "$tmp/real-bad/h700-bullseye/index"
    sed 's/^Version: .*/Version: 99.99/' "$real_inrelease" \
        >"$tmp/real-bad/h700-bullseye/index/InRelease"
    expect_fail "real gpgv rejects an altered cached InRelease (--offline)" "signature not verified" \
        real_signature "$bookworm_keys" "$tmp/real-bad" --offline
    expect_fail "...and online replaces it with the genuine one (stopping later, at the index)" \
        "main/binary-arm64/Packages.xz" real_signature "$bookworm_keys" "$tmp/real-bad"
    holds "...which is what the cache now holds" \
        cmp -s "$real_inrelease" "$tmp/real-bad/h700-bullseye/index/InRelease"
    # Genuinely signed, but not exactly one message: gpgv alone would accept these.
    for variant in twice trailing leading; do
        d=$tmp/real-$variant/h700-bullseye/index
        mkdir -p "$d"
        case $variant in
            twice)    cat "$real_inrelease" "$real_inrelease" ;;
            trailing) cat "$real_inrelease"; echo "Codename: bullseye" ;;
            leading)  echo "Codename: bullseye"; cat "$real_inrelease" ;;
        esac >"$d/InRelease"
        expect_fail "a genuine InRelease with a second message or stray text ($variant) is refused" \
            "exactly one clear-signed" real_signature "$bookworm_keys" "$tmp/real-$variant" --offline
    done
else
    echo "skip  real-gpgv half: no bookworm InRelease in /var/lib/apt/lists or no archive keyrings"
fi

# --- 2. a stand-in gpgv for the fixture ---------------------------------------------

# The file is clear-signed in shape (BEGIN SIGNED MESSAGE, Hash, blank, body,
# BEGIN SIGNATURE, "FIXTURE-SIG <signer> <sha256 of body>", END SIGNATURE); a
# keyring file is a list of signer names. It speaks gpgv's status protocol for the cases the
# script cares about: a good signature, a bad one, and one by an unknown key.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/gpgv" <<'EOF'
#!/usr/bin/env bash
keys=(); out=; in=
while (($#)); do
    case $1 in
        --keyring) keys+=("$2"); shift 2 ;;
        --output)  out=$2; shift 2 ;;
        --status-fd) shift 2 ;;
        *) in=$1; shift ;;
    esac
done
sigline=$(awk 'f { print; exit } /^-----BEGIN PGP SIGNATURE-----/ { f = 1 }' "$in")
body=$(awk '/^-----BEGIN PGP SIGNATURE-----/ { exit } h { print } !h && /^$/ { h = 1 }' "$in")
read -r _ signer sum <<<"$sigline"
if [[ $(printf '%s\n' "$body" | sha256sum | cut -d' ' -f1) != "$sum" ]]; then
    echo "[GNUPG:] BADSIG 0 $signer"; exit 1
fi
if cat "${keys[@]}" | grep -qx "$signer"; then
    printf '%s\n' "$body" >"$out"
    echo "[GNUPG:] VALIDSIG $signer"; exit 0
fi
echo "[GNUPG:] ERRSIG 0 $signer"; echo "[GNUPG:] NO_PUBKEY $signer"; exit 2
EOF
chmod +x "$tmp/bin/gpgv"
echo fixture-good  >"$tmp/good.gpg"
echo fixture-other >"$tmp/other.gpg"

# fixture_sign SIGNER IN OUT
fixture_sign()
{
    {
        printf -- '-----BEGIN PGP SIGNED MESSAGE-----\nHash: SHA512\n\n'
        cat "$2"
        printf -- '-----BEGIN PGP SIGNATURE-----\nFIXTURE-SIG %s %s\n-----END PGP SIGNATURE-----\n' \
            "$1" "$(sha256sum <"$2" | cut -d' ' -f1)"
    } >"$3"
}

# --- the package list the fixture serves --------------------------------------------

packages=$tmp/test.packages
{
    echo "snapshot 20240915T000000Z"
    grep -vE '^[[:space:]]*(#|$)' "$here/h700-sysroot.packages" | grep -v '^snapshot '
} >"$packages"
mapfile -t names < <(grep -vE '^(snapshot|-)' "$packages")

# The toolchain list as it is, with the C++ libraries it is allowed to name.
tc_packages=$tmp/test-toolchain.packages
grep -vE '^[[:space:]]*(#|$)' "$here/h700-toolchain.packages" >"$tc_packages"
mapfile -t tc_names < <(grep -vE '^(snapshot|arch|lock|-)' "$tc_packages")

repo=$tmp/repo
for a in arm64 amd64 all; do mkdir -p "$repo/dists/bullseye/main/binary-$a"; done

# make_deb NAME VERSION ARCH TREE [DEPENDS [dpkg-deb options]]
make_deb()
{
    local name=$1 ver=$2 arch=$3 tree=$4 deps=${5:-} opts=("${@:6}")
    [[ ${#opts[@]} -gt 0 ]] || opts=(-Zxz)
    mkdir -p "$tree/DEBIAN" "$repo/pool/main/${name:0:1}"
    {
        echo "Package: $name"
        echo "Version: $ver"
        echo "Architecture: $arch"
        echo "Maintainer: fixture <fixture@example.invalid>"
        echo "Description: fixture"
        if [[ -n $deps ]]; then echo "Depends: $deps"; fi
    } >"$tree/DEBIAN/control"
    dpkg-deb --root-owner-group "${opts[@]}" -b "$tree" \
        "$repo/pool/main/${name:0:1}/${name}_${ver}_${arch}.deb" >/dev/null
}

glibc_ver=2.36
for name in "${names[@]}"; do
    tree=$tmp/tree/$name
    mkdir -p "$tree"
    ver=1.0-1
    arch=arm64
    deps=
    case $name in
        libc6)
            ver=$glibc_ver-9+fixture
            mkdir -p "$tree/lib/aarch64-linux-gnu"
            for l in libc.so.6 libm.so.6 libdl.so.2 libpthread.so.0 librt.so.1; do
                cp "$host_sysroot/lib/$l" "$tree/lib/aarch64-linux-gnu/$l"
            done
            cp "$host_sysroot/lib/ld-linux-aarch64.so.1" "$tree/lib/ld-linux-aarch64.so.1"
            ;;
        libc6-dev)
            ver=$glibc_ver-9+fixture
            mkdir -p "$tree/usr/lib/aarch64-linux-gnu" "$tree/usr/include"
            (cd "$host_sysroot/include" && tar --exclude=./c++ -cf - .) |
                tar -xf - -C "$tree/usr/include"
            for f in crt1.o Scrt1.o crti.o crtn.o libc.a libc_nonshared.a libm.a libdl.a \
                     libpthread.a librt.a; do
                cp "$host_sysroot/lib/$f" "$tree/usr/lib/aarch64-linux-gnu/$f"
            done
            # What bullseye's libc6-dev ships: absolute paths, meant to be read
            # relative to the sysroot the script sits in.
            cat >"$tree/usr/lib/aarch64-linux-gnu/libc.so" <<'EOF'
/* GNU ld script */
OUTPUT_FORMAT(elf64-littleaarch64)
GROUP ( /lib/aarch64-linux-gnu/libc.so.6 /usr/lib/aarch64-linux-gnu/libc_nonshared.a  AS_NEEDED ( /lib/ld-linux-aarch64.so.1 ) )
EOF
            ln -s /lib/aarch64-linux-gnu/libm.so.6 "$tree/usr/lib/aarch64-linux-gnu/libm.so"
            ;;
        libgcc-s1)
            mkdir -p "$tree/lib/aarch64-linux-gnu"
            cp "$host_sysroot/lib/libgcc_s.so.1" "$tree/lib/aarch64-linux-gnu/"
            ;;
        libgbm1)
            mkdir -p "$tree/usr/lib/aarch64-linux-gnu"
            echo placeholder >"$tree/usr/lib/aarch64-linux-gnu/libgbm.so.1"
            ;;
        libgbm-dev)
            mkdir -p "$tree/usr/lib/aarch64-linux-gnu" "$tree/usr/include"
            ln -s /usr/lib/aarch64-linux-gnu/libgbm.so.1 "$tree/usr/lib/aarch64-linux-gnu/libgbm.so"
            echo '/* gbm */' >"$tree/usr/include/gbm.h"
            ;;
        libpulse-dev)
            mkdir -p "$tree/usr/include/pulse"
            echo '/* pulse */' >"$tree/usr/include/pulse/pulseaudio.h"
            # one dependency marked absent in the list, one that is nowhere
            deps='libglib2.0-dev (>= 2.0), libfixture-unlisted-dev | libfixture-other-dev'
            ;;
        wayland-protocols)
            arch=all
            mkdir -p "$tree/usr/share/wayland-protocols"
            echo placeholder >"$tree/usr/share/wayland-protocols/README"
            ;;
        *)
            mkdir -p "$tree/usr/share/doc/$name"
            echo "$name" >"$tree/usr/share/doc/$name/copyright"
            ;;
    esac
    make_deb "$name" "$ver" "$arch" "$tree" "$deps"
done

# The toolchain packages, in the layout Debian's cross packages use. The
# compiler inside is the host's GCC 12, so $gcc_major is 12 in its file names.
gcc_major=12
tc_tree=$tmp/tree-tc
gdir=usr/lib/gcc-cross/aarch64-linux-gnu/$gcc_major
for name in "${tc_names[@]}"; do
    tree=$tc_tree/$name
    arch=all
    mkdir -p "$tree/usr/share/doc/$name"
    echo "$name" >"$tree/usr/share/doc/$name/copyright"
    case $name in
        gcc-10-aarch64-linux-gnu)
            arch=amd64
            mkdir -p "$tree/usr/bin" "$tree/$gdir"
            cp "/usr/bin/aarch64-linux-gnu-gcc-$gcc_major" "$tree/usr/bin/"
            cp "$host_gcc/collect2" "$host_gcc/lto-wrapper" "$host_gcc/liblto_plugin.so" "$tree/$gdir/"
            # An absolute link to a host library, which assemble must not leave
            # pointing at the host.
            ln -s /usr/lib/x86_64-linux-gnu/libcc1.so.0 "$tree/$gdir/libcc1.so"
            ;;
        g++-10-aarch64-linux-gnu)
            arch=amd64
            mkdir -p "$tree/usr/bin" "$tree/$gdir"
            cp "/usr/bin/aarch64-linux-gnu-g++-$gcc_major" "$tree/usr/bin/"
            cp "$host_gcc/cc1plus" "$tree/$gdir/"
            ;;
        cpp-10-aarch64-linux-gnu)
            arch=amd64
            mkdir -p "$tree/usr/bin" "$tree/$gdir"
            cp "/usr/bin/aarch64-linux-gnu-cpp-$gcc_major" "$tree/usr/bin/"
            cp "$host_gcc/cc1" "$tree/$gdir/"
            ;;
        gcc-10-aarch64-linux-gnu-base) arch=amd64 ;;
        libgcc-10-dev-arm64-cross)
            mkdir -p "$tree/$gdir"
            (cd "$host_gcc" && cp -a crtbegin.o crtbeginS.o crtbeginT.o crtend.o crtendS.o \
                libgcc.a libgcc_eh.a libgcc_s.so include "$tree/$gdir/")
            ln -s ../../../../aarch64-linux-gnu/lib/libatomic.so.1 "$tree/$gdir/libatomic.so"
            ;;
        libstdc++-10-dev-arm64-cross)
            mkdir -p "$tree/$gdir" "$tree/usr/aarch64-linux-gnu/include"
            (cd "$host_gcc" && cp -a libstdc++.a libstdc++fs.a libsupc++.a "$tree/$gdir/")
            ln -s ../../../../aarch64-linux-gnu/lib/libstdc++.so.6 "$tree/$gdir/libstdc++.so"
            cp -a /usr/aarch64-linux-gnu/include/c++ "$tree/usr/aarch64-linux-gnu/include/"
            ;;
        libgcc-s1-arm64-cross)
            mkdir -p "$tree/usr/aarch64-linux-gnu/lib"
            cp "$host_sysroot/lib/libgcc_s.so.1" "$tree/usr/aarch64-linux-gnu/lib/"
            ;;
        libstdc++6-arm64-cross)
            mkdir -p "$tree/usr/aarch64-linux-gnu/lib"
            cp -a "$host_sysroot"/lib/libstdc++.so.6* "$tree/usr/aarch64-linux-gnu/lib/"
            ;;
        libatomic1-arm64-cross)
            mkdir -p "$tree/usr/aarch64-linux-gnu/lib"
            cp -a "$host_sysroot"/lib/libatomic.so.1* "$tree/usr/aarch64-linux-gnu/lib/"
            ;;
    esac
    make_deb "$name" "10.2.1-6cross1" "$arch" "$tree" "" -Znone
done

# index_repo SIGNER [MODE [DATE]]: Packages, Release and an InRelease signed by
# SIGNER. binary-arm64 and binary-amd64 each list their own architecture and, as
# Debian's do, the Architecture: all packages. MODE says whether those are also
# in binary-all:
#   noall    no, and Release carries No-Support-for-Architecture-all (what
#            bullseye's own Release looks like; the default)
#   both     yes, identical, as older releases do
#   conflict as "both", but the binary-all copy has a different version
index_repo()
{
    local mode=${2:-noall} date=${3:-} d=dists/bullseye/main a
    (
        cd "$repo"
        rm -f dists/bullseye/InRelease dists/bullseye/Release $d/binary-*/Packages*
        for a in arm64 amd64; do
            apt-ftparchive --arch "$a" packages pool >"$d/binary-$a/Packages"
        done
        if [[ $mode != noall ]]; then
            awk -v RS= -v ORS='\n\n' '/Architecture: all/' "$d/binary-arm64/Packages" \
                >"$d/binary-all/Packages"
            if [[ $mode == conflict ]]; then
                sed -i 's/^Version: .*/Version: 9.9-1/' "$d/binary-all/Packages"
            fi
            xz -f "$d/binary-all/Packages"
        fi
        xz -f "$d/binary-arm64/Packages" "$d/binary-amd64/Packages"
        apt-ftparchive -o APT::FTPArchive::Release::Codename=bullseye \
            -o APT::FTPArchive::Release::Suite=oldoldstable \
            release dists/bullseye >"$tmp/Release"
        if [[ $mode == noall ]]; then sed -i '1i No-Support-for-Architecture-all: Packages' "$tmp/Release"; fi
        if [[ -n $date ]]; then sed -i "s/^Date: .*/Date: $date/" "$tmp/Release"; fi
        fixture_sign "$1" "$tmp/Release" dists/bullseye/InRelease
    )
}
index_repo fixture-good

export WREEL_SYSROOT_MIRROR=file://$repo
export WREEL_SYSROOT_KEYRING=$tmp/good.gpg
# A curl that records its arguments, to check the options a real run passes.
printf '#!/bin/sh\necho "$@" >>"%s"\nexec %s "$@"\n' "$tmp/curl.args" "$(command -v curl)" >"$tmp/bin/curl"
chmod +x "$tmp/bin/curl"
PATH=$tmp/bin:$PATH

# The tests name their own package lists, so a committed lock for the real ones
# must not be applied to them. Tests of the lock itself call the script directly.
# run_tc fetches the toolchain list instead.
run()
{
    local sub=$1; shift
    case $sub in
        fetch)    "$fetch" --no-lock --packages "$packages" "$@" ;;
        assemble) "$script" assemble --no-lock --packages "$packages" \
                      --toolchain-packages "$tc_packages" "$@" ;;
        *)        "$script" "$sub" --no-lock --packages "$packages" "$@" ;;
    esac
}
run_tc() { "$fetch" --no-lock --packages "$tc_packages" "$@"; }

# --- dry run ------------------------------------------------------------------------

run fetch --dest "$tmp/dry" --dry-run >"$tmp/out" 2>&1 || true
if grep -q "file://$repo/dists/bullseye/InRelease" "$tmp/out" && [[ ! -e $tmp/dry ]]; then
    pass "dry-run prints the InRelease URL and writes nothing"
else
    fail "dry-run prints the InRelease URL and writes nothing"; cat "$tmp/out"
fi
expect_fail "a lock that does not exist is an error" "does not exist" \
    "$fetch" --packages "$packages" --lock "$tmp/none.lock" --dest "$tmp/dry" --dry-run

expect_ok "h700-sysroot.sh fetch runs the fetch script" \
    "$script" fetch --no-lock --packages "$packages" --dest "$tmp/dry" --dry-run
holds "...and prints its URLs" grep -q "file://$repo/dists/bullseye/InRelease" "$tmp/out"

# --- fetch ----------------------------------------------------------------------------

dest=$tmp/cache
expect_ok "fetch" run fetch --dest "$dest"
count=$(find "$dest/h700-bullseye/debs" -name '*.deb' | wc -l)
if [[ $count -eq ${#names[@]} ]]; then
    pass "fetched all ${#names[@]} packages"
else
    fail "fetched $count of ${#names[@]}"
fi
holds "an unlisted dependency is reported" \
    grep -q 'unmet   libpulse-dev needs libfixture-unlisted-dev|libfixture-other-dev' "$tmp/out"
lacks "a dependency marked '-' is not reported" \
    grep -q 'unmet   libpulse-dev needs libglib2.0-dev' "$tmp/out"
holds "an Architecture: all package listed in binary-arm64 alone resolves once" \
    grep -q '^pkg wayland-protocols .* all ' "$dest/h700-bullseye/h700-bullseye.lock"
lacks "...and no binary-all index is read or kept" test -e "$dest/h700-bullseye/index/Packages.all"
# shellcheck disable=SC2016  # awk program, not shell
holds "curl ignores ~/.curlrc and cannot stall for ever" \
    awk '$1 != "-q" { bad = 1 } !/--speed-time/ || !/--connect-timeout/ { bad = 1 } END { exit bad }' "$tmp/curl.args"
holds "the output names the key and keyring that signed" grep -q 'signed by key fixture-good, keyring good.gpg' "$tmp/out"
holds "test hooks that are set are printed" grep -q "^environment WREEL_SYSROOT_MIRROR=file://$repo\$" "$tmp/out"
holds "...the keyring one too" grep -q "^environment WREEL_SYSROOT_KEYRING=$tmp/good.gpg\$" "$tmp/out"
holds "curl retries on every error, with a pause long enough for a slow origin" grep -q -- '--retry 5 --retry-all-errors --retry-delay 15' "$tmp/curl.args"
holds "the snapshot is recorded beside the cached index" \
    test "$(cat "$dest/h700-bullseye/index/snapshot")" = 20240915T000000Z
lacks "a current Release raises no date warning" grep -q 'warning:' "$tmp/out"
holds "the lock records versions" \
    grep -q "^pkg libc6 $glibc_ver-9+fixture arm64 " "$dest/h700-bullseye/h700-bullseye.lock"
lacks "no work directory left behind" has_work_dir "$dest/h700-bullseye"
holds "the decompressed Packages index is kept" \
    test -s "$dest/h700-bullseye/index/Packages.arm64"
holds "...and is what the xz decompresses to" \
    test "$(xz -dc "$dest/h700-bullseye/index/Packages.arm64.xz" | sha256sum)" = \
         "$(sha256sum <"$dest/h700-bullseye/index/Packages.arm64")"

cp "$dest/h700-bullseye/h700-bullseye.lock" "$tmp/pinned.lock"
expect_ok "re-fetch is idempotent and matches the lock" \
    "$fetch" --packages "$packages" --lock "$tmp/pinned.lock" --dest "$dest"
lacks "re-fetch downloaded nothing" grep -q 'fetch   .*\.deb' "$tmp/out"

# The lock is sorted by name, so it must not follow the caller's locale: en_US
# collation puts libcrypt1 before libcrypt-dev, C the reverse.
holds "the lock is in C order (libcrypt-dev before libcrypt1)" test \
    "$(grep -n '^pkg libcrypt' "$dest/h700-bullseye/h700-bullseye.lock" | cut -d' ' -f2 | tr '\n' ' ')" = "libcrypt-dev libcrypt1 "
if [[ $(printf 'libcrypt-dev\nlibcrypt1\n' | LC_ALL=en_US.UTF-8 sort | head -n 1) == libcrypt1 ]]; then
    LC_ALL=en_US.UTF-8 expect_ok "a fetch under en_US.UTF-8 matches a lock written under C" \
        "$fetch" --packages "$packages" --lock "$tmp/pinned.lock" --dest "$tmp/cache-locale"
    holds "...and writes the same lock" \
        cmp -s "$dest/h700-bullseye/h700-bullseye.lock" "$tmp/cache-locale/h700-bullseye/h700-bullseye.lock"
else
    echo "skip  locale test: en_US.UTF-8 is not installed or does not collate differently"
fi

sed -i 's/^\(pkg libc6 [^ ]* [^ ]* \)[0-9a-f]\{8\}/\1deadbeef/' "$tmp/pinned.lock"
expect_fail "a lock that disagrees with the archive fails" "resolves differently" \
    "$fetch" --packages "$packages" --lock "$tmp/pinned.lock" --dest "$tmp/cache-lockfail"

# An index cached for another snapshot is not used offline.
sed 's/^snapshot .*/snapshot 20240916T000000Z/' "$packages" >"$tmp/other-snapshot.packages"
expect_fail "--offline refuses a cached index of another snapshot" "not for snapshot 20240916T000000Z" \
    "$fetch" --no-lock --offline --packages "$tmp/other-snapshot.packages" --dest "$dest"

# --- the toolchain: bullseye's amd64 index, its own lock, the same debs/ ---------------

expect_ok "toolchain fetch, into the same cache" run_tc --dest "$dest"
tcl=$dest/h700-bullseye/h700-toolchain.lock
holds "it writes its own lock" test -s "$tcl"
holds "...with every listed package" test "$(grep -c '^pkg ' "$tcl")" = "${#tc_names[@]}"
holds "...the compiler from the amd64 index" grep -q '^pkg gcc-10-aarch64-linux-gnu 10.2.1-6cross1 amd64 ' "$tcl"
holds "...and an Architecture: all package listed there" grep -q '^pkg libgcc-10-dev-arm64-cross 10.2.1-6cross1 all ' "$tcl"
holds "...and a C++ library, which this list may name" grep -q '^pkg libstdc++-10-dev-arm64-cross ' "$tcl"
holds "the sysroot lock is untouched" grep -q '^pkg libc6 ' "$dest/h700-bullseye/h700-bullseye.lock"
holds "the amd64 index is kept beside the arm64 one" \
    test -s "$dest/h700-bullseye/index/Packages.amd64" -a -s "$dest/h700-bullseye/index/Packages.arm64"
holds "the toolchain .debs are in the shared debs/" \
    test -s "$dest/h700-bullseye/debs/gcc-10-aarch64-linux-gnu_10.2.1-6cross1_amd64.deb"
lacks "no work directory left behind by either" has_work_dir "$dest/h700-bullseye"
expect_ok "a second toolchain fetch downloads nothing" run_tc --dest "$dest"
lacks "...not even a .deb" grep -q 'fetch   .*\.deb' "$tmp/out"
{ cat "$packages"; echo "g++-10-aarch64-linux-gnu"; } >"$tmp/cxx-sysroot.packages"
expect_fail "the sysroot list may not name a C++ compiler either" "C++ library" \
    "$fetch" --no-lock --packages "$tmp/cxx-sysroot.packages" --dest "$tmp/cache-cxx" --dry-run

# --- resolve: the unmet-dependency report, offline ------------------------------------

# The first fetch showed an unlisted dependency. Fix the list and check it again
# with the network gone: the mirror is pointed somewhere that does not exist.
tree_state() { (cd "$1" && find . -type f -printf '%p %s %T@\n' | sort | sha256sum); }
before=$(tree_state "$dest")
expect_ok "resolve runs offline on the cached index" env WREEL_SYSROOT_MIRROR=file:///nonexistent \
    "$script" resolve --no-lock --packages "$packages" --dest "$dest"
holds "resolve reports the same unmet dependency" \
    grep -q 'unmet   libpulse-dev needs libfixture-unlisted-dev|libfixture-other-dev' "$tmp/out"
holds "resolve says every .deb is already cached" grep -q '^offline: 0 of ' "$tmp/out"
holds "resolve writes nothing into the cache" test "$(tree_state "$dest")" = "$before"
lacks "resolve leaves no work directory" has_work_dir "$dest/h700-bullseye"

{ cat "$packages"; echo "-libfixture-unlisted-dev"; echo "-libfixture-other-dev"; } >"$tmp/fixed.packages"
expect_ok "an edited list is resolved offline" \
    "$script" resolve --no-lock --packages "$tmp/fixed.packages" --dest "$dest"
holds "...and has nothing unmet" grep -q 'every dependency is listed' "$tmp/out"

# A .deb missing from the cache is what a second operator run would download:
# resolve names its URL, SHA256 and size, and fetch then gets only that one.
gone=$(find "$dest/h700-bullseye/debs" -name 'libudev1_*' | head -n 1)
mv "$gone" "$tmp/gone.deb"
expect_ok "resolve lists the one .deb still to download" \
    "$script" resolve --no-lock --packages "$tmp/fixed.packages" --dest "$dest"
holds "...with its URL" grep -q "needed  file://$repo/pool/main/l/$(basename "$gone")" "$tmp/out"
holds "...and its SHA256" grep -q "sha256 $(sha256sum <"$tmp/gone.deb" | cut -d' ' -f1)," "$tmp/out"
holds "...and says it is one" grep -q '^offline: 1 of ' "$tmp/out"
expect_ok "the second fetch downloads only what is missing" \
    run fetch --dest "$dest" --packages "$tmp/fixed.packages"
holds "...exactly that .deb" test "$(grep -c '^  fetch   .*\.deb' "$tmp/out")" = 1
holds "...and it is the same bytes" cmp -s "$tmp/gone.deb" "$gone"

printf 'x' >>"$dest/h700-bullseye/index/Packages.arm64.xz"
expect_fail "resolve rejects a cached index that is not the one Release names" "run without --offline" \
    "$script" resolve --no-lock --packages "$packages" --dest "$dest"
expect_ok "fetch repairs it" run fetch --dest "$dest"
expect_fail "resolve without a cached index says to fetch first" "fetch first" \
    "$script" resolve --no-lock --packages "$packages" --dest "$tmp/never-fetched"

# --- the chain after the signature ---------------------------------------------------

mkdir -p "$tmp/cache-forged/h700-bullseye/index"
sed 's/^Suite: .*/Suite: tampered/' "$repo/dists/bullseye/InRelease" \
    >"$tmp/cache-forged/h700-bullseye/index/InRelease"
expect_fail "altered InRelease (a cached copy is checked too, offline)" "signature not verified" \
    run fetch --offline --dest "$tmp/cache-forged"
expect_ok "online, a bad cached InRelease is replaced by a verified one" run fetch --dest "$tmp/cache-forged"
holds "...and the cache holds the repository's" \
    cmp -s "$repo/dists/bullseye/InRelease" "$tmp/cache-forged/h700-bullseye/index/InRelease"

index_repo fixture-other
expect_fail "InRelease signed by a key outside the keyring" "signature not verified" \
    run fetch --dest "$tmp/cache-otherkey"
index_repo fixture-good

cp "$repo/dists/bullseye/main/binary-arm64/Packages.xz" "$tmp/Packages.xz.good"
echo "Package: evil" | xz -c >"$repo/dists/bullseye/main/binary-arm64/Packages.xz"
expect_fail "Packages.xz that is not the one Release names" "does not match" \
    run fetch --dest "$tmp/cache-badindex"
cp "$tmp/Packages.xz.good" "$repo/dists/bullseye/main/binary-arm64/Packages.xz"

victim=$(find "$repo/pool" -name 'libudev1_*' | head -n 1)
cp "$victim" "$tmp/victim.good"
printf 'x' >>"$victim"
expect_fail ".deb that is not the one Packages names" "does not match" \
    run fetch --dest "$tmp/cache-baddeb"
cp "$tmp/victim.good" "$victim"

# gpgv alone accepts text around a signed message, or a second one; none of these
# may reach it.
for variant in twice trailing leading unsigned; do
    d=$tmp/cache-block-$variant/h700-bullseye/index
    mkdir -p "$d"
    case $variant in
        twice)    cat "$repo/dists/bullseye/InRelease" "$repo/dists/bullseye/InRelease" ;;
        trailing) cat "$repo/dists/bullseye/InRelease"; echo "Codename: bullseye" ;;
        leading)  echo "Codename: bullseye"; cat "$repo/dists/bullseye/InRelease" ;;
        unsigned) sed '/^-----BEGIN PGP SIGNATURE-----/,$d' "$repo/dists/bullseye/InRelease" ;;
    esac >"$d/InRelease"
    expect_fail "InRelease that is not exactly one signed message ($variant)" \
        "exactly one clear-signed" run fetch --offline --dest "$tmp/cache-block-$variant"
done
{ cat "$repo/dists/bullseye/InRelease"; echo; echo; } >"$tmp/blank.InRelease"
mkdir -p "$tmp/cache-blank/h700-bullseye/index"
cp "$tmp/blank.InRelease" "$tmp/cache-blank/h700-bullseye/index/InRelease"
echo 20240915T000000Z >"$tmp/cache-blank/h700-bullseye/index/snapshot"
expect_fail "...but blank lines after the signature are allowed (it gets as far as the index)" \
    "is not cached" run fetch --offline --dest "$tmp/cache-blank"

# Architecture: all packages as Debian lists them. In "both" the same stanza is in
# two indexes and must resolve once; in "conflict" the copies disagree.
index_repo fixture-good both
expect_ok "arch:all in both indexes, identical, resolves" run fetch --dest "$tmp/cache-both"
holds "...from both indexes" test -s "$tmp/cache-both/h700-bullseye/index/Packages.all"
holds "...once" test "$(grep -c '^pkg wayland-protocols ' "$tmp/cache-both/h700-bullseye/h700-bullseye.lock")" = 1
index_repo fixture-good conflict
expect_fail "arch:all in two indexes with different stanzas is refused" "DUPLICATE wayland-protocols" \
    run fetch --dest "$tmp/cache-conflict"
index_repo fixture-good noall "Sat, 01 Jan 2022 00:00:00 UTC"
expect_ok "an old Release is accepted" run fetch --dest "$tmp/cache-old" --dry-run
expect_ok "...with the verified Release only warned about" run fetch --dest "$tmp/cache-old"
holds "...naming its date" grep -q 'warning: Release is dated Sat, 01 Jan 2022' "$tmp/out"
index_repo fixture-good

# --log: a copy of the output, its directory made, and the exit status is the
# script's own (there is no pipe here, so tee's status cannot be what is seen).
log=$tmp/logs/deeper/fetch.log
expect_ok "--log creates its directory and a good run exits 0" \
    run fetch --dest "$tmp/cache-log" --log "$log"
holds "...the log is what was printed" cmp -s "$tmp/out" "$log"
index_repo fixture-other
expect_fail "a failed run exits non-zero under --log" "signature not verified" \
    run fetch --dest "$tmp/cache-log-bad" --log "$tmp/logs/bad.log"
holds "...and its log ends with the error" sh -c "tail -n 1 '$tmp/logs/bad.log' | grep -q '^error: '"
index_repo fixture-good

{ cat "$packages"; echo "libstdc++-10-dev"; } >"$tmp/cxx.packages"
expect_fail "a package list that names libstdc++" "C++ library" \
    "$fetch" --no-lock --packages "$tmp/cxx.packages" --dest "$tmp/cache-cxx" --dry-run

# --- assemble -----------------------------------------------------------------------------

expect_ok "assemble" run assemble --dest "$dest"
sr=$dest/h700-bullseye/sysroot
tc=$dest/h700-bullseye/toolchain
holds "MANIFEST written" test -f "$sr/MANIFEST"
holds "GLIBC_VERSION written" test "$(cat "$sr/GLIBC_VERSION")" = "glibc $glibc_ver"
holds "absolute symlink made relative" \
    test "$(readlink "$sr/usr/lib/aarch64-linux-gnu/libgbm.so")" = libgbm.so.1
holds "cross-directory symlink made relative" \
    test "$(readlink "$sr/usr/lib/aarch64-linux-gnu/libm.so")" = ../../../lib/aarch64-linux-gnu/libm.so.6
holds "C and C++ link against the sysroot" grep -q 'link with --sysroot' "$tmp/out"
holds "...with throw/catch and shared_ptr in the C++ one" grep -q 'throw/catch, shared_ptr' "$tmp/out"
if command -v qemu-aarch64-static >/dev/null 2>&1; then
    holds "C and C++ run under qemu -L sysroot" grep -q 'both run under' "$tmp/out"
fi
lacks "no C++ headers in the sysroot" test -e "$sr/usr/include/c++"

# The toolchain: relocated by where it stands, named the way the build wants it.
holds "toolchain MANIFEST written" test -f "$tc/MANIFEST"
for t in gcc g++ cpp; do
    holds "aarch64-linux-gnu-$t names the versioned driver, by a relative link" \
        test "$(readlink "$tc/usr/bin/aarch64-linux-gnu-$t")" = "aarch64-linux-gnu-$t-$gcc_major"
done
holds "an absolute link to a host library is not left pointing at the host" \
    test "$(readlink "$tc/$gdir/libcc1.so")" = ../../../x86_64-linux-gnu/libcc1.so.0
host_bin=$(dirname "$(command -v aarch64-linux-gnu-as)")
holds "the assembler is the host's aarch64 one, where the driver looks first" \
    test "$(readlink "$tc/usr/aarch64-linux-gnu/bin/as")" = "$host_bin/aarch64-linux-gnu-as"
holds "the only absolute links in the toolchain are to the host's binutils" \
    test -z "$(find "$tc" -type l -lname '/*' -printf '%l\n' | grep -v "^$host_bin/aarch64-linux-gnu-" || true)"
holds "the driver finds that assembler by its own path" \
    test "$("$tc/usr/bin/aarch64-linux-gnu-gcc" -print-prog-name=as)" = "$tc/usr/bin/../lib/gcc-cross/aarch64-linux-gnu/$gcc_major/../../../../aarch64-linux-gnu/bin/as"

# Moved to another place, it still finds its own libraries, headers and assembler.
mv "$tc" "$tmp/moved-toolchain"
cat >"$tmp/hello.cc" <<'CCEOF'
#include <cstdio>
#include <memory>
int main() { std::printf("moved %d\n", *std::make_unique<int>(3)); }
CCEOF
expect_ok "a moved toolchain still compiles" \
    "$tmp/moved-toolchain/usr/bin/aarch64-linux-gnu-g++" --sysroot="$sr" -static-libstdc++ \
        -static-libgcc -v "$tmp/hello.cc" -o "$tmp/hello"
holds "...with its own C++ headers" \
    grep -q "^ $tmp/moved-toolchain/.*/aarch64-linux-gnu/include/c++/$gcc_major\$" "$tmp/out"
lacks "...and none from the host's" grep -q "^ /usr/aarch64-linux-gnu/include/c++/" "$tmp/out"
if command -v qemu-aarch64-static >/dev/null 2>&1; then
    holds "...and the result runs" test "$(qemu-aarch64-static -L "$sr" "$tmp/hello")" = "moved 3"
fi
mv "$tmp/moved-toolchain" "$tc"

expect_ok "assemble is repeatable" run assemble --dest "$dest"

printf 'x' >>"$dest/h700-bullseye/debs/$(basename "$victim")"
expect_fail "assemble re-checks the sysroot debs" "does not match" run assemble --dest "$dest"
cp "$victim" "$dest/h700-bullseye/debs/$(basename "$victim")"
tc_victim=$dest/h700-bullseye/debs/g++-10-aarch64-linux-gnu_10.2.1-6cross1_amd64.deb
cp "$tc_victim" "$tmp/tc-victim.good"
printf 'x' >>"$tc_victim"
expect_fail "...and the toolchain debs" "does not match" run assemble --dest "$dest"
cp "$tmp/tc-victim.good" "$tc_victim"

sed 's/^snapshot .*/snapshot 20240916T000000Z/' "$tc_packages" >"$tmp/other-snapshot-tc.packages"
expect_fail "the two package lists must name the same snapshot" "another snapshot" \
    "$script" assemble --no-lock --packages "$packages" \
        --toolchain-packages "$tmp/other-snapshot-tc.packages" --dest "$dest"
mkdir -p "$tmp/cache-notc/h700-bullseye"
cp -al "$dest/h700-bullseye/debs" "$tmp/cache-notc/h700-bullseye/debs"
cp "$dest/h700-bullseye/h700-bullseye.lock" "$tmp/cache-notc/h700-bullseye/"
expect_fail "assemble without the toolchain's lock says to fetch it" "no lock file .*h700-toolchain.lock: run .*h700-sysroot-fetch.sh" \
    run assemble --dest "$tmp/cache-notc"

# Pretend the lock says glibc 2.31 while the libraries are 2.36: the proof must
# see a binary above the floor, and nothing is put in place.
sed 's/^\(pkg libc6 \)2\.36-9+fixture/\12.31-13+deb11u0/' \
    "$dest/h700-bullseye/h700-bullseye.lock" >"$tmp/lie.lock"
lie_assemble()
{
    "$script" assemble --packages "$packages" --lock "$tmp/lie.lock" \
        --toolchain-packages "$tc_packages" \
        --toolchain-lock "$dest/h700-bullseye/h700-toolchain.lock" "$@"
}
expect_fail "a binary above the glibc floor fails the proof" "above 2.31" lie_assemble --dest "$dest"
holds "...and leaves the sysroot already there as it was" \
    test "$(cat "$sr/GLIBC_VERSION")" = "glibc $glibc_ver"
mkdir -p "$tmp/cache-lie/h700-bullseye"
cp -al "$dest/h700-bullseye/debs" "$tmp/cache-lie/h700-bullseye/debs"
expect_fail "the same on a cache with nothing assembled" "above 2.31" lie_assemble --dest "$tmp/cache-lie"
lacks "...which gets no sysroot" test -e "$tmp/cache-lie/h700-bullseye/sysroot"
lacks "...and no toolchain" test -e "$tmp/cache-lie/h700-bullseye/toolchain"
lacks "...and no work directory" has_work_dir "$tmp/cache-lie/h700-bullseye"

echo
if ((failures)); then echo "$failures failed"; exit 1; fi
echo "all passed"
