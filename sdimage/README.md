# Imagem microSD (Debian 13 trixie armhf)

U-Boot + kernel 6.12.120-de10 + rootfs Debian 13. Compilada com gcc-arm-linux-gnueabihf 14, debootstrap e qemu-arm.

## gravar

```
xzcat artifacts/de10-nano-trixie.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

Para crescer o rootfs no cartão: `growpart /dev/mmcblk0 2 && resize2fs /dev/mmcblk0p2`.

## layout (MBR, disk id `0xde10d00e`)

| part | início | tamanho | tipo | conteúdo |
|---|---|---|---|---|
| p3 | 1 MiB | 4 MiB | 0xA2 raw | `u-boot-with-spl.sfp` (4 cópias do SPL em 0, `u-boot.img` em +256 KiB) |
| p1 | 5 MiB | 256 MiB | 0x0C FAT32, bootable, label BOOT | zImage, dtbs, `boot.scr`, `boot.cmd`, `soc_system.rbf` |
| p2 | 261 MiB | ~3.2 GiB | 0x83 ext4, label rootfs | Debian 13 |

O env do U-Boot (`CONFIG_ENV_OFFSET=0x4400`, 8 KiB) fica no vão antes de 1 MiB.

## versões

- **U-Boot:** altera-opensource/u-boot-socfpga, branch `socfpga_v2025.07`, commit `35abb4f1` (tag `QPDS25.1STD_REL_GSRD_PR`). Config: `socfpga_de10_nano_defconfig` + `uboot/uboot-de10.fragment` + `uboot/uboot-0001-sdram_soc32-gcc14-implicit-decl.patch`. Config completa em `uboot/uboot.config`.
  - O fragmento liga `CONFIG_WDT` (sem isso o SPL não compila) e o boot MMC raw pela partição 0xA2, setor 0x200 (o commit da Altera só aplicou isso no `socfpga_cyclone5_defconfig`).
  - O patch protege a chamada a `hw_watchdog_init()`, que o GCC 14 recusa como declaração implícita.
- **Kernel:** mainline **6.12.120** LTS. Release `6.12.120-de10`. Config: `socfpga_defconfig` + `kernel/kernel-de10.fragment`. Completa em `kernel/kernel.config`.
  - simpledrm com emulação fbdev (`/dev/fb0`), FPGA manager e bridges, dwc2 dual-role, USB HID (`HID_SONY` + `SONY_FF`, `INPUT_UINPUT`), stmmac/dwmac-socfpga, i2c-dev, DEVMEM (`STRICT_DEVMEM` off).
- **DTB:** `dts/socfpga_cyclone5_de10_nano.dts` inclui o dts mainline do DE0-Nano-SoC (HPS idêntico), reserva 16 MiB em `0x3F000000` e declara `fpga-video@ff200000` (`compatible = "de10,fpga-video"`). Mainline não tem dts do DE10.
- **Rootfs:** Debian 13 armhf via debootstrap (`--foreign --variant=minbase`) + segundo estágio no chroot com qemu-arm. `devmem2` não existe no trixie: `/usr/local/bin/devmem2` é um shim para `busybox devmem`.
- **Toolchain:** gcc-arm-linux-gnueabihf 14 (Debian 13).

## credenciais (temporárias, troque no primeiro login)

- `root` / `doom`
- `igor` / `doom` (sudo, audio, video, input, dialout, plugdev)

SSH com senha e root login em `/etc/ssh/sshd_config.d/10-de10.conf` (RJ45, `eth0` DHCP). Host keys geradas no primeiro boot por `regen-ssh-hostkeys.service`. Hostname `de10-nano`, TZ America/Sao_Paulo, getty serial em ttyS0 @115200. O micro-USB OTG é o DualShock 3.

## boot

BootROM → SPL na partição A2 → `u-boot.img` (A2 + 0x200 setores) → `boot.scr` em p1 → zImage + dtb do DE10 → `bootz` com `root=/dev/mmcblk0p2`.

`boot/boot.cmd` carrega `soc_system.rbf`, habilita as pontes e libera f2sdram (`fpgaportrst=0x3fff`). `setenv nofpga 1; boot` pula a FPGA. Consoles: tty1 (HDMI) e ttyS0.

`assemble-image.sh` gera `boot.scr` a partir de `boot/boot.cmd` e copia `artifacts/soc_system.rbf` para o FAT se o arquivo existir. `configure-rootfs.sh` faz `apt-get full-upgrade` (trixie-updates + security), instala `asound.conf`, o driver ALSA, ferramentas, o `fpga-quiesce` e o doom (`install-doom-funk.sh`) quando `artifacts/doomfb-fpga.so` existir.

## reconstruir

A partir deste diretório (`sdimage/`):

```
sudo apt install gcc-arm-linux-gnueabihf qemu-user-static debootstrap fdisk dosfstools e2fsprogs mtools bison flex bc libssl-dev libgnutls28-dev u-boot-tools device-tree-compiler python3-pyelftools swig
# binfmt, se /proc/sys/fs/binfmt_misc/qemu-arm não existir:
sudo sh -c 'grep -v "^#" /usr/lib/binfmt.d/qemu-arm.conf > /proc/sys/fs/binfmt_misc/register'

mkdir -p work && cd work
git clone --depth 1 -b socfpga_v2025.07 https://github.com/altera-opensource/u-boot-socfpga u-boot   # commit 35abb4f1
(cd u-boot && git apply ../../uboot/uboot-0001-*.patch && export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- &&
 make socfpga_de10_nano_defconfig && scripts/kconfig/merge_config.sh -m .config ../../uboot/uboot-de10.fragment && make olddefconfig && make -j8)

curl -LO https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.12.120.tar.xz && tar xf linux-6.12.120.tar.xz
(cd linux-6.12.120 && export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- &&
 cp ../../dts/socfpga_cyclone5_de10_nano.dts arch/arm/boot/dts/intel/socfpga/ &&
 sed -i 's/socfpga_cyclone5_de0_nano_soc.dtb \\/&\n\tsocfpga_cyclone5_de10_nano.dtb \\/' arch/arm/boot/dts/intel/socfpga/Makefile &&
 make socfpga_defconfig && scripts/kconfig/merge_config.sh -m .config ../../kernel/kernel-de10.fragment && make olddefconfig && make -j8 zImage modules dtbs)

sudo debootstrap --arch=armhf --foreign --variant=minbase --include=systemd,systemd-sysv,udev,dbus,openssh-server,sudo,ifupdown,isc-dhcp-client,nano,i2c-tools,alsa-utils,usbutils,ca-certificates,wget,kmod,iproute2,iputils-ping,netbase,locales,less,procps,systemd-timesyncd,busybox trixie rootfs http://deb.debian.org/debian
sudo chroot rootfs /debootstrap/debootstrap --second-stage
cd .. && sudo ./configure-rootfs.sh work/rootfs work/linux-6.12.120 && sudo ./assemble-image.sh
```

`assemble-image.sh` monta os filesystems em arquivos (`mkfs.vfat` + `mcopy`, `mkfs.ext4 -d`) e dá `dd` no `.img`. Não usa loop devices. Saída: `images/de10-nano-trixie.img` e `.xz`.
