# Shippable Anbernic H700 build environment: Debian 11 (bullseye).
#
# Why bullseye. A binary links the glibc and the libgcc/libstdc++ runtime of the
# toolchain that built it. Debian 12's GCC 12 and glibc 2.36 emit references to
# GLIBC_2.32 .. 2.36 that a firmware with glibc 2.31 (PortMaster's documented
# floor) cannot load. Bullseye is glibc 2.31 and GCC 10.2.1, so everything built
# here asks for 2.31 at most; `ctest` runs the glibc_floor test to prove it.
#
# Everything is installed from snapshot.debian.org at one timestamp, so a rebuild
# next year resolves the same package versions. The base image is a dated tag,
# pinned by digest, built before that timestamp: apt never downgrades, so a base
# newer than the snapshot would hold packages the snapshot cannot match.
#
# Normally driven by scripts/h700-docker.sh, which builds this image, runs the
# `h700-sysroot` preset inside it and prints the evidence. By hand:
#
#     docker build -f devices/docker/h700.Dockerfile -t agnus-h700 .
#     docker run --rm -it --user "$(id -u):$(id -g)" -e HOME=/tmp \
#         -v "$PWD":/src -w /src agnus-h700 bash
#     cmake --preset h700-sysroot -B /src/.cache/h700-docker/build \
#         -DAGNUS_TARGET_FIRMWARE=portmaster
#
# The compiler is bullseye's own aarch64 cross GCC. The "sysroot" is the image's
# own root directory: the arm64 -dev packages are installed beside the amd64
# ones (Debian multiarch), which is why AGNUS_H700_SYSROOT is "/". See
# devices/toolchains/aarch64-handheld.cmake for how that is told apart from the
# host's own files.

# debian:bullseye-20240904, the multi-arch index digest. From
#   https://hub.docker.com/v2/repositories/library/debian/tags/bullseye-20240904
# on 2026-12-30 (pushed 2024-09-04). Not the moving `bullseye` tag: that one
# is rebuilt with each security update, and by now holds package versions newer
# than DEBIAN_SNAPSHOT, which apt cannot install against.
ARG BASE_IMAGE=debian:bullseye-20240904@sha256:8ccc486c29a3ad02ad5af7f1156e2152dff3ba5634eec9be375269ef123457d8
FROM ${BASE_IMAGE}

# The archive state every package below is resolved against: the same three
# suites the base image's own sources.list names. It is on or after the base
# image's build date (2024-09-04), so nothing the image holds is newer than what
# apt can see. Bullseye's last point release (11.11, 2024-08-31) is before it.
# Changing it changes every version.
ARG DEBIAN_SNAPSHOT=20240915T000000Z

# CMake is 3.31.6 because the presets need 3.21 and bullseye has 3.18. The
# official release binary, as devices/docker/miyoomini.Dockerfile takes it.
# SHA-256 from
#   https://github.com/Kitware/CMake/releases/download/v3.31.6/cmake-3.31.6-SHA-256.txt
# (the cmake-3.31.6-linux-x86_64.tar.gz line).
ARG CMAKE_VERSION=3.31.6
ARG CMAKE_SHA256=5a1133ff103c71eb5120e2cc3de922733e7d8a26a98ae716397e8676adb367bf

# patchelf, as in miyoomini.Dockerfile: `bundle-portmaster` drops NEEDED entries
# a binary does not use and clears RUNPATH with it, and skips both without it.
# The release publishes no checksum file; this is the "digest" GitHub records for
# the asset, from
#   https://api.github.com/repos/NixOS/patchelf/releases/tags/0.19.1
ARG PATCHELF_VERSION=0.19.1
ARG PATCHELF_SHA256=a6818fef80128fb354423234ecacdcca3e993913d774e5d8346bc63f70fed4cf

ENV DEBIAN_FRONTEND=noninteractive

