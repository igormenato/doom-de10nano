# artifacts

Binários, ignorados pelo git. `./fetch-artifacts.sh` copia da placa / de `~`, ou reconstrua:

| arquivo | origem | reconstruir |
|---|---|---|
| `soc_system.rbf` | `/boot` | `fpga/build.sh` (Quartus 25.1std Lite) |
| `de10-nano-trixie.img.xz` | `~/de10-nano-trixie.img.xz` | [sdimage/README.md](../sdimage/README.md) |
| `u-boot-with-spl-autoboot.sfp` | `~/u-boot-with-spl-autoboot.sfp` | [sdimage/README.md](../sdimage/README.md) |
| `crispy-doom-opt` | `/usr/local/games/crispy-doom-opt` | [doom/crispy/README.md](../doom/crispy/README.md) |
| `doomfb-fpga.so`, `doomfb.so` | `/usr/local/lib` | `doom/shim/build.sh` |
| `snd-de10-hdmi.ko` | `/lib/modules/6.12.120-de10/...` | `make -C linux/snd-de10-hdmi KDIR=...` |
| `hid-sony.ko`, `uinput.ko` | `/lib/modules/6.12.120-de10/updates/` | `linux/ds3/kmod/` |
| `drmgrab`, `fpgagrab`, `fbtest`, `audiotool` | `/usr/local/bin` | `linux/tools/` |
