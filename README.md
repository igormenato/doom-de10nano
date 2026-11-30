# doom-de10nano

crispy-doom + freedoom2 rodando no **DE10-Nano** (Cyclone V SoC), com vídeo e áudio HDMI saindo pela FPGA e trilha de funk mandelão. Debian 13 (trixie) armhf, kernel 6.12.120-de10.

![MAP01 em hires 60 fps, capturado do framebuffer da FPGA](docs/img/doom_hdmi_hires60_map01.png)

## arquitetura

```
 HPS (ARM Cortex-A9 x2, Linux)                               FPGA (fpga/rtl)
 ┌──────────────────────────────────────┐   f2sdram (64b)   ┌─────────────────────────────────┐
 │ crispy-doom-opt (CPU1)               │ ◄──────────────── │ fb_reader -> video_timing        │──► ADV7513
 │   └ doomfb-fpga.so (LD_PRELOAD)      │   lê DDR          │   640x480@60, XRGB, FB_BASE no   │    HDMI
 │       thread CPU0: paleta+escala ──► │ 0x3F400000..      │   vblank (page flip sem tearing) │
 │       3 buffers, escreve FB_BASE     │                   │ audio_ring_reader -> async_fifo  │
 │ SDL2 -> ALSA "default"               │                   │   -> i2s_tx 48 kHz 16 bit        │──► I2S
 │   └ snd-de10-hdmi (ring 8 KB         │   lw bridge regs  │ adv7513_i2c (init do HDMI)       │
 │      em 0x3F200000)                  │ ◄──── 0xFF200000 ─│                                  │
 │ simpledrm (console em 0x3F000000)    │                   └─────────────────────────────────┘
 └──────────────────────────────────────┘
```
- **Janela reservada na DDR:** 0x3F000000–0x3FFFFFFF.
  - console simpledrm: 0x3F000000
  - ring de áudio: 0x3F200000
  - buffers do doom: 0x3F400000, 0x3F600000, 0x3F800000
- **Registradores (ponte LW, 0xFF200000):**
  - 0x08 FB_BASE
  - 0x10 FRAMES
  - 0x14 UNDERFLOW
  - 0x30 A_PLAYED
  - 0x100.. CSR de áudio (0x110 A_RPTR, 0x114 A_UNDERRUN)
  - Mapa completo em [docs/fpga-video.md](docs/fpga-video.md).
- **Fit (vídeo+áudio):** 856 ALMs (2%), 7 blocos de RAM, 2 PLLs, timing fecha com folga (pior slack: setup 22.4 ns, hold 0.114 ns). Quartus Prime Lite 25.1std, sem Platform Designer. O `fpga/build.sh` reproduz o rbf da placa byte a byte (sha256 b4b8868f…).

## estrutura
| pasta | o quê |
|---|---|
| `fpga/` | `rtl/` (SystemVerilog), `quartus/` (qpf/qsf/sdc), `sim/video` (Verilator, testbench que compara o quadro pixel a pixel), `sim/audio` (testbench do ring→I2S + mutantes), `reports/`, `build.sh`, scripts de deploy |
| `linux/` | driver ALSA `snd-de10-hdmi`; ferramentas (`fbtest`, `vidregs`, `audiotool`, `drmgrab`, `fpgagrab`); `asound.conf`; modules-load/modprobe; `verify-board.sh`, `fpga-quiesce`, `de10-usb-mode`; controle DS3 (`ds3/`) |
| `sdimage/` | scripts da imagem (U-Boot fragment + patch + config, kernel fragment + config, dts, boot.cmd) |
| `doom/` | shim `doomfb` (v3) e build; patch + build do crispy otimizado; launcher `doom-funk`, `doom-funk-track`, service, `install-doom-funk.sh`; configs; mapa do music pack |
| `docs/` | notas detalhadas: [fpga-video](docs/fpga-video.md), [doom](docs/doom-notes.md), [controle PS3](docs/controle-ps3.md), [escopo](docs/escopo.md), [imagem SD](sdimage/README.md) |
| `artifacts/` | binários, ignorados pelo git. Veja [artifacts/README.md](artifacts/README.md) e `./fetch-artifacts.sh` |

## como compilar
1. **FPGA:** no laptop, rode `PATH=/home/igor/altera_lite/25.1std/quartus/bin:$PATH fpga/build.sh` (~4 min). Ele gera `artifacts/soc_system.built.rbf` (compactado; MSEL FPPx32) e confere se o timing fecha.
   - simulação: `make -C fpga/sim/video` e `make -C fpga/sim/audio run`.
2. **Imagem SD (U-Boot + kernel + rootfs):** siga [sdimage/README.md](sdimage/README.md). Usa Debian 13 x86_64, gcc-arm-linux-gnueabihf 14, debootstrap e qemu-arm.
3. **Driver de áudio:** `make -C linux/snd-de10-hdmi KDIR=/caminho/linux-6.12.120`. A árvore precisa estar compilada com `sdimage/kernel/kernel.config`. Depois instale em `/lib/modules/6.12.120-de10/updates/`.
4. **Ferramentas:** `arm-linux-gnueabihf-gcc -O2 -o X linux/tools/X.c` (para `audiotool` e `fbtest` também).
5. **Shim:** `doom/shim/build.sh`.
6. **crispy otimizado:** compila na placa. Veja [doom/crispy/README.md](doom/crispy/README.md).

