#!/bin/sh
# compila o bitstream (Quartus Prime Lite 25.1std) e gera o .rbf que o U-Boot carrega.
# uso: ./build.sh   -> artifacts/soc_system.rbf
set -e
cd "$(dirname "$0")/quartus"
quartus_sh --flow compile de10_video
quartus_cpf -c -o bitstream_compression=on output_files/de10_video.sof ../../artifacts/soc_system.rbf
grep -A3 "Slow 1100mV 85C Model Setup" output_files/de10_video.sta.summary || true
