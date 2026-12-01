---
title: "Escopo do Projeto Final: Doom no DE10-Nano com pipeline de vídeo e áudio HDMI em FPGA"
author: "Igor Fortes Oliveira Lobo"
---

# Objetivo

Executar o crispy-doom (com os assets livres do Freedoom) no processador ARM Cortex-A9 do Cyclone V SoC da placa DE10-Nano, com vídeo e áudio saindo pela interface HDMI através de hardware próprio implementado na lógica programável, e com uma trilha sonora customizada substituindo a música original do jogo.

# Escopo incluído

## 1. Hardware (FPGA, Verilog/SystemVerilog)

- Integração do HPS via átomos Cyclone V (pontes f2sdram e lightweight HPS-to-FPGA), sem Platform Designer.
- Pipeline de vídeo: PLL de pixel, gerador de timing 640x480 a 60 Hz, leitor de framebuffer na DDR e interface paralela com o transmissor HDMI ADV7513.
- Pipeline de áudio: leitor de ring buffer na DDR, travessia de domínio de clock (FIFO assíncrona), serializador I2S de 48 kHz e 16 bits, e PLL de áudio.
- Registradores de controle e status (ponteiros, nível e contador de underrun).

## 2. Software (Linux embarcado no HPS)

- Device tree com framebuffer reservado na DDR.
- Driver simples de áudio integrado ao ALSA.
- Inicialização do ADV7513 via I2C.
- crispy-doom compilado para ARM, com shim de vídeo direto na FPGA e patch de `R_DrawColumn`/`R_DrawSpan` de saída idêntica.

## 3. Conteúdo

- Trilha sonora customizada via music pack do crispy (substituição por SHA1 dos lumps).

## 4. Verificação

- Simulação Verilator do vídeo (comparação pixel a pixel) e do áudio (transferência bit a bit, frequências de clock, underrun e mutantes).
- Testes na placa: timedemo, captura do HDMI e checagem do ring ALSA/I2S.

# Fora do escopo

- Aceleração gráfica em hardware.
- Resolução além de 640x480.
- Qualquer hardware adicional além da placa DE10-Nano.

# Entregáveis

- Bitstream e código-fonte do RTL.
- Imagem e configuração do Linux.
- Testbenches com resultados.
- Demonstração ao vivo.
- Relatório final.

# Riscos principais

- Sincronia entre o clock do ALSA e o do FPGA (drift do áudio).
- Configuração da ponte f2sdram durante o boot.
- Fechamento de timing no Quartus.

# Etapas

1. Pipeline de áudio em simulação — feito.
2. Pipeline de vídeo em simulação — feito.
3. Integração no Quartus e testes na placa — feito.
4. Linux, driver de áudio e execução do jogo — feito.
5. Testes finais e relatório — feito.
