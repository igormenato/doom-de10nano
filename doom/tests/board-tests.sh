#!/bin/bash
# Roda NA PLACA (root). Gera /root/doom-results/*
R=/root/doom-results; mkdir -p $R; cd $R
IW=/usr/share/games/doom/freedoom2.wad
log() { echo "=== $(date +%T) $*"; }
log versions; /usr/games/crispy-doom -version 2>&1 | head -1; dpkg -l crispy-doom freedoom libsdl2-2.0-0 libsdl2-mixer-2.0-0 | grep ^ii
ls -l /usr/share/games/doom/; aplay -l 2>&1 | head; aplay -L 2>&1 | grep -E '^(default|sysdefault|hw)' | head
log "music load + decode (disk audio, -warp 1, 25s)"
SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=disk SDL_DISKAUDIOFILE=$R/map01.raw timeout 25 doom-funk -warp 1 -nosfx > $R/music_map01.log 2>&1
grep -iE "music|subst|mixer|error|fail" $R/music_map01.log; ls -l $R/map01.raw
log "title music (no warp, 20s)"
SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=disk SDL_DISKAUDIOFILE=$R/title.raw timeout 20 doom-funk -nosfx > $R/music_title.log 2>&1
grep -iE "music|subst|error|fail" $R/music_title.log; ls -l $R/title.raw
log "ogg decode direct to null"; ogg123 -d null /usr/local/share/doom-funk/pack/mandelao.* 2>&1 | tail -3
log "ALSA default playback test (3s, of mandelao via ogg123 -d alsa)"; timeout 8 ogg123 -d alsa /usr/local/share/doom-funk/pack/mandelao.* -K 3 2>&1 | tail -3; echo rc=$?
log "screenshots via kmsdrm"
SDL_AUDIODRIVER=dummy doom-funk > $R/shot_title.log 2>&1 & P=$!; sleep 12
drmgrab $R/title.ppm 2>&1; cat /dev/fb0 > $R/title_fb0.raw; kill $P; wait $P 2>/dev/null; sleep 2
SDL_AUDIODRIVER=dummy doom-funk -warp 1 > $R/shot_map01.log 2>&1 & P=$!; sleep 15
drmgrab $R/map01.ppm 2>&1; cat /dev/fb0 > $R/map01_fb0.raw; kill $P; wait $P 2>/dev/null; sleep 2
SDL_AUDIODRIVER=dummy doom-funk -timedemo demo2 > /dev/null 2>&1 & P=$!; sleep 20
drmgrab $R/demo2.ppm 2>&1; kill $P; wait $P 2>/dev/null; sleep 2
cat /dev/fb0 > $R/console_after_fb0.raw
log "timedemos, final config (kmsdrm, hires0, smooth0, sound on via dummy driver)"
for d in demo1 demo2 demo3; do
  for vs in 1 0; do
    cp /var/lib/doom-funk/crispy-doom.cfg /tmp/td.cfg; sed -i -E "s/^(crispy_vsync\s+).*/\1$vs/" /tmp/td.cfg
    SDL_AUDIODRIVER=dummy timeout 400 /usr/games/crispy-doom -iwad $IW -config /var/lib/doom-funk/default.cfg -extraconfig /tmp/td.cfg -nogui -timedemo $d > /tmp/td.log 2>&1
    echo "final $d vsync=$vs sound=on(dummy) :: $(grep -o 'timed.*' /tmp/td.log || tail -2 /tmp/td.log)"
  done
done
log "comparison matrix (demo1)"
cd /root/spike 2>/dev/null || cd /root/doom-funk-files
./bench.sh k_h1s1v1 demo1 kmsdrm - 1 1 1 -nosound
./bench.sh k_h1s0v0 demo1 kmsdrm - 1 0 0 -nosound
./bench.sh k_h0s0v0 demo1 kmsdrm - 0 0 0 -nosound
./bench.sh k_sw_h0 demo1 kmsdrm software 0 0 0 -nosound
./bench.sh k_gl_h0 demo1 kmsdrm opengles2 0 0 0 -nosound
./bench.sh nodraw_h0 demo1 dummy - 0 0 0 -nosound -nodraw
./bench.sh nodraw_h1 demo1 dummy - 1 0 0 -nosound -nodraw
log ALLDONE
