---
title: "Escopo do Projeto Final: Doom no DE10-Nano com pipeline de vídeo e áudio HDMI em FPGA"
author: "Igor Fortes Oliveira Lobo"
---

# Objetivo

Executar o crispy-doom (com os assets livres do Freedoom) no processador ARM Cortex-A9 do Cyclone V SoC da placa DE10-Nano, com vídeo e áudio saindo pela interface HDMI através de hardware próprio implementado na lógica programável, e com uma trilha sonora customizada substituindo a música original do jogo.

# Escopo incluído

## 1. Hardware (FPGA, Verilog/SystemVerilog)

- Integração do HPS no Platform Designer (pontes f2sdram e lightweight HPS-to-FPGA).
- Pipeline de vídeo: PLL de pixel, gerador de timing 640x480 a 60 Hz, leitor de framebuffer na DDR e interface paralela com o transmissor HDMI ADV7513.
- Pipeline de áudio: leitor de ring buffer na DDR, travessia de domínio de clock (FIFO assíncrona), serializador I2S de 48 kHz e 16 bits, e PLL de áudio.
- Registradores de controle e status (ponteiros, nível e contador de underrun).

## 2. Software (Linux embarcado no HPS)

- Device tree com framebuffer reservado na DDR.
- Driver simples de áudio integrado ao ALSA.
- Inicialização do ADV7513 via I2C.
- crispy-doom compilado para ARM e configurado para o framebuffer.

## 3. Conteúdo

- Trilha sonora customizada empacotada como PWAD, sem alteração do código do jogo.

## 4. Verificação

- Simulação com testbench automatizado em Verilator (já validado para o áudio: transferência bit a bit exata, frequências de clock e tratamento de underrun).
- Testes na placa: medição de FPS com timedemo e avaliação da qualidade do áudio.

# Fora do escopo

- Aceleração gráfica em hardware.
- Escalonamento de vídeo além de 640x480.
- Alteração do motor do jogo.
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

1. Pipeline de áudio em simulação (concluído).
2. Pipeline de vídeo em simulação.
3. Integração no Quartus e testes na placa.
4. Linux, driver de áudio e execução do jogo.
5. Testes finais e relatório.
