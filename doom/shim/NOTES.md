# doomfb — shim LD_PRELOAD de vídeo

- `doomfb.c` (v3, padrão): pega o screenbuffer 8-bit do crispy (hook em SDL_LowerBlit). Uma thread no CPU0 faz paleta + escala 640x400→640x480, direto em 3 buffers na DDR reservada (0x3F400000/0x3F600000/0x3F800000, via /dev/mem). Depois troca `FB_BASE` (0xFF200008); o fpga-video trava o valor no vblank, então não tem tearing. O jogo fica no CPU1.
  - `DOOMFB_VSYNC=1` (padrão) espera o vblank; `0` = mailbox.
  - `DOOMFB_STATS=1` mostra fps no HDMI, repeats e tempos.
  - `DOOMFB_THREAD=0` desliga a thread.
  - `DOOMFB_MODE=drm` usa o fallback simpledrm.
  - `DOOMFB_ASPECT=letterbox` mostra 640x400 sem esticar.
  - `DOOMFB_DUMP=N` salva o quadro N em /tmp (teste A/B).
- Antes de abrir o /dev/mem, ele confere se a FPGA está em user mode (0xFF706000) e se a ponte LW saiu de reset (0xFFD0501C). Ao sair, devolve `FB_BASE=0x3F000000` (console).
- `doomfb_v1_drm.c`: versão antiga. Escreve num dumb buffer do simpledrm e chama DIRTYFB. Usada como fallback: `DOOMFB_LEGACY=1 doom-funk`.
