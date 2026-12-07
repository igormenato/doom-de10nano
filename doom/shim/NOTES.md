# Shim de vídeo `doomfb`

O SDL2 com kmsdrm não apresenta um framebuffer de software. O Mesa llvmpipe sobre
o simpledrm rende cerca de 12 fps. O shim intercepta o blit do crispy e escreve o
quadro direto na FPGA. O launcher carrega o shim com `LD_PRELOAD`.

## `doomfb.c` (padrão)

O shim captura a função `SDL_LowerBlit` e lê o screenbuffer de 8 bits. Uma thread
no CPU0 aplica a paleta, escala a imagem de 640×400 para 640×480 e escreve nos três
buffers da DDR reservada, pelo `/dev/mem`. No vblank, o shim troca o `FB_BASE`.
O jogo roda no CPU1. O mapa de memória está em
[docs/fpga-video.md](../../docs/fpga-video.md).

Antes de abrir o `/dev/mem`, o shim confere se a FPGA está em user mode e se a
ponte LW está fora de reset. Os endereços vêm do device tree (`linux/de10.h`). Ao
sair, o shim devolve o `FB_BASE` ao console.

| Variável | Efeito |
|---|---|
| `DOOMFB_VSYNC=1` | Espera o vblank. É o padrão. Com `0`, usa o modo mailbox. |
| `DOOMFB_STATS=1` | Imprime fps, repetições e tempos no stderr a cada 5 segundos. |
| `DOOMFB_THREAD=0` | Desliga a thread de conversão. |
| `DOOMFB_AFFINITY=0` | Desliga a fixação de CPUs. Por padrão, o jogo roda no CPU1 e as outras threads (áudio do SDL, decodificação da música) no CPU0. |
| `DOOMFB_MODE=drm` | Usa o simpledrm no lugar da FPGA e não abre o `/dev/mem`. |
| `DOOMFB_DEVICE` | Dispositivo DRM do modo `drm`. O padrão é `/dev/dri/card0`. |
| `DOOMFB_ASPECT=letterbox` | Mostra a imagem de 640×400 sem esticar. |
| `DOOMFB_DUMP=N` | Salva o quadro de número N em `/tmp`. |

Para compilar, rode `doom/shim/build.sh`. O resultado é `artifacts/doomfb-fpga.so`.
As variáveis de fallback do launcher (`DOOMFB_LEGACY`, `DOOMFB`, `DOOM_BIN`) estão
em [doom/README.md](../README.md#variáveis-do-launcher).

## `doomfb_v1_drm.c`

O shim antigo escreve num dumb buffer do simpledrm e avisa o kernel com `DIRTYFB`.
Para usá-lo, rode `DOOMFB_LEGACY=1 doom-funk`.
