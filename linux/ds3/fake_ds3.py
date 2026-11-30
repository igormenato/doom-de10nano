#!/usr/bin/env python3
"""Virtual DualShock 3: same evdev identity/caps as hid-sony creates for a USB DS3
(054c:0268, version 0x8111), then plays a scripted button sequence.
usage: fake_ds3.py SCRIPT   where SCRIPT lines are: <seconds> <action> [arg]
actions: press BTN secs | axis ABS value | wait secs | shot name"""
import sys, time, subprocess
from evdev import UInput, ecodes as e, AbsInfo
btns = [e.BTN_SOUTH, e.BTN_EAST, e.BTN_NORTH, e.BTN_WEST, e.BTN_TL, e.BTN_TR, e.BTN_TL2, e.BTN_TR2,
        e.BTN_SELECT, e.BTN_START, e.BTN_MODE, e.BTN_THUMBL, e.BTN_THUMBR,
        e.BTN_DPAD_UP, e.BTN_DPAD_DOWN, e.BTN_DPAD_LEFT, e.BTN_DPAD_RIGHT]
ai = AbsInfo(value=128, min=0, max=255, fuzz=0, flat=0, resolution=0)
tr = AbsInfo(value=0, min=0, max=255, fuzz=0, flat=0, resolution=0)
caps = {e.EV_KEY: btns, e.EV_ABS: [(e.ABS_X, ai), (e.ABS_Y, ai), (e.ABS_Z, tr), (e.ABS_RX, ai), (e.ABS_RY, ai), (e.ABS_RZ, tr)]}
ui = UInput(caps, name="Sony PLAYSTATION(R)3 Controller", vendor=0x054c, product=0x0268, version=0x8111, bustype=e.BUS_USB)
print("fake DS3:", ui.device.path, flush=True)
trig = {e.BTN_TL2: e.ABS_Z, e.BTN_TR2: e.ABS_RZ}
for line in open(sys.argv[1]):
    p = line.split()
    if not p or p[0].startswith('#'): continue
    a = p[0]
    if a == 'wait': time.sleep(float(p[1]))
    elif a == 'press':
        b = getattr(e, p[1]); d = float(p[2])
        ui.write(e.EV_KEY, b, 1)
        if b in trig: ui.write(e.EV_ABS, trig[b], 255)
        ui.syn(); time.sleep(d)
        ui.write(e.EV_KEY, b, 0)
        if b in trig: ui.write(e.EV_ABS, trig[b], 0)
        ui.syn()
    elif a == 'axis':
        ui.write(e.EV_ABS, getattr(e, p[1]), int(p[2])); ui.syn()
    elif a == 'shot':
        subprocess.run(['drmgrab', '/root/ds3/shot_%s.ppm' % p[1]]); print('shot', p[1], flush=True)
    print(time.strftime('%T'), line.strip(), flush=True)
ui.close()