## como gravar e instalar
1. **Cartão SD:** `xzcat artifacts/de10-nano-trixie.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress`.
2. **Bitstream e boot:** copie `soc_system.rbf`, `sdimage/boot/boot.cmd` (gera o boot.scr com `mkimage -A arm -T script -d boot.cmd boot.scr`) e o dtb para a partição FAT (`/boot`). Quem carrega a FPGA é o U-Boot. Para pular, no prompt serial: `setenv nofpga 1; boot`.
3. **Rede:** a placa fala com o laptop por USB gadget ethernet (`g_ether`), em 10.42.0.77. Login `root`/`doom` (senha temporária, troque!).
4. **Linux:** `asound.conf` → `/etc`; confs → `/etc/modules-load.d` e `/etc/modprobe.d`; scripts e ferramentas → `/usr/local/bin`; `fpga-quiesce` → `/usr/lib/systemd/system-shutdown/`.
5. **Doom:** copie para uma pasta na placa os arquivos de `doom/launcher/`, `doom/install-doom-funk.sh`, `doomfb-fpga.so`, `crispy-doom-opt` e `mandelao.ogg`. Depois rode `bash install-doom-funk.sh`. Ele instala crispy-doom e freedoom pelo apt e aplica a config hires 60.

## como rodar
- Jogar: `doom-funk` (opcional: `-warp 1`). Benchmark: `doom-funk -timedemo demo1`. Trocar a música: `doom-funk-track arquivo.ogg|mp3|flac`.
- **fallbacks:**
  - `DOOMFB_LEGACY=1 doom-funk`: shim antigo + crispy do Debian
  - `DOOMFB_MODE=drm`: sem escrever direto na FPGA
  - `DOOMFB=0`: kmsdrm/GLES, lento
  - `DOOM_BIN=/usr/games/crispy-doom`: binário do Debian
- **diagnóstico:**
  - `DOOMFB_STATS=1 doom-funk` mostra fps no HDMI
  - `fpgagrab out.ppm` captura o quadro que está na tela
  - `audiotool check` confere o ring de áudio
  - `verify-board.sh` faz o check geral
- **controle PS3 com fio:** [docs/controle-ps3.md](docs/controle-ps3.md). Precisa do modo host no OTG: `de10-usb-mode`.

## autostart (opcional, desligado por padrão)
`doom-funk.service` faz a placa entrar direto no jogo no HDMI (tty1) a cada boot. Se o jogo fechar, ele reabre em 3 s.
O console continua acessível pelo serial (ttyS0, 115200) e pelo ssh.
```
systemctl enable --now doom-funk                          # liga (já abre o jogo)
systemctl disable --now doom-funk; systemctl start getty@tty1   # desliga e volta o login no tty1
systemctl stop doom-funk; systemctl start getty@tty1      # só fecha agora, sem mexer no boot
journalctl -u doom-funk -f                                # log
```

## resultados (30/11/2026)
| config (hires 640x400, ALSA) | timedemo demo1 |
|---|---|
| antes: crispy Debian + shim v1 (simpledrm) | 45.5 fps |
| shim v3 (FPGA direto, conversão no CPU0) | 49.5 |
| + -O3/NEON/LTO | 51.3 |
| + R_DrawColumn/R_DrawSpan otimizados (saída idêntica) | 57.6 |
| + `snd_musicdevice 8` (sem o emulador OPL rodando à toa) | **92.5** |

- **Em jogo** (uncapped + vsync): MAP01 e MAP20 a **60 fps estáveis no HDMI** (≈299 quadros novos / 299 vblanks, 0–1 repeat). O jogo ainda tem ~8 ms livres por quadro. Medido com o jogador parado no início do mapa, sem combate.
- **Áudio:**
  - ALSA 48 kHz, A_PLAYED ~49k quadros/s, A_UNDERRUN 0, ring com L≠R.
  - Captura da música: pico em 51.9 Hz, correlação 1.00 com a trilha original.
- **FPGA:** simulação do vídeo com 0 pixels diferentes em 307200; testbench do áudio pega os 5 mutantes.

## problemas conhecidos
- **Warm reboot:** antes travava o U-Boot SPL. Com o `fpga-quiesce` instalado, passou no teste de 30/11 (15:37): `systemctl reboot` → um só banner do SPL, FPGA carregada pelo U-Boot, ssh de volta em ~40 s, `verify-board.sh` com vídeo 60 fps e áudio OK (log em `artifacts/warmreboot-serial.log`). Se travar de novo, desligue e ligue na tomada. O plano B é carregar o rbf pelo Linux (fpga-manager) em vez do U-Boot.
- **NUNCA leia endereços físicos aleatórios** com devmem. `devmem 0xFF800000` travou a placa.
  - Só leia 0xFF200000 depois de conferir FPGA em user mode (`0xFF706000 & 7 == 4`) e ponte LW fora de reset (`0xFFD0501C` bit1 == 0). O `verify-board.sh` e o shim já fazem isso.
- **OTG: rede ou controle, não os dois.** A porta OTG é a rede USB (gadget) **ou** o host do controle PS3. Mudar para host derruba a rede 10.42.0.77, e o hardware precisa de ID pin/VBUS (ver docs/controle-ps3.md).
- **`/dev/fb0` não mostra o jogo.** É a emulação fbdev do simpledrm. Use `fpgagrab`.
- **Dicas de áudio:**
  - `aplay` com WAV 44.1 kHz direto no hw falha. Use o `default`, que reamostra.
  - `SDL_DISKAUDIODELAY=0` gera captura muda.
- **Música:** a trilha não está no git (direitos autorais). Veja [doom/music/README.md](doom/music/README.md).
