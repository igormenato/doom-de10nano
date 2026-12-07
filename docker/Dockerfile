# SDK: cross gcc, debootstrap, qemu-arm, libs armhf pro crispy-opt.
# Contexto: docker/  (o repo entra no run via -v)
FROM docker.io/library/debian:trixie
ENV DEBIAN_FRONTEND=noninteractive
# default: ftp.br.debian.org (official BR mirror, C3SL/UFPR); override with DEBIAN_MIRROR.
ARG DEBIAN_MIRROR=http://ftp.br.debian.org/debian
ARG DEBIAN_SECURITY=http://security.debian.org/debian-security
RUN printf '%s\n' \
      "Types: deb" \
      "URIs: ${DEBIAN_MIRROR}" \
      "Suites: trixie trixie-updates" \
      "Components: main contrib non-free-firmware" \
      "Signed-By: /usr/share/keyrings/debian-archive-keyring.pgp" \
      "" \
      "Types: deb" \
      "URIs: ${DEBIAN_SECURITY}" \
      "Suites: trixie-security" \
      "Components: main contrib non-free-firmware" \
      "Signed-By: /usr/share/keyrings/debian-archive-keyring.pgp" \
      > /etc/apt/sources.list.d/debian.sources \
 && dpkg --add-architecture armhf \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl git wget xz-utils rsync file \
      build-essential bison flex bc pkg-config \
      gcc-arm-linux-gnueabihf binutils-arm-linux-gnueabihf \
      qemu-user-static binfmt-support debootstrap \
      fdisk dosfstools e2fsprogs mtools u-boot-tools device-tree-compiler kmod \
      libssl-dev libgnutls28-dev python3 python3-setuptools python3-pyelftools \
      python3-jsonschema swig \
      autoconf automake \
      libsdl2-dev:armhf libsdl2-mixer-dev:armhf libsdl2-net-dev:armhf \
      libsamplerate0-dev:armhf libpng-dev:armhf zlib1g-dev:armhf \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
ENTRYPOINT ["/src/sdimage/build-all.sh"]
