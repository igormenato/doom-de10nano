# FPGA: vídeo e áudio HDMI

A lógica programável do Cyclone V varre um framebuffer e um ring de áudio na DDR
do HPS e manda HDMI pelo ADV7513. Sem Platform Designer — átomos HPS no estilo
do MiSTer `sys/sysmem.sv` (GPL-3.0).

O SPL do U-Boot configura DDR e I/O do HPS. O projeto FPGA não leva pinos de DDR.

## Pipeline

```
DDR  ──f2sdram p0 128b──► fb_reader ──► timing 640×480@60 ──► ADV7513 (RGB)
DDR  ──f2sdram p1  64b──► ring_reader ──► async_fifo ──► i2s_tx 48 kHz ──► ADV7513 (I2S)
HPS  ──AXI3 LW─────────────────────────► registradores
                                          adv7513_i2c (init ~2 s)
```

Dois PLLs a partir do oscilador de 50 MHz: 25.175 MHz (pixel) e 24.576 MHz
(MCLK = 512 fs). Os grupos são assíncronos no SDC. `HDMI_TX_CLK` sai invertido
por DDIO.

| LED | |
|---|---|
| 0 | heartbeat de vblank |
| 1 | init HDMI |
| 2 | dma |
| 3 | reader ocupado |
| 4 | underflow de vídeo |
| 5 | pal8 |
| 6 | underrun de áudio (gruda) |
| 7 | PLL unlock |

## DDR reservada

16 MiB `no-map` em `0x3F000000`–`0x3FFFFFFF` (`sdimage/dts/socfpga_cyclone5_de10_nano.dts`):

| região | endereço |
|---|---|
| console simpledrm (640×480 XRGB, stride 2560) | `0x3F000000` |
| ring de áudio (até 128 KiB) | `0x3F200000` |
| buffers do doom (3) | `0x3F400000`, `0x3F600000`, `0x3F800000` |

`/dev/fb0` é o console. O quadro do HDMI está em `FB_BASE`: `fpgagrab out.ppm`.

O dts declara `fpga-video@ff200000` (`compatible = "de10,fpga-video"`). Driver e
ferramentas leem o device tree; sem ele, os fallbacks estão em `linux/de10.h`.

## Registradores (ponte LW)

Base `0xFF200000`. Dump na placa: `vidregs`. Cabeçalho canônico: `fpga/rtl/video_core.sv`
e `fpga/rtl/audio_ring_reader.sv`.

Leia a ponte só com FPGA em user mode (`0xFF706000 & 7 == 4`) e LW fora de reset
(`0xFFD0501C` bit 1 == 0). `devmem 0xFF800000` (L3 GPV) trava o barramento.

### Vídeo

| off | nome | |
|---|---|---|
| 00 | ID | RO `0xD00DF802` |
| 04 | CTRL | [0] dma [1] test pattern [2] W1 re-init ADV7513 [3] auto re-init [4] pal8 |
| 08 | FB_BASE | endereço do quadro; reset `0x3F000000`; travado no vblank |
| 0C | STATUS | [0] init done [1] init NACK [2] HDMI_TX_INT [3] busy [4] fifo |
| 10 | FRAMES | vblanks |
| 14 | UNDERFLOW | grupos de 4 px sem dado |
| 18 | I2C | host R/W no ADV7513 |
| 1C | WORDS | palavras de 128 bits |
| 20 | STALLS | read && waitrequest |
| 24 | POS | y≪16 \| x |
| 28 | FIFO | ocupação |
| 2C | SCRATCH | |
| 30 | A_PLAYED | frames 48 kHz tocados (sem silêncio) |
| 40 | PALETTE | W `[31:24]` índice `[23:0]` RGB; uma cor por write |

`CTRL[4]=0` (reset): framebuffer XRGB8888. `CTRL[4]=1`: 8 bpp + LUT. Grave as
256 cores em `PALETTE` antes de ligar pal8. pal8=1 sobre um buffer XRGB é lixo.

### Áudio (`0x100 + 4×n`)

| off | nome | |
|---|---|---|
| 100 | A_CTRL | [0] EN. Com EN=0 e idle, RPTR = 0 |
| 104 | A_BASE | início do ring, alinhado em 8 bytes |
| 108 | A_SIZE | tamanho em bytes, múltiplo de 8 |
| 10C | A_WPTR | offset de escrita (software) |
| 110 | A_RPTR | offset de leitura (hardware) |
| 114 | A_UNDERRUN | frames de silêncio; qualquer write zera |
| 118 | A_LEVEL | ocupação da FIFO |
| 11C | A_ID | RO `0xA0D10001` |

Ring vazio ⇔ RPTR == WPTR. O escritor deixa pelo menos 8 bytes livres.
BASE/SIZE só mudam com EN=0.

## Boot

`sdimage/boot/boot.cmd` carrega `soc_system.rbf`, `fpga load`, `bridge enable` e
libera as portas f2sdram. RBF compactado (`fpga/build.sh`); MSEL da placa é FPPx32.

No U-Boot: `setenv nofpga 1; boot`.

No shutdown, `linux/scripts/fpga-quiesce` desliga DMA/áudio e desconfigura a FPGA.
Sem isso, `systemctl reboot` com f2sdram ativo trava o SPL.

## Linux e ferramentas

Driver ALSA e `vidregs` / `fpgagrab` / `verify-board.sh`: [linux/README.md](../linux/README.md).
Síntese e simulação: [fpga/README.md](../fpga/README.md).
