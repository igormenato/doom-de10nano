#!/bin/sh
# Laptop -> placa na LAN (RJ45, DHCP). Copia driver, ferramentas e o doom.
# uso: BOARD=root@<ip> ./provision-board.sh   (DOOM_PASS=senha se não for a padrão, doom)
#   UPDATE_RBF=1   substitui /boot/soc_system.rbf (backup em /boot/soc_system.rbf.bak)
#   DROP_GADGET=1  remove g_ether/usb0 (derruba o ssh se a placa só tem a rede USB)
set -eu
ROOT=$(cd "$(dirname "$0")" && pwd)
if [ -z "${BOARD:-}" ]; then
  echo "uso: BOARD=root@<ip> $0" >&2
  echo "     UPDATE_RBF=1    grava artifacts/soc_system.rbf em /boot (com backup)" >&2
  echo "     DROP_GADGET=1   remove g_ether/usb0 (cuidado se o ssh for pela usb0)" >&2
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
  NEW=$(sha256sum "$A/soc_system.rbf" | awk '{print $1}')
  OLD=$($SSH "sha256sum /boot/soc_system.rbf 2>/dev/null" | awk '{print $1}')
  echo "rbf na placa: ${OLD:-ausente}"
  echo "rbf no repo:  $NEW"
  if [ "${UPDATE_RBF:-}" = 1 ]; then
    if [ -n "$OLD" ] && [ "$OLD" = "$NEW" ]; then
      echo "rbf já é o mesmo; pulando"
    else
      $SSH 'if [ -f /boot/soc_system.rbf ]; then cp -a /boot/soc_system.rbf /boot/soc_system.rbf.bak; fi'
      $SCP "$A/soc_system.rbf" "$B:/boot/soc_system.rbf"
      echo "rbf atualizado (backup em /boot/soc_system.rbf.bak). vale no próximo reboot."
    fi
  elif [ -n "$OLD" ] && [ "$OLD" = "$NEW" ]; then
    echo "rbf já é o mesmo; pulando"
  else
    echo "aviso: rbf diferente; não mexi em /boot. pra gravar: UPDATE_RBF=1 BOARD=$BOARD $0" >&2
  fi
fi

$SCP "$ROOT/linux/conf/asound.conf" "$B:/etc/asound.conf"
$SSH "mkdir -p /etc/modules-load.d /usr/lib/systemd/system-shutdown /usr/local/bin"
$SCP "$ROOT/linux/conf/modules-load.d/de10-hdmi.conf" "$B:/etc/modules-load.d/"
$SCP "$ROOT/linux/scripts/fpga-quiesce" "$B:/usr/lib/systemd/system-shutdown/fpga-quiesce"
$SSH "chmod 755 /usr/lib/systemd/system-shutdown/fpga-quiesce"
if [ "${DROP_GADGET:-}" = 1 ]; then
  echo "aviso: removendo g_ether (se a placa só tem usb0, o ssh cai agora)." >&2
  $SSH "rm -f /etc/modules-load.d/g_ether.conf /etc/modprobe.d/g_ether.conf; rmmod g_ether 2>/dev/null || true"
elif $SSH "grep -q '^g_ether ' /proc/modules" 2>/dev/null; then
  echo "aviso: g_ether está carregado; não removi (derrubaria usb0). pra remover: DROP_GADGET=1 BOARD=$BOARD $0" >&2
fi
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
if [ "${UPDATE_RBF:-}" = 1 ]; then
  echo "ok. reboot para carregar o rbf novo: $SSH reboot"
else
  echo "ok."
fi
