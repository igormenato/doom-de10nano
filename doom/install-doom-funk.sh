#!/bin/bash
# Roda NA PLACA como root. Idempotente.
# Espera nesta pasta (copie de artifacts/ ou compile, ver README.md):
#   doom-funk doom-funk-track doom-funk.service   (de doom/launcher/)
#   doomfb-fpga.so     shim v3 (doom/shim/doomfb.c)       -- obrigatório
#   doomfb.so          shim v1 drm (fallback DOOMFB_LEGACY) -- opcional
#   crispy-doom-opt    crispy otimizado (doom/crispy/)    -- opcional; sem ele usa /usr/games/crispy-doom
#   drmgrab fpgagrab   ferramentas de captura              -- opcional
#   mandelao.ogg ou funk_xhakinha.ogg (ou $MUSIC_TRACK)    -- opcional na 1a vez
#   pick-track.sh     doom/music/pick-track.sh             -- opcional; senão só mandelao.*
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
systemctl daemon-reload 2>/dev/null || true
mkdir -p /etc/systemd/system/multi-user.target.wants
ln -sfn /etc/systemd/system/doom-funk.service /etc/systemd/system/multi-user.target.wants/doom-funk.service
mkdir -p "$CONF" "$PACK"
if [ -d config ]; then
  [ -f "$CONF/default.cfg" ] || install -m644 config/default.cfg "$CONF/"
  [ -f "$CONF/crispy-doom.cfg" ] || install -m644 config/crispy-doom.cfg "$CONF/"
fi
if [ ! -f "$CONF/crispy-doom.cfg" ]; then
  SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy timeout 60 /usr/games/crispy-doom -iwad $IWAD \
    -config $CONF/default.cfg -extraconfig $CONF/crispy-doom.cfg -nogui -nosound -nodraw -timedemo demo1 >/dev/null 2>&1 || true
fi
set_cfg() { # file key value
  if grep -qE "^$2\s" "$1"; then sed -i -E "s|^($2\s+).*|\1$3|" "$1"; else echo "$2 $3" >> "$1"; fi; }
set_joy() { # key value — whichever cfg already has the key
  local f; for f in "$CONF/default.cfg" "$CONF/crispy-doom.cfg"; do
    grep -qE "^$1\s" "$f" && { set_cfg "$f" "$1" "$2"; return; }
  done
  echo "$1 $2" >> "$CONF/crispy-doom.cfg"
}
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
# DualShock 3 (mesmo mapeamento de linux/ds3/joypad.cfg.sh)
set_joy use_joystick 1
set_joy use_gamepad 1
set_joy use_analog 1
set_joy joystick_index -1
set_joy joystick_guid '"030000004c0500006802000011810000"'
set_joy joystick_x_axis 2
set_joy joystick_y_axis 1
set_joy joystick_strafe_axis 0
set_joy joystick_look_axis -1
set_joy joystick_x_invert 0
set_joy joystick_y_invert 0
set_joy joystick_strafe_invert 0
phys="22 2 21 9 10 1 0 6 3 4 5 7 8 11 12 13 14"
i=0; for p in $phys; do set_joy joystick_physical_button$i $p; i=$((i+1)); done
set_joy joyb_fire 0
set_joy joyb_use 1
set_joy joyb_speed 2
set_joy joyb_strafeleft 3
set_joy joyb_straferight 4
set_joy joyb_prevweapon 5
set_joy joyb_nextweapon 6
set_joy joyb_menu_activate 7
set_joy joyb_toggle_automap 8
for k in joyb_strafe joyb_jump joyb_useartifact joyb_invleft joyb_invright joyb_flyup joyb_flydown joyb_flycenter; do set_joy $k -1; done
# music pack: todas as músicas do freedoom2 -> mandelao.{ext} (ogg/mp3/flac)
SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy /usr/games/crispy-doom -iwad $IWAD -nogui \
  -dumpsubstconfig /tmp/freedoom2-subst.cfg >/dev/null 2>&1 || true
{ echo "# doom-funk: todas as faixas do freedoom2 tocam mandelao.{ext} (ogg, mp3 ou flac)"
  echo "# pra uma faixa diferente numa fase, troque o nome do arquivo na linha dela."
  grep -E '^[0-9a-f]{40} = ' /tmp/freedoom2-subst.cfg | sed -E 's/= ([A-Za-z0-9_]+)\.ogg/= mandelao.{ext}   # \1/'
} > $PACK/mandelao.cfg
have=0; for e in ogg mp3 flac; do [ -f "$PACK/mandelao.$e" ] && have=1; done
if [ $have = 0 ]; then
  pick=
  [ -f ./pick-track.sh ] && pick=./pick-track.sh
  if [ -n "$pick" ] && track=$("$pick" .); then
    ext=$(printf '%s' "${track##*.}" | tr 'A-Z' 'a-z')
    install -m644 "$track" "$PACK/mandelao.$ext"
  elif [ -z "$pick" ]; then
    echo "aviso: SEM TRILHA. coloque mandelao.ogg (ou funk_xhakinha.ogg) nesta pasta," >&2
    echo "aviso: ou defina MUSIC_TRACK=arquivo.ogg, ou rode doom-funk-track arquivo.ogg" >&2
  fi
fi
echo "ok: $(grep -c '^[0-9a-f]' $PACK/mandelao.cfg) faixas mapeadas em $PACK/mandelao.cfg"
# start/restart só no fim: cfg, music pack e binários já estão no lugar (restart recarrega o shim/crispy novos)
if [ -d /run/systemd/system ]; then
  systemctl restart doom-funk
fi
