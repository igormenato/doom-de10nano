# Linux no HPS

Driver ALSA, ferramentas e DualShock 3.

A imagem SD já leva driver, tools e (com `artifacts/doomfb-fpga.so`) o doom.
Atualizar uma placa na LAN: `BOARD=root@<ip> ./provision-board.sh`. Não grava o RBF nem remove o g_ether/usb0 a menos que você passe `UPDATE_RBF=1` ou `DROP_GADGET=1`.

`/dev/fb0` é o console simpledrm. O quadro HDMI: `fpgagrab out.ppm`.
Check: `verify-board.sh`. Endereços: [docs/fpga-video.md](../docs/fpga-video.md).

## snd-de10-hdmi

Card `DE10HDMI`, playback 48 kHz S16_LE estéreo. O PCM é o ring na DDR
(`ioremap_wc`). Sem mmap — `/etc/asound.conf` faz `default = plug:hw:DE10HDMI,0`.
`aplay` de 44.1 kHz direto no `hw` falha.

```
make -C linux/snd-de10-hdmi KDIR=/caminho/linux-6.12.120 CROSS_COMPILE=arm-linux-gnueabihf-
```

Instale em `/lib/modules/$(uname -r)/updates/` e `depmod`. A árvore do kernel
precisa do `sdimage/kernel/kernel.config`. Probe recusa (`-ENODEV`) se a FPGA
estiver fora de user mode ou o ID de áudio não bater. Carrega no boot por
`conf/modules-load.d/de10-hdmi.conf`.

## Ferramentas (`tools/`)

`make -C linux/tools`. Cross: `make CC=arm-linux-gnueabihf-gcc`.

| bin | uso |
|---|---|
| `vidregs` | dump da ponte LW; `vidregs i2c 42` lê o ADV7513 |
| `fbtest` | padrão no console (`fbtest`, `fbtest anim 10`, `fbtest fill ff0000`) |
| `fpgagrab out.ppm` | quadro que a FPGA está varrendo |
| `drmgrab out.ppm` | CRTC simpledrm (fallback do shim v1) |
| `audiotool` | `mkwav` / `mksine` / `check` no ring (`-lm`) |

## Scripts (`scripts/`)

| script | uso |
|---|---|
| `verify-board.sh` | vídeo 60 fps, I2C do ADV7513, áudio ALSA |
| `fpga-quiesce` | shutdown: desliga DMA/áudio e a FPGA (warm reboot) |
| `de10-usb-mode` | `status` / `host` (o pino ID do OTG decide o modo) |
| `devmem2` | shim para `busybox devmem` |

Na imagem: módulo em `updates/`, `asound.conf` em `/etc`, tools em
`/usr/local/bin`, `fpga-quiesce` em `/usr/lib/systemd/system-shutdown/`.

## DualShock 3 (`ds3/`)

O fragmento do kernel liga `HID_SONY`, `SONY_FF`, `INPUT_JOYDEV` e `INPUT_UINPUT`.
`install-doom-funk.sh` grava o mapeamento. `joypad.cfg.sh` reaplica.
`fake_ds3.py` emula um pad por uinput.

Uso: [docs/controle-ps3.md](../docs/controle-ps3.md).
