#!/bin/sh
# Laptop -> placa na LAN (eth0 DHCP). Copia RBF, driver, ferramentas e o doom.
# uso: BOARD=root@<ip> ./provision-board.sh
set -eu
ROOT=$(cd "$(dirname "$0")" && pwd)
if [ -z "${BOARD:-}" ]; then
  echo "uso: BOARD=root@<ip-eth0> $0" >&2
  exit 1
fi
B=$BOARD
P=${DOOM_PASS:-doom}
SSHO="-o StrictHostKeyChecking=accept-new -o ConnectTimeout=5"
SSH="sshpass -p $P ssh $SSHO $B"
SCP="sshpass -p $P scp $SSHO"
A="$ROOT/artifacts"

echo "esperando $B..."
until $SSH true 2>/dev/null; do sleep 2; done

if [ -f "$A/soc_system.rbf" ]; then
  $SCP "$A/soc_system.rbf" "$B:/boot/soc_system.rbf"
  echo "rbf em /boot"
fi

$SCP "$ROOT/linux/conf/asound.conf" "$B:/etc/asound.conf"
$SSH "mkdir -p /etc/modules-load.d /usr/lib/systemd/system-shutdown /usr/local/bin"
$SCP "$ROOT/linux/conf/modules-load.d/de10-hdmi.conf" "$B:/etc/modules-load.d/"
$SCP "$ROOT/linux/scripts/fpga-quiesce" "$B:/usr/lib/systemd/system-shutdown/fpga-quiesce"
$SSH "chmod 755 /usr/lib/systemd/system-shutdown/fpga-quiesce"
$SSH "rm -f /etc/modules-load.d/g_ether.conf /etc/modprobe.d/g_ether.conf; rmmod g_ether 2>/dev/null || true"
$SCP "$ROOT/linux/scripts/verify-board.sh" "$ROOT/linux/scripts/de10-usb-mode" "$ROOT/linux/tools/vidregs" "$B:/usr/local/bin/"
$SSH "chmod 755 /usr/local/bin/verify-board.sh /usr/local/bin/de10-usb-mode /usr/local/bin/vidregs"

KREL=$($SSH uname -r)
if [ -f "$A/snd-de10-hdmi.ko" ]; then
  $SSH "mkdir -p /lib/modules/$KREL/updates"
  $SCP "$A/snd-de10-hdmi.ko" "$B:/lib/modules/$KREL/updates/"
  $SSH "depmod -a"
fi
for t in fbtest fpgagrab audiotool drmgrab; do
  [ -f "$A/$t" ] && $SCP "$A/$t" "$B:/usr/local/bin/" && $SSH "chmod 755 /usr/local/bin/$t"
done

$SSH "mkdir -p /tmp/doom-install/config"
$SCP "$ROOT/doom/install-doom-funk.sh" "$ROOT/doom/music/pick-track.sh" "$ROOT/doom/launcher/"* "$B:/tmp/doom-install/"
$SCP "$ROOT/doom/config/"* "$B:/tmp/doom-install/config/"
[ -f "$A/doomfb-fpga.so" ] && $SCP "$A/doomfb-fpga.so" "$B:/tmp/doom-install/"
[ -f "$A/doomfb.so" ] && $SCP "$A/doomfb.so" "$B:/tmp/doom-install/"
[ -f "$A/crispy-doom-opt" ] && $SCP "$A/crispy-doom-opt" "$B:/tmp/doom-install/"
if track=$("$ROOT/doom/music/pick-track.sh" "$A"); then
  ext=$(printf '%s' "${track##*.}" | tr 'A-Z' 'a-z')
  $SCP "$track" "$B:/tmp/doom-install/mandelao.$ext"
fi
$SSH "cd /tmp/doom-install && bash install-doom-funk.sh"
echo "ok. reboot para carregar o rbf novo: $SSH reboot"
