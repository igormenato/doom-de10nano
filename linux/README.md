# Linux no HPS

Driver ALSA, ferramentas, scripts de placa e suporte ao DualShock 3.

A imagem SD já leva driver, tools e (com `artifacts/doomfb-fpga.so`) o doom. Atualizar uma placa na LAN: `BOARD=root@<ip-eth0> ./provision-board.sh`.

## na placa

- `snd-de10-hdmi.ko` → `/lib/modules/$(uname -r)/updates/` + `depmod`; `conf/modules-load.d/de10-hdmi.conf` → `/etc`
- `conf/asound.conf` → `/etc/asound.conf` (`default` reamostra; `aplay` de 44.1 kHz direto no `hw` falha)
- ferramentas e scripts → `/usr/local/bin`
- `fpga-quiesce` → `/usr/lib/systemd/system-shutdown/`

`/dev/fb0` é o console do simpledrm. O quadro do HDMI: `fpgagrab out.ppm`. Check geral: `verify-board.sh`.

## snd-de10-hdmi

Driver out-of-tree: card `DE10HDMI`, playback 48 kHz S16_LE estéreo. O buffer PCM é o ring na DDR (`0x3F200000`, `ioremap_wc`). hw pointer = `A_RPTR`; `A_WPTR` acompanha o `appl_ptr`. Sem mmap — `/etc/asound.conf` faz `default = plug:hw:DE10HDMI,0`.

```
make -C linux/snd-de10-hdmi KDIR=/caminho/linux-6.12.120 CROSS_COMPILE=arm-linux-gnueabihf-
# instale em /lib/modules/$(uname -r)/updates/ e depmod
```

A árvore do kernel precisa ter sido compilada com `sdimage/kernel/kernel.config`. O dts declara `compatible = "de10,fpga-video"`; sem esse nó o módulo cria o platform device sozinho (endereços `0xFF200000` / `0x3F200000`). Probe recusa (`-ENODEV`) se a FPGA estiver fora de user mode ou o ID de áudio não bater. Carrega no boot por `conf/modules-load.d/de10-hdmi.conf`.

## ferramentas (`tools/`)

`make -C linux/tools`. Cross: `make CC=arm-linux-gnueabihf-gcc`.

| bin | uso |
|---|---|
| `vidregs` | dump dos registradores LW; `vidregs i2c 42` lê o ADV7513 |
| `fbtest` | padrão no console (`fbtest`, `fbtest anim 10`, `fbtest fill ff0000`) |
| `fpgagrab out.ppm` | quadro que a FPGA está varrendo (`FB_BASE`) |
| `drmgrab out.ppm` | buffer do CRTC simpledrm (libdrm); fallback do shim v1 |
| `audiotool` | `mkwav` / `mksine` / `check` no ring (`-lm`) |

## scripts (`scripts/`)

| script | uso |
|---|---|
| `verify-board.sh` | check de vídeo 60 fps, I2C do ADV7513 e áudio ALSA |
| `fpga-quiesce` | hook de shutdown: desliga DMA/áudio e desconfigura a FPGA (warm reboot) |
| `de10-usb-mode` | `status` / `host` / `install-dtb` / `restore-dtb` (OTG → DS3) |
| `devmem2` | shim para `busybox devmem` |

## DualShock 3 (`ds3/`)

O fragmento do kernel liga `HID_SONY=m`, `SONY_FF=y`, `INPUT_JOYDEV=m` e `INPUT_UINPUT=m`. `install-doom-funk.sh` grava o mapeamento no crispy (R2 atira, quadrado usa, etc.). `joypad.cfg.sh` reaplica. `fake_ds3.py` emula um pad por uinput para teste sem hardware.

Guia de uso: [docs/controle-ps3.md](../docs/controle-ps3.md).
