# doom-de10nano

crispy-doom + freedoom2 no **DE10-Nano** (Cyclone V SoC): vídeo e áudio HDMI pela FPGA, trilha de funk mandelão. Debian 13 (trixie) armhf, kernel 6.12.120-de10.

![MAP01 em hires 60 fps, capturado do framebuffer da FPGA](docs/img/doom_hdmi_hires60_map01.png)

## arquitetura

```
 HPS (ARM Cortex-A9 x2, Linux)                               FPGA (fpga/rtl)
 ┌──────────────────────────────────────┐                   ┌─────────────────────────────────┐
 │ crispy-doom-opt (CPU1)               │ ◄── f2sdram ───── │ fb_reader -> video_timing        │──► ADV7513
 │   └ doomfb-fpga.so (LD_PRELOAD)      │   lê DDR          │   640x480@60, XRGB, FB_BASE no   │    HDMI
 │       thread CPU0: paleta+escala ──► │ 0x3F400000..      │   vblank (page flip sem tearing) │
 │       3 buffers, escreve FB_BASE     │                   │ audio_ring_reader -> async_fifo  │
 │ SDL2 -> ALSA "default"               │                   │   -> i2s_tx 48 kHz 16 bit        │──► I2S
 │   └ snd-de10-hdmi (ring 8 KB         │   lw bridge regs  │ adv7513_i2c (init do HDMI)       │
 │      em 0x3F200000)                  │ ◄──── 0xFF200000 ─│                                  │
 │ simpledrm (console em 0x3F000000)    │                   └─────────────────────────────────┘
 └──────────────────────────────────────┘
```

Janela reservada na DDR, `0x3F000000`–`0x3FFFFFFF`:

| região | endereço |
|---|---|
| console simpledrm | `0x3F000000` |
| ring de áudio | `0x3F200000` |
| buffers do doom (3) | `0x3F400000`, `0x3F600000`, `0x3F800000` |

Registradores na ponte LW (`0xFF200000`): `FB_BASE` em `0x08`, CSR de áudio em `0x100…`. Mapa em [docs/fpga-video.md](docs/fpga-video.md).

O RTL cabe em 856 ALMs (2%), 7 blocos de RAM e 2 PLLs. Quartus Prime Lite 25.1std, sem Platform Designer. `fpga/build.sh` gera o rbf.

## estrutura

| pasta | conteúdo |
|---|---|
| `fpga/` | RTL SystemVerilog, projeto Quartus, simulação Verilator (vídeo e áudio) |
| `linux/` | driver ALSA, ferramentas, scripts, módulos DS3 — [linux/README.md](linux/README.md) |
| `sdimage/` | U-Boot, kernel, dts e scripts da imagem SD — [sdimage/README.md](sdimage/README.md) |
| `doom/` | shim, patch do crispy, launcher, music pack |
| `docs/` | [FPGA](docs/fpga-video.md), [controle PS3](docs/controle-ps3.md), [escopo](docs/escopo.md) |
| `artifacts/` | binários (fora do git) — [artifacts/README.md](artifacts/README.md), `./fetch-artifacts.sh` |

## na placa

1. Grave o cartão: `xzcat artifacts/de10-nano-trixie.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress`.
2. Na partição FAT (`/boot`): `soc_system.rbf`, o dtb e `boot.scr` gerado de `sdimage/boot/boot.cmd`:

   ```
   mkimage -A arm -T script -d boot.cmd boot.scr
   ```

   O U-Boot carrega a FPGA. No prompt serial, `setenv nofpga 1; boot` sobe o Linux sem ela.
3. Rede USB gadget em `10.42.0.77`. Login `root` / `doom` (senha temporária).
4. Conf e ferramentas: `asound.conf` em `/etc`; modules-load/modprobe em `/etc`; scripts e bins em `/usr/local/bin`; `fpga-quiesce` em `/usr/lib/systemd/system-shutdown/`.
5. Doom: copie para a placa `doom/launcher/*`, `doom/install-doom-funk.sh`, `doomfb-fpga.so`, `crispy-doom-opt` e `mandelao.ogg`. Rode `bash install-doom-funk.sh` (instala crispy-doom e freedoom pelo apt, aplica hires 60).

Jogar:

```
doom-funk                  # opcional: -warp 1
doom-funk -timedemo demo1
doom-funk-track arquivo.ogg|mp3|flac
```