# Only the Debian archive's signed Release file vouches for what apt installs, so
# the transport can stay plain http (the base image has no CA certificates yet).
# check-valid-until=no because a snapshot's Release file expired long ago.
RUN set -eux; \
    printf '%s\n' \
        "deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/${DEBIAN_SNAPSHOT}/ bullseye main" \
        "deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/${DEBIAN_SNAPSHOT}/ bullseye-updates main" \
        "deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/${DEBIAN_SNAPSHOT}/ bullseye-security main" \
        > /etc/apt/sources.list; \
    rm -f /etc/apt/sources.list.d/*; \
    printf 'Acquire::Retries "5";\nAPT::Install-Recommends "false";\n' \
        > /etc/apt/apt.conf.d/99agnus; \
    dpkg --add-architecture arm64

# Host tools, the GCC 10 cross compiler, and what the build runs on the host:
#
#   g++-aarch64-linux-gnu  bullseye's 4:10.2.1, with binutils (readelf) and the
#                          cross libc it links against
#   libwayland-bin         wayland-scanner, which SDL2's Wayland backend runs
#   qemu-user-static       ctest runs the arm64 binaries; `-L /` is its loader path
#   ninja-build            bullseye's 1.10.1. ninja publishes no checksum for its
#                          release binaries, and apt's signed index is a stronger
#                          check than none. CMake 3.31 needs 1.10.
#   git, ca-certificates   FetchContent clones the dependencies; wget fetches the
#                          two release binaries below
#
# No ccache: nothing is required to cache, and HOME is /tmp in the container.
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        ca-certificates wget git pkg-config \
        gcc-aarch64-linux-gnu g++-aarch64-linux-gnu binutils-aarch64-linux-gnu \
        libwayland-bin qemu-user-static ninja-build; \
    rm -rf /var/lib/apt/lists/*

# What SDL2 loads with dlopen() on the device and needs headers for here: the
# arm64 -dev packages for KMSDRM, EGL/GLES2, Wayland, ALSA, PulseAudio and udev.
# apt adds their own dependencies (libglib2.0-dev for libpulse-dev, and so on).
# libc6 and libc6-dev name the arm64 glibc explicitly: its version is the floor,
# and libc6:arm64 is what puts the loader at /lib/ld-linux-aarch64.so.1 for qemu.
# The -dev packages are Multi-Arch: same, so they install beside the amd64 ones.
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        libc6:arm64 libc6-dev:arm64 \
        libdrm-dev:arm64 libgbm-dev:arm64 \
        libegl-dev:arm64 libgles-dev:arm64 \
        libasound2-dev:arm64 libpulse-dev:arm64 libudev-dev:arm64 \
        libwayland-dev:arm64 libxkbcommon-dev:arm64 libffi-dev:arm64 \
        wayland-protocols; \
    rm -rf /var/lib/apt/lists/*

# `sha256sum -c` fails the build, with the file name, on a mismatch.
RUN set -eux; \
    mkdir -p /opt/cmake; \
    wget -nv -O /tmp/cmake.tar.gz \
        "https://github.com/Kitware/CMake/releases/download/v${CMAKE_VERSION}/cmake-${CMAKE_VERSION}-linux-x86_64.tar.gz"; \
    echo "${CMAKE_SHA256}  /tmp/cmake.tar.gz" | sha256sum -c -; \
    tar -xzf /tmp/cmake.tar.gz -C /opt/cmake --strip-components=1; \
    wget -nv -O /tmp/patchelf.tar.gz \
        "https://github.com/NixOS/patchelf/releases/download/${PATCHELF_VERSION}/patchelf-${PATCHELF_VERSION}-x86_64.tar.gz"; \
    echo "${PATCHELF_SHA256}  /tmp/patchelf.tar.gz" | sha256sum -c -; \
    tar -xzf /tmp/patchelf.tar.gz -C /usr/local ./bin/patchelf; \
    rm /tmp/cmake.tar.gz /tmp/patchelf.tar.gz

# Ahead of /usr/bin so the modern CMake wins over bullseye's 3.18.
ENV PATH="/opt/cmake/bin:${PATH}"

# What the `h700-sysroot` preset reads (CMakePresets.json). The sysroot is this
# image's own root; the compiler prefix is absolute on purpose, so that a build
# never falls back to a GCC found on PATH.
ENV AGNUS_H700_SYSROOT=/
ENV AGNUS_H700_TOOLCHAIN=/usr/bin/aarch64-linux-gnu-

# Tells devices/packaging/Packaging.cmake that this configure runs in this
# image, so the bundle's README may say Debian 11 and glibc 2.31. Only its
# presence matters.
ENV AGNUS_H700_IMAGE=1

# Fails the build, rather than a later configure, if the pieces are not what the
# shippable build needs. The versions print for whoever reads the log.
RUN set -eu; \
    cxx="${AGNUS_H700_TOOLCHAIN}g++"; \
    "$cxx" --version | head -n 1; \
    case "$("$cxx" -dumpfullversion)" in 10.*) ;; \
        *) echo "error: $cxx is not GCC 10" >&2; exit 1 ;; esac; \
    cmake --version | head -n 1; \
    ninja --version; \
    patchelf --version; \
    qemu-aarch64-static --version | head -n 1; \
    "${AGNUS_H700_TOOLCHAIN}readelf" --version | head -n 1; \
    git --version; \
    wayland-scanner --version; \
    libc="$(dpkg-query -W -f='${Version}' libc6:arm64)"; \
    echo "libc6:arm64 ${libc}"; \
    case "$libc" in 2.31-*) ;; \
        *) echo "error: libc6:arm64 is ${libc}, not 2.31" >&2; exit 1 ;; esac; \
    test -e /lib/ld-linux-aarch64.so.1; \
    PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig \
        pkg-config --modversion libdrm gbm egl glesv2 alsa libpulse libudev \
            wayland-client wayland-egl wayland-cursor xkbcommon

WORKDIR /src
CMD ["/bin/bash"]
