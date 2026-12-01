# crispy-doom 7.0 (otimizado)

O mesmo crispy do Debian trixie. `./build.sh` (Docker) gera
`artifacts/crispy-doom-opt` no PC. Na placa (~10 min):

```
apt-get install -y build-essential autoconf automake pkgconf libsdl2-dev libsdl2-mixer-dev libsdl2-net-dev libsamplerate0-dev libpng-dev python3
wget https://github.com/fabiangreffrath/crispy-doom/archive/refs/tags/crispy-doom-7.0.tar.gz && tar xf crispy-doom-7.0.tar.gz
mv crispy-doom-crispy-doom-7.0 src-opt
(cd src-opt && patch src/doom/r_draw.c < ../crispy-r_draw-opt.patch && autoreconf -fi)
mkdir o3p && sh build-board.sh
install -m755 o3p/src/crispy-doom /usr/local/games/crispy-doom-opt
```

`build-board.sh` usa `/root/build/{o3p,src-opt}` e as flags `-O3 -mcpu=cortex-a9 -mfpu=neon -mfloat-abi=hard -ftree-vectorize -flto=2 -fno-plt`.

O patch `crispy-r_draw-opt.patch` reescreve `R_DrawColumn` e `R_DrawSpan` com variáveis locais. Os stores de byte aliasam as globais, e o GCC recarregava as globais a cada pixel. Com a vista sem espelho, o destino vira um ponteiro contíguo. Os quadros 700 e 1900 do demo2 batem byte a byte com o binário sem patch.

timedemo `demo1`, hires 640×400, ALSA:

| config | fps |
|---|---|
| crispy Debian + shim v1 (simpledrm) | 45.5 |
| shim v3 (FPGA direto, conversão no CPU0) | 49.5 |
| + -O3/NEON/LTO | 51.3 |
| + `R_DrawColumn`/`R_DrawSpan` | 57.6 |
| + `snd_musicdevice 8` (sem emulador OPL ocioso) | **92.5** |

O `snd_musicdevice 3` deixava o OPL3 misturando silêncio o tempo todo (~33% de um núcleo). O music pack continua tocando com o device 8.
