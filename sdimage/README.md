# Imagem microSD

Imagem de 3,5 GiB com U-Boot, kernel 6.12.120-de10 e um rootfs Debian 13
(trixie, armhf). O toolchain é `gcc-arm-linux-gnueabihf` 14, `debootstrap` e
`qemu-arm`.

Para gerar e gravar a imagem, siga o [README da raiz](../README.md). Esta página
descreve o conteúdo da imagem e como reconstruí-la com outras opções.

## Sistema

- Hostname `de10-nano`, fuso `America/Sao_Paulo`.
- Console serial no `ttyS0` a 115200 e console no HDMI (`tty1`).
- Rede: DHCP na interface `end0` (o systemd 257 renomeia a `eth0`). O SSH aceita
  senha, inclusive para root. As senhas de fábrica e como trocá-las estão no
  [README da raiz](../README.md#4-primeiro-boot).
- O usuário `igor` está nos grupos `sudo`, `audio`, `video`, `input`, `dialout` e `plugdev`.
- O rootfs ocupa 3,2 GiB. Para usar o cartão inteiro, instale as ferramentas e
  cresça a partição 2 (precisa de rede):

```
apt-get install -y cloud-guest-utils e2fsprogs
growpart /dev/mmcblk0 2
resize2fs /dev/mmcblk0p2
```

## Layout

A tabela de partições é MBR, com disk id `0xde10d00e`.

| Partição | Início | Tamanho | Tipo | Conteúdo |
|---|---|---|---|---|
| p3 | 1 MiB | 4 MiB | 0xA2 (raw) | SPL em quatro cópias e `u-boot.img` em +256 KiB |
| p1 | 5 MiB | 256 MiB | FAT32, bootável, rótulo BOOT | `zImage`, dtbs, `boot.scr`, `soc_system.rbf` |
| p2 | 261 MiB | cerca de 3,2 GiB | ext4 | Debian 13 |

O ambiente do U-Boot (`CONFIG_ENV_OFFSET=0x4400`) fica no espaço antes de 1 MiB.

## Boot

O BootROM carrega o SPL da partição 0xA2. O SPL carrega o `u-boot.img`, que lê
o `boot.scr` da p1. O script carrega o `zImage` e o dtb, e chama `bootz` com
`root=/dev/mmcblk0p2`.

O `boot/boot.cmd` carrega o `soc_system.rbf`, configura a FPGA e libera as portas
f2sdram. Para subir só o Linux, sem a FPGA, pare no prompt do U-Boot pelo
console serial e rode `setenv nofpga 1; boot`.

Dois scripts montam a imagem:

- `assemble-image.sh` gera o `boot.scr` a partir do `boot.cmd`, copia
  `artifacts/soc_system.rbf` para o FAT e escreve o `.img` e o `.img.xz`.
- `configure-rootfs.sh` roda `apt-get full-upgrade`, instala o módulo ALSA, as
  ferramentas e o `fpga-quiesce`, e instala o doom quando existe
  `artifacts/doomfb-fpga.so`. A trilha vem de `artifacts/`
  ([doom/music/README.md](../doom/music/README.md)). Sem ela, a imagem sobe sem música.

## Versões

- **U-Boot:** `altera-opensource/u-boot-socfpga`, branch `socfpga_v2025.07`,
  commit `35abb4f1`. Usa `socfpga_de10_nano_defconfig`, `uboot/uboot-de10.fragment`
  e um patch para o GCC 14 (`hw_watchdog_init`). A configuração final está em
  `uboot/uboot.config`. O fragmento liga `CONFIG_WDT` e o boot MMC raw pela
  partição 0xA2.
- **Kernel:** mainline 6.12.120 LTS (`6.12.120-de10`), com `socfpga_defconfig` e
  `kernel/kernel-de10.fragment`. A configuração final está em `kernel/kernel.config`.
  Inclui simpledrm, FPGA manager, dwc2 em modo dual-role, `HID_SONY`, `SONY_FF`,
  `INPUT_UINPUT` e DEVMEM.
- **Device tree:** `dts/socfpga_cyclone5_de10_nano.dts`. O kernel mainline não tem
  a DE10-Nano, e o HPS é igual ao da DE0-Nano-SoC. O dts reserva 16 MiB em
  `0x3F000000` e declara `fpga-video@ff200000`.
- **Rootfs:** `debootstrap` trixie armhf com `--variant=minbase`. O trixie não tem
  `devmem2`, então `/usr/local/bin/devmem2` chama `busybox devmem`.

## Reconstruir

Na raiz do repositório:

```
./build.sh
```

O resultado é `artifacts/de10-nano-trixie.img.xz`. As opções vêm por variáveis de
ambiente:

| Variável | Efeito |
|---|---|
| `FORCE=1` | Refaz o U-Boot, o kernel e o rootfs, mesmo que já existam em `sdimage/work/`. |
| `JOBS=n` | Número de jobs do `make`. O padrão é `nproc`. |
| `DEBIAN_MIRROR` | Espelho do apt durante o build. O padrão é `http://ftp.br.debian.org/debian`. |
| `DEBIAN_SECURITY` | Espelho de segurança. O padrão é `http://security.debian.org/debian-security`. |

A imagem final volta a usar `deb.debian.org` no `sources.list`. No `./build.sh`, a
faixa de música precisa estar em `artifacts/`. A variável `MUSIC_TRACK` só
vale fora do container (receita manual e `provision-board.sh`).

### Receita manual

Use esta receita se você não quer container. Ela roda em Debian ou Ubuntu, como
root, e a partir do diretório `sdimage/`.

```
sudo apt install gcc-arm-linux-gnueabihf qemu-user-static debootstrap fdisk dosfstools e2fsprogs mtools bison flex bc libssl-dev libgnutls28-dev u-boot-tools device-tree-compiler python3-pyelftools swig
# se /proc/sys/fs/binfmt_misc/qemu-arm não existir:
sudo sh -c 'grep -v "^#" /usr/lib/binfmt.d/qemu-arm.conf > /proc/sys/fs/binfmt_misc/register'

cd sdimage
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
sudo cp /usr/bin/qemu-arm-static rootfs/usr/bin/qemu-arm-static
sudo chroot rootfs /usr/bin/qemu-arm-static /debootstrap/debootstrap --second-stage
cd ..
sudo ./configure-rootfs.sh work/rootfs work/linux-6.12.120
sudo ./assemble-image.sh
```

A receita não compila o shim nem o crispy otimizado. Sem `artifacts/doomfb-fpga.so`,
a imagem sai sem o doom. Gere o shim antes com `doom/shim/build.sh`
([doom/README.md](../doom/README.md)). Para usar uma trilha de outro caminho, rode
`sudo MUSIC_TRACK=/caminho/faixa.ogg ./configure-rootfs.sh …`.

O `assemble-image.sh` monta os sistemas de arquivos em arquivos (`mkfs.vfat` com
`mcopy`, e `mkfs.ext4 -d`) e grava tudo no `.img` com `dd`. Não usa loop device.
A saída é `images/de10-nano-trixie.img` e `images/de10-nano-trixie.img.xz`. Se você
reaproveitar um `work/rootfs` antigo e rodar só o `assemble-image.sh`, os pacotes
não são atualizados.
