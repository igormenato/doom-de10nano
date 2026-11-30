# DE10-Nano microSD image (Debian 13 trixie armhf)

Built 2026-11-30 on the box (Debian 13 x86_64). Igor asked to switch the rootfs from bookworm to **trixie**
mid-build, so the rootfs is Debian 13; U-Boot and the kernel were not changed.

## Output
| file | size | sha256 |
|---|---|---|
| `images/de10-nano-trixie.img` | 3 758 096 384 B (3.5 GiB) | `d3ec9c96d900346f0eb0a5307f3a8a3277b09dc5bacdb512325edb991b626078` |
| `images/de10-nano-trixie.img.xz` | 74 198 004 B (71 MiB) | `3d109db945aff7fe70a2087c22c69fe90f3e6367eb083efe5da6f8d9ba6f57c0` |

To flash: `xzcat de10-nano-trixie.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress`, or use balenaEtcher.
To grow the rootfs later, run `growpart /dev/mmcblk0 2 && resize2fs /dev/mmcblk0p2`.
p2 is the last partition on disk, so it can grow.

## Layout (MBR, disk id 0xde10d00e)
| part | start | size | type | contents |
|---|---|---|---|---|
| p3 | 1 MiB | 4 MiB | 0xA2 raw | `u-boot-with-spl.sfp` (4x SPL copies at 0, u-boot.img at +256 KiB) |
| p1 | 5 MiB | 256 MiB | 0x0C FAT32, bootable, label BOOT | zImage, socfpga_cyclone5_de10_nano.dtb, socfpga_cyclone5_de0_nano_soc.dtb, boot.scr, boot.cmd |
| p2 | 261 MiB | ~3.2 GiB | 0x83 ext4, label rootfs | Debian 13 rootfs |
The U-Boot env (CONFIG_ENV_OFFSET=0x4400, 8 KiB) sits in the gap before 1 MiB.

