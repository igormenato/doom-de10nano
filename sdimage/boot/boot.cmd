# U-Boot boot script for DE10-Nano (compile: mkimage -A arm -T script -C none -d boot.cmd boot.scr)
echo "== DE10-Nano boot.scr =="
setenv fdtfile socfpga_cyclone5_de10_nano.dtb

# --- FPGA -------------------------------------------------------------------
# soc_system.rbf = compressed .rbf from quartus_cpf (MSEL 01010 = FPPx32, compression ok).
# Skip with:  setenv nofpga 1; boot   (from the U-Boot prompt on the serial console)
# fpgaportrst 0x3fff releases all f2sdram ports (same value MiSTer uses);
# 'bridge enable' already applied the FPGA port config (staticcfg.applycfg).
if test "${nofpga}" != "1" && test -e mmc 0:1 soc_system.rbf; then
  echo "== FPGA: loading soc_system.rbf =="
  load mmc 0:1 0x03000000 soc_system.rbf
  if fpga load 0 0x03000000 ${filesize}; then
    bridge enable
    mw.l 0xffc25080 0x3fff
    echo "== FPGA: configured, bridges enabled =="
  else
    echo "== FPGA: load FAILED, booting without it =="
  fi
fi
# ---------------------------------------------------------------------------

setenv bootargs "console=tty1 console=ttyS0,115200 root=/dev/mmcblk0p2 rootfstype=ext4 rootwait rw"
load mmc 0:1 ${kernel_addr_r} zImage
load mmc 0:1 ${fdt_addr_r} ${fdtfile}
bootz ${kernel_addr_r} - ${fdt_addr_r}
