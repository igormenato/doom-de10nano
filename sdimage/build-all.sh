#!/bin/bash
# Monta U-Boot + kernel + rootfs + doom e gera artifacts/de10-nano-trixie.img.xz
# Rode via ./build.sh (Docker/Podman). Como root, também: ./sdimage/build-all.sh
set -euo pipefail
log() { printf '==> %s\n' "$*"; }
die() { printf 'erro: %s\n' "$*" >&2; exit 1; }

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/.." && pwd)
W=$HERE/work
U=$W/u-boot
K=$W/linux-6.12.120
R=$W/rootfs
JOBS=${JOBS:-$(nproc)}
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-
export DEBIAN_MIRROR=${DEBIAN_MIRROR:-http://ftp.de.debian.org/debian}
export DEBIAN_SECURITY=${DEBIAN_SECURITY:-http://security.debian.org/debian-security}

[ "$(id -u)" -eq 0 ] || die "precisa root (o container já é)"
[ -f "$REPO/artifacts/soc_system.rbf" ] || die "falta artifacts/soc_system.rbf (Quartus ou o RBF do repo)"
mkdir -p "$W" "$REPO/artifacts"

enable_qemu_arm() {
  if [ ! -e /proc/sys/fs/binfmt_misc/qemu-arm ]; then
    mkdir -p /proc/sys/fs/binfmt_misc
    mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc 2>/dev/null || true
    if [ -f /usr/lib/binfmt.d/qemu-arm.conf ]; then
      grep -v '^#' /usr/lib/binfmt.d/qemu-arm.conf > /proc/sys/fs/binfmt_misc/register || true
    fi
  fi
  [ -e /proc/sys/fs/binfmt_misc/qemu-arm ] || die "binfmt qemu-arm ausente (--privileged?)"
}

# --- shim (cross) ---
if [ -n "${FORCE:-}" ] || [ ! -f "$REPO/artifacts/doomfb-fpga.so" ]; then
  log "shim"
  (cd "$REPO/doom/shim" && ./build.sh)
fi

# --- crispy-opt (cross, opcional se as libs armhf existirem) ---
if [ -n "${FORCE:-}" ] || [ ! -f "$REPO/artifacts/crispy-doom-opt" ]; then
  if [ -d /usr/lib/arm-linux-gnueabihf/pkgconfig ]; then
    log "crispy-doom-opt (cross)"
    "$REPO/doom/crispy/build-cross.sh"
  else
    log "sem libs armhf; imagem usa o crispy do Debian"
  fi
fi

# --- U-Boot ---
if [ -n "${FORCE:-}" ] || [ ! -f "$U/u-boot-with-spl.sfp" ]; then
  log "U-Boot socfpga_v2025.07"
  if [ ! -d "$U/.git" ]; then
    rm -rf "$U"
    git clone --depth 1 --branch socfpga_v2025.07 --single-branch \
      https://github.com/altera-opensource/u-boot-socfpga "$U"
  fi
  for p in "$HERE/uboot/uboot-0001-"*.patch; do
    git -C "$U" apply --check "$p" 2>/dev/null && git -C "$U" apply "$p"
  done
  make -C "$U" socfpga_de10_nano_defconfig
  (cd "$U" && scripts/kconfig/merge_config.sh -m .config "$HERE/uboot/uboot-de10.fragment" && make olddefconfig)
  make -C "$U" -j"$JOBS"
  [ -f "$U/u-boot-with-spl.sfp" ] || die "U-Boot não gerou u-boot-with-spl.sfp"
fi

# --- kernel ---
if [ -n "${FORCE:-}" ] || [ ! -f "$K/arch/arm/boot/zImage" ]; then
  log "kernel 6.12.120"
  if [ ! -d "$K" ]; then
    curl -L --fail -o "$W/linux-6.12.120.tar.xz" \
      https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.12.120.tar.xz
    tar -C "$W" -xf "$W/linux-6.12.120.tar.xz"
  fi
  cp "$HERE/dts/socfpga_cyclone5_de10_nano.dts" \
    "$K/arch/arm/boot/dts/intel/socfpga/"
  grep -q socfpga_cyclone5_de10_nano.dtb "$K/arch/arm/boot/dts/intel/socfpga/Makefile" \
    || sed -i 's/socfpga_cyclone5_de0_nano_soc.dtb \\/&\n\tsocfpga_cyclone5_de10_nano.dtb \\/' \
         "$K/arch/arm/boot/dts/intel/socfpga/Makefile"
  make -C "$K" socfpga_defconfig
  (cd "$K" && scripts/kconfig/merge_config.sh -m .config "$HERE/kernel/kernel-de10.fragment" && make olddefconfig)
  make -C "$K" -j"$JOBS" zImage modules dtbs
fi

# --- rootfs ---
enable_qemu_arm
if [ -n "${FORCE:-}" ] || [ ! -x "$R/usr/bin/apt-get" ]; then
  log "debootstrap trixie armhf"
  rm -rf "$R"
  mkdir -p "$R"
  debootstrap --arch=armhf --foreign --variant=minbase \
    --include=systemd,systemd-sysv,udev,dbus,openssh-server,sudo,ifupdown,isc-dhcp-client,nano,i2c-tools,alsa-utils,usbutils,ca-certificates,wget,kmod,iproute2,iputils-ping,netbase,locales,less,procps,systemd-timesyncd,busybox \
    trixie "$R" "$DEBIAN_MIRROR"
  cp /usr/bin/qemu-arm-static "$R/usr/bin/qemu-arm-static"
  chroot "$R" /usr/bin/qemu-arm-static /debootstrap/debootstrap --second-stage
fi

log "configure-rootfs"
"$HERE/configure-rootfs.sh" "$R" "$K"

log "assemble-image"
(cd "$HERE" && ./assemble-image.sh)

cp -f "$HERE/images/de10-nano-trixie.img.xz" "$REPO/artifacts/de10-nano-trixie.img.xz"
# Dono do bind-mount: uid 0 no Podman rootless (= usuário do host); HOST_UID no Docker rootful.
owner=$(stat -c %u:%g "$REPO")
chown "$owner" "$REPO/artifacts/de10-nano-trixie.img.xz" 2>/dev/null || true
chown -R "$owner" "$W" "$HERE/images" 2>/dev/null || true
log "ok: artifacts/de10-nano-trixie.img.xz"
ls -lh "$REPO/artifacts/de10-nano-trixie.img.xz"