Fallbacks: `DOOMFB_LEGACY=1` (shim antigo + crispy do Debian), `DOOMFB_MODE=drm` (sem escrita direta na FPGA), `DOOMFB=0` (kmsdrm/GLES), `DOOM_BIN=/usr/games/crispy-doom`.

Diagnóstico: `DOOMFB_STATS=1 doom-funk` (fps no HDMI), `fpgagrab out.ppm`, `audiotool check`, `verify-board.sh`.

Controle PS3 com fio: [docs/controle-ps3.md](docs/controle-ps3.md). A porta OTG é rede USB **ou** host do controle; `de10-usb-mode` troca.

Autostart (desligado por padrão): `doom-funk.service` abre o jogo no HDMI (tty1) a cada boot e reabre em 3 s se fechar. Serial (ttyS0, 115200) e ssh continuam no ar.

```
systemctl enable --now doom-funk
systemctl disable --now doom-funk; systemctl start getty@tty1
systemctl stop doom-funk; systemctl start getty@tty1
journalctl -u doom-funk -f
```

## reconstruir

1. **FPGA:** `PATH=/caminho/quartus/bin:$PATH fpga/build.sh` (~4 min). Gera `artifacts/soc_system.built.rbf` (compactado, MSEL FPPx32) e recusa slack negativo.
   Simulação: `make -C fpga/sim/video` e `make -C fpga/sim/audio run`.
2. **Imagem SD:** [sdimage/README.md](sdimage/README.md).
3. **Driver ALSA:** `make -C linux/snd-de10-hdmi KDIR=/caminho/linux-6.12.120` (árvore compilada com `sdimage/kernel/kernel.config`). Instale em `/lib/modules/6.12.120-de10/updates/`.
4. **Ferramentas:** `arm-linux-gnueabihf-gcc -O2 -o X linux/tools/X.c` (`audiotool` precisa `-lm`; `drmgrab` precisa de libdrm).
5. **Shim:** `doom/shim/build.sh`.
6. **crispy otimizado:** na placa, [doom/crispy/README.md](doom/crispy/README.md).

## resultados

timedemo demo1, hires 640x400, ALSA:

| config | fps |
|---|---|
| crispy Debian + shim v1 (simpledrm) | 45.5 |
| shim v3 (FPGA direto, conversão no CPU0) | 49.5 |
| + -O3/NEON/LTO | 51.3 |
| + `R_DrawColumn`/`R_DrawSpan` (saída idêntica) | 57.6 |
| + `snd_musicdevice 8` (sem emulador OPL ocioso) | **92.5** |

Em jogo (uncapped + vsync): MAP01 e MAP20 a **60 fps estáveis no HDMI** (~299 quadros novos / 299 vblanks). Sobram ~8 ms por quadro com o jogador parado no início do mapa.

Áudio: ALSA 48 kHz, `A_PLAYED` ~49k quadros/s, `A_UNDERRUN` 0, ring com L≠R. Captura da música com pico em 51.9 Hz e correlação 1.00 com a trilha.

FPGA: simulação de vídeo com 0 pixels diferentes em 307200; testbench de áudio pega os 5 mutantes.

## problemas conhecidos

- **Warm reboot.** O `fpga-quiesce` no shutdown deixa a FPGA no estado de power-on, para o SPL do U-Boot não travar. Se travar, desligue e ligue na tomada.
- **devmem em endereço aleatório trava a placa.** `devmem 0xFF800000` (L3 GPV) já fez isso. Leia `0xFF200000` só com FPGA em user mode (`0xFF706000 & 7 == 4`) e ponte LW fora de reset (`0xFFD0501C` bit 1 == 0). `verify-board.sh` e o shim já conferem.
- **OTG: rede ou controle.** A mesma porta é gadget ethernet (`10.42.0.77`) ou host do DS3. Ver [docs/controle-ps3.md](docs/controle-ps3.md).
- **`/dev/fb0` é o console do simpledrm.** O quadro do HDMI está nos buffers da FPGA: `fpgagrab`.
- **Áudio.** `aplay` de WAV 44.1 kHz direto no `hw` falha; o `default` reamostra. `SDL_DISKAUDIODELAY=0` gera captura muda.
- **Música.** A trilha fica fora do git (direitos autorais): [doom/music/README.md](doom/music/README.md).
