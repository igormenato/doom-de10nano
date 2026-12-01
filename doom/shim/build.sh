#!/bin/sh
# cross-compila o shim (no PC, Debian/Fedora com arm-linux-gnueabihf-gcc) -> artifacts/doomfb-fpga.so
set -e; cd "$(dirname "$0")"; OUT=../../artifacts; mkdir -p $OUT
CC=${CC:-arm-linux-gnueabihf-gcc}
F="-O3 -mcpu=cortex-a9 -mfpu=neon -mfloat-abi=hard -shared -fPIC -Wall"
$CC $F -I../../linux -o $OUT/doomfb-fpga.so doomfb.c -ldl -lpthread
$CC $F -o $OUT/doomfb.so doomfb_v1_drm.c -ldl
echo ok: $OUT/doomfb-fpga.so $OUT/doomfb.so
