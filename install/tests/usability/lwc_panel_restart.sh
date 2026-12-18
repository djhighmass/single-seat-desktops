#!/bin/bash
# labwc: choices applied from a shell outside the session replace the real panel, and the
# panel's own saving when it exits later does not bring the old commands back.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

as_ut bash -c 'cat > ~/.config/desktop-settings.conf' <<'CONF'
WANT_TERMINAL=n
WANT_WEATHER=y
WEATHER_LOC='Testville'
WEATHER_LAT='10.0'
WEATHER_LON='20.0'
WANT_CLOCK=y
CLOCK_SPEC='SYD:Australia/Sydney'
CONF
old_pid="$(pgrep -u "$UT" -x xfce4-panel | head -1)"
as_ut env -u WAYLAND_DISPLAY /usr/local/bin/desktop-customize.sh --apply >/dev/null 2>&1
wait_for 30 '[[ "$(panel_text)" == *SYD* ]]'
assert_contains "applied with no display: the running panel shows the new clock" "$(panel_text)" "SYD"
assert_eq "...in a new panel process" "$([ "$(pgrep -u "$UT" -x xfce4-panel | head -1)" != "$old_pid" ] && echo new)" "new"

# The panel is restarted again, as a user's own restart would: it saves its settings as it exits.
pkill -u "$UT" -x xfce4-panel
wait_for 20 '! pgrep -u "$UT" -x xfce4-panel >/dev/null && ! pgrep -u "$UT" -f "xfce4/panel/wrapper.*libgenmon" >/dev/null'
rc="$UT_HOME/.config/xfce4/panel"
assert_contains "the weather item keeps its command after the panel exits" "$(cat "$rc/genmon-7.rc")" "panel-weather.sh"
assert_contains "the clock item keeps its command after the panel exits" "$(cat "$rc/genmon-8.rc")" "panel-extraclock.sh"
as_ut setsid xfce4-panel </dev/null >/dev/null 2>&1 &
wait_for 40 '[[ "$(panel_text)" == *SYD* ]]'
assert_contains "...and the restarted panel shows the clock" "$(panel_text)" "SYD"
assert_contains "...and both items still hold their commands" "$(cat "$rc/genmon-7.rc" "$rc/genmon-8.rc")" "panel-weather.sh"
summarize_and_exit
