# FPGA

O RTL do vídeo HDMI e do áudio I2S fica em `rtl/`, o projeto Quartus em
`quartus/` e os testbenches Verilator em `sim/`. O mapa de memória e os
registradores estão em [docs/fpga-video.md](../docs/fpga-video.md).

## Sintetizar o bitstream

A síntese usa o Quartus Prime Lite 25.1std, com suporte ao Cyclone V. O script
compila o projeto, converte o `.sof` em `.rbf` e recusa o resultado se algum slack
de timing for negativo. O `.rbf` vai para `artifacts/soc_system.built.rbf`, sem
sobrescrever o `artifacts/soc_system.rbf`.

```
PATH=<pasta-do-quartus-lite-25.1std>/quartus/bin:$PATH ./fpga/build.sh
```

Os resumos de síntese, fitting e timing ficam em `reports/`.

Para usar o bitstream novo, copie o `.built.rbf` por cima do `artifacts/soc_system.rbf`
(este arquivo vai no git e é o que o `./build.sh` coloca na imagem). Para
atualizar uma placa que já está rodando, use o `UPDATE_RBF=1` do `provision-board.sh`
([linux/README.md](../linux/README.md#atualizar-uma-placa-na-rede)).

## Simulação

As simulações usam o Verilator 5 (testado com a 5.046), `make` e um compilador C++.
Elas rodam o RTL de produção. O `de10_video_top` (PLL, DDIO e os átomos do HPS)
fica de fora do Verilator, e o TimeQuest verifica o timing dele no `build.sh`.

```
make -C fpga/sim/video run
make -C fpga/sim/audio run
```

A simulação de vídeo testa o formato XRGB, a troca do `FB_BASE`, o modo pal8 e o
I2C do ADV7513. Os resultados vão para `fpga/sim/video/out/`. A de áudio
leva um ring da DDR até a saída I2S e precisa de Python com numpy. Veja
[fpga/sim/audio/README.md](sim/audio/README.md).
