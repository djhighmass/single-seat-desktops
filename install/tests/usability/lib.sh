# shellcheck shell=bash
# Helpers for the usability tests (sourced). The desktop runs as $UT in a
# headless wayfire, set up by the real installer. Pointer, keyboard,
# screenshots and window state all come from outside the desktop's windows.
UT=wftest
UT_UID="$(id -u wftest)"
UT_HOME="$(getent passwd "$UT" | cut -d: -f6)"
export UT UT_UID UT_HOME
# The desktop under test (DESK=labwc for labwc): its display name, and extra environment for as_ut.
DESK="${DESK:-wayfire}"; WL=wayland-1; UT_ENV=()
SHOTS="${SHOTS:-/tmp/usability-shots}"

# as_ut <cmd...>: run a command inside the desktop session.
as_ut() {
  runuser -u "$UT" -- env XDG_RUNTIME_DIR="/run/user/$UT_UID" WAYLAND_DISPLAY="$WL" \
    XDG_CURRENT_DESKTOP="$DESK" WAYFIRE_SOCKET=/tmp/wayfire-wayland-1.socket "${UT_ENV[@]}" "$@"
}

session_start() {
  install -d /run/dbus && dbus-daemon --system --fork
  chmod 666 /dev/dri/* 2>/dev/null
  install -d -m 700 -o "$UT" -g "$UT" "/run/user/$UT_UID" "$SHOTS" && chmod 777 "$SHOTS"
  # The real installer, as on a real machine (non-interactive).
  SEAT_DESKTOP="$DESK" /repo/install/10-install-wayfire-desktops.sh --users="$UT" --host=droid --timezone="$UT:UTC" >/tmp/install.log 2>&1 \
    || { tail -20 /tmp/install.log; return 1; }
  desktop_start
}

# desktop_start: wayfire (from the installed config) plus the virtual input, then the polkit dialog.
desktop_start() {
  # The installed config plus wayfire's IPC plugins, which only let the tests
  # read window state and geometry; nothing else differs.
  runuser -u "$UT" -- sed '0,/^plugins *=.*/s//& ipc ipc-rules/' "$UT_HOME/.config/wayfire.ini" > /tmp/wayfire-test.ini
  chmod 644 /tmp/wayfire-test.ini
  runuser -u "$UT" -- env XDG_RUNTIME_DIR="/run/user/$UT_UID" XDG_CURRENT_DESKTOP=wayfire XDG_SESSION_TYPE=wayland \
    WAYFIRE_CONFIG_FILE=/tmp/wayfire-test.ini \
    WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=1 WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
    WLR_RENDER_DRM_DEVICE="$(ls /dev/dri/card* | head -1)" \
    dbus-run-session -- wayfire >/tmp/wayfire.log 2>&1 &
  wait_for 20 '[ -S "/run/user/$UT_UID/wayland-1" ]' || { tail -20 /tmp/wayfire.log; return 1; }
  # One virtual keyboard and pointer, kept open for the whole session.
  as_ut python3 /repo/install/tests/usability/inputd.py serve >/tmp/inputd.log 2>&1 &
  wait_for 20 '[ -S /tmp/inputd.sock ]' || { cat /tmp/inputd.log; return 1; }
  # No logind here, so the polkit agent reports an error dialog at start; dismiss it.
  wait_for 10 'window_geom lxpolkit >/dev/null' || { echo "the polkit error dialog never appeared" >&2; return 1; }
  click_in "$(window_geom lxpolkit)" 117 101
  wait_for 5 '! window_geom lxpolkit >/dev/null'
}

# desktop_stop: end the session, so a test can change what starts with it.
desktop_stop() {
  pkill -u "$UT" -f 'inputd.py serve'; pkill -u "$UT" wayfire; pkill -u "$UT" -f dbus-run-session
  wait_for 10 '! pgrep -u "$UT" wayfire >/dev/null'
  rm -f /tmp/inputd.sock "/run/user/$UT_UID"/wayland-1* /tmp/wayfire-wayland-1.socket
}

