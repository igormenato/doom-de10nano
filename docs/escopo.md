# Escopo — Doom no DE10-Nano

Igor Fortes Oliveira Lobo.

## Objetivo

Rodar crispy-doom com os assets livres do Freedoom no Cortex-A9 do Cyclone V
SoC (DE10-Nano), com vídeo e áudio HDMI gerados na FPGA e trilha própria no
lugar da música original.

## Incluído

**FPGA (SystemVerilog, sem Platform Designer)**

- Átomos Cyclone V: pontes f2sdram e lightweight HPS-to-FPGA.
- Vídeo: PLL de pixel, timing 640×480@60, leitor de framebuffer na DDR, ADV7513.
- Áudio: ring na DDR, FIFO assíncrona, I2S 48 kHz/16 bit, PLL de áudio.
- Registradores de controle na ponte LW.

**Software no HPS**

- Device tree com DDR reservada para o framebuffer.
- Driver ALSA (`snd-de10-hdmi`).
- Init do ADV7513 por I2C (na FPGA).
- crispy-doom para ARM, shim de vídeo na FPGA, patch de `R_DrawColumn`/`R_DrawSpan`
  com saída idêntica ao vanilla.

**Conteúdo**

- Music pack do crispy (substituição por SHA1 dos lumps).

**Verificação**

- Verilator: vídeo pixel a pixel, áudio bit a bit (underrun e mutantes).
- Placa: timedemo, captura HDMI, ring ALSA/I2S.

## Fora

- Aceleração gráfica em hardware.
- Resolução além de 640×480.
- Hardware além da DE10-Nano.
- Desktop Linux, VNC/RDP ou streaming remoto do jogo. O HDMI da FPGA é a tela.

## Entregáveis

- RTL e bitstream.
- Imagem e configuração do Linux.
- Testbenches.
- Demonstração ao vivo.
- Relatório.
