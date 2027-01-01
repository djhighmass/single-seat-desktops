#!/bin/bash
# labwc: on a phone's full screen the panel is shortened and centred, and it is full width again
# on a monitor. A headless display reports no physical size, so the adapter is given a stand-in
# wlr-randr; the display itself is set to the phone's size.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

stub="$SCRATCH/stub"; mkdir -p "$stub"; chmod 755 "$stub"
screen() { # physical-size pixels
  printf '#!/bin/sh\nprintf "  Physical size: %s mm\\n    %s px, 60 Hz (current)\\n"\n' "$1" "$2" > "$stub/wlr-randr"; chmod 755 "$stub/wlr-randr"
  as_ut wlr-randr --output HEADLESS-1 --custom-mode "$2"; sleep 2
  as_ut env PATH="$stub:/usr/local/bin:/usr/bin:/bin" /usr/local/lib/desktop-customize/adapter displays-changed
}
# The panel's light background, read along its middle: "first last width" of it.
span() {
  as_ut grim -t ppm - | python3 -I -c '
import sys
f = sys.stdin.buffer
f.readline(); w, h = map(int, f.readline().split()); f.readline()
d = f.read(w * 3 * 16)[w * 3 * 15:]
lit = [x for x in range(w) if min(d[x * 3:x * 3 + 3]) > 200]
print(lit[0], lit[-1], w) if lit else print(-1, -1, w)'
}
fitted() { read -r l r w <<< "$(span)"; local off=$((l - (w - 1 - r))); [ "$l" -ge 60 ] && [ "$r" -le $((w - 60)) ] && [ "${off#-}" -le 4 ]; }
full() { read -r l r w <<< "$(span)"; [ "$l" -ge 0 ] && [ "$l" -le 4 ] && [ "$r" -ge $((w - 5)) ]; }

as_ut bash -c 'printf "WANT_TERMINAL=n\nPANEL_PHONE=pixel-9-pro-xl\n" > ~/.config/desktop-settings.conf'
screen 70x150 1008x2244
wait_for 40 fitted
assert_success "on the phone's full screen both ends are clear, and the panel is centred ($(span))" -- fitted
shot phone-panel
screen 70x140 1008x2122   # the same phone with the terminal app's menu showing
wait_for 40 full
assert_success "a window nearly the screen's size keeps the full width ($(span))" -- full
screen 70x150 1008x2244
wait_for 40 fitted
# unpicking the phone, applied from outside the session, takes effect at once. The panel is
# started with the stand-in first: apply gives the fit the panel's environment.
panel() { as_ut pkill -x xfce4-panel; sleep 1; as_ut env PATH="$1" setsid xfce4-panel </dev/null >/dev/null 2>&1 & sleep 4; }
panel "$stub:/usr/local/bin:/usr/bin:/bin"
as_ut bash -c 'printf "WANT_TERMINAL=n\nPANEL_PHONE=\n" > ~/.config/desktop-settings.conf'
as_ut env -u WAYLAND_DISPLAY /usr/local/bin/desktop-customize.sh --apply >/dev/null 2>&1
wait_for 40 full
assert_success "with no phone chosen it is full width again ($(span))" -- full
as_ut rm -f "$UT_HOME/.config/desktop-settings.conf"
panel /usr/local/bin:/usr/bin:/bin
screen 300x190 1280x720   # the size the other tests expect
wait_for 40 full
assert_success "...and on a monitor it is full width again ($(span))" -- full
as_ut xfconf-query -c xfce4-panel -p /panels/panel-1/position -s "p=6;x=0;y=0"   # as set up
summarize_and_exit
