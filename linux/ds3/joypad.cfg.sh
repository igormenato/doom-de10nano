#!/bin/bash
# Applies the DS3 gamepad mapping to /var/lib/doom-funk/crispy-doom.cfg (idempotent).
# SDL GameController buttons: 0 A/cross 1 B/circle 2 X/square 3 Y/triangle 4 back/select 5 guide/PS 6 start
# 7 L3 8 R3 9 L1 10 R1 11-14 dpad up/down/left/right; crispy adds 21 = L2 (trigger), 22 = R2 (trigger).
D=/var/lib/doom-funk/default.cfg C=/var/lib/doom-funk/crispy-doom.cfg
# each key lives in either default.cfg (vanilla keys) or crispy-doom.cfg (extra keys)
set_cfg() { local f; for f in $D $C; do grep -qE "^$1\s" $f && { sed -i -E "s|^($1\s+).*|\1$2|" $f; return; }; done
            echo "missing key $1" >&2; return 1; }
set_cfg use_joystick 1
set_cfg use_gamepad 1
set_cfg use_analog 1
set_cfg joystick_index -1
# crispy skips joystick init when the GUID is empty; any value works (falls back to the first gamepad found)
set_cfg joystick_guid \"030000004c0500006802000011810000\"
set_cfg joystick_x_axis 2        # right stick X = turn
set_cfg joystick_y_axis 1        # left stick Y = forward/back
set_cfg joystick_strafe_axis 0   # left stick X = strafe
set_cfg joystick_look_axis -1
set_cfg joystick_x_invert 0; set_cfg joystick_y_invert 0; set_cfg joystick_strafe_invert 0
# virtual slot -> physical SDL button
phys=(22 2 21 9 10 1 0 6 3 4 5 7 8 11 12 13 14)
for i in "${!phys[@]}"; do set_cfg joystick_physical_button$i ${phys[$i]}; done
set_cfg joyb_fire 0            # R2
set_cfg joyb_use 1             # square
set_cfg joyb_speed 2           # L2 (hold to run)
set_cfg joyb_strafeleft 3      # L1
set_cfg joyb_straferight 4     # R1
set_cfg joyb_prevweapon 5      # circle
set_cfg joyb_nextweapon 6      # cross
set_cfg joyb_menu_activate 7   # start
set_cfg joyb_toggle_automap 8  # triangle
for k in joyb_strafe joyb_jump joyb_useartifact joyb_invleft joyb_invright joyb_flyup joyb_flydown joyb_flycenter; do set_cfg $k -1; done
