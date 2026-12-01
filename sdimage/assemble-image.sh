#!/bin/bash
# usage: sudo ./assemble-image.sh  (run from sdimage/) -> images/de10-nano-trixie.img(.xz)
# No loop devices needed: filesystems are built as files (mkfs.vfat+mcopy, mkfs.ext4 -d) and dd'd in.
set -e
W=work; U=$W/u-boot; K=$W/linux-6.12.120; R=$W/rootfs; O=images
IMG=$O/de10-nano-trixie.img
TOTAL_MIB=3584; A2_START=1; A2_MIB=4; FAT_START=5; FAT_MIB=256
EXT_START=$((FAT_START+FAT_MIB)); EXT_MIB=$((TOTAL_MIB-EXT_START))
mkdir -p $O; rm -f $IMG $IMG.xz $W/p1.vfat $W/p2.ext4
truncate -s ${TOTAL_MIB}M $IMG
sfdisk -q $IMG <<SF
label: dos
label-id: 0xde10d00e
unit: sectors
start=$((FAT_START*2048)), size=$((FAT_MIB*2048)), type=c, bootable
start=$((EXT_START*2048)), size=$((EXT_MIB*2048)), type=83
start=$((A2_START*2048)),  size=$((A2_MIB*2048)),  type=a2
SF
# p1 FAT32
mkimage -A arm -O linux -T script -C none -n "de10-nano boot" -d boot/boot.cmd $W/boot.scr >/dev/null
truncate -s ${FAT_MIB}M $W/p1.vfat
mkfs.vfat -F 32 -n BOOT $W/p1.vfat >/dev/null
mcopy -i $W/p1.vfat $K/arch/arm/boot/zImage $K/arch/arm/boot/dts/intel/socfpga/socfpga_cyclone5_de10_nano.dtb \
      $K/arch/arm/boot/dts/intel/socfpga/socfpga_cyclone5_de0_nano_soc.dtb $W/boot.scr boot/boot.cmd ::/
if [ -f ../artifacts/soc_system.rbf ]; then
  mcopy -i $W/p1.vfat ../artifacts/soc_system.rbf ::/
fi
# p2 ext4 from rootfs dir (as root, keeps ownership/perms)
mkfs.ext4 -q -L rootfs -O ^metadata_csum_seed -d $R $W/p2.ext4 ${EXT_MIB}M
dd if=$W/p1.vfat of=$IMG bs=1M seek=$FAT_START conv=notrunc status=none
dd if=$W/p2.ext4 of=$IMG bs=1M seek=$EXT_START conv=notrunc status=none
dd if=$U/u-boot-with-spl.sfp of=$IMG bs=1M seek=$A2_START conv=notrunc status=none
rm -f $W/p1.vfat $W/p2.ext4
xz -T0 -6 -k $IMG
if [ -n "${SUDO_UID:-}" ]; then
  chown "$SUDO_UID:$SUDO_GID" $IMG $IMG.xz
fi
sha256sum $IMG $IMG.xz > $O/SHA256SUMS
cat $O/SHA256SUMS
