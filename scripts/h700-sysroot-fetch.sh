#!/usr/bin/env bash
# The ONLY networked step of the h700 build kit: fetch the Debian 11 (bullseye)
# packages a list names (h700-sysroot.packages: the arm64 sysroot;
# h700-toolchain.packages: the amd64 GCC 10 cross compiler) from a pinned
# snapshot.debian.org state, verified link by link. Self-contained, so an
# operator can read this one file before running it. Unpacking is
# h700-sysroot.sh assemble, offline.
#
#   h700-sysroot-fetch.sh [--dest DIR] [--packages FILE] [--lock FILE|--no-lock]
#                         [--log FILE] [--dry-run | --offline]
#
# Each link is checked against the one before it:
#   InRelease    one clear-signed block, then gpgv against Debian's archive
#                keyrings; must be bullseye
#   Packages.xz  SHA256 and size from that Release (the list's arch, and all
#                unless Release says No-Support-for-Architecture-all: Packages)
#   each .deb    SHA256 and size from that Packages
#   lock         the list's .lock beside it, once committed, pins versions and
#                SHA256s; a fetch that resolves differently fails
# --offline repeats the checks on the cached index and downloads nothing
# (h700-sysroot.sh resolve). --log FILE copies output to FILE (replacing it).
#
# Writes only under DEST/h700-bullseye/ (debs/, index/, the resolved lock, a
# .work.* dir removed on exit) and to --log; no sudo. Undo: rm -rf that
# directory. DEST defaults to $WREEL_SYSROOT_CACHE, else
# ${XDG_CACHE_HOME:-~/.cache}/wreel-sysroot. Needs curl gpgv xz awk sha256sum
# debian-archive-keyring (bullseye's and bookworm's keys are accepted: the
# snapshot's signer is unknown offline). Set WREEL_SYSROOT_* hooks are printed.

set -euo pipefail
# Sorted lock, diffed: en_US collation ignores '-', C does not.
export LC_ALL=C

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
args=("$@")
suite=${WREEL_SYSROOT_SUITE:-bullseye}
mirror_override=${WREEL_SYSROOT_MIRROR:-}
keyring_override=${WREEL_SYSROOT_KEYRING:-}
k=/usr/share/keyrings/debian-archive
keys=("$k-bullseye-stable.gpg" "$k-bullseye-automatic.gpg"
    "$k-bookworm-stable.gpg" "$k-bookworm-automatic.gpg")

die()  { echo "error: $*" >&2; exit 1; }
note() { echo "$*"; }
usage() { sed -n '/^#   h700-sysroot-fetch/,/^#  .*--offline\]/p' "${BASH_SOURCE[0]}" | cut -c3-; }

dest=${WREEL_SYSROOT_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/wreel-sysroot}
packages_file=$here/h700-sysroot.packages
lock_file='' log='' no_lock=0 dry_run=0 offline=0
while (($#)); do
    case $1 in
        --dest)     dest=${2:?--dest needs a directory}; shift 2 ;;
        --packages) packages_file=${2:?--packages needs a file}; shift 2 ;;
        --lock)     lock_file=${2:?--lock needs a file}; shift 2 ;;
        --log)      log=${2:?--log needs a file}; shift 2 ;;
        --no-lock)  no_lock=1; shift ;;
        --dry-run)  dry_run=1; shift ;;
        --offline)  offline=1; shift ;;
        -h|--help)  usage; exit 0 ;;
        *)          usage >&2; exit 2 ;;
    esac
done
((!dry_run || !offline)) || die "--dry-run and --offline are alternatives"

# Re-run through tee; the child's status is returned.
if [[ -n $log && -z ${WREEL_FETCH_LOGGED:-} ]]; then
    mkdir -p -- "${log%/*}"
    : >"$log"
    set +e
    WREEL_FETCH_LOGGED=1 bash "${BASH_SOURCE[0]}" "${args[@]}" 2>&1 | tee -- "$log"
    exit "${PIPESTATUS[0]}"
fi

root=$dest/h700-bullseye
debs=$root/debs
index=$root/index

