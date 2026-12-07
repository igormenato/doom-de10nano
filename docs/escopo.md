# Escopo: Doom no DE10-Nano

Projeto final de Igor Fortes Oliveira Lobo, aluno de Engenharia Elétrica (ênfase
em computação e sistemas embarcados) da UTFPR.

## Objetivo

Rodar o crispy-doom com os dados livres do Freedoom no Cortex-A9 do Cyclone V SoC
(DE10-Nano), com vídeo e áudio HDMI gerados na FPGA, a 60 fps em alta resolução
(hires 640×400), jogável com um controle de PlayStation 3 e com uma trilha própria
no lugar da música original.

## Incluído

### FPGA (SystemVerilog, sem Platform Designer)

- Átomos do Cyclone V: pontes f2sdram e lightweight HPS-to-FPGA.
- Vídeo: PLL de pixel, timing 640×480@60, leitor de framebuffer na DDR e ADV7513.
- Áudio: ring na DDR, FIFO assíncrona, I2S de 48 kHz e 16 bits, PLL de áudio.
- Registradores de controle na ponte LW.

### Software no HPS

- Device tree com DDR reservada para o framebuffer.
- Driver ALSA (`snd-de10-hdmi`).
- Init do ADV7513 por I2C (feito na FPGA).
- crispy-doom para ARM, com um shim de vídeo que escreve direto na FPGA e um patch
  de `R_DrawColumn` e `R_DrawSpan` com saída idêntica ao vanilla.
- Suporte ao DualShock 3 por USB OTG, com o mapeamento de botões configurado.
- Imagem de SD Debian reproduzível, gerada por um único comando (`./build.sh`).

### Conteúdo

- Music pack do crispy (substituição por SHA1 dos lumps).

### Verificação

- Verilator: vídeo pixel a pixel e áudio bit a bit (underrun e mutantes).
- Placa: timedemo, captura HDMI e ring ALSA/I2S.
- Controle: teste com um pad virtual (uinput). O teste com o controle físico
  continua pendente.

## Fora do escopo

- Aceleração gráfica em hardware.
- Resolução de saída além de 640×480.
- Hardware além da DE10-Nano e do controle.
- Desktop Linux, VNC/RDP ou streaming remoto do jogo. O HDMI da FPGA é a tela.

## Entregáveis

- RTL e bitstream.
- Imagem e configuração do Linux.
- Testbenches.
- Demonstração ao vivo.
- Relatório.
