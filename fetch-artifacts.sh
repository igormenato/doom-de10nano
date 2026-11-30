#!/bin/sh
# copia os binários atuais para artifacts/ (rode no laptop, placa em 10.42.0.77 via USB). Não apaga nada.
set -e; cd "$(dirname "$0")/artifacts"
B=root@10.42.0.77; P=${DOOM_PASS:-doom}
for f in ~/de10-nano-trixie.img.xz ~/u-boot-with-spl-autoboot.sfp; do [ -f "$f" ] && cp -n "$f" . ; done
for f in /boot/soc_system.rbf /usr/local/games/crispy-doom-opt /usr/local/lib/doomfb-fpga.so /usr/local/lib/doomfb.so \
         /usr/local/bin/drmgrab /usr/local/bin/fpgagrab /usr/local/bin/fbtest /usr/local/bin/audiotool \
         /lib/modules/6.12.120-de10/extra/snd-de10-hdmi.ko /lib/modules/6.12.120-de10/updates/uinput.ko \
         /lib/modules/6.12.120-de10/updates/hid-sony.ko; do
  sshpass -p "$P" scp "$B:$f" . || echo "falhou: $f"
done
sha256sum $(ls | grep -v -e README.md -e SHA256SUMS) > SHA256SUMS; ls -la
