# FPGA: vídeo e áudio HDMI

Pipeline na lógica programável do Cyclone V: framebuffer e ring de áudio na DDR do HPS, HDMI pelo ADV7513. Sem Platform Designer — átomos HPS crus, no mesmo estilo do MiSTer `sys/sysmem.sv` (GPL-3.0).

O HPS (DDR e I/O) é configurado pelo SPL do U-Boot; o projeto FPGA não leva pinos de DDR.

## pipeline

```
DDR 0x3F000000 ──f2sdram p0 128b──► fb_reader ──► video_timing 640x480@60 ──► ADV7513 (RGB)
DDR 0x3F200000 ──f2sdram p1  64b──► audio_ring_reader ──► async_fifo ──► i2s_tx 48 kHz ──► ADV7513 (I2S)
HPS AXI3 ────────lw bridge──────────────────────► registradores em 0xFF200000
                                                   adv7513_i2c (init ~2 s)
```

Clocks: PLL fracionário 50 → 25.175 MHz (pixel); segundo PLL 50 → 24.576 MHz (MCLK = 512 fs). Os dois grupos são assíncronos no SDC.

`HDMI_TX_CLK` sai invertido por `altddio_out`. Dados/DE/HS/VS passam por registradores de saída rápidos. I2S: `HDMI_I2S` T13, `HDMI_LRCLK` T11, `HDMI_MCLK` U11 (DDIO), `HDMI_SCLK` T12. Saídas HDMI/LED/I2C: 8 mA, slew 1.

PLLs: reset de power-on (~64 ciclos do oscilador de 50 MHz). `LED[7]` acende se pixel ou áudio perder lock.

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

## RTL (`fpga/rtl/`)

| arquivo | função |
|---|---|
| `de10_video_top.sv` | top: PLLs, pinos, HPS, DDIO |
| `hps_fpga_interfaces.sv` | átomos Cyclone V: f2sdram (p0 128-bit, p1/p2 64-bit) + AXI3 lightweight |
| `video_core.sv` | slave AXI3, timing, `fb_reader`, mux do test pattern, CSR de áudio |
| `fb_reader.sv` | a cada vblank drena, dá flush, trava `FB_BASE`. XRGB: 76800 palavras de 128 bits (4 px). `pal8`: 19200 palavras (16 índices) + LUT 256×24. Bursts de 32, FIFO FWFT de 512. Underflow → vermelho escuro |
| `video_timing.sv` | 640×480@60 |
| `adv7513_i2c.sv` | tabela de init (28 writes, `0xD6=0xC0` força HPD); reexecuta a cada ~2 s; R/W de registrador pelo host |
| `audio_ring_reader.sv` | CSR + master Avalon-MM 64-bit no ring |
| `async_fifo.sv` | FIFO dual-clock, ponteiros Gray, 32 × 64 bit (64 frames) |
| `i2s_tx.sv` | Philips I2S, SCLK 64 fs, 16 bit; underrun → silêncio |
| `fwft_fifo.sv` | FIFO do leitor de vídeo |

Áudio no ADV7513: N = 6144 (`0x01..03 = 00 18 00`), `0x0A=00`, `0x0B=0E`, `0x0C=04`, `0x0D=10`, `0x14=02`, `0x15=20`, `0xAF=06`.

## mapa de registradores (ponte LW, `0xFF200000`)

Dump na placa: `vidregs`. Leia só com FPGA em user mode e ponte LW fora de reset.

### vídeo

| off | nome | |
|---|---|---|
| 00 | ID | RO `0xD00DF802` |
| 04 | CTRL | [0] dma_en=1, [1] test pattern, [2] W1 re-init ADV7513, [3] auto re-init=1, [4] pal8 (8 bpp + paleta) |
| 08 | FB_BASE | endereço do quadro (XRGB8888 ou 8 bpp); reset `0x3F000000`; travado no vblank |
| 40 | PALETTE | W `[31:24]` índice, `[23:0]` RGB (uma cor por write); só com `pal8` |
| 0C | STATUS | [0] init done, [1] init NACK, [2] HDMI_TX_INT, [3] reader busy, [4] fifo nonempty, [31:16] init passes |
| 10 | FRAMES | vblanks |
| 14 | UNDERFLOW | grupos de 4 px sem dado, depois do primeiro fetch |
| 18 | I2C | W: [16] read, [15:8] reg, [7:0] data. R: [7:0] data, [8] busy, [9] nack |
| 1C | WORDS | palavras de 128 bits recebidas |
| 20 | STALLS | ciclos com read && waitrequest |
| 24 | POS | y≪16 \| x |
| 28 | FIFO | ocupação |
| 2C | SCRATCH | |
| 30 | A_PLAYED | frames estéreo de 48 kHz tocados (sem silêncio) |

