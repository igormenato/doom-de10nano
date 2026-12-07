# crispy-doom 7.0 otimizado

O jogo usa o crispy-doom 7.0, a mesma versão do pacote do Debian trixie, mas
compilado com `-O3`, NEON e LTO e com um patch em `r_draw.c`. O binário otimizado
fica em `/usr/local/games/crispy-doom-opt`. Sem ele, o launcher usa
`/usr/games/crispy-doom`.

## Compilar no computador

O `./build.sh` da raiz já gera `artifacts/crispy-doom-opt` dentro do container,
com o compilador cruzado. Para compilar só o crispy, rode `doom/crispy/build-cross.sh`
num ambiente com `arm-linux-gnueabihf-gcc` e as bibliotecas SDL2 armhf (o container
do `./build.sh` tem tudo isso). O script baixa o código-fonte, aplica o patch e
grava `artifacts/crispy-doom-opt`.

## Compilar na placa

A compilação na placa leva cerca de 10 minutos e precisa de rede. O
`build-board.sh` espera os diretórios `/root/build/src-opt` e `/root/build/o3p`.

No computador, copie os arquivos para a placa:

```
ssh root@<ip> mkdir -p /root/build
scp doom/crispy/build-board.sh doom/crispy/crispy-r_draw-opt.patch root@<ip>:/root/build/
```

Na placa, como root:

```
apt-get install -y build-essential autoconf automake pkgconf libsdl2-dev libsdl2-mixer-dev libsdl2-net-dev libsamplerate0-dev libpng-dev python3
cd /root/build
wget https://github.com/fabiangreffrath/crispy-doom/archive/refs/tags/crispy-doom-7.0.tar.gz
tar xf crispy-doom-7.0.tar.gz
mv crispy-doom-crispy-doom-7.0 src-opt
(cd src-opt && patch src/doom/r_draw.c < ../crispy-r_draw-opt.patch && autoreconf -fi)
mkdir o3p
sh build-board.sh
install -m755 o3p/src/crispy-doom /usr/local/games/crispy-doom-opt
```

O script grava o progresso em `o3p/configure.log` e `o3p/make.log`, e imprime
`BUILD_DONE` no fim. As flags de compilação são `-O3 -mcpu=cortex-a9 -mfpu=neon
-mfloat-abi=hard -ftree-vectorize -flto=2 -fno-plt`.

## O patch

O patch `crispy-r_draw-opt.patch` reescreve `R_DrawColumn` e `R_DrawSpan`, as duas
funções que desenham as paredes e o piso. Elas passam a usar variáveis locais.
Antes, os stores de byte aliasavam as variáveis globais, e o GCC recarregava as
globais a cada pixel. Com o modo espelho desligado, o destino vira um ponteiro
contíguo. Os quadros 700 e 1900 do `demo2` são idênticos byte a byte aos do
binário sem o patch.

## Desempenho

Medido com o timedemo `demo1`, em hires 640×400 e com ALSA:

| Configuração | fps |
|---|---|
| crispy do Debian com o shim v1 (simpledrm) | 45,5 |
| shim v3 (FPGA direto, conversão no CPU0) | 49,5 |
| mais `-O3`, NEON e LTO | 51,3 |
| mais `R_DrawColumn` e `R_DrawSpan` reescritas | 57,6 |
| mais `snd_musicdevice 8` (sem o emulador OPL3 parado) | **92,5** |

Com `snd_musicdevice 3`, o emulador OPL3 (o chip de som FM do doom original)
mixava silêncio o tempo todo e ocupava cerca de 33% de um núcleo. O music pack
continua tocando com o device 8.
