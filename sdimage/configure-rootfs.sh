#!/bin/bash
# usage: sudo ./configure-rootfs.sh <rootfs-dir> <linux-src-dir>
set -e
R=$(realpath "$1"); K=$(realpath "$2")
KREL=$(cat "$K/include/config/kernel.release")
make -C "$K" ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- INSTALL_MOD_PATH="$R" INSTALL_MOD_STRIP=1 modules_install >/dev/null
rm -f "$R/etc/apt/sources.list"
cat > "$R/etc/apt/sources.list.d/debian.sources" <<'EOF'
Types: deb
URIs: http://deb.debian.org/debian
Suites: trixie trixie-updates
Components: main contrib non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: http://deb.debian.org/debian-security
Suites: trixie-security
Components: main contrib non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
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
for m in proc sys dev dev/pts; do mount --bind /$m "$R/$m"; done
trap 'for m in dev/pts dev sys proc; do umount -l "$R/$m"; done' EXIT
cp /etc/resolv.conf "$R/etc/resolv.conf"
chroot "$R" /bin/bash -ec "
export DEBIAN_FRONTEND=noninteractive LC_ALL=C
apt-get update -q >/dev/null
apt-get -y -q upgrade >/dev/null
echo root:doom | chpasswd
id igor >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo,audio,video,input,dialout,plugdev igor
echo igor:doom | chpasswd
systemctl enable serial-getty@ttyS0.service ssh.service systemd-timesyncd.service regen-ssh-hostkeys.service
sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/; s/^# *pt_BR.UTF-8/pt_BR.UTF-8/' /etc/locale.gen; locale-gen >/dev/null
echo LANG=en_US.UTF-8 > /etc/default/locale
ln -sf /usr/share/zoneinfo/America/Sao_Paulo /etc/localtime; echo America/Sao_Paulo > /etc/timezone
depmod -a $KREL
rm -f /etc/ssh/ssh_host_*
apt-get clean; rm -rf /var/lib/apt/lists/*
"
: > "$R/etc/resolv.conf"
echo "configured rootfs for $KREL"
