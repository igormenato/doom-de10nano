# doom-board: crispy-doom + freedoom2 + funk mandelão on the DE10-Nano (no monitor needed to verify)

Status: works headless. Results at the bottom.

## What's on the board
| path | what |
|---|---|
| apt: `crispy-doom 7.0-1`, `freedoom 0.13.0-2`, `alsa-utils`, `vorbis-tools`, `libdrm-tests`, mesa EGL/GLES (`libegl1 libegl-mesa0 libgles2 libgl1-mesa-dri`) | game, IWADs `/usr/share/games/doom/freedoom{1,2}.wad`; note binary is `/usr/games/crispy-doom` (root's PATH lacks /usr/games) |
| `/usr/local/bin/doom-funk` | launcher: `LD_PRELOAD=/usr/local/lib/doomfb.so`, `SDL_VIDEODRIVER=evdev`, ALSA `default`, freedoom2, configs in `/var/lib/doom-funk/` (`DOOMFB=0` = slow kmsdrm+GLES fallback) |
| `/usr/local/lib/doomfb.so` | display shim (source `files/doomfb.c`), see below |
| `/var/lib/doom-funk/{default,crispy-doom}.cfg` | tuned: fullscreen, crispy_hires 0, crispy_smoothscaling 0, crispy_vsync 0, snd_samplerate 48000, snd_musicdevice 3, music_pack_path → pack dir |
| `/usr/local/share/doom-funk/pack/mandelao.cfg` | music pack: **every** freedoom2 music lump SHA1 → `mandelao.{ext}` (crispy picks .flac/.ogg/.mp3) |
| `/usr/local/share/doom-funk/pack/mandelao.ogg` | placeholder (440 Hz test tone) until Igor sends the real track |
| `/usr/local/bin/doom-funk-track` | swap the track (one command) |
| `/etc/systemd/system/doom-funk.service` | optional autostart on tty1, **not enabled** |
| `/usr/local/bin/drmgrab` | dumps the framebuffer currently scanned out on the DRM CRTC to PPM (DRM ioctls only, no /dev/mem) |

Sources for all of the above: `files/` here (`install-doom-funk.sh` is idempotent, run on the board as root from that folder). `drmgrab.c` = source of drmgrab (cross-compiled static armhf on the box).

## Commands
```
ssh root@10.42.0.77            # pw doom (via Igor's laptop USB gadget net)
doom-funk                      # play (title → new game)
doom-funk -warp 1              # straight to MAP01
doom-funk -timedemo demo1      # benchmark
sudo doom-funk-track ~/meu_funk.mp3   # swap the soundtrack (ogg/mp3/flac), takes effect next launch
systemctl enable --now doom-funk      # autostart on boot (tty1); disable --now to undo
```
Per-level different tracks: edit `/usr/local/share/doom-funk/pack/mandelao.cfg`, each line is commented with its lump name (D_RUNNIN = MAP01, D_DM2TTL = title, ...), point it to another file in the same folder.

## Display path: why a shim (doomfb.so)
Measured on the board, demo1:
| path | fps | picture? |
|---|---|---|
| SDL2 kmsdrm, default/software renderer | 69-83 | **black** (SDL2 kmsdrm can't present a software framebuffer; numbers are fake) |
| SDL2 kmsdrm + opengles2 (Mesa llvmpipe on simpledrm) | 12 | yes |
| Xorg + fbdev + SDL x11 | 9.4 | yes, but wrong size/letterboxed |
| **doomfb.so shim + SDL evdev** | **84-86** (320x200), 42-45 (hires 640x400) | **yes** |

doomfb.so hooks `SDL_UpdateTexture` (crispy hands it each finished 320x200 XRGB frame), scales 2x / 2.4x (4:3) into a DRM dumb
buffer it put on the CRTC, then `DIRTYFB` so simpledrm copies it into the FPGA scanout memory. `SDL_RenderCopy/Clear/Present` become
no-ops. No fork of crispy-doom; `SDL_VIDEODRIVER=evdev` = SDL dummy video + evdev keyboard/mouse input (works on tty/serial-less setups).
Xorg + fbdev packages were installed for the test (`/etc/X11/xorg.conf.d/10-doom-fbdev.conf`), unused now.

## Verification without a monitor
- fps: `-timedemo` (prints `timed N gametics in M realtics (X fps)`).
- picture: `drmgrab out.ppm` (retries until non-black) while the game runs = the exact buffer simpledrm copies to the HDMI scanout buffer. `/dev/fb0` is the fbdev *emulation* buffer (shows the text console), it does **not** show what a KMS client is displaying, so `cat /dev/fb0` alone would capture the console, not the game.
- music: SDL `disk` audio driver writes the mixed output to a raw file (S16LE stereo 48 kHz); `fft2.py` finds the 440 Hz placeholder peak. crispy prints `Loaded N music substitutions from config files.`

## Results (2026-11-30, board 10.42.0.77)
fps (`-timedemo`, final config hires 0, doomfb):
- dummy audio: demo1 84.4, demo2 85.5, demo3 86.2
- **real ALSA default (DE10HDMI) + music pack + sfx: demo1 77.5**
- -nosound: demo1 104.9
- hires 1 (640x400→640x480): demo1 41.8, demo2 42.0, demo3 45.0 (still ≥35; optional nicer look)
- normal play is capped at 35 tics; crispy uses ~83% of one core while playing MAP01 with ALSA.

Screenshots of the actual scanout buffer (drmgrab): `doom_hdmi_title.png`, `doom_hdmi_map01.png`, `doom_hdmi_demo2.png`, `doom_hdmi_strip.png`.
Note `/dev/fb0` is NOT what HDMI shows while a DRM client owns the CRTC (it still holds the old test pattern).

Music: crispy prints `Loaded 35 music substitutions from config files.`; disk-audio capture of `doom-funk -warp 1` → 440.2 Hz peak (placeholder) at 48 kHz.
ALSA while playing (doom-funk -warp 1): `/proc/asound/card0/pcm0p/sub0/hw_params` = S16_LE 2ch 48000, period 1024, buffer 2048, RUNNING;
FPGA A_PLAYED +49640 frames/s, A_RPTR moving, A_UNDERRUN 0; `audiotool check`: ring 2047/2048 frames nonzero.
Known: `aplay -D default` of a 44.1 kHz WAV fails `Unable to install hw params` (plug→hw rate conversion with aplay's 0.5 s buffer); crispy
asks 48 kHz so it isn't affected. Audio worker's area.

Raw logs: `results-tests2.txt`, `doom-results/` (first run), `r2/`, `r3/`.

## Needs monitor/speakers
- that the HDMI picture looks like the PNGs (colors/aspect on a real screen), and the music/sfx are audible and not distorted.
- keyboard: the micro-USB OTG port is used for the USB-ethernet gadget; to play locally a USB keyboard needs that port (or play test via ssh is not possible: input is evdev on the board).

## Real track (2026-11-30 13:46)
Igor's track: https://www.youtube.com/watch?v=HTZoERS0cqE — "mega funk xhakinha pagando de máquina - mc luana sp, mc mn, mc j9, xhakinha (dj mattos sc, petroski)", 2:40.
yt-dlp bestaudio (webm/opus) → `ffmpeg -ac 2 -ar 48000 -c:a libvorbis -q:a 5` → `track/mandelao.ogg` (2.6 MB, 132 kb/s) → board `doom-funk-track /root/funk_xhakinha.ogg` (sha256 f7c8c2e8… matches).
Verified: ALSA 48000 RUNNING, A_PLAYED +~49.7k frames/s, A_UNDERRUN 0, ring 2048/2048 nonzero with L≠R (real stereo).
Disk capture via launcher: spectrum peak 51.9 Hz (bass), 440 Hz band 0.5% of energy; correlates 0.83 with the source track. Excerpt: `funk_capture.ogg` (10 s, 48 kHz stereo).
timedemo demo1 with ALSA + funk: 85.9 / 84.7 fps (decode cost not measurable; earlier 77.5 run with placeholder was noise).

## DS3 (wired PS3 controller) support (2026-11-30 ~14:00)
Kernel (running 6.12.120-de10, /proc/config.gz == sdimage tree .config): USB_DWC2_DUAL_ROLE=y, USB=y, HID=y, USB_HID=y,
HID_GENERIC=y, HID_SONY=m (present), INPUT_EVDEV=y, INPUT_JOYDEV=m (present), LEDS_CLASS=y, POWER_SUPPLY=y, USB_ROLE_SWITCH=y.
Missing: CONFIG_SONY_FF (rumble) and CONFIG_INPUT_UINPUT (only needed for the virtual-pad test). HIDRAW off (not needed: SDL uses evdev).
Built from the same tree as out-of-tree modules (vermagic `6.12.120-de10 SMP mod_unload ARMv7 p2v8`), installed to
`/lib/modules/6.12.120-de10/updates/{uinput,hid-sony}.ko` + depmod (hid-sony rebuilt with -DCONFIG_SONY_FF; originals untouched in kernel/). Sources: `ds3/kmod/`.
No zImage/boot changes.

USB role: DT has no dr_mode → dwc2 runs OTG; host bus 1 is registered next to the gadget. The ID pin of an OTG adapter should
flip it to host live (USB3300 ID pin; unverified without hardware). Fallback prepared, NOT installed: `/usr/local/share/de10-usb/rolesw.dtb`
= current /boot dtb + `usb-role-switch; role-switch-default-mode = "peripheral"` on /soc/usb@ffb40000 (made with fdtput on the board).
With it, boot stays in gadget mode and `/sys/class/usb_role/ffb40000.usb-role-switch/role` switches live.
`/usr/local/bin/de10-usb-mode status|host|gadget|install-dtb|restore-dtb` (source `ds3/de10-usb-mode`). Only `status` was run.

crispy: crispy skips joystick init when `joystick_guid` is empty, so the mapping script sets a DS3 GUID (falls back to the first pad).
`/usr/local/share/de10-usb/joypad.cfg.sh` (applied) writes use_joystick 1, use_gamepad 1 (SDL GameController API) and:
R2 fire, square use, L2 run, L1/R1 strafe, circle/cross prev/next weapon, Start menu, triangle automap; left stick move/strafe, right stick turn.
SDL_VIDEODRIVER=evdev does not block the joystick subsystem.
Verified with a uinput virtual DS3 (`fake_ds3.py`, same name/VID 054c/PID 0268/version 0x8111/evdev codes as hid-sony):
SDL maps it as "PS3 Controller" (GUID 0300afd34c0500006802000011810000, start->6, triangle->3, square->2), crispy prints
`I_InitGamepad: PS3 Controller`, and screenshots `ds3/ds3_virtual_pad_test.png` show: start → menu, triangle → automap,
R2 → ammo 50→43, left stick + right stick → moved/turned. Note: crispy re-toggles menu/automap every 5 tics while held → tap, don't hold.
Needs hardware: OTG adapter ID-pin auto host, VBUS power to the pad, the real hid-sony DS3 handshake (PS button), rumble.
Igor's guide (pt): `ds3/CONTROLE_PS3.md`.

## Hires 60 fps (2026-11-30)
In-game, the new default is a steady 60 fps on HDMI in hires (640x400 → 640x480): crispy uncapped + vsync. MAP01 and MAP20 each ran about 32 s with the player standing at the start: "shown 59.7–59.8 fps on HDMI, 0–1 repeats / 299 vblanks". The game is blocked about 8 ms per frame waiting for vsync, which means headroom.
timedemo demo1, hires, ALSA, mailbox (DOOMFB_VSYNC=0):
| config | demo1 fps |
|---|---|
| before: Debian crispy + doomfb.so v1 (simpledrm dirty copy) | 45.5 |
| + shim v2 (direct FPGA triple buffer + FB_BASE flip) | 45.8 |
| + shim v3 (conversion thread on CPU0, game on CPU1) | 49.5 |
| + -O3/NEON/LTO build | 51.3 |
| + R_DrawColumn/R_DrawSpan rewritten with locals (frames 700/1900 bit-identical) | 57.6 |
| + snd_musicdevice 8 (no OPL emulation running in the background; the music pack still plays) | **92.5** |
The real culprit: snd_musicdevice 3 kept the OPL3 emulator mixing silence non-stop (about 33% of the CPU, measured with perf).
- Board files: /usr/local/games/crispy-doom-opt (build: /root/build/o3p, src-opt), /usr/local/lib/doomfb-fpga.so, launcher /usr/local/bin/doom-funk.
- Backup of the previous configs and launcher: /var/lib/doom-funk/backup-pre-hires60/.
- Fallbacks: DOOMFB_LEGACY=1 (v1 + Debian binary), DOOMFB_MODE=drm, DOOMFB=0, DOOM_BIN=/usr/games/crispy-doom.
- Screenshot from the FPGA buffer: doom_hdmi_hires60_map01.png.
Music check with the hires60 default (snd_musicdevice 8): disk capture of `doom-funk -warp 1 -nosfx` (15.7 s) → peak 51.9 Hz, 91% energy <200 Hz, correlation 1.00 with mandelao.ogg (offset 2.25 s), L≠R 95%. Real ALSA: A_PLAYED advancing ~49k frames/s, A_UNDERRUN 0, ring 2048/2048 frames nonzero, L≠R. Excerpt: funk_capture_hires60.ogg. (Note: SDL_DISKAUDIODELAY=0 produces a silent capture; use the default delay.)
