#!/bin/sh
# Laptop -> placa já ligada (USB gadget 10.42.0.77).
# Copia RBF, driver, conf, ferramentas e o doom; corre install-doom-funk.sh.
set -eu
ROOT=$(cd "$(dirname "$0")" && pwd)
B=${BOARD:-root@10.42.0.77}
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
$SSH "mkdir -p /etc/modules-load.d /etc/modprobe.d /usr/lib/systemd/system-shutdown /usr/local/bin"
$SCP "$ROOT/linux/conf/modules-load.d/de10-hdmi.conf" "$ROOT/linux/conf/modules-load.d/g_ether.conf" "$B:/etc/modules-load.d/"
$SCP "$ROOT/linux/conf/modprobe.d/g_ether.conf" "$B:/etc/modprobe.d/"
$SCP "$ROOT/linux/scripts/fpga-quiesce" "$B:/usr/lib/systemd/system-shutdown/fpga-quiesce"
$SSH "chmod 755 /usr/lib/systemd/system-shutdown/fpga-quiesce"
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
$SCP "$ROOT/doom/install-doom-funk.sh" "$ROOT/doom/launcher/"* "$B:/tmp/doom-install/"
$SCP "$ROOT/doom/config/"* "$B:/tmp/doom-install/config/"
[ -f "$A/doomfb-fpga.so" ] && $SCP "$A/doomfb-fpga.so" "$B:/tmp/doom-install/"
[ -f "$A/doomfb.so" ] && $SCP "$A/doomfb.so" "$B:/tmp/doom-install/"
[ -f "$A/crispy-doom-opt" ] && $SCP "$A/crispy-doom-opt" "$B:/tmp/doom-install/"
$SSH "cd /tmp/doom-install && bash install-doom-funk.sh"
echo "ok. reboot para carregar o rbf novo: $SSH reboot"
