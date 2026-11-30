# fpga-video: HPS DDR framebuffer -> HDMI 640x480@60 on the DE10-Nano

Lab spike, 2026-11-30. Mirror of the Quartus project on Igor's laptop: `~/doom-spike/fpga-video/`.

## Design (no Platform Designer)
- `rtl/hps_fpga_interfaces.sv`: raw Cyclone V HPS atoms, adapted from MiSTer `sys/sysmem.sv` (GPL-3.0).
  The f2sdram config is the same as MiSTer's: port0 128-bit, ports 1/2 64-bit and idle.
  Added the lightweight HPS-to-FPGA AXI3 atom. The HPS DDR/IO are configured by the U-Boot SPL, so the FPGA project needs no HPS DDR pins.
- `rtl/de10_video_top.sv`: altera_pll 50 -> 25.175 MHz (fractional, exact), with a single clock domain.
  HDMI_TX_CLK is forwarded inverted through altddio_out. Data/DE/HS/VS go through fast output registers.
- `rtl/video_core.sv`: AXI3 register slave, timing, fb_reader, and the test pattern mux.
- `rtl/fb_reader.sv`: every vblank it drains, flushes, latches FB_BASE, and fetches 76800 x 128-bit words in 32-word bursts into a 512-word FWFT FIFO. Each word holds 4 XRGB8888 pixels. On underflow it outputs dark red.
- `rtl/adv7513_i2c.sv`: ADV7513 init table (28 writes, with 0xD6=0xC0 so HPD is forced high), re-run every ~2 s.
  It also handles host register read/write through the lw-bridge I2C register.
- I2S pins T13/T11/U11/T12 are left unassigned.

## Register map (lw bridge 0xFF200000), see `linux/vidregs`
| off | name | |
|---|---|---|
| 00 | ID | 0xD00DF801 |
| 04 | CTRL | [0] dma_en=1, [1] test pattern, [2] W1 re-init ADV7513, [3] auto re-init=1 |
| 08 | FB_BASE | 0x3F000000 |
| 0C | STATUS | [0] init done, [1] init NACK, [2] HDMI_TX_INT, [3] reader busy, [4] fifo nonempty, [31:16] init passes |
| 10 | FRAMES | |
| 14 | UNDERFLOW | 4-px groups with no data, counted after the first fetch |
| 18 | I2C | W: [16] read, [15:8] reg, [7:0] data. R: [7:0] data, [8] busy, [9] nack |
| 1C | WORDS | 128-bit words received |
| 20 | STALLS | read && waitrequest cycles |
| 24 | POS | y<<16, x |
| 28 | FIFO | level |
| 2C | SCRATCH | |

## Linux side
- DTS (`../sdimage/dts/socfpga_cyclone5_de10_nano.dts`): reserved-memory 0x3F000000 + 16 MiB no-map, and /chosen simple-framebuffer 640x480 x8r8g8b8, stride 2560. simpledrm gives /dev/fb0.
- `sdcard/boot.cmd`: load soc_system.rbf at 0x03000000, then `fpga load 0`, `bridge enable`, and `mw.l 0xffc25080 0x3fff` (fpgaportrst, same as MiSTer).
  Bootargs add `console=tty1`, so fbcon shows on HDMI.
  Escape hatch: at the U-Boot prompt run `setenv nofpga 1; boot`.
- RBF: `quartus_cpf -c -o bitstream_compression=on output_files/de10_video.sof soc_system.rbf`. MSEL reads 01010 (FPPx32, compression allowed).
- Tools: `linux/fbtest` (static armhf: `fbtest`, `fbtest anim 10`, `fbtest fill ff0000`), `linux/vidregs` (`vidregs`, `vidregs i2c 42`), and `linux/verify-board.sh`.
- `deploy.sh` (laptop) backs up /boot files into /boot/pre-fpga-video/, copies, reboots, captures serial, and runs verify. It writes deploy.log, boot-serial.log and verify.log.

## Verified
- Verilator (`sim/`, `make run`) with an Avalon memory model (30% random waitrequest, 10-40 cycle latency), an AXI master and an ADV7513 I2C slave model:
  - 307200/307200 pixels match the DDR image.
  - A buffer switch via FB_BASE matches.
  - 0 underflows.
  - 28 I2C init writes land.
  - A host I2C read of 0x42 returns 0x70, and a host write works.
- Quartus 25.1std Lite: 488 ALMs (1%), 707 regs, 5 M10K, 1 PLL. Fmax 76.5 MHz (slow 100C) against 25.175 MHz needed. Worst setup slack 25.98 ns, hold 0.17 ns.

## Recovery
- Bad FPGA image: interrupt U-Boot on serial, then `setenv nofpga 1; boot`.
- Restore the old boot files: `cp /boot/pre-fpga-video/* /boot/`.
- Never read 0xFF800000 (L3 GPV) with devmem: it hangs the bus. This happened once on 2026-11-30 and needed a power cycle.