shot() { as_ut grim "$SHOTS/$1.png"; }
# inp <command...>: pointer and keyboard (see inputd.py).
inp() { local r; r="$(python3 /repo/install/tests/usability/inputd.py "$@")" || { echo "inputd: $* -> $r" >&2; return 1; }; }
click() { inp move "$1" "$2" && inp click "${3:-left}"; }

# wf <method> [json]: ask wayfire (IPC) and print the reply.
wf() { as_ut python3 /repo/install/tests/usability/wfmsg.py "$@"; }

# Windows as lines "id|title|app-id|x|y|w|h|minimized|maximized" (real windows only).
windows() {
  local out; out="$(wf window-rules/list-views)" || { echo "wayfire IPC failed" >&2; return 1; }
  python3 -c '
import json, sys
for v in json.load(sys.stdin):
    if v.get("role") != "toplevel": continue
    g = v["geometry"]
    print("|".join(str(x) for x in (v["id"], v.get("title"), v.get("app-id"), g["x"], g["y"], g["width"], g["height"], v.get("minimized"), v.get("tiled-edges", 0) == 15)))' <<<"$out"
}
# window_geom <title-or-app-id>: "x y w h" of the first match.
window_geom() { windows | awk -F'|' -v k="$1" '$2 == k || $3 == k {print $4, $5, $6, $7; exit}' | grep .; }
# window_count <title-or-app-id>: how many windows match; fails if wayfire does not answer.
window_count() { local w; w="$(windows)" || return 1; [ -z "$w" ] && { echo 0; return; }; awk -F'|' -v k="$1" '$2 == k || $3 == k' <<<"$w" | wc -l; }
# click_in "<x y w h>" <dx> <dy>: click at an offset inside a window.
click_in() { set -- $1 "$2" "$3"; click $(( $1 + $5 )) $(( $2 + $6 )); }

# The title-bar buttons, as offsets from the window's right edge and its top.
BTN_Y=25; BTN_MIN=-83; BTN_MAX=-54; BTN_CLOSE=-25
# title_button <title> min|max|close
title_button() {
  local x y w h off
  read -r x y w h <<<"$(window_geom "$1")" || return 1
  case "$2" in min) off=$BTN_MIN ;; max) off=$BTN_MAX ;; close) off=$BTN_CLOSE ;; esac
  click $(( x + w + off )) $(( y + BTN_Y ))
}
# wait_for <seconds> '<condition>': retry a shell condition until it holds. Quote it, so it is
# evaluated on every try, not once up front.
wait_for() { local n=$(( $1 * 4 )); while [ "$n" -gt 0 ]; do eval "$2" && return 0; sleep 0.25; n=$((n-1)); done; return 1; }
# field <title> <name>: one value from a window's line (minimized|maximized|w|h|x|y).
field() {
  windows | awk -F'|' -v k="$1" -v f="$2" '$2 == k { m["x"]=$4; m["y"]=$5; m["w"]=$6; m["h"]=$7; m["minimized"]=$8; m["maximized"]=$9; print m[f]; exit }'
}

# known_problem <description> <actual> <expected>: a check for behaviour that is
# wrong today. It is reported but does not fail the run; when it starts to pass,
# turn it into a plain assert_eq.
known_problem() {
  if [ "$2" = "$3" ]; then echo "  ok - $1 (fixed? make this a plain check)"
  else echo "  known problem - $1 (got: $2 | want: $3)"; fi
}

# settled <title>: wait until the window stops moving (wobbly windows settle slowly).
settled() {
  local a b n=0; a="$(window_geom "$1")"
  for _ in $(seq 40); do
    sleep 0.25; b="$(window_geom "$1")"
    if [ "$a" = "$b" ]; then n=$((n+1)); [ "$n" -ge 4 ] && return 0; else n=0; fi
    a="$b"
  done; return 1
}

