#!/bin/bash
# Runs on Igor's laptop. Waits for the board, installs the FPGA video files on
# /boot (backups in /boot/pre-fpga-video/), reboots, captures the serial boot
# log and runs verify-board.sh. Everything goes to deploy.log.
set -u
B=10.42.0.77; D=$(dirname "$(readlink -f "$0")"); LOG=$D/deploy.log
SSHO="-o StrictHostKeyChecking=accept-new -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=3"
SSH="sshpass -p doom ssh $SSHO root@$B"
SCP="sshpass -p doom scp $SSHO"
exec >>"$LOG" 2>&1
echo "=== $(date) waiting for board"
until $SSH true 2>/dev/null; do sleep 5; done
echo "=== board up: $($SSH uname -a)"
$SSH 'cd /boot && mkdir -p pre-fpga-video && for f in boot.scr boot.cmd socfpga_cyclone5_de10_nano.dtb; do [ -e pre-fpga-video/$f ] || cp -p $f pre-fpga-video/; done; ls -la /boot/pre-fpga-video'
$SCP "$D"/sdcard/{soc_system.rbf,boot.scr,boot.cmd,socfpga_cyclone5_de10_nano.dtb} root@$B:/boot/ || exit 1
$SCP "$D"/sdcard/{fbtest,vidregs,verify-board.sh} root@$B:/usr/local/bin/ || exit 1
echo "=== sha256 laptop vs board"
(cd "$D"/sdcard && sha256sum soc_system.rbf boot.scr socfpga_cyclone5_de10_nano.dtb fbtest vidregs)
$SSH 'cd /boot && sha256sum soc_system.rbf boot.scr socfpga_cyclone5_de10_nano.dtb; cd /usr/local/bin && sha256sum fbtest vidregs; sync'
stty -F /dev/ttyUSB0 115200 raw -echo
timeout 200 cat /dev/ttyUSB0 > "$D"/boot-serial.log &
SERPID=$!
echo "=== $(date) rebooting"
$SSH 'systemctl reboot' ; sleep 25
n=0; until $SSH true 2>/dev/null; do sleep 5; n=$((n+1)); [ $n -gt 36 ] && { echo "=== board did NOT come back in ~3 min; see boot-serial.log"; wait $SERPID; exit 2; }; done
sleep 5; kill $SERPID 2>/dev/null
echo "=== $(date) board back, verifying"
$SSH 'sh /usr/local/bin/verify-board.sh' > "$D"/verify.log 2>&1
echo "=== verify exit $? (output in verify.log)"
echo "=== $(date) done"