### áudio (`0x100 + 4*n`, ver `audio_ring_reader.sv`)

| off | nome | |
|---|---|---|
| 100 | A_CTRL | [0] EN. Com EN=0 e idle, RPTR fica em 0 |
| 104 | A_BASE | início do ring, alinhado em 8 bytes |
| 108 | A_SIZE | tamanho em bytes, múltiplo de 8 |
| 10C | A_WPTR | offset de escrita (software) |
| 110 | A_RPTR | offset de leitura (hardware) |
| 114 | A_UNDERRUN | frames de silêncio; qualquer write zera |
| 118 | A_LEVEL | ocupação da FIFO em beats |
| 11C | A_ID | RO `0xA0D10001` |

Ring vazio ⇔ RPTR == WPTR. O escritor deixa pelo menos 8 bytes livres. BASE/SIZE só mudam com EN=0. Até 64 frames (~1.3 ms) ficam em voo na FIFO.

## DDR reservada

16 MiB `no-map` em `0x3F000000`–`0x3FFFFFFF` (`sdimage/dts/socfpga_cyclone5_de10_nano.dts`):

| região | endereço |
|---|---|
| console simpledrm (640×480 XRGB, stride 2560) | `0x3F000000` |
| ring de áudio (até 128 KiB) | `0x3F200000` |
| buffers do doom (3) | `0x3F400000`, `0x3F600000`, `0x3F800000` |

`/dev/fb0` é o console. O quadro do HDMI está em `FB_BASE`: `fpgagrab out.ppm`.

O dts expõe a ponte LW como `fpga-video@ff200000` (`compatible = "de10,fpga-video"`, `memory-region = <&fpga_fb>`). O driver ALSA e as ferramentas leem esses nós; sem dtb novo, caem nos endereços da tabela.

## boot

`sdimage/boot/boot.cmd`: carrega `soc_system.rbf` em `0x03000000`, `fpga load 0`, `bridge enable`, `mw.l 0xffc25080 0x3fff` (libera as portas f2sdram). RBF compactado (`quartus_cpf -c -o bitstream_compression=on`); MSEL da placa é FPPx32.

Escape no prompt do U-Boot: `setenv nofpga 1; boot`.

No shutdown, `linux/scripts/fpga-quiesce` desliga DMA de vídeo e EN de áudio, zera `fpgaportrst`, põe as pontes em reset e puxa `nconfigpull`. Sem isso, `systemctl reboot` com f2sdram ativo trava o SPL.

Leia a ponte LW (`0xFF200000`) só com FPGA em user mode (`0xFF706000 & 7 == 4`) e ponte fora de reset (`0xFFD0501C` bit 1 == 0). `devmem 0xFF800000` (L3 GPV) trava o barramento.

## Linux

- `linux/snd-de10-hdmi/`: ALSA `DE10HDMI`, playback 48 kHz S16_LE estéreo. O buffer PCM é o próprio ring (`ioremap_wc`). hw pointer = `A_RPTR`; `A_WPTR` sai do `appl_ptr` em `.ack` e num hrtimer de 2 ms. Sem mmap (só RW); `/etc/asound.conf` faz `default = plug:hw:DE10HDMI,0`. Probe recusa (`-ENODEV`) se o bitstream estiver errado ou a FPGA descarregada.
- Ferramentas: `vidregs`, `fbtest`, `audiotool`, `fpgagrab`, `verify-board.sh`. Ver [linux/README.md](../linux/README.md).

## simulação

```
make -C fpga/sim/video          # pixel a pixel + I2C + troca de FB_BASE
make -C fpga/sim/audio run      # ring → I2S bit a bit; mutate.sh = 5 mutantes
```

Vídeo (modelo Avalon com waitrequest aleatório): 307200/307200 pixels XRGB e 307200/307200 no modo `pal8`, 0 underflows, 28 writes de init no ADV7513.

Áudio (200 ms): 48000.2 frames/s, 9601/9601 frames I2S iguais ao ring, 0 underruns com escritor ativo. Os 5 mutantes falham o testbench.

## síntese

Quartus Prime Lite 25.1std, `fpga/build.sh` (~4 min). Recusa slack negativo e copia os summaries para `fpga/reports/`.

Fit atual: 902 ALMs (2%), 1261 registradores, 10 M10K (paleta 256×24), 2 PLLs. Pior slack: setup 18.2 ns (clk50), hold 0.105 ns.
