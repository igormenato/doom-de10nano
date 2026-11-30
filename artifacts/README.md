Binários (ignorados pelo git). Use `./fetch-artifacts.sh` para copiar da placa / de ~ ou reconstrua:
| arquivo | de onde vem | como reconstruir |
|---|---|---|
| soc_system.rbf | /boot da placa | fpga/build.sh (Quartus 25.1std Lite) |
| de10-nano-trixie.img.xz | ~/de10-nano-trixie.img.xz | sdimage/README.md |
| u-boot-with-spl-autoboot.sfp | ~/u-boot-with-spl-autoboot.sfp | sdimage/README.md |
| crispy-doom-opt | /usr/local/games/crispy-doom-opt | doom/crispy/README.md |
| doomfb-fpga.so, doomfb.so | /usr/local/lib | doom/shim/build.sh |
| snd-de10-hdmi.ko | /lib/modules/6.12.120-de10/... | linux/snd-de10-hdmi (make KDIR=...) |
| drmgrab, fpgagrab, fbtest, audiotool | /usr/local/bin | linux/tools (arm-linux-gnueabihf-gcc -O2 x.c -o x) |
