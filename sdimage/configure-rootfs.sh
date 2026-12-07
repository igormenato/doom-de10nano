#!/bin/bash
# usage: sudo ./configure-rootfs.sh <rootfs-dir> <linux-src-dir>
set -e
R=$(realpath "$1"); K=$(realpath "$2")
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/.." && pwd)
KREL=$(cat "$K/include/config/kernel.release")
CC=${CROSS_COMPILE:-arm-linux-gnueabihf-}gcc
make -C "$K" ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- INSTALL_MOD_PATH="$R" INSTALL_MOD_STRIP=1 modules_install >/dev/null
# board files (ALSA, tools, FPGA shutdown hook)
install -m644 "$REPO/linux/conf/asound.conf" "$R/etc/asound.conf"
install -D -m644 "$REPO/linux/conf/modules-load.d/de10-hdmi.conf" "$R/etc/modules-load.d/de10-hdmi.conf"
rm -f "$R/etc/modules-load.d/g_ether.conf" "$R/etc/modprobe.d/g_ether.conf"
install -D -m755 "$REPO/linux/scripts/fpga-quiesce" "$R/usr/lib/systemd/system-shutdown/fpga-quiesce"
mkdir -p "$R/usr/local/bin"
install -m755 "$REPO/linux/scripts/verify-board.sh" "$REPO/linux/scripts/de10-usb-mode" "$R/usr/local/bin/"
ST=$HERE/work/board-build
rm -rf "$ST"
mkdir -p "$ST/snd-de10-hdmi" "$ST/tools"
cp "$REPO/linux/snd-de10-hdmi/Makefile" "$REPO/linux/snd-de10-hdmi/"*.c "$ST/snd-de10-hdmi/"
cp "$REPO/linux/de10.h" "$ST/"
cp "$REPO/linux/tools/"*.c "$REPO/linux/tools/Makefile" "$REPO/linux/tools/vidregs" "$ST/tools/"
make -C "$ST/snd-de10-hdmi" KDIR="$K" CROSS_COMPILE=arm-linux-gnueabihf-
install -D -m644 "$ST/snd-de10-hdmi/snd-de10-hdmi.ko" "$R/lib/modules/$KREL/updates/snd-de10-hdmi.ko"
make -C "$ST/tools" CC="$CC" CFLAGS="-O2 -Wall -I$K/include/uapi -I$K/include" DESTDIR="$R" PREFIX=/usr/local install
write_apt_sources() {
  local mirror=$1 security=$2
  local keyring=/usr/share/keyrings/debian-archive-keyring.gpg
  if [ -e "$R/usr/share/keyrings/debian-archive-keyring.pgp" ]; then
    keyring=/usr/share/keyrings/debian-archive-keyring.pgp
  fi
  rm -f "$R/etc/apt/sources.list"
  mkdir -p "$R/etc/apt/sources.list.d"
  cat > "$R/etc/apt/sources.list.d/debian.sources" <<EOF
Types: deb
URIs: ${mirror}
Suites: trixie trixie-updates
Components: main contrib non-free-firmware
Signed-By: ${keyring}

Types: deb
URIs: ${security}
Suites: trixie-security
Components: main contrib non-free-firmware
Signed-By: ${keyring}
EOF
}
# Mirror during the chroot apt (default ftp.br.debian.org; override with DEBIAN_MIRROR).
# Official URIs go back in before the image is sealed.
BUILD_MIRROR=${DEBIAN_MIRROR:-http://ftp.br.debian.org/debian}
BUILD_SECURITY=${DEBIAN_SECURITY:-http://security.debian.org/debian-security}
write_apt_sources "$BUILD_MIRROR" "$BUILD_SECURITY"
echo de10-nano > "$R/etc/hostname"
printf '127.0.0.1\tlocalhost\n127.0.1.1\tde10-nano\n::1\tlocalhost ip6-localhost ip6-loopback\n' > "$R/etc/hosts"
cat > "$R/etc/fstab" <<'EOF'
# <device>       <mount>  <type>  <options>                     <dump> <pass>
/dev/mmcblk0p2   /        ext4    defaults,noatime              0      1
/dev/mmcblk0p1   /boot    vfat    defaults,noatime,umask=0022   0      2
EOF
mkdir -p "$R/etc/network/interfaces.d"
cat > "$R/etc/network/interfaces" <<'EOF'
source /etc/network/interfaces.d/*
auto lo
iface lo inet loopback
# Debian 13 (systemd 257) renomeia eth0 para end0 no socfpga-dwmac.
allow-hotplug end0
iface end0 inet dhcp
allow-hotplug eth0
iface eth0 inet dhcp
EOF
mkdir -p "$R/etc/ssh/sshd_config.d"
cat > "$R/etc/ssh/sshd_config.d/10-de10.conf" <<'EOF'
# TEMPORARY: password login enabled for first boot. Change passwords / switch to keys.
PasswordAuthentication yes
PermitRootLogin yes
EOF
# regenerate ssh host keys on first boot (so every card gets unique keys)
cat > "$R/etc/systemd/system/regen-ssh-hostkeys.service" <<'EOF'
[Unit]
Description=Generate SSH host keys on first boot
Before=ssh.service
ConditionPathExists=!/etc/ssh/ssh_host_ed25519_key
[Service]
Type=oneshot
ExecStart=/usr/bin/ssh-keygen -A
[Install]
WantedBy=multi-user.target
EOF
# devmem2 is not packaged in trixie; busybox provides 'devmem'
cat > "$R/usr/local/bin/devmem2" <<'EOF'
#!/bin/sh
# compat shim: devmem2 ADDR [b|h|w [VALUE]] -> busybox devmem ADDR [8|16|32 [VALUE]]
a=$1; t=${2:-w}; v=$3
case $t in b) w=8;; h) w=16;; *) w=32;; esac
exec busybox devmem "$a" $w $v
EOF
chmod +x "$R/usr/local/bin/devmem2"
DOOMST=$HERE/work/doom-install
rm -rf "$DOOMST"
mkdir -p "$DOOMST/config"
cp "$REPO/doom/install-doom-funk.sh" "$REPO/doom/launcher/"* "$DOOMST/"
cp "$REPO/doom/music/pick-track.sh" "$DOOMST/"
cp "$REPO/doom/config/"* "$DOOMST/config/"
for f in doomfb-fpga.so doomfb.so crispy-doom-opt; do
  [ -f "$REPO/artifacts/$f" ] && cp "$REPO/artifacts/$f" "$DOOMST/"
done
if track=$("$REPO/doom/music/pick-track.sh" "$REPO/artifacts"); then
  ext=$(printf '%s' "${track##*.}" | tr 'A-Z' 'a-z')
  cp "$track" "$DOOMST/mandelao.$ext"
fi
if [ -f "$DOOMST/doomfb-fpga.so" ]; then
  rm -rf "$R/tmp/doom-install"
  mkdir -p "$R/tmp"
  cp -a "$DOOMST" "$R/tmp/doom-install"
else
  echo "aviso: sem artifacts/doomfb-fpga.so; imagem sem doom-funk"
fi
# Rootless Podman: /sys bind falha; rbind funciona. binfmt no chroot é
# instável — o qemu-arm-static copiado no rootfs interpreta o armhf.
mkdir -p "$R/proc" "$R/sys" "$R/dev/pts"
mount -t proc proc "$R/proc"
mount --rbind /sys "$R/sys" 2>/dev/null && mount --make-rslave "$R/sys" 2>/dev/null || true
mount --bind /dev "$R/dev"
mount --bind /dev/pts "$R/dev/pts" 2>/dev/null || true
trap 'for m in dev/pts dev sys proc; do umount -l "$R/$m" 2>/dev/null || true; done' EXIT
[ -x "$R/usr/bin/qemu-arm-static" ] || cp /usr/bin/qemu-arm-static "$R/usr/bin/qemu-arm-static"
cp /etc/resolv.conf "$R/etc/resolv.conf"
chroot "$R" /usr/bin/qemu-arm-static /bin/bash -ec "
export DEBIAN_FRONTEND=noninteractive LC_ALL=C
apt-get update -q >/dev/null
apt-get -y -q full-upgrade >/dev/null
echo root:doom | chpasswd
id igor >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo,audio,video,input,dialout,plugdev igor
echo igor:doom | chpasswd
systemctl enable serial-getty@ttyS0.service ssh.service systemd-timesyncd.service regen-ssh-hostkeys.service
sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/; s/^# *pt_BR.UTF-8/pt_BR.UTF-8/' /etc/locale.gen; locale-gen >/dev/null
echo LANG=en_US.UTF-8 > /etc/default/locale
ln -sf /usr/share/zoneinfo/America/Sao_Paulo /etc/localtime; echo America/Sao_Paulo > /etc/timezone
depmod -a $KREL
if [ -f /tmp/doom-install/doomfb-fpga.so ]; then
  cd /tmp/doom-install && bash install-doom-funk.sh
  rm -rf /tmp/doom-install
fi
rm -f /etc/ssh/ssh_host_*
apt-get clean; rm -rf /var/lib/apt/lists/*
"
rm -f "$R/usr/bin/qemu-arm-static"
write_apt_sources http://deb.debian.org/debian http://deb.debian.org/debian-security
: > "$R/etc/resolv.conf"
echo "configured rootfs for $KREL"
