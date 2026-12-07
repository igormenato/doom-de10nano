# artifacts

Binários. `./build.sh` gera a imagem SD. `soc_system.rbf` vai no git; o resto
é local. `BOARD=root@<ip> ./fetch-artifacts.sh` copia da placa na LAN. Reconstruir:

| arquivo | origem | reconstruir |
|---|---|---|
| `soc_system.rbf` | `/boot` | [fpga/README.md](../fpga/README.md) |
| `de10-nano-trixie.img.xz` | `~/de10-nano-trixie.img.xz` | [sdimage/README.md](../sdimage/README.md) |
| `u-boot-with-spl-autoboot.sfp` | `~/u-boot-with-spl-autoboot.sfp` | [sdimage/README.md](../sdimage/README.md) |
| `crispy-doom-opt` | `/usr/local/games/crispy-doom-opt` | [doom/crispy/README.md](../doom/crispy/README.md) |
| `doomfb-fpga.so`, `doomfb.so` | `/usr/local/lib` | `doom/shim/build.sh` |
| `snd-de10-hdmi.ko` | `/lib/modules/$(uname -r)/updates/` | `make -C linux/snd-de10-hdmi KDIR=...` |
| `drmgrab`, `fpgagrab`, `fbtest`, `audiotool` | `/usr/local/bin` | `make -C linux/tools` |
| `mandelao.{ogg,mp3,flac}` | `/usr/local/share/doom-funk/pack/` | [doom/music/README.md](../doom/music/README.md) |