## Versions
- **U-Boot**: altera-opensource/u-boot-socfpga, branch `socfpga_v2025.07`, commit `35abb4f1cedc` (tag `QPDS25.1STD_REL_GSRD_PR`, the same release as Igor's Quartus 25.1std).
  - Base config: `socfpga_de10_nano_defconfig` + `uboot-de10.fragment` + `uboot-0001-sdram_soc32-gcc14-implicit-decl.patch`. The full config is in `uboot.config`.
  - Fragment, part 1: `CONFIG_WDT=y`. Without it, the stock defconfig doesn't build the SPL (DESIGNWARE_WATCHDOG has an unmet dependency).
  - Fragment, part 2: the raw-MMC options `SYS_MMCSD_RAW_MODE_U_BOOT_USE_PARTITION(_TYPE)=y`, type 0xa2, sector 0x200. Altera commit 35abb4f1 says Cyclone V doesn't boot from MMC since v2025.01 without them, and it fixed only `socfpga_cyclone5_defconfig`, not the DE10 defconfig.
  - Patch: guards the `hw_watchdog_init()` call, which GCC 14 rejects as an implicit declaration.
- **Kernel**: mainline **6.12.120** LTS, from kernel.org tarball sha256 `00cef364529fbbb19aa0b69b28292af615d60d395caff411c76c753e3292ac24`. Release string is `6.12.120-de10`.
  - Config: `socfpga_defconfig` + `kernel-de10.fragment`. The full config is in `kernel.config`.
  - Built in: simpledrm with fbdev emulation (gives /dev/fb0), FPGA manager, socfpga and freeze bridges, fpga-region with OF overlays, dwc2 dual-role USB with gadget support, USB HID keyboard, stmmac/dwmac-socfpga with the Micrel PHY, i2c-dev, DEVMEM (STRICT_DEVMEM off).
  - Modules: snd-dummy, snd-aloop, uio_pdrv_genirq, uio_dmem_genirq, and the gadget modules.
  - `FB_SIMPLE` is not set because it conflicts with `DRM_SIMPLEDRM`, and simpledrm binds `simple-framebuffer` nodes anyway. `OF_CONFIGFS` doesn't exist in mainline.
- **DTB**: `dts/socfpga_cyclone5_de10_nano.dts` includes mainline `socfpga_cyclone5_de0_nano_soc.dts`, because the HPS side of the two boards is identical. It overrides the model to "Terasic DE10-Nano". Mainline has no DE10 dts.
- **Rootfs**: Debian **13.8 trixie** armhf. Built with debootstrap 1.0.141 (`--foreign --variant=minbase`, deb.debian.org), with the second stage run in a chroot through qemu-arm binfmt.
  - Packages: systemd, openssh-server, sudo, ifupdown + isc-dhcp-client (DHCP on eth0), nano, i2c-tools, alsa-utils, usbutils, ca-certificates, wget, busybox, locales, systemd-timesyncd.
  - **devmem2 is not packaged in trixie.** `/usr/local/bin/devmem2` is a shim around `busybox devmem`.
- **Toolchain**: gcc-arm-linux-gnueabihf 14.2.0-19 (Debian 13).

## Credentials (TEMPORARY, change on first login)
- `root` / `doom`
- `igor` / `doom` (in sudo, audio, video, input, dialout, plugdev)
- SSH password login and root login are enabled in `/etc/ssh/sshd_config.d/10-de10.conf`. SSH host keys are generated on first boot by `regen-ssh-hostkeys.service`.
- Other system settings: serial getty on ttyS0 @115200, hostname `de10-nano`, TZ America/Sao_Paulo.

## Boot flow
BootROM → SPL from the A2 partition → u-boot.img (A2 + 0x200 sectors) → distro bootcmd finds `boot.scr` on p1 (the bootable partition) → loads zImage and the de10 dtb → `bootz` with `root=/dev/mmcblk0p2 rootwait console=ttyS0,115200`.
`boot.cmd` has a commented FPGA stub: `load soc_system.rbf` → `fpga load 0` → `bridge enable`.

## Rebuild
```
sudo apt install gcc-arm-linux-gnueabihf qemu-user-static debootstrap fdisk dosfstools e2fsprogs mtools bison flex bc libssl-dev libgnutls28-dev u-boot-tools device-tree-compiler python3-pyelftools swig
# binfmt: if /proc/sys/fs/binfmt_misc/qemu-arm is missing:
sudo sh -c 'grep -v "^#" /usr/lib/binfmt.d/qemu-arm.conf > /proc/sys/fs/binfmt_misc/register'
cd work
git clone --depth 1 -b socfpga_v2025.07 https://github.com/altera-opensource/u-boot-socfpga u-boot   # commit 35abb4f1
(cd u-boot && git apply ../../uboot-0001-*.patch && export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- &&
 make socfpga_de10_nano_defconfig && scripts/kconfig/merge_config.sh -m .config ../../uboot-de10.fragment && make olddefconfig && make -j8)
curl -LO https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.12.120.tar.xz && tar xf linux-6.12.120.tar.xz
(cd linux-6.12.120 && export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- &&
 cp ../../dts/socfpga_cyclone5_de10_nano.dts arch/arm/boot/dts/intel/socfpga/ &&
 sed -i 's/socfpga_cyclone5_de0_nano_soc.dtb \\/&\n\tsocfpga_cyclone5_de10_nano.dtb \\/' arch/arm/boot/dts/intel/socfpga/Makefile &&
 make socfpga_defconfig && scripts/kconfig/merge_config.sh -m .config ../../kernel-de10.fragment && make olddefconfig && make -j8 zImage modules dtbs)
sudo debootstrap --arch=armhf --foreign --variant=minbase --include=systemd,systemd-sysv,udev,dbus,openssh-server,sudo,ifupdown,isc-dhcp-client,nano,i2c-tools,alsa-utils,usbutils,ca-certificates,wget,kmod,iproute2,iputils-ping,netbase,locales,less,procps,systemd-timesyncd,busybox trixie rootfs http://deb.debian.org/debian
sudo chroot rootfs /debootstrap/debootstrap --second-stage
mkimage -A arm -O linux -T script -C none -n "de10-nano boot" -d ../boot.cmd boot.scr
cd .. && sudo ./configure-rootfs.sh work/rootfs work/linux-6.12.120 && sudo ./assemble-image.sh
```
`assemble-image.sh` doesn't use loop devices. It builds the filesystems as files (`mkfs.vfat` + `mcopy`, `mkfs.ext4 -d`) and dd's them in.

## Verified on the box
- `sfdisk -l` shows the layout above. The `.sfp` in p3 is byte-identical to the build output. The sector at A2+0x200 starts with the uImage magic `27 05 19 56`, which is u-boot.img.
- p1 (mdir) holds zImage, both dtbs, boot.scr and boot.cmd.
- p2 passes `e2fsck -fn` clean. It has `/lib/modules/6.12.120-de10`, matching the kernel release, including snd-dummy.ko. `/etc/shadow` has yescrypt hashes for root and igor, igor is in `sudo`, `/usr/bin/sudo` is setuid root, and `serial-getty@ttyS0` is enabled. fstab and hostname are set, and debian_version is 13.8.
- The SPL is 60 882 B, under the 64 KiB OCRAM limit.

## NOT verified (needs the real board)
- No hardware boot yet. BootROM→SPL→U-Boot handoff on the DE10-Nano and the SDRAM calibration in the SPL (from the de10 board's qts handoff files in u-boot) are untested.
- No qemu boot test: QEMU has no socfpga machine, and this kernel has no vexpress support.
- The raw-mode MMC fix (fragment, part 2) was checked by reading the source, not on hardware.
- Ethernet RGMII skews, USB host on the OTG port, and the de0-derived dtb on DE10 are untested.
- `bridge enable` and `fpga load` are only stubbed. f2sdram will also need the FPGA2SDRAM port config (`fpgaportrst` / `staticcfg`) once a real .rbf exists.

## 2026-11-30 fix: autoboot
Stock bootcmd was undefined (u-boot stopped at prompt). Rebuilt with CONFIG_USE_BOOTCOMMAND, BOOTCOMMAND="bootflow scan -lb; load mmc 0:1 0x2000000 boot.scr && source 0x2000000". Written into image p3 (offset 1MiB). Linux also: eth is end0 (interfaces fixed on board only), g_ether usb0 dhcp added on board only.

## 2026-11-30 fpga-video changes (see ../fpga-video/README.md)
- `dts/socfpga_cyclone5_de10_nano.dts`: added reserved-memory 0x3F000000/16 MiB no-map and a /chosen simple-framebuffer (640x480 x8r8g8b8). The old version is kept as `.dts.pre-fb`.
- `boot.cmd`: loads soc_system.rbf, then `fpga load`, `bridge enable`, and fpgaportrst=0x3fff. `nofpga=1` skips it. `console=tty1` was added. The old version is kept as `boot.cmd.pre-fb`.
- On the board, the originals are backed up in /boot/pre-fpga-video/.
