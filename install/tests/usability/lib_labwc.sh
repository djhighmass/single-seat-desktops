# shellcheck shell=bash
# The labwc half of the usability harness, sourced by lib.sh when DESK=labwc, so these
# replace the wayfire ones. labwc cannot be asked where a window is, so the windows the tests
# look at are probe.py windows (one solid colour) found in a screenshot, and a terminator by
# its process (Debian's x-terminal-emulator may be its name); that a terminator has a window is
# shown by typing into it.
WL=wayland-0
UT_BUS="unix:path=/run/user/$UT_UID/bus"
UT_ENV=(DBUS_SESSION_BUS_ADDRESS="$UT_BUS")

desktop_start() {
  runuser -u "$UT" -- dbus-daemon --session --address="$UT_BUS" --fork
  runuser -u "$UT" -- env XDG_RUNTIME_DIR="/run/user/$UT_UID" DBUS_SESSION_BUS_ADDRESS="$UT_BUS" \
    XDG_CURRENT_DESKTOP=labwc XDG_SESSION_TYPE=wayland \
    WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=1 WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
    WLR_RENDER_DRM_DEVICE="$(ls /dev/dri/card* | head -1)" \
    labwc >/tmp/labwc.log 2>&1 &
  wait_for 20 '[ -S "/run/user/$UT_UID/$WL" ]' || { tail -20 /tmp/labwc.log; return 1; }
  as_ut python3 /repo/install/tests/usability/inputd.py serve >/tmp/inputd.log 2>&1 &
  wait_for 20 '[ -S /tmp/inputd.sock ]' || { cat /tmp/inputd.log; return 1; }
  # No logind here, so the polkit agent reports an error dialog at start (centred; OK is its button).
  # The panel's menu does not answer a click until its plugins have loaded. Both are waited for
  # until the screen stops changing.
  wait_for 20 'pgrep -u "$UT" -x xfce4-panel >/dev/null'
  wait_for 10 'pgrep -u "$UT" -x lxpolkit >/dev/null' && {
    wait_stable_screen 20 || echo "note: the screen kept changing at start" >&2
    before="$(screen_hash)"; click 640 398
    wait_stable_screen 10; [ "$(screen_hash)" != "$before" ] || echo "note: the polkit dialog did not close" >&2
  }
  wait_for 40 '[[ "$(panel_text)" == *free* ]]' || { echo "the panel never showed its memory item" >&2; return 1; }
}

# (a failed screenshot is an error, not a screen)
screen_hash() { local h; h="$(as_ut grim -t ppm - 2>/dev/null | md5sum; exit "${PIPESTATUS[0]}")" && echo "$h"; }

# wait_stable_screen SECS: succeed once the screen has not changed for two checks, a second apart.
wait_stable_screen() {
  local prev="" cur n=0 _
  for _ in $(seq "$1"); do
    cur="$(screen_hash)" || { n=0; sleep 1; continue; }
    if [ "$cur" = "$prev" ]; then n=$((n + 1)); else n=0; fi
    [ "$n" -ge 2 ] && return 0
    prev="$cur"; sleep 1
  done
  return 1
}

desktop_stop() {
  pkill -u "$UT" -f 'inputd.py serve'; pkill -u "$UT" labwc; pkill -u "$UT" dbus-daemon
  wait_for 10 '! pgrep -u "$UT" labwc >/dev/null'
  rm -f /tmp/inputd.sock "/run/user/$UT_UID"/wayland-0* "/run/user/$UT_UID/bus"
}

test_begin() {
  chmod 777 "$SCRATCH"
  pkill -u "$UT" -f probe.py; pkill -u "$UT" -f 'terminator|x-terminal-emulator'
  wait_for 5 'w="$(windows)" && test -z "$w"'; inp move 640 400
}

# probe [--title T] [--width W] [--height H]: open a magenta window and wait until it is on screen.
probe() {
  as_ut python3 /repo/install/tests/usability/probe.py "$@" >/dev/null 2>&1 &
  wait_for 10 'g=($(window_geom Probe)); [ "${g[2]:-0}" -gt 0 ] && [ "${g[3]:-0}" -gt 0 ]'   # on screen, not just running
}

# Windows as lines "id|title|app-id|x|y|w|h|minimized|maximized": the probe (its content only; all
# zeros and minimized when it is running but not on screen) and terminator (its process, no
# geometry: running, not necessarily a window).
windows() {
  if pgrep -u "$UT" -f probe.py >/dev/null; then
    as_ut grim -t ppm "$SHOTS/windows.ppm" || return 1
    python3 -c '
import re, sys
d = sys.stdin.buffer.read()
m = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", d)
w, h = int(m[1]), int(m[2]); px = d[m.end():]
pat = b"\xff\x00\xff"; xs = []; ys = []
for y in range(h):
    row = px[y * w * 3:(y + 1) * w * 3]
    a = row.find(pat)
    while a >= 0 and a % 3: a = row.find(pat, a + 1)
    if a < 0: continue
    b = row.rfind(pat)
    while b % 3: b = row.rfind(pat, 0, b)
    xs += [a // 3, b // 3 + 1]; ys.append(y)
if xs: x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys) + 1; print("1|Probe|Probe|%d|%d|%d|%d|False|%s" % (x0, y0, x1 - x0, y1 - y0, x1 - x0 == w))
else: print("1|Probe|Probe|0|0|0|0|True|False")' < "$SHOTS/windows.ppm" || return 1
  fi
  pgrep -u "$UT" -f 'terminator|x-terminal-emulator' >/dev/null && echo "2|terminator|terminator|0|0|0|0|False|False"
  return 0
}

# The title-bar buttons, as offsets from the probe's right edge and its top (its content only).
BTN_Y=-13; BTN_MIN=-65; BTN_MAX=-39; BTN_CLOSE=-13

MENU_AT="14 15"
VOL_NEXT='^up'; VOL_BACK=33; VOL_Y=15
SLIDER_DX=39; SLIDER_Y=55
UPDATER_AT="1268 15"
