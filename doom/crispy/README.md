# crispy-doom otimizado (7.0)

Base: crispy-doom 7.0 (o mesmo do Debian trixie). Compilado **na placa** (~10 min):
```
apt-get install -y build-essential autoconf automake pkgconf libsdl2-dev libsdl2-mixer-dev libsdl2-net-dev libsamplerate0-dev libpng-dev python3
wget https://github.com/fabiangreffrath/crispy-doom/archive/refs/tags/crispy-doom-7.0.tar.gz && tar xf crispy-doom-7.0.tar.gz
mv crispy-doom-crispy-doom-7.0 src-opt && (cd src-opt && patch src/doom/r_draw.c < ../crispy-r_draw-opt.patch && autoreconf -fi)
mkdir o3p && sh build-board.sh        # flags: -O3 -mcpu=cortex-a9 -mfpu=neon -mfloat-abi=hard -ftree-vectorize -flto=2 -fno-plt
install -m755 o3p/src/crispy-doom /usr/local/games/crispy-doom-opt
```
(`build-board.sh` usa /root/build/{o3p,src-opt}; ajuste os caminhos se precisar.)

O patch `crispy-r_draw-opt.patch` reescreve `R_DrawColumn` e `R_DrawSpan` usando variáveis locais. Os stores de byte fazem alias com as globais, então o GCC recarregava as globais a cada pixel. Quando a vista não está espelhada, o destino vira um ponteiro contíguo. A saída é idêntica: os quadros 700 e 1900 do demo2 batem byte a byte com o binário sem patch.
O patch foi feito com `diff -u` em cima do r_draw.c original. Para aplicar: `patch src/doom/r_draw.c < crispy-r_draw-opt.patch`.
