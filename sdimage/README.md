# Imagem microSD (Debian 13 trixie armhf)

U-Boot + kernel 6.12.120-de10 + rootfs Debian 13. Toolchain:
gcc-arm-linux-gnueabihf 14, debootstrap, qemu-arm.

## Gravar

```
xzcat artifacts/de10-nano-trixie.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

Para crescer o rootfs no cartão: `growpart /dev/mmcblk0 2 && resize2fs /dev/mmcblk0p2`.

Login: `root` / `doom` e `igor` / `doom` (sudo, audio, video, input). Troque no
primeiro acesso. SSH com senha na RJ45 (`eth0` DHCP). Hostname `de10-nano`,
TZ America/Sao_Paulo, getty em ttyS0 @115200. O micro-USB OTG é o DualShock 3.

## Layout (MBR, disk id `0xde10d00e`)

| part | início | tamanho | tipo | conteúdo |
|---|---|---|---|---|
| p3 | 1 MiB | 4 MiB | 0xA2 raw | SPL (4 cópias) + `u-boot.img` em +256 KiB |
| p1 | 5 MiB | 256 MiB | FAT32, bootable, BOOT | zImage, dtbs, `boot.scr`, `soc_system.rbf` |
| p2 | 261 MiB | ~3.2 GiB | ext4, rootfs | Debian 13 |

Env do U-Boot (`CONFIG_ENV_OFFSET=0x4400`) fica no vão antes de 1 MiB.

## Boot

BootROM → SPL na partição A2 → `u-boot.img` → `boot.scr` em p1 → zImage + dtb →
`bootz` com `root=/dev/mmcblk0p2`. Consoles: tty1 (HDMI) e ttyS0.

`boot/boot.cmd` carrega o RBF e libera f2sdram. `setenv nofpga 1; boot` pula a FPGA.

`assemble-image.sh` gera `boot.scr` a partir de `boot.cmd` e copia
`artifacts/soc_system.rbf` para o FAT se existir. `configure-rootfs.sh` faz
`apt-get full-upgrade`, instala ALSA/tools/`fpga-quiesce` e o doom quando
`artifacts/doomfb-fpga.so` existir. A trilha vem de `artifacts/mandelao.ogg`, `funk_xhakinha.ogg`, um único `*.ogg`, ou `MUSIC_TRACK` ([doom/music/README.md](../doom/music/README.md)); sem ela a imagem sobe mudo.

## Versões

- **U-Boot:** altera-opensource/u-boot-socfpga, branch `socfpga_v2025.07`,
  commit `35abb4f1`. `socfpga_de10_nano_defconfig` + `uboot/uboot-de10.fragment`
  + patch GCC 14 (`hw_watchdog_init`). Config fechada: `uboot/uboot.config`.
  O fragmento liga `CONFIG_WDT` e o boot MMC raw pela partição 0xA2.
- **Kernel:** mainline 6.12.120 LTS (`6.12.120-de10`). `socfpga_defconfig` +
  `kernel/kernel-de10.fragment`. Completa: `kernel/kernel.config`. simpledrm,
  FPGA manager, dwc2 dual-role, `HID_SONY`/`SONY_FF`/`INPUT_UINPUT`, DEVMEM.
- **DTB:** `dts/socfpga_cyclone5_de10_nano.dts` (mainline não tem DE10; HPS
  idêntico ao DE0-Nano-SoC). Reserva 16 MiB em `0x3F000000` e declara
  `fpga-video@ff200000`.
- **Rootfs:** debootstrap trixie armhf `--variant=minbase`. `devmem2` no
  trixie não existe: `/usr/local/bin/devmem2` chama `busybox devmem`.

## Reconstruir

Na raiz do repo (Podman ou Docker):

```
./build.sh
```

Gera `artifacts/de10-nano-trixie.img.xz`. `FORCE=1 ./build.sh` refaz U-Boot,
kernel e rootfs. Mirror do apt no build: `DEBIAN_MIRROR` / `DEBIAN_SECURITY`
(default `ftp.br.debian.org`; a imagem selada volta a `deb.debian.org`).
Sem container, como root, a receita abaixo.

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

sudo debootstrap --arch=armhf --foreign --variant=minbase --include=systemd,systemd-sysv,udev,dbus,openssh-server,sudo,ifupdown,isc-dhcp-client,nano,i2c-tools,alsa-utils,usbutils,ca-certificates,wget,kmod,iproute2,iputils-ping,netbase,locales,less,procps,systemd-timesyncd,busybox trixie rootfs http://ftp.br.debian.org/debian
sudo chroot rootfs /debootstrap/debootstrap --second-stage
cd .. && sudo ./configure-rootfs.sh work/rootfs work/linux-6.12.120 && sudo ./assemble-image.sh
```

`assemble-image.sh` monta os filesystems em arquivos (`mkfs.vfat` + `mcopy`,
`mkfs.ext4 -d`) e dá `dd` no `.img`. Sem loop device. Saída:
`images/de10-nano-trixie.img` e `.xz`. Reusar um `work/rootfs` velho e só
rodar `assemble-image.sh` não atualiza pacotes.
