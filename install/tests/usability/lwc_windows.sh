#!/bin/bash
# labwc windows: open, minimize and restore, maximize and restore, close.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

probe --width 300 --height 150 || { fail "the test window appears"; summarize_and_exit; exit; }
assert_eq "a window opens with a title bar" "$(window_count Probe)" "1"
read -r X Y W H <<<"$(window_geom Probe)"

title_button Probe min
wait_for 5 'test "$(field Probe minimized)" = True'
assert_eq "the minimize button minimizes it" "$(field Probe minimized)" "True"
click_text '^Probe' "$PANEL"   # its entry on the panel
wait_for 5 'test "$(field Probe minimized)" = False'
assert_eq "its panel entry restores it" "$(field Probe minimized)" "False"

title_button Probe max
wait_for 5 'test "$(field Probe maximized)" = True'
sleep 1   # labwc ignores a click that comes straight after the change
assert_eq "the maximize button maximizes it" "$(field Probe maximized)" "True"
assert_eq "...to the full width of the screen" "$(field Probe w)" "1280"
# (the screen is 1280x720 and the panel is at the top)
assert_eq "...and down to the bottom of it" "$(( $(field Probe y) + $(field Probe h) ))" "720"
title_button Probe max
wait_for 5 'test "$(field Probe maximized)" = False'
assert_eq "pressing it again un-maximizes it" "$(field Probe maximized)" "False"
read -r _ _ W2 H2 <<<"$(window_geom Probe)"
assert_eq "...to the size it had before" "${W2}x$H2" "${W}x$H"

title_button Probe close
wait_for 5 'test "$(window_count Probe)" = 0'
assert_eq "the close button closes it" "$(window_count Probe)" "0"
shot windows
summarize_and_exit
