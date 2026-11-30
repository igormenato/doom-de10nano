#!/bin/bash
# After Igor power-cycles the board: everything from deploy-audio.sh is already
# on the SD. Wait for the board, install the shutdown quiesce hook, verify. No reboot.
set -u
B=10.42.0.77; D=$(dirname "$(readlink -f "$0")"); P=$D/audio-pkg
SSHO="-o StrictHostKeyChecking=accept-new -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=3"
SSH="sshpass -p doom ssh $SSHO root@$B"; SCP="sshpass -p doom scp $SSHO"
exec >>"$D/deploy-audio.log" 2>&1
echo "=== $(date) deploy-audio-2: waiting for board (needs power cycle)"
stty -F /dev/ttyUSB0 115200 raw -echo
timeout 1800 cat /dev/ttyUSB0 > "$D/boot-serial-audio2.log" & SERPID=$!
until $SSH true 2>/dev/null; do sleep 5; done
sleep 20; kill $SERPID 2>/dev/null
echo "=== $(date) board up: $($SSH uptime)"
$SSH "mkdir -p /usr/lib/systemd/system-shutdown" && $SCP "$P/fpga-quiesce" root@$B:/usr/lib/systemd/system-shutdown/fpga-quiesce && $SSH 'chmod +x /usr/lib/systemd/system-shutdown/fpga-quiesce; ls -la /usr/lib/systemd/system-shutdown/'
$SSH 'sh /usr/local/bin/verify-board.sh' > "$D/verify-audio.log" 2>&1
echo "=== verify exit $? ; $(date) done"
