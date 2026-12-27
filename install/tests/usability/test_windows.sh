#!/bin/bash
# Windows: open, minimize and restore, maximize and restore, close, type.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

probe --entry --text=type --width=300 >"$SCRATCH/entry.txt"
assert_eq "a window opens with a title bar" "$(window_count Probe)" "1"
read -r X Y W H <<<"$(window_geom Probe)"

title_button Probe min
wait_for 5 'test "$(field Probe minimized)" = True'
assert_eq "the minimize button minimizes it" "$(field Probe minimized)" "True"
click_text '^Probe' "$PANEL"   # its entry on the panel
wait_for 5 'test "$(field Probe minimized)" = False'
assert_eq "its panel entry restores it" "$(field Probe minimized)" "False"

read -r X Y W H <<<"$(window_geom Probe)"
title_button Probe max
wait_for 5 'test "$(field Probe maximized)" = True'
assert_eq "the maximize button maximizes it" "$(field Probe maximized)" "True"
assert_eq "...to the full width of the screen" "$(field Probe w)" "1280"
title_button Probe max
wait_for 5 'test "$(field Probe maximized)" = False'
assert_eq "pressing it again un-maximizes it" "$(field Probe maximized)" "False"
# Each maximize and restore grows the window by the title bar and border (20 x 50).
read -r _ _ W2 H2 <<<"$(window_geom Probe)"
known_problem "...to the size it had before" "${W2}x$H2" "${W}x$H"

# typing: click into the entry, type, press the OK default with Enter
settled Probe
read -r X Y W H <<<"$(window_geom Probe)"
shot typing-before
click $((X + W/2)) $((Y + 55))
sleep 1
inp type "hello world"
shot typing
inp key Return
wait_for 5 'test -s "$SCRATCH/entry.txt"'
assert_eq "typed text reaches the window" "$(cat "$SCRATCH/entry.txt")" "hello world"

# Stop here if the typing window stays open, or the next one does not open: the close test
# would otherwise close the old window and pass.
stop() { fail "$1"; summarize_and_exit; exit; }
wait_for 5 'test "$(window_count Probe)" = 0' || stop "the typing window closed"
probe --text=close --button=OK:0 >/dev/null || stop "the second window opened"
assert_eq "the second window opens" "$(window_count Probe)" "1"
title_button Probe close
wait_for 5 'test -z "$(window_geom Probe)"'
assert_eq "the close button closes it" "$(window_count Probe)" "0"
shot windows
summarize_and_exit
