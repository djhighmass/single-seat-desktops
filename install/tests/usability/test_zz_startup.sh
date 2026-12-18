#!/bin/bash
# Last, because it restarts the desktop. The startup terminal: chosen in the settings, applied, and there after the desktop restarts.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

assert_eq "no terminal is open before the choice" "$(window_count terminator)" "0"
as_ut bash -c 'cat > ~/.config/desktop-settings.conf' <<'CONF'
WANT_TERMINAL=y
WANT_WEATHER=n
WANT_CLOCK=n
CLOCK_SPEC=''
CONF
as_ut /usr/local/bin/desktop-customize.sh --apply >/dev/null 2>&1
desktop_stop
desktop_start || { fail "the desktop did not restart"; summarize_and_exit; exit; }
wait_for 20 'window_geom terminator >/dev/null'
assert_eq "a terminal is started by itself after the restart (its process; labwc has no window list)" "$(window_count terminator)" "1"
shot startup
summarize_and_exit
