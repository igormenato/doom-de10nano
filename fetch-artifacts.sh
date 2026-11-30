#!/bin/sh
# copia os binários atuais para artifacts/ (rode no laptop, placa em 10.42.0.77 via USB). Não apaga nada.
set -e; cd "$(dirname "$0")/artifacts"
B=root@10.42.0.77; P=${DOOM_PASS:-doom}
S="sshpass -p $P scp"
for f in ~/de10-nano-trixie.img.xz ~/u-boot-with-spl-autoboot.sfp; do [ -f "$f" ] && cp -n "$f" . ; done
$S $B:/boot/soc_system.rbf $B:/usr/local/games/crispy-doom-opt $B:/usr/local/lib/doomfb-fpga.so $B:/usr/local/lib/doomfb.so \
   $B:/usr/local/bin/drmgrab $B:/usr/local/bin/fpgagrab $B:/usr/local/bin/fbtest $B:/usr/local/bin/audiotool . 
$S "$B:/lib/modules/6.12.120-de10/updates/*.ko" . 2>/dev/null || true
sshpass -p $P ssh $B 'find /lib/modules/6.12.120-de10 -name "snd-de10-hdmi.ko*"' | while read k; do $S $B:$k .; done
sha256sum * > SHA256SUMS; ls -la
