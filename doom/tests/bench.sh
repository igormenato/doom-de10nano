#!/bin/bash
# usage: bench.sh label demo videodriver renderdriver hires smooth vsync [extra args...]
label=$1 demo=$2 vd=$3 rd=$4 hires=$5 smooth=$6 vsync=$7; shift 7
cfg=/tmp/bench-$label.cfg
cp /root/.local/share/crispy-doom/crispy-doom.cfg $cfg
sed -i -E "s/^(crispy_hires\s+).*/\1$hires/; s/^(crispy_smoothscaling\s+).*/\1$smooth/; s/^(crispy_vsync\s+).*/\1$vsync/" $cfg
env=(SDL_VIDEODRIVER=$vd SDL_AUDIODRIVER=dummy)
[ "$rd" != "-" ] && env+=(SDL_RENDER_DRIVER=$rd)
env "${env[@]}" timeout 400 /usr/games/crispy-doom -iwad /usr/share/games/doom/freedoom2.wad -extraconfig $cfg -timedemo $demo -nogui "$@" >/tmp/bench-$label.log 2>&1
r=$(grep -o "timed.*" /tmp/bench-$label.log)
echo "$label demo=$demo vd=$vd rd=$rd hires=$hires smooth=$smooth vsync=$vsync args=[$*] :: ${r:-FAILED $(tail -2 /tmp/bench-$label.log | tr '\n' ' ')}"
