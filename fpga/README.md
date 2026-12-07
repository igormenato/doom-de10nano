# FPGA

RTL em `rtl/`, projeto Quartus em `quartus/`, testbenches Verilator em `sim/`.
Mapa de memória e registradores: [docs/fpga-video.md](../docs/fpga-video.md).

## Síntese

Quartus Prime Lite 25.1std. Recusa slack negativo e grava
`artifacts/soc_system.built.rbf` (não sobrescreve o RBF da placa).

```
PATH=<quartus-lite-25.1std>/quartus/bin:$PATH ./fpga/build.sh
```

Summaries em `reports/`. Copie o `.built.rbf` para `artifacts/soc_system.rbf`
(vai no git; `./build.sh` usa esse arquivo na imagem).

## Simulação

```
make -C fpga/sim/video run     # XRGB, troca de FB_BASE, pal8, I2C (saída em sim/video/out/)
make -C fpga/sim/audio run     # ring → I2S; ./mutate.sh = 5 mutantes (precisa de numpy)
```

Usa o RTL de produção. `de10_video_top` (PLL, DDIO, átomos HPS) não entra no
Verilator; o TimeQuest fecha timing no `build.sh`.