# The list: "snapshot TIMESTAMP", NAME (fetch), -NAME (absent), and optionally
# "arch ARCH" (index to read, default arm64) and "lock NAME" (resolved lock).
[[ -r $packages_file ]] || die "cannot read $packages_file"
snapshot='' target_arch=arm64 lock_name=h700-bullseye
want=()
omit=()
while IFS= read -r line || [[ -n $line ]]; do
    read -r -a f <<<"${line%%#*}"
    ((${#f[@]})) || continue
    case ${f[0]} in
        snapshot) snapshot=${f[1]:-} ;;
        arch)     target_arch=${f[1]:-} ;;
        lock)     lock_name=${f[1]:-} ;;
        -*)       omit+=("${f[0]#-}") ;;
        *)        ((${#f[@]} == 1)) || die "$packages_file: cannot read line '$line'"
                  want+=("${f[0]}") ;;
    esac
done <"$packages_file"
[[ $snapshot =~ ^[0-9]{8}T[0-9]{6}Z$ ]] ||
    die "$packages_file: needs a 'snapshot YYYYMMDDTHHMMSSZ' line"
[[ $target_arch =~ ^[a-z0-9]+$ && $lock_name =~ ^[a-z0-9-]+$ ]] ||
    die "$packages_file: bad 'arch' or 'lock' line"
((${#want[@]})) || die "$packages_file lists no packages"
default_lock=${packages_file%.packages}.lock
resolved_lock=$root/$lock_name.lock
for name in "${want[@]}"; do
    # In the sysroot a libstdc++-10-dev would shadow the compiler's own headers.
    [[ $target_arch == arm64 && ( $name == libstdc++* || $name == g++* ) ]] &&
        die "$packages_file names $name; the sysroot must not hold a C++ library"
    [[ $name =~ ^[a-z0-9][a-z0-9+.-]+$ ]] || die "$packages_file: '$name' is not a package name"
done

base=https://snapshot.debian.org/archive/debian/$snapshot
curl_proto=(--proto '=https' --proto-redir '=https')
if [[ -n $mirror_override ]]; then
    base=$mirror_override
    curl_proto=(--proto '=https,file' --proto-redir '=https,file')
fi

work=
cleanup() { [[ -z $work ]] || rm -rf -- "$work"; }
trap cleanup EXIT

sha256_of() { sha256sum -- "$1" | cut -d' ' -f1; }

# get URL OUTFILE: OUTFILE exists only when complete.
get()
{
    local url=$1 out=$2
    curl -q --fail --silent --show-error --location "${curl_proto[@]}" \
        --retry 5 --retry-all-errors --retry-delay 15 --connect-timeout 30 \
        --speed-limit 1000 --speed-time 60 --max-time 1800 \
        --output "$out.part" "$url" ||
        { rm -f -- "$out.part"; die "download failed: $url"; }
    mv -f -- "$out.part" "$out"
}

# Exactly one clear-signed message, as apt requires (gpgv alone accepts extra
# text or a second one). Consecutive signature blocks (one per signer) are one.
single_block()
{
    awk '
        NR == 1 && $0 != "-----BEGIN PGP SIGNED MESSAGE-----" { bad = 1 }
        /^-----BEGIN PGP SIGNED MESSAGE-----\r?$/ { if (++msgs > 1) bad = 1; next }
        /^-----BEGIN PGP SIGNATURE-----\r?$/ { if (armor) bad = 1; armor = sigs = sigs + 1; next }
        /^-----END PGP SIGNATURE-----\r?$/ { if (!armor) bad = 1; armor = 0; next }
        sigs && !armor && /[^[:space:]]/ { bad = 1 }
        END { exit (bad || msgs != 1 || !sigs || armor) ? 1 : 0 }' "$1"
}

# Verify InRelease $1 into $2, one keyring at a time (the log names the
# signer). gpgv's status stream decides, not its exit status (an extra signer we
# lack fails it): any BADSIG/EXPSIG/EXPKEYSIG/REVKEYSIG, or no VALIDSIG, rejects.
verify_inrelease()
{
    local in=$1 out=$2 status k ok=0
    single_block "$in" || die "InRelease is not exactly one clear-signed message"
    install -d -m 700 -- "$work/gnupg"
    for k in "${keys[@]}"; do
        status=$(GNUPGHOME=$work/gnupg gpgv --status-fd 1 --keyring "$k" \
            --output "$work/gpgv.out" "$in" 2>>"$work/gpgv.err" || true)
        if grep -qE '^\[GNUPG:\] (BADSIG|EXPSIG|EXPKEYSIG|REVKEYSIG) ' <<<"$status"; then
            ok=0; break
        elif grep -qE '^\[GNUPG:\] VALIDSIG ' <<<"$status"; then
            ok=1
            mv -f -- "$work/gpgv.out" "$out"
            awk -v k="${k##*/}" '$2 == "VALIDSIG" { print "  signed by key " ($12 == "" ? $3 : $12) ", keyring " k }' <<<"$status"
        fi
    done
    if ((!ok)); then
        rm -f -- "$out"
        sed 's/^/  /' "$work/gpgv.err" >&2
        die "InRelease signature not verified by the Debian archive keys (${keys[*]##*/})"
    fi
    grep -qx "Codename: $suite" "$out" || die "verified Release is not for $suite"
}

release_entry()
{
    awk -v path="$2" '
        /^SHA256:/ { on = 1; next }
        /^[^ ]/    { on = 0 }
        on && $3 == path { print $1, $2; found = 1; exit }
        END { exit found ? 0 : 1 }' "$1"
}

# fetch_index RELEASE PATH OUT: OUT matches the verified Release, or this dies.
fetch_index()
{
    local rel=$1 path=$2 out=$3 want_sha want_size
    read -r want_sha want_size < <(release_entry "$rel" "$path") ||
        die "Release has no entry for $path"
    if [[ -f $out && $(sha256_of "$out") == "$want_sha" ]]; then
        note "  cached  $path"
        return 0
    fi
    ((!offline)) || die "$path is not cached, or differs from Release: run without --offline"
    note "  fetch   $path"
    get "$base/dists/$suite/$path" "$out"
    if [[ $(sha256_of "$out") != "$want_sha" || $(wc -c <"$out") -ne $want_size ]]; then
        rm -f -- "$out"
        die "$path does not match the SHA256/size in the verified Release"
    fi
}

# One line per wanted package: name version arch filename sha256 size depends
# (Depends and Pre-Depends, spaces as "_"). A package in two indexes must be
# the same stanza in both.
resolve()
{
    awk -v wanted="$(printf '%s\n' "${want[@]}")" '
        BEGIN {
            n = split(wanted, w, "\n")
            for (i = 1; i <= n; i++) if (w[i] != "") want[w[i]] = 1
        }
        function emit(   pkg, l) {
            pkg = f["Package"]
            if (pkg in want) {
                gsub(/ /, "_", dep)
                l = pkg " " f["Version"] " " f["Architecture"] " " f["Filename"] " " f["SHA256"] " " f["Size"] " " (dep == "" ? "-" : dep)
                if ((pkg in out) && out[pkg] != l) dup = dup " " pkg
                out[pkg] = l
            }
            delete f; dep = ""
        }
        /^$/ { emit(); next }
        /^(Package|Version|Architecture|Filename|SHA256|Size): / { k = $1; sub(/:$/, "", k); f[k] = substr($0, length($1) + 2) }
        /^(Pre-)?Depends: /     { d = $0; sub(/^[^:]*: /, "", d); dep = dep (dep == "" ? "" : ", ") d }
        END {
            emit()
            if (dup != "") { print "DUPLICATE" dup > "/dev/stderr"; exit 3 }
            for (p in want) {
                if (!(p in out)) { missing = missing " " p }
                else print out[p]
            }
            if (missing != "") { print "MISSING" missing > "/dev/stderr"; exit 4 }
        }' "$@" | sort
}

requirements()
{
    tr ',' '\n' <<<"${1//_/ }" | sed -E \
        -e 's/\([^)]*\)//g' -e 's/:[a-z0-9-]+//g' -e 's/\[[^]]*\]//g' \
        -e 's/<[^>]*>//g' -e 's/ +//g' -e '/^$/d'
}

report_unmet()
{
    local name req alt dep unmet=0 listed=" ${want[*]} ${omit[*]} "
    while read -r name _ _ _ _ _ dep; do
        [[ $dep != - ]] || continue
        while read -r req; do
            for alt in ${req//|/ }; do [[ $listed == *" $alt "* ]] && continue 2; done
            echo "  unmet   $name needs $req"
            unmet=$((unmet + 1))
        done < <(requirements "$dep")
    done <<<"$1"
    if ((unmet)); then echo "  $unmet unmet: add each to the list, or mark it '-' (absent), and re-run"
    else echo "  every dependency is listed or marked '-'"; fi
}

tracked=$lock_file
if ((no_lock)); then tracked=; elif [[ -z $tracked && -f $default_lock ]]; then tracked=$default_lock; fi
[[ -z $tracked || -f $tracked ]] || die "lock file $tracked does not exist"

note "snapshot   $snapshot"
note "mirror     $base"
note "dest       $root"
note "packages   ${#want[@]} listed, ${#omit[@]} absent, in $(basename "$packages_file")"
note "lock       ${tracked:-none yet; this run writes $resolved_lock}"
for v in ${!WREEL_SYSROOT_@}; do note "environment $v=${!v}"; done

if ((dry_run)); then
    note $'\nwould fetch (nothing is written):'
    note "  $base/dists/$suite/InRelease"
    note "  $base/dists/$suite/main/binary-$target_arch/Packages.xz"
    note "  $base/dists/$suite/main/binary-all/Packages.xz  (unless Release has No-Support-for-Architecture-all)"
    if [[ -n $tracked ]]; then awk -v b="$base" '$1 == "pkg" { print "  " b "/" $7 }' "$tracked"
    else note "  one pool/ URL per package, known once the index is cached (--offline)"; fi
    exit 0
fi

for t in curl gpgv xz awk sha256sum sort mktemp date; do command -v "$t" >/dev/null || die "$t not found"; done
if [[ -n $keyring_override ]]; then IFS=: read -r -a keys <<<"$keyring_override"; fi
for k in "${keys[@]}"; do
    [[ -r $k ]] || die "keyring $k not readable (apt install debian-archive-keyring)"
done
if ((offline)); then
    [[ -f $index/InRelease ]] || die "no cached index at $index: fetch first"
else
    mkdir -p -- "$debs" "$index"
fi
work=$(mktemp -d -- "$root/.work.XXXXXX")

note $'\n1. archive signature'
# Online, a fresh InRelease replaces the cached one only once it verifies.
inrelease=$index/InRelease
if ((offline)); then note "  cached  InRelease"; else
    inrelease=$work/InRelease
    get "$base/dists/$suite/InRelease" "$inrelease"
    note "  fetch   InRelease"
fi
verify_inrelease "$inrelease" "$work/Release"
if ((offline)); then
    [[ $(cat "$index/snapshot" 2>/dev/null) == "$snapshot" ]] ||
        die "cached index is not for snapshot $snapshot: run without --offline"
else
    mv -f -- "$inrelease" "$index/InRelease"
    echo "$snapshot" >"$index/snapshot"
fi
# Warn only: an older signed Release may not be the one asked for.
rel_date=$(sed -n 's/^Date: //p' "$work/Release")
snap_s=$(date -u -d "${snapshot:0:4}-${snapshot:4:2}-${snapshot:6:2} ${snapshot:9:2}:${snapshot:11:2}" +%s)
((snap_s - $(date -u -d "$rel_date" +%s 2>/dev/null || echo 0) < 45 * 86400)) ||
    note "  warning: Release is dated $rel_date, 45+ days before the snapshot"

note $'\n2. package indexes'
# index/ keeps the decompressed index (--offline: a temp copy). Release says
# whether arch:all lives in the arch's index alone; if not, read both.
unpacked=$index archs=("$target_arch") files=()
if ((offline)); then unpacked=$work; fi
grep -qx 'No-Support-for-Architecture-all: Packages' "$work/Release" || archs+=(all)
for arch in "${archs[@]}"; do
    fetch_index "$work/Release" "main/binary-$arch/Packages.xz" "$index/Packages.$arch.xz"
    xz -dc -- "$index/Packages.$arch.xz" >"$unpacked/Packages.$arch.part"
    mv -f -- "$unpacked/Packages.$arch.part" "$unpacked/Packages.$arch"
    files+=("$unpacked/Packages.$arch")
done

note $'\n'"3. resolve ${#want[@]} packages"
lines=$(resolve "${files[@]}") || die "could not resolve the package list (see above)"
{
    echo "# From h700-sysroot-fetch.sh; commit it beside the package list to pin."
    echo "snapshot $snapshot"
    echo "suite $suite"
    while read -r name ver arch fn sha size dep; do
        echo "pkg $name $ver $arch $sha $size $fn"
    done <<<"$lines"
} >"$work/lock"
if [[ -n $tracked ]]; then
    if ! diff -u <(grep -v '^#' "$tracked") <(grep -v '^#' "$work/lock") >"$work/lock.diff"; then
        sed 's/^/  /' "$work/lock.diff" >&2
        die "the archive resolves differently from $tracked (diff above)"
    fi
    note "  identical to $tracked"
fi
while read -r name ver arch fn sha size dep; do
    printf '  %-24s %-24s %s\n' "$name" "$ver" "$arch"
done <<<"$lines"

note $'\n4. packages'
total=0 todo=0 todo_bytes=0
while read -r name ver arch fn sha size dep; do
    deb=${fn##*/}
    file=$debs/$deb
    total=$((total + size))
    if [[ -f $file && $(sha256_of "$file") == "$sha" ]]; then
        note "  cached  $deb"
        continue
    fi
    todo=$((todo + 1))
    todo_bytes=$((todo_bytes + size))
    if ((offline)); then
        note "  needed  $base/$fn"
        note "          sha256 $sha, $size bytes"
        continue
    fi
    note "  fetch   $deb ($size bytes)"
    get "$base/$fn" "$file"
    if [[ $(sha256_of "$file") != "$sha" || $(wc -c <"$file") -ne $size ]]; then
        rm -f -- "$file"
        die "$deb does not match the SHA256/size in the verified Packages"
    fi
done <<<"$lines"
((offline)) || cp -- "$work/lock" "$resolved_lock"

note $'\n5. dependencies of the listed packages'
report_unmet "$lines"

note ""
if ((offline)); then
    note "offline: $todo of $(wc -l <<<"$lines") packages still to download ($todo_bytes bytes); nothing written"
else
    note "fetched $todo new of $(wc -l <<<"$lines") packages ($total bytes in all) into $root"
    [[ -n $tracked ]] || note "to pin this: cp $resolved_lock $default_lock and commit it"
    note "next: h700-sysroot.sh assemble --dest $dest"
fi
