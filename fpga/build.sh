#!/bin/sh
# compila o bitstream (Quartus Prime Lite 25.1std) e gera artifacts/soc_system.built.rbf
# (não sobrescreve artifacts/soc_system.rbf = o que está rodando na placa).
# uso: PATH=/home/igor/altera_lite/25.1std/quartus/bin:$PATH ./fpga/build.sh
set -e
cd "$(dirname "$0")/quartus"
mkdir -p ../../artifacts
quartus_sh --flow compile de10_video
quartus_cpf -c -o bitstream_compression=on output_files/de10_video.sof ../../artifacts/soc_system.built.rbf
cp output_files/de10_video.fit.summary output_files/de10_video.map.summary output_files/de10_video.sta.summary ../reports/
# timing: todo slack tem que ser >= 0
if awk '/^Slack/{ if ($3+0 < 0) bad=1 } END{ exit !bad }' output_files/de10_video.sta.summary; then
  echo "TIMING FALHOU (slack negativo), veja output_files/de10_video.sta.summary" >&2; exit 1
fi
echo "ok: timing fechou; artifacts/soc_system.built.rbf"
cmp -s ../../artifacts/soc_system.built.rbf ../../artifacts/soc_system.rbf 2>/dev/null && echo "(idêntico ao soc_system.rbf da placa)" || true
