# doomfb — shim LD_PRELOAD de vídeo

O SDL2 kmsdrm não apresenta framebuffer software (timedemo alto com tela preta). Mesa llvmpipe no simpledrm rende, mas a ~12 fps. O shim intercepta o blit do crispy e escreve o quadro na FPGA.

## `doomfb.c` (v3, padrão)

Hook em `SDL_LowerBlit`: pega o screenbuffer 8-bit. Uma thread no CPU0 faz paleta + escala 640×400→640×480, direto em 3 buffers na DDR reservada (`0x3F400000` / `0x3F600000` / `0x3F800000`, via `/dev/mem`). Troca `FB_BASE` (`0xFF200008`); o RTL trava o valor no vblank. O jogo fica no CPU1.

Antes de abrir `/dev/mem`, confere FPGA em user mode (`0xFF706000`) e ponte LW fora de reset (`0xFFD0501C`). Endereços vêm do device tree (`linux/de10.h`); sem o dtb novo, usa `0xFF200000` / `0x3F000000`. Ao sair, devolve `FB_BASE` ao console.

| variável | efeito |
|---|---|
| `DOOMFB_VSYNC=1` | espera o vblank (padrão); `0` = mailbox |
| `DOOMFB_STATS=1` | fps, repeats e tempos no HDMI |
| `DOOMFB_THREAD=0` | desliga a thread de conversão |
| `DOOMFB_MODE=drm` | fallback simpledrm (mesmo código, sem `/dev/mem`) |
| `DOOMFB_ASPECT=letterbox` | 640×400 sem esticar |
| `DOOMFB_DUMP=N` | salva o quadro N em `/tmp` |

Build: `doom/shim/build.sh` → `artifacts/doomfb-fpga.so`.

Fallbacks do launcher: `DOOMFB_LEGACY=1` (shim v1 + crispy do Debian), `DOOMFB=0` (kmsdrm/GLES), `DOOM_BIN=/usr/games/crispy-doom`.

## `doomfb_v1_drm.c`

Versão antiga: dumb buffer do simpledrm + `DIRTYFB`. Fallback: `DOOMFB_LEGACY=1 doom-funk`.
