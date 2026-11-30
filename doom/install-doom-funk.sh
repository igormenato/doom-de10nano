#!/bin/bash
# Roda NA PLACA como root. Idempotente.
# Espera nesta pasta (copie de artifacts/ ou compile, ver docs/README.md):
#   doom-funk doom-funk-track doom-funk.service   (de doom/launcher/)
#   doomfb-fpga.so     shim v3 (doom/shim/doomfb.c)       -- obrigatório
#   doomfb.so          shim v1 drm (fallback DOOMFB_LEGACY) -- opcional
#   crispy-doom-opt    crispy otimizado (doom/crispy/)    -- opcional; sem ele usa /usr/games/crispy-doom
#   drmgrab fpgagrab   ferramentas de captura              -- opcional
#   mandelao.ogg       a trilha (fora do git)              -- opcional na 1a vez
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
CONF=/var/lib/doom-funk
PACK=/usr/local/share/doom-funk/pack
IWAD=/usr/share/games/doom/freedoom2.wad
apt-get install -y --no-install-recommends crispy-doom freedoom >/dev/null
install -m755 doom-funk doom-funk-track /usr/local/bin/
for t in drmgrab fpgagrab; do [ -f $t ] && install -m755 $t /usr/local/bin/; done
install -m644 doomfb-fpga.so /usr/local/lib/doomfb-fpga.so
[ -f doomfb.so ] && install -m644 doomfb.so /usr/local/lib/doomfb.so
[ -f crispy-doom-opt ] && install -D -m755 crispy-doom-opt /usr/local/games/crispy-doom-opt
install -m644 doom-funk.service /etc/systemd/system/doom-funk.service
systemctl daemon-reload            # NÃO habilita o autostart
mkdir -p "$CONF" "$PACK"
# configs base geradas pelo próprio crispy
if [ ! -f "$CONF/crispy-doom.cfg" ]; then
  SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy timeout 60 /usr/games/crispy-doom -iwad $IWAD \
    -config $CONF/default.cfg -extraconfig $CONF/crispy-doom.cfg -nogui -nosound -nodraw -timedemo demo1 >/dev/null 2>&1 || true
fi
set_cfg() { # file key value
  if grep -qE "^$2\s" "$1"; then sed -i -E "s|^($2\s+).*|\1$3|" "$1"; else echo "$2 $3" >> "$1"; fi; }
C=$CONF/crispy-doom.cfg D=$CONF/default.cfg
set_cfg $C fullscreen 1
set_cfg $C crispy_hires 1
set_cfg $C crispy_smoothscaling 0
set_cfg $C crispy_vsync 1
set_cfg $C crispy_uncapped 1
set_cfg $C snd_samplerate 48000
set_cfg $C music_pack_path "\"$PACK\""
set_cfg $D snd_musicdevice 8   # 8 = music pack via SDL_mixer; 3 deixava o emulador OPL rodando (-33% CPU)
set_cfg $D snd_sfxdevice 3
set_cfg $D music_volume 12
# music pack: todas as músicas do freedoom2 -> mandelao.{ext} (ogg/mp3/flac)
SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy /usr/games/crispy-doom -iwad $IWAD -nogui \
  -dumpsubstconfig /tmp/freedoom2-subst.cfg >/dev/null 2>&1 || true
{ echo "# doom-funk: todas as faixas do freedoom2 tocam mandelao.{ext} (ogg, mp3 ou flac)"
  echo "# pra uma faixa diferente numa fase, troque o nome do arquivo na linha dela."
  grep -E '^[0-9a-f]{40} = ' /tmp/freedoom2-subst.cfg | sed -E 's/= ([A-Za-z0-9_]+)\.ogg/= mandelao.{ext}   # \1/'
} > $PACK/mandelao.cfg
have=0; for e in ogg mp3 flac; do [ -f "$PACK/mandelao.$e" ] && have=1; done
if [ $have = 0 ]; then
  if [ -f mandelao.ogg ]; then install -m644 mandelao.ogg $PACK/mandelao.ogg; else echo "aviso: sem trilha; rode doom-funk-track arquivo.ogg"; fi
fi
echo "ok: $(grep -c '^[0-9a-f]' $PACK/mandelao.cfg) faixas mapeadas em $PACK/mandelao.cfg"
