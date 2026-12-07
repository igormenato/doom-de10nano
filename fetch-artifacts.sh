#!/bin/sh
# copia os binários atuais para artifacts/ (rode no laptop, placa na LAN). Não apaga nada.
# uso: BOARD=root@<ip-eth0> ./fetch-artifacts.sh
set -e; cd "$(dirname "$0")/artifacts"
if [ -z "${BOARD:-}" ]; then
  echo "uso: BOARD=root@<ip-eth0> $0" >&2
  exit 1
fi
B=$BOARD
P=${DOOM_PASS:-doom}
for f in ~/de10-nano-trixie.img.xz ~/u-boot-with-spl-autoboot.sfp; do [ -f "$f" ] && cp -n "$f" . ; done
# módulo de som: copia exatamente o que o kernel carrega (updates/ tem prioridade sobre extra/)
KO=$(sshpass -p "$P" ssh "$B" 'modinfo -n snd-de10-hdmi' 2>/dev/null || true)
if [ -n "$KO" ]; then sshpass -p "$P" scp "$B:$KO" . || echo "falhou: $KO"; else echo "falhou: snd-de10-hdmi não encontrado na placa"; fi
for f in /boot/soc_system.rbf /usr/local/games/crispy-doom-opt /usr/local/lib/doomfb-fpga.so /usr/local/lib/doomfb.so \
         /usr/local/bin/drmgrab /usr/local/bin/fpgagrab /usr/local/bin/fbtest /usr/local/bin/audiotool; do
  sshpass -p "$P" scp "$B:$f" . || echo "falhou: $f"
done
got_track=
for e in ogg mp3 flac; do
  if sshpass -p "$P" scp "$B:/usr/local/share/doom-funk/pack/mandelao.$e" "./mandelao.$e"; then
    got_track=1
    break
  fi
done
[ -n "$got_track" ] || echo "falhou: /usr/local/share/doom-funk/pack/mandelao.{ogg,mp3,flac}"
find . -maxdepth 1 -type f ! -name README.md ! -name SHA256SUMS -printf '%f\n' | sort | xargs -r sha256sum > SHA256SUMS; ls -la
