#!/bin/sh
# Um comando: clone → artifacts/de10-nano-trixie.img.xz
# Precisa de Podman ou Docker. Quartus só se não houver artifacts/soc_system.rbf.
set -e
REPO=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
cd "$REPO"

if [ ! -f artifacts/soc_system.rbf ]; then
  if command -v quartus_sh >/dev/null 2>&1; then
    echo "==> Quartus: artifacts/soc_system.rbf"
    ./fpga/build.sh
    cp artifacts/soc_system.built.rbf artifacts/soc_system.rbf
  else
    echo "erro: falta artifacts/soc_system.rbf (rode o Quartus ou use o RBF do repo)" >&2
    exit 1
  fi
fi

ENGINE=
if command -v podman >/dev/null 2>&1; then ENGINE=podman
elif command -v docker >/dev/null 2>&1; then ENGINE=docker
else
  echo "erro: instale podman ou docker" >&2
  exit 1
fi

VOL="$REPO:/src"
# :Z is needed on SELinux (Fedora) for both Podman and Docker to write the bind mount.
if [ "$ENGINE" = podman ] || [ -e /sys/fs/selinux/enforce ]; then
  VOL="$REPO:/src:Z"
fi

MIRROR=${DEBIAN_MIRROR:-http://ftp.br.debian.org/debian}
SECURITY=${DEBIAN_SECURITY:-http://security.debian.org/debian-security}

echo "==> $ENGINE build doom-de10nano-sdk"
$ENGINE build --network=host \
  --build-arg DEBIAN_MIRROR="$MIRROR" \
  --build-arg DEBIAN_SECURITY="$SECURITY" \
  -t doom-de10nano-sdk -f docker/Dockerfile docker/

echo "==> imagem SD (~20–40 min na primeira vez)"
$ENGINE run --privileged --network=host --rm \
  -v "$VOL" -w /src \
  -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" \
  -e FORCE="${FORCE:-}" -e JOBS="${JOBS:-}" \
  -e DEBIAN_MIRROR="$MIRROR" -e DEBIAN_SECURITY="$SECURITY" \
  doom-de10nano-sdk

echo
echo "gravar:"
echo "  xzcat artifacts/de10-nano-trixie.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress"
