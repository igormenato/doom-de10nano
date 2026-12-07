# FPGA: vídeo e áudio HDMI

A lógica programável do Cyclone V lê um framebuffer e um ring de áudio na DDR
do HPS e manda o sinal HDMI pelo ADV7513. O projeto não usa o Platform Designer.
Os átomos do HPS seguem o estilo do `sys/sysmem.sv` do MiSTer (GPL-3.0).

O SPL do U-Boot configura a DDR e os I/Os do HPS. O projeto FPGA não leva pinos
de DDR.

## Pipeline

```
DDR  ──f2sdram p0 128b──► fb_reader ──► timing 640×480@60 ──► ADV7513 (RGB)
DDR  ──f2sdram p1  64b──► audio_ring_reader ──► async_fifo ──► i2s_tx 48 kHz ──► ADV7513 (I2S)
HPS  ──AXI3 LW─────────────────────────► registradores
                                          adv7513_i2c (init em cerca de 2 s)
```

Dois PLLs a partir do oscilador de 50 MHz: 25,175 MHz (pixel) e 24.576 MHz
(MCLK = 512 fs). Os grupos são assíncronos no SDC. O `HDMI_TX_CLK` sai invertido
por DDIO.

| LED | Indica |
|---|---|
| 0 | heartbeat de vblank |
| 1 | init do HDMI concluído |
| 2 | DMA ligado |
| 3 | leitor ocupado |
| 4 | underflow de vídeo |
| 5 | pal8 |
| 6 | underrun de áudio (fica aceso) |
| 7 | PLL sem lock |

## DDR reservada

16 MiB `no-map` em `0x3F000000`–`0x3FFFFFFF` (`sdimage/dts/socfpga_cyclone5_de10_nano.dts`):

| Região | Endereço |
|---|---|
| console simpledrm (640×480 XRGB, stride 2560) | `0x3F000000` |
| ring de áudio (até 128 KiB) | `0x3F200000` |
| buffers do doom (3) | `0x3F400000`, `0x3F600000`, `0x3F800000` |

`/dev/fb0` é o console. O quadro do HDMI está em `FB_BASE`: `fpgagrab out.ppm`.

O dts declara `fpga-video@ff200000` (`compatible = "de10,fpga-video"`). Driver e
ferramentas leem o device tree; sem ele, os valores padrão estão em `linux/de10.h`.

## Registradores (ponte LW)

Base `0xFF200000`. Dump na placa: `vidregs`. Cabeçalho canônico: `fpga/rtl/video_core.sv`
e `fpga/rtl/audio_ring_reader.sv`.

Leia a ponte só com FPGA em user mode (`0xFF706000 & 7 == 4`) e LW fora de reset
(`0xFFD0501C` bit 1 == 0). `devmem 0xFF800000` (L3 GPV) trava o barramento.

### Vídeo

| Offset | Nome | Descrição |
|---|---|---|
| 00 | ID | RO `0xD00DF802` |
| 04 | CTRL | [0] dma [1] test pattern [2] W1 re-init ADV7513 [3] auto re-init [4] pal8 |
| 08 | FB_BASE | endereço do quadro (reset em `0x3F000000`, travado no vblank) |
| 0C | STATUS | [0] init done [1] init NACK [2] HDMI_TX_INT [3] busy [4] fifo |
| 10 | FRAMES | vblanks |
| 14 | UNDERFLOW | grupos de 4 px sem dado |
| 18 | I2C | host R/W no ADV7513 |
| 1C | WORDS | palavras de 128 bits |
| 20 | STALLS | read && waitrequest |
| 24 | POS | y≪16 \| x |
| 28 | FIFO | ocupação |
| 2C | SCRATCH | registrador livre para teste |
| 30 | A_PLAYED | frames 48 kHz tocados (sem silêncio) |
| 40 | PALETTE | escrita: `[31:24]` é o índice e `[23:0]` é o RGB, uma cor por escrita |

`CTRL[4]=0` (reset): framebuffer XRGB8888. `CTRL[4]=1`: 8 bpp + LUT. Grave as
256 cores em `PALETTE` antes de ligar o pal8. Com pal8 ligado sobre um buffer XRGB,
o HDMI mostra lixo.

### Áudio (`0x100 + 4×n`)

| Offset | Nome | Descrição |
|---|---|---|
| 100 | A_CTRL | [0] EN. Com EN=0 e idle, RPTR = 0 |
| 104 | A_BASE | início do ring, alinhado em 8 bytes |
| 108 | A_SIZE | tamanho em bytes, múltiplo de 8 |
| 10C | A_WPTR | offset de escrita (software) |
| 110 | A_RPTR | offset de leitura (hardware) |
| 114 | A_UNDERRUN | frames de silêncio (qualquer escrita zera) |
| 118 | A_LEVEL | ocupação da FIFO |
| 11C | A_ID | RO `0xA0D10001` |

Ring vazio ⇔ RPTR == WPTR. O escritor deixa pelo menos 8 bytes livres.
BASE/SIZE só mudam com EN=0.

## Boot

`sdimage/boot/boot.cmd` carrega `soc_system.rbf`, `fpga load`, `bridge enable` e
libera as portas f2sdram. O RBF é compactado (`fpga/build.sh`) e o MSEL da placa é FPPx32.

Para iniciar o Linux sem carregar a FPGA, rode no prompt do U-Boot
`setenv nofpga 1; boot`.

No desligamento, o `linux/scripts/fpga-quiesce` desliga o DMA e o áudio e
desconfigura a FPGA. Sem ele, um `systemctl reboot` com a f2sdram ativa trava o SPL.

## Linux e ferramentas

O driver ALSA, o `vidregs`, o `fpgagrab` e o `verify-board.sh` estão em [linux/README.md](../linux/README.md).
A síntese e a simulação estão em [fpga/README.md](../fpga/README.md).
