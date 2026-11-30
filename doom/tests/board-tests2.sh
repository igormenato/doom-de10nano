#!/bin/bash
R=/root/doom-results; mkdir -p $R; cd $R
IW=/usr/share/games/doom/freedoom2.wad
log() { echo "=== $(date +%T) $*"; }
td() { # label cfgedits... ; env passed via ENVV
  cp /var/lib/doom-funk/crispy-doom.cfg /tmp/td.cfg
  for kv in $CFG; do k=${kv%=*}; v=${kv#*=}; sed -i -E "s/^($k\s+).*/\1$v/" /tmp/td.cfg; done
  SDL_AUDIODRIVER=${AUD:-dummy} SDL_VIDEODRIVER=evdev LD_PRELOAD=/usr/local/lib/doomfb.so timeout 400 /usr/games/crispy-doom -iwad $IW -config /var/lib/doom-funk/default.cfg -extraconfig /tmp/td.cfg -nogui -timedemo $1 $EXTRA > /tmp/td.log 2>&1
  echo "$1 [$CFG] audio=${AUD:-dummy} $EXTRA :: $(grep -o 'timed.*' /tmp/td.log || tail -2 /tmp/td.log | tr '\n' ' ')"
}
log "timedemos doomfb, final config (hires0)"
for d in demo1 demo2 demo3; do CFG="" td $d; done
log "hires 1 (640x400 -> 640x480)"
for d in demo1 demo2 demo3; do CFG="crispy_hires=1" td $d; done
log "with real ALSA default (HDMI card) + music + sfx"
AUD=alsa CFG="" td demo1; grep -iE "alsa|audio|music|subst|error" /tmp/td.log | head
log "-nosound baseline"; CFG="" EXTRA=-nosound td demo1
log "screenshots"
SDL_AUDIODRIVER=dummy doom-funk >/tmp/s1.log 2>&1 & sleep 10; drmgrab $R/v2_title.ppm; pkill crispy-doom; sleep 2
SDL_AUDIODRIVER=dummy doom-funk -warp 1 >/tmp/s2.log 2>&1 & sleep 12; drmgrab $R/v2_map01.ppm; pkill crispy-doom; sleep 2
SDL_AUDIODRIVER=dummy doom-funk -timedemo demo2 >/tmp/s3.log 2>&1 & sleep 20; drmgrab $R/v2_demo2.ppm; pkill crispy-doom; sleep 2
cat /tmp/s2.log | grep -E "doomfb|Loaded|S_Change|rror"
log "music via launcher (disk audio)"
SDL_VIDEODRIVER=dummy LD_PRELOAD= SDL_AUDIODRIVER=disk SDL_DISKAUDIOFILE=$R/v2_map01.raw timeout 20 doom-funk -warp 1 -nosfx > $R/v2_music.log 2>&1; ls -l $R/v2_map01.raw
log "ALSA default device"; cat /etc/asound.conf; aplay -L | head -5
ogg123 -d wav -f /tmp/m.wav /usr/local/share/doom-funk/pack/mandelao.* >/dev/null 2>&1; timeout 10 aplay -D default -d 3 /tmp/m.wav; echo aplay_rc=$?
log ALLDONE
