# doomfb — shim LD_PRELOAD

O SDL2 kmsdrm não apresenta framebuffer software. Mesa llvmpipe no simpledrm
rende ~12 fps. O shim intercepta o blit do crispy e escreve o quadro na FPGA.

## `doomfb.c` (padrão)

Hook em `SDL_LowerBlit`: screenbuffer 8-bit. Thread no CPU0 faz paleta + escala
640×400→640×480 nos três buffers da DDR reservada (`/dev/mem`). Troca `FB_BASE`
no vblank. O jogo fica no CPU1. Mapa: [docs/fpga-video.md](../../docs/fpga-video.md).

Antes de abrir `/dev/mem`, confere FPGA em user mode e ponte LW fora de reset.
Endereços vêm do device tree (`linux/de10.h`). Ao sair, devolve `FB_BASE` ao
console.

| variável | efeito |
|---|---|
| `DOOMFB_VSYNC=1` | espera o vblank (padrão); `0` = mailbox |
| `DOOMFB_STATS=1` | fps, repeats e tempos no HDMI |
| `DOOMFB_THREAD=0` | desliga a thread de conversão |
| `DOOMFB_MODE=drm` | fallback simpledrm (sem `/dev/mem`) |
| `DOOMFB_ASPECT=letterbox` | 640×400 sem esticar |
| `DOOMFB_DUMP=N` | salva o quadro N em `/tmp` |

Build: `doom/shim/build.sh` → `artifacts/doomfb-fpga.so`.

Fallbacks do launcher: `DOOMFB_LEGACY=1` (shim v1 + crispy Debian), `DOOMFB=0`
(kmsdrm/GLES), `DOOM_BIN=/usr/games/crispy-doom`.

## `doomfb_v1_drm.c`

Dumb buffer do simpledrm + `DIRTYFB`. `DOOMFB_LEGACY=1 doom-funk`.
