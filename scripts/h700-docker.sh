#!/usr/bin/env bash
# The shippable Anbernic H700 build, in Docker: builds
# devices/docker/h700.Dockerfile (bullseye, GCC 10, glibc 2.31), then inside it
# configures the `h700-sysroot` preset, builds, runs ctest (including
# glibc_floor), builds the PortMaster bundle and prints the evidence. Run from
# anywhere; it works on this worktree.
#
#   scripts/h700-docker.sh            build and test, log to .cache/h700-docker/log.txt
#   scripts/h700-docker.sh --clean    undo it
#
# Writes: the `agnus-h700` image, and the layers its build caches, in Docker's
# storage; the base image the Dockerfile names, if it was not already there;
# .cache/h700-docker/ (build tree and log); pkg/agnus-<version>-h700-portmaster.zip.
# The container runs as your user, so nothing it writes is root-owned. The first
# run is slow: it downloads the base image and every package, then builds SDL2
# and its siblings.
#
# --clean removes the `agnus-h700` image, .cache/h700-docker/ and the zip, and
# the .cache/ and pkg/ directories if that leaves them empty. It leaves the base
# image and, where BuildKit built the image, its build cache (the classic
# builder, docker.io 20.10's default, has none: its layers go with the image).
# Other builds may share both. It says so; removing them is yours to do.
#
# Ctrl-C stops the container (docker kill) and exits 130.
#
# The dependency cache is mounted read-only, as docs/DEVELOPMENT.md § The
# containers describes. Without one, FetchContent clones from github.com.

set -euo pipefail

image=agnus-h700
state=.cache/h700-docker
# Absolute, and before the cd: it is run again below, from the worktree root.
self=$(readlink -f -- "${BASH_SOURCE[0]}")
cd -- "$(dirname -- "$self")/.."

if [[ ${1:-} == --clean ]]; then
    rm -rf "$state" pkg/agnus-*-h700-portmaster.zip
    rmdir .cache pkg 2>/dev/null || true
    echo "removed $state and pkg/agnus-*-h700-portmaster.zip (and .cache/ and pkg/ if empty)"
    command -v docker >/dev/null || {
        echo "docker is not installed, or is not on PATH: the image $image, if any, is still there" >&2
        exit 1
    }
    if ! ids=$(docker images -q "$image"); then
        echo "could not ask docker about $image: is the daemon running? The image, if any, is still there" >&2
        exit 1
    fi
    if [[ -z $ids ]]; then
        echo "no image $image to remove"
    elif docker rmi "$image"; then
        echo "removed image $image"
    else
        echo "docker could not remove image $image (in use?): it is still there" >&2
        exit 1
    fi
    echo "left in place, for other builds to share: the base image and, under BuildKit, its build cache."
    echo "to drop them yourself: find the base image with 'docker images --digests debian' (a pull by digest keeps no tag; the Dockerfile's ARG BASE_IMAGE names it) and 'docker image rm <IMAGE ID>'; 'docker builder prune' empties BuildKit's cache, all builds' and not only this one's."
    exit 0
