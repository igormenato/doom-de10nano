#!/bin/sh
# Escolhe a trilha do music pack.
# Uso: pick-track.sh [dir...]
# Prefere, nesta ordem:
#   $MUSIC_TRACK
#   mandelao.{ogg,mp3,flac} em cada dir
#   funk_xhakinha.{ogg,mp3,flac} em cada dir
#   um único *.{ogg,mp3,flac} somando todos os dirs
# stdout: caminho. stderr: o que foi escolhido, ou aviso alto se falhar.
# exit 0 se achou, 1 se não.
set -eu

err() { printf '%s\n' "$*" >&2; }

if [ -n "${MUSIC_TRACK:-}" ]; then
  if [ -f "$MUSIC_TRACK" ]; then
    err "trilha: $MUSIC_TRACK (MUSIC_TRACK)"
    printf '%s\n' "$MUSIC_TRACK"
    exit 0
  fi
  err "erro: MUSIC_TRACK=$MUSIC_TRACK não existe"
  exit 1
fi

if [ $# -eq 0 ]; then
  set -- .
fi

for dir in "$@"; do
  for name in mandelao.ogg mandelao.mp3 mandelao.flac \
              funk_xhakinha.ogg funk_xhakinha.mp3 funk_xhakinha.flac; do
    if [ -f "$dir/$name" ]; then
      err "trilha: $dir/$name"
      printf '%s\n' "$dir/$name"
      exit 0
    fi
  done
done

found=
count=0
for dir in "$@"; do
  for f in "$dir"/*.ogg "$dir"/*.mp3 "$dir"/*.flac; do
    [ -f "$f" ] || continue
    found="$found $f"
    count=$((count + 1))
  done
done

if [ "$count" -eq 1 ]; then
  f=${found# }
  err "trilha: $f (único arquivo de áudio)"
  printf '%s\n' "$f"
  exit 0
fi

if [ "$count" -gt 1 ]; then
  err "aviso: várias trilhas possíveis:$found"
  err "aviso: SEM TRILHA instalada. defina MUSIC_TRACK=arquivo.ogg, ou deixe só uma, ou chame de mandelao.ogg / funk_xhakinha.ogg."
  exit 1
fi

err "aviso: SEM TRILHA. coloque mandelao.ogg (ou funk_xhakinha.ogg) em artifacts/ ou nesta pasta,"
err "aviso: ou defina MUSIC_TRACK=arquivo.ogg, ou na placa: doom-funk-track arquivo.ogg"
exit 1
