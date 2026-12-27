#!/bin/bash
# The panel's volume control: its icon opens a slider that changes the sound server's volume.
# The server is a real PulseAudio with a null device; real sound is checked on the phone.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

# The default panel: an earlier test's extra items would sit beside the icon.
as_ut bash -c 'printf "%s\n" WANT_TERMINAL=n WANT_WEATHER=n WANT_CLOCK=n > ~/.config/desktop-settings.conf'
as_ut /usr/local/bin/desktop-customize.sh --apply >/dev/null 2>&1

# As on a real machine, the sound server is up before the panel.
desktop_stop
as_ut pulseaudio -n --daemonize=yes --exit-idle-time=-1 --load=module-null-sink --load=module-native-protocol-unix
desktop_start

volume() { as_ut pactl get-sink-volume @DEFAULT_SINK@ | grep -o '[0-9]*%' | head -1 | tr -d %; }
# The icon sits left of the next panel item, whose width varies.
wait_for 30 'box="$(find_text "$VOL_NEXT" "$PANEL")"' || { fail "the panel item beside the volume icon was not found"; as_ut pulseaudio --kill; summarize_and_exit; exit; }

assert_eq "the volume starts full" "$(volume)" "100"
x=$(( ${box%% *} - VOL_BACK ))
click "$x" "$VOL_Y"; sleep 2; shot volume-popup
click $(( x + SLIDER_DX )) "$SLIDER_Y"
wait_for 5 '[ "$(volume)" -lt 60 ]'
now="$(volume)"
if [ "$now" -lt 60 ]; then pass "clicking the icon and its slider turns the volume down"
else fail "clicking the icon and its slider turns the volume down (still $now%)"; fi

inp key Escape
as_ut pulseaudio --kill
summarize_and_exit