# assert_near <description> <actual> <expected> <tolerance>: a wobbly window ends a few pixels off.
assert_near() {
  local d=$(( $2 - $3 )); [ "$d" -lt 0 ] && d=$(( -d ))
  if [ "$d" -le "$4" ]; then pass "$1"; else fail "$1 (got: $2 | want: $3 +/- $4)"; fi
}

# Reading the screen. Text is read at twice the size.
# ocr <psm> [region "x,y WxH"] [tesseract arguments...]: what tesseract reads there.
ocr() {
  local psm="$1" region="${2:-}"
  as_ut grim -s 2 ${region:+-g "$region"} "$SHOTS/ocr.png" && tesseract "$SHOTS/ocr.png" - --psm "$psm" "${@:3}" 2>/dev/null
}
# Copes with a coloured background, but misses the panel's small text.
ON_COLOUR="-c thresholding_method=2"
PANEL="0,0 1280x52"
# panel_text: what the panel says.
panel_text() { ocr 7 "$PANEL" | tr -s ' \n' ' '; }
# find_text <regex> [region]: "x y w h" on screen of the first word that matches; fails if none does.
# Each way of reading misses some words, so both are tried.
find_text() {
  local at="${2:-0,0}" how; at="${at%% *}"
  for how in "" "$ON_COLOUR"; do
    ocr 11 "${2:-}" $how tsv | awk -F'\t' -v re="$1" -v ox="${at%,*}" -v oy="${at#*,}" \
      'NR > 1 && $12 ~ re { print int($7/2) + ox, int($8/2) + oy, int($9/2), int($10/2); found = 1; exit } END { exit !found }' && return 0
  done
  return 1
}
# click_middle "<x y w h>": click the middle of what find_text found.
click_middle() { set -- $1; click $(( $1 + $3 / 2 )) $(( $2 + $4 / 2 )); }
# click_text <regex> [region]: wait for the word to show, and click its middle.
click_text() {
  local box re="$1" region="${2:-}"   # wait_for evaluates its text with its own $1..$3
  wait_for 10 'box="$(find_text "$re" "$region")"' || { echo "not on screen: $re" >&2; return 1; }
  click_middle "$box"
}

# stop <why>: fail and end the test file, when the checks after it cannot mean anything.
stop() { fail "$1"; summarize_and_exit; exit; }

# Where the things with no text are (lib_labwc.sh has labwc's). Panel icons at the right keep
# their place; the volume icon is found from the text after it.
MENU_AT="30 25"                                     # the menu button
VOL_NEXT='^[0-9.]+G$'; VOL_BACK=57; VOL_Y=25        # the text after the volume icon, and the way back to it
SLIDER_DX=-109; SLIDER_Y=84                         # in the volume popup, from the icon
UPDATER_AT="1255 25"                                # the updater's icon

# pixel <x> <y>: the colour on screen there, as hex rgb.
pixel() { as_ut grim -g "$1,$2 1x1" -t ppm - | tail -c3 | od -An -tx1 | tr -d ' \n'; }

# test_begin: the start of every test file: close whatever the previous test left open,
# reset the pointer, and make $SCRATCH writable by the desktop user.
test_begin() {
  chmod 777 "$SCRATCH"
  pkill -u "$UT" -x yad; pkill -u "$UT" -f terminator
  wait_for 5 'w="$(windows)" && test -z "$w"'; inp move 640 400
}

# probe <yad args>: open a window titled Probe and wait until it is there.
probe() { as_ut yad --title=Probe "$@" 2>/dev/null & wait_for 10 'window_geom Probe >/dev/null'; }

# labwc replaces what only wayfire could answer (see lib_labwc.sh).
[ "$DESK" = wayfire ] || source "$(dirname "${BASH_SOURCE[0]}")/lib_$DESK.sh"
