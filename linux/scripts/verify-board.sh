#!/bin/sh
# Run on the DE10-Nano as root after booting with soc_system.rbf.
# Safe (non-FPGA) checks first; lightweight-bridge reads last, and only if
# the FPGA is in user mode with the lw bridge out of reset.
echo "=== kernel / cmdline"; uname -r; cat /proc/cmdline
echo "=== dmesg (fb/drm/reserved)"; dmesg | grep -iE "simpledrm|simple-frame|fb0|\[drm\]|framebuffer|reserved mem|fpga|bridge" | head -30
echo "=== /proc/iomem 3f..."; grep -iE "3f000000|simple|framebuffer" /proc/iomem
echo "=== devices"; ls -l /dev/fb0 /dev/dri/ 2>&1; cat /sys/class/graphics/fb0/name 2>/dev/null; cat /sys/class/graphics/fb0/virtual_size 2>/dev/null
D=busybox
stat=$($D devmem 0xff706000 32); brg=$($D devmem 0xffd0501c 32); port=$($D devmem 0xffc25080 32); scfg=$($D devmem 0xffc2505c 32)
echo "=== HPS side"
echo "fpgamgr stat   0xff706000 = $stat  (mode[2:0]=4 user mode, msel[7:3]=0x0a)"
echo "brgmodrst      0xffd0501c = $brg  (0 = all bridges out of reset)"
echo "fpgaportrst    0xffc25080 = $port  (0x3fff = all f2sdram ports released)"
echo "staticcfg      0xffc2505c = $scfg"
sync
mode=$(( stat & 7 ))
if [ $mode -ne 4 ] || [ $(( brg & 2 )) -ne 0 ]; then echo "FPGA not in user mode or lw bridge in reset -> skipping lw reads"; exit 1; fi
echo "=== fpga-video regs"; vidregs
f0=$($D devmem 0xff200010 32); sleep 1; f1=$($D devmem 0xff200010 32)
echo "frames/s = $(( f1 - f0 ))   (expect 60)"
echo "=== ADV7513 over FPGA I2C"
for r in 00 41 42 3e 3d 9e af 15 16 d6 96 c8; do vidregs i2c $r; done
echo "(0x42: bit6 HPD, bit5 monitor sense/RxSense; 0x3e[7:2]=detected VIC (expect 1 -> 0x04); 0x9e bit4 = TMDS PLL lock; 0x41 bit6=0 powered up)"
echo "=== fbtest"
echo 0 > /sys/class/graphics/fbcon/cursor_blink 2>/dev/null
w0=$($D devmem 0xff20001c 32); u0=$($D devmem 0xff200014 32)
fbtest
sleep 1
echo "pixel(10,10)  @0x3f00640a*4 = $($D devmem $((0x3f000000 + (10*640+10)*4)) 32)  (expect 0x00FF0000 red)"
echo "pixel(320,10) @ ... = $($D devmem $((0x3f000000 + (10*640+320)*4)) 32)  (expect 0x00FF00FF magenta bar)"
echo "pixel(630,470) = $($D devmem $((0x3f000000 + (470*640+630)*4)) 32)  (expect 0x00FFFFFF white)"
sleep 1
w1=$($D devmem 0xff20001c 32); u1=$($D devmem 0xff200014 32)
echo "WORDS delta over ~2s = $(( w1 - w0 ))  (expect ~2*60*76800 = 9.2M)"
echo "UNDERFLOW before/after = $u0 / $u1"
vidregs

echo "=== AUDIO"
lsmod | grep -i de10 ; cat /proc/asound/cards; dmesg | grep -i "snd-de10\|de10hdmi" | tail -5
aplay -l 2>&1 | grep -i card
for r in 01 02 03 0a 0b 0c 0d 14 15 07 08 09 44 73 af; do vidregs i2c $r; done
echo "(expect 01..03 = 00 18 00 (N=6144), 0a=00 0b=0e 0c=04 0d=10 14=02 15=20, af=06)"
echo "--- speaker-test sine (1 loop, 2 ch)"
p0=$(busybox devmem 0xff200030 32)
t0=$(date +%s.%N)
speaker-test -c2 -t sine -l1 -D default >/tmp/st.log 2>&1; echo "speaker-test exit $?"; tail -3 /tmp/st.log
t1=$(date +%s.%N); p1=$(busybox devmem 0xff200030 32)
echo "A_PLAYED delta $(( p1 - p0 )) frames in $(echo "$t1 - $t0" | bc 2>/dev/null || echo "?") s"
echo "--- ramp WAV via aplay, ring check while playing"
audiotool mkwav /tmp/ramp.wav 4
u0=$(busybox devmem 0xff200114 32)
aplay -v /tmp/ramp.wav >/tmp/aplay.log 2>&1 &
sleep 1.5; p0=$(busybox devmem 0xff200030 32); r0=$(busybox devmem 0xff200110 32); sleep 1
p1=$(busybox devmem 0xff200030 32); r1=$(busybox devmem 0xff200110 32)
echo "A_PLAYED/s during aplay = $(( p1 - p0 ))  (expect ~48000), A_RPTR $r0 -> $r1"
audiotool check
echo "A_UNDERRUN during aplay = $(busybox devmem 0xff200114 32)"
wait; echo "aplay exit $?"; grep -iE "buffer_size|period_size|Hardware PCM|xrun|underrun" /tmp/aplay.log | head -6
echo "A_UNDERRUN after stream end (silence after drain counts) = $(busybox devmem 0xff200114 32)"
