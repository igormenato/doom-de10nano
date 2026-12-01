#!/bin/sh
# Cross-compile crispy-doom 7.0 + patch → artifacts/crispy-doom-opt
# Precisa: arm-linux-gnueabihf-gcc e libsdl2-*:armhf (o container do ./build.sh tem).
set -e
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
REPO=$(CDPATH= cd -- "$HERE/../.." && pwd)
OUT=$REPO/artifacts
W=${CRISPY_WORK:-$REPO/sdimage/work/crispy}
JOBS=${JOBS:-$(nproc)}
CC=${CC:-arm-linux-gnueabihf-gcc}
export PKG_CONFIG_LIBDIR=${PKG_CONFIG_LIBDIR:-/usr/lib/arm-linux-gnueabihf/pkgconfig}
export PKG_CONFIG_PATH=$PKG_CONFIG_LIBDIR
export PKG_CONFIG_SYSROOT_DIR=${PKG_CONFIG_SYSROOT_DIR:-/}

mkdir -p "$OUT" "$W"
if [ ! -x "$W/src-opt/configure" ]; then
  curl -L --fail -o "$W/crispy.tgz" \
    https://github.com/fabiangreffrath/crispy-doom/archive/refs/tags/crispy-doom-7.0.tar.gz
  tar -C "$W" -xf "$W/crispy.tgz"
  rm -rf "$W/src-opt"
  mv "$W/crispy-doom-crispy-doom-7.0" "$W/src-opt"
  patch --forward "$W/src-opt/src/doom/r_draw.c" < "$HERE/crispy-r_draw-opt.patch"
  (cd "$W/src-opt" && autoreconf -fi)
fi

rm -rf "$W/o3p"
mkdir -p "$W/o3p"
(
  cd "$W/o3p"
  CFLAGS="-O3 -mcpu=cortex-a9 -mtune=cortex-a9 -mfpu=neon -mfloat-abi=hard -ftree-vectorize -flto=2 -fno-plt" \
  LDFLAGS="-flto=2" \
  ../src-opt/configure --host=arm-linux-gnueabihf --prefix=/usr
  make -j"$JOBS" -C textscreen
  make -j"$JOBS" -C opl
  make -j"$JOBS" -C pcsound
  make -j"$JOBS" -C src crispy-doom
)
install -m755 "$W/o3p/src/crispy-doom" "$OUT/crispy-doom-opt"
echo ok: "$OUT/crispy-doom-opt"