## 2026-11-30 (2): HDMI audio
- RTL: `async_fifo.sv`, `audio_ring_reader.sv` and `i2s_tx.sv` come from `../audio-sim`.
  - `i2s_tx` gained `played_toggle`.
  - `audio_ring_reader`'s `localparam` in the port list became a `parameter`, because Quartus std rejects it. The FIFO array was also rewritten in `[0:N-1]` form.
- f2sdram port 1 (64-bit, already in MiSTer's config) is the audio ring reader, clocked by clk_pix. Port 0 is still video.
- Second fractional PLL: `apll` gives exactly 24.576 MHz (MCLK = 512 fs). SCLK is 64 fs and LRCLK is 48 kHz.
- Pins: HDMI_I2S T13, HDMI_LRCLK T11, HDMI_MCLK U11 (through DDIO), HDMI_SCLK T12.
- The SDC treats pll and apll as asynchronous clock groups.
- ADV7513 init adds: N = 6144 (0x01..03 = 00 18 00), 0x0A=00, 0x0B=0E, 0x0C=04, 0x0D=10, 0x14=02, CTS 74250 in 0x07..09 (auto CTS, so these are unused, same as MiSTer), 0x73=01, 0x76=00. 0x15=20 and 0xAF=06 were already there.
- New registers: 0x30 A_PLAYED. The audio CSR sits at 0x100..0x11C: CTRL, BASE, SIZE, WPTR, RPTR, UNDERRUN (write clears), LEVEL, ID 0xA0D10001.
- Ring: 0x3F200000, up to 128 KiB. It sits inside the existing 16 MiB no-map reservation at 0x3F000000, so the dts is unchanged.
- Linux: `linux/snd-de10-hdmi/` is an out-of-tree ALSA driver, card `DE10HDMI`, 48 kHz S16_LE stereo playback.
  - The PCM buffer is the ring itself (ioremap_wc).
  - hw pointer = A_RPTR. A_WPTR is set from appl_ptr in `.ack` and in a 2 ms hrtimer, holding back 2 frames when the ring is full.
  - No mmap (RW access only), so `/etc/asound.conf` makes default = `plug:hw:DE10HDMI,0`.
  - Loaded at boot through `/etc/modules-load.d/de10-hdmi.conf`. If the bitstream is wrong or the FPGA isn't loaded, the probe refuses (-ENODEV).
  - Latency: the ring is whatever ALSA buffer the app picks, plus at most 64 frames (1.3 ms) of FPGA FIFO.
- Tools: `linux/audiotool` (`mkwav`, `mksine`, `check`) and `verify-board.sh`, which now has an audio section.
- Sim: `sim/` covers video and audio with two clocks.
  - 200 ms run: 48000.2 frames/s.
  - 9601/9601 I2S frames match the ring.
  - 0 underruns while fed. Underrun counts once the writer stops, and RPTR goes back to 0 on disable.
- Quartus:
  - Size: 856 ALMs (2%), 1148 registers, 7 M10K, 2 PLLs.
  - Fmax: clk_pix 57.7 MHz (needs 25.175), clk_audio 141 MHz (needs 24.576).
  - Slack: worst setup 22.4 ns; worst hold 0.114 ns.
- Deploy: `deploy-audio.sh` on the laptop. Backups go to `/boot/pre-audio/soc_system.rbf` (the video-only rbf) and `/etc/asound.conf.pre-de10` (there was none).
- **12:36 warm-reboot hang:** `systemctl reboot` with the FPGA configured and f2sdram active hung the board. The serial log shows 4 SPL banners and then silence, and it needed a power cycle.
  - The fix is `linux/fpga-quiesce`, a systemd-shutdown hook. It turns off video DMA and audio EN, sets fpgaportrst=0 and brgmodrst=7, and sets nconfigpull. That puts the FPGA in the same unconfigured state as after power-on.
  - `deploy-audio-2.sh` installs the hook after the power cycle. It has NOT been tested with a warm reboot yet.
- **12:52 hook installed** at `/usr/lib/systemd/system-shutdown/fpga-quiesce` (`/lib` is the same directory on usrmerge). Mode 0755, sha256 `bf268610fc0dbdeaffb1e977f397edd2bb69ac5eac02ca6e4067527887d98531`, same as `linux/fpga-quiesce`.
  - deploy-audio-2.sh did run, and verify exited 0 at 12:51. Its scp of the hook failed only because the directory didn't exist, so I created it.
  - Dry run with the writes turned into echo: fpgamgr stat 0x54 (user mode), brgmodrst 0, and fpgamgr ctrl 0x2C0, which the hook would set to 0x2C5. All 5 writes would run.
  - Not yet tested with a real warm reboot.