elif [[ $# -gt 0 ]]; then
    echo "usage: ${0##*/} [--clean]" >&2
    exit 2
fi

# Everything below goes to the terminal and the log. The exit status is the
# real one: the pipeline's first command, not tee's. tee ignores SIGINT (-i), so
# that the log still has what the script says after Ctrl-C.
if [[ -z ${AGNUS_H700_DOCKER_LOGGING:-} ]]; then
    mkdir -p "$state"
    export AGNUS_H700_DOCKER_LOGGING=1
    set +e
    "$self" 2>&1 | tee -i "$state/log.txt"
    exit "${PIPESTATUS[0]}"
fi

step=starting
on_exit() { local rc=$?; [[ $rc -eq 0 ]] || echo "FAILED at: $step (exit $rc)" >&2; }
trap on_exit EXIT
begin() { step=$*; printf '\n==> %s\n' "$step"; }

begin "dependency check"
[[ $(uname -m) == x86_64 ]] ||
    { echo "this host is $(uname -m); the image downloads x86_64 release binaries" >&2; exit 1; }
command -v docker >/dev/null ||
    { echo "docker is not installed, or is not on PATH" >&2; exit 1; }
docker --version
if ! info=$(docker info 2>&1); then
    echo "$info" | tail -n 5 >&2
    echo "the docker daemon is not reachable: is it running, and is your user in the 'docker' group?" >&2
    exit 1
fi
echo "docker daemon: reachable"
# The container runs as your uid and writes into the bind-mounted worktree. A
# rootless daemon, or one with userns-remap, maps that uid to a subordinate one,
# so the worktree is not writable there. SecurityOptions names both
# ("name=rootless", "name=userns"). A CLI that cannot format it is not refused:
# the check is skipped, with a warning.
if security=$(docker info --format '{{range .SecurityOptions}}{{println .}}{{end}}' 2>/dev/null); then
    if grep -Eqx 'name=(rootless|userns)' <<<"$security"; then
        echo "this container engine is rootless or remaps user namespaces (userns-remap): your uid in the container would map to a subordinate uid that cannot write the bind-mounted worktree." >&2
        echo "use a rootful docker without userns-remap; see docs/DEVELOPMENT.md § Anbernic H700." >&2
        exit 1
    fi
else
    echo "warning: 'docker info --format' failed (an old docker CLI?), so a rootless or userns-remap engine, which this run cannot use, was not checked for" >&2
fi
cache=${AGNUS_DEP_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/agnus-deps}
cache_args=()
if [[ -d $cache ]]; then
    echo "dependency cache: $cache (mounted read-only)"
    # The comparison cmake/Dependencies.cmake makes at configure, with the
    # extraction scripts/fetch-deps-cache.sh uses, so a stale cache fails here
    # in seconds and not after the image build. As there, the project prefix of
    # a name (`AGNUS_PIN_`, or the `WREEL_PIN_` of a cache stamped before the
    # rename) is dropped from both sides: the dependency set and the tags must
    # match, the prefix need not.
    strip_pin_prefix() { sed -E 's/^[A-Z0-9]+_PIN_//' | sort; }
    pins_want=$(sed -n 's/^set(\(AGNUS_PIN_[A-Z0-9_]*\)[[:space:]]*"\([^"]*\)").*/\1=\2/p' \
        cmake/Dependencies.cmake | strip_pin_prefix)
    pins_have=$(strip_pin_prefix 2>/dev/null <"$cache/PINS" || true)
    if [[ $pins_want != "$pins_have" ]]; then
        echo "the dependency cache $cache is missing, incomplete, or was populated for other pins than cmake/Dependencies.cmake names." >&2
        echo "refresh it on the host, with network, and run this again:" >&2
        echo "    $PWD/scripts/fetch-deps-cache.sh --cache $cache" >&2
        exit 1
    fi
    cache_args=(-v "$cache":/cache:ro -e AGNUS_DEP_CACHE=/cache)
else
    echo "dependency cache: none at $cache; FetchContent will need the network (scripts/fetch-deps-cache.sh makes one)"
fi

begin "docker build (the first run is slow)"
docker build -f devices/docker/h700.Dockerfile -t "$image" .

# The container's script. It is an argument to `bash -c`, not stdin: a child
# that read stdin would swallow the rest of a script fed to `bash -s`, and bash
# would still exit 0.
IFS= read -r -d '' container_script <<'EOF' || true
set -euo pipefail
b=/src/.cache/h700-docker/build
stage=starting
trap 'rc=$?; [[ $rc -eq 0 ]] || echo "FAILED in the container at: $stage (exit $rc)" >&2' EXIT
begin() { stage=$*; printf '\n--> %s\n' "$stage"; }

# Debian 11's git is 2.30. It ignores the GIT_CONFIG_COUNT variables that
# cmake/Dependencies.cmake uses to point FetchContent at the cache (git 2.31
# added them), and its submodule clones refuse the file transport unless
# protocol.file.allow says otherwise (Debian's CVE-2022-39253 backport), so both
# settings go in the global config. '*' because the mount may belong to another
# uid.
#
# When /src is a linked worktree its .git is a file naming a gitdir on the host,
# which is not mounted, and git dies (exit 128) on that gitfile wherever it finds
# it, `git config --global` included. The ceiling stops discovery from below /src
# short of it (each dependency's clone has its own .git, found first), and a
# ceiling does not cover the working directory itself, so the config calls run
# from /.
export GIT_CEILING_DIRECTORIES=/src
if [[ -d /cache ]]; then
    git -C / config --global url."file:///cache/github.com/".insteadOf https://github.com/
    git -C / config --global protocol.file.allow always
    git -C / config --global --add safe.directory '*'
fi

# A failing ctest or glibc check still gets its evidence printed, and still
# fails the run.
fail=0

begin "1/5 cmake --preset h700-sysroot"
cmake --preset h700-sysroot -B "$b" -DAGNUS_TARGET_FIRMWARE=portmaster
begin "2/5 cmake --build"
# -k 0: a failed compile does not stop ninja, so one run reports every error
# (GCC 10 has not compiled this tree before).
cmake --build "$b" -- -k 0
begin "3/5 ctest"
ctest --test-dir "$b" --output-on-failure || fail=$?
begin "4/5 cmake --build --target bundle-portmaster"
cmake --build "$b" --target bundle-portmaster

begin "5/5 evidence"
echo "compiler:"
grep -h -E '^set\(CMAKE_(C|CXX)_COMPILER(_VERSION)? ' "$b"/CMakeFiles/*/CMake{C,CXX}Compiler.cmake
mapfile -t files < <(find "$b/bundle/portmaster/ports" -type f \
    \( -name '*.aarch64' -o -name '*.so*' \) | sort)
[[ ${#files[@]} -gt 0 ]] || { echo "no staged binaries under $b/bundle/portmaster" >&2; exit 1; }
echo "NEEDED, per shipped binary:"
for f in "${files[@]}"; do
    echo "  ${f#"$b"/bundle/portmaster/}"
    "${AGNUS_H700_TOOLCHAIN}readelf" -d "$f" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/      \1/p'
done
echo "highest GLIBC_ version, per shipped binary (floor 2.31):"
AGNUS_TOOLCHAIN_PREFIX=$AGNUS_H700_TOOLCHAIN scripts/check-glibc-floor.sh --max 2.31 "${files[@]}" ||
    fail=$?
zip=$(ls -t pkg/agnus-*-h700-portmaster.zip | head -n 1)
echo "bundle: $zip"
sha256sum "$zip"
if [[ $fail -ne 0 ]]; then
    stage="ctest or the glibc floor check (output above)"
    exit "$fail"
fi
echo "$zip" > "$b/bundle-zip.txt"
EOF

# A record from an earlier run must not pass for this one.
rm -f "$state/build/bundle-zip.txt"

begin "docker run: configure, build, ctest, bundle"
# The container has a name so that Ctrl-C and SIGTERM can stop it. `--init`
# would not: tini signals only its child, and a non-interactive bash carries on
# after a foreground child that did not die of the signal. The run is a
# background job so that `wait` returns when the signal arrives; a foreground
# `docker run` would hold the trap until the container had already exited.
# docker kill is repeated until the client has gone, in case the signal came
# before the container existed. --rm still removes the container.
#
# The handler ignores INT, TERM and PIPE first and kills before it writes
# anything. With a SIGTERM to the whole process group (timeout(1), systemd) tee
# is killed too, since only Ctrl-C's SIGINT is ignored by `tee -i`; stderr is
# then a pipe with no reader, and an echo would kill this shell, or fail it under
# `set -e`, before docker kill ran. The loop gives up after ten kills when the
# daemon answers with errors. Each docker kill still waits on the daemon: one
# that hangs instead of answering blocks the handler, and with INT and TERM
# ignored only Ctrl-\ or a dockerd restart ends it. SIGHUP is not trapped, so
# run this in tmux or screen when the terminal may go away.
name=agnus-h700-run-$$
echo "container: $name (Ctrl-C stops it; so does: docker kill $name)"
run_pid=
interrupted() {
    local sig=$1 tries=10 pid=${run_pid:-${!-}}
    trap '' INT TERM PIPE
    while ((tries-- > 0)); do
        docker kill "$name" >/dev/null 2>&1 || true
        if [[ -z $pid ]] || ! kill -0 "$pid" 2>/dev/null; then break; fi
        sleep 0.5
    done
    {
        echo
        if [[ -z $pid ]]; then
            echo "interrupted before the container was started"
        elif kill -0 "$pid" 2>/dev/null; then
            echo "interrupted: docker did not stop the container $name; run: docker kill $name"
        else
            echo "interrupted: the container $name has stopped"
        fi
    } >&2 || true
    exit "$sig"
}
trap 'interrupted 130' INT
trap 'interrupted 143' TERM
docker run --rm --init --name "$name" --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "$PWD":/src -w /src "${cache_args[@]}" "$image" \
    bash -c "$container_script" h700-container & run_pid=$!
run_rc=0
wait "$run_pid" || run_rc=$?
trap - INT TERM
[[ $run_rc -eq 0 ]] || exit "$run_rc"

begin "done"
if [[ ! -s $state/build/bundle-zip.txt ]]; then
    echo "the container exited 0 but left no bundle record, $state/build/bundle-zip.txt" >&2
    exit 1
fi
zip=$(<"$state/build/bundle-zip.txt")
if [[ ! -f $zip ]]; then
    echo "the container named $zip as the bundle, and it is not there" >&2
    exit 1
fi
echo "bundle: $zip"
echo "log:    $state/log.txt (undo everything: scripts/h700-docker.sh --clean)"
