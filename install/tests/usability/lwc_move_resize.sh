#!/bin/bash
# labwc: move a window by its title bar and resize it by its corner, with the pointer.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

probe --width 300 --height 150 || { fail "the test window appears"; summarize_and_exit; exit; }
read -r X Y W H <<<"$(window_geom Probe)"

# the title bar is the 25 pixels above the content
inp drag $((X + 60)) $((Y - 13)) $((X + 160)) $((Y + 67))
wait_for 5 'read -r x y _ <<<"$(window_geom Probe)"; (( x - X >= 90 && x - X <= 110 && y - Y >= 70 && y - Y <= 90 ))' || fail "the window did not settle after the move"
read -r X2 Y2 W2 H2 <<<"$(window_geom Probe)"
assert_near "dragging the title bar moves it right" "$((X2 - X))" 100 10
assert_near "...and down" "$((Y2 - Y))" 80 10
assert_eq "...without changing its size" "${W2}x$H2" "${W}x$H"

# the resize handle: the bottom-right corner, just outside the content
inp drag $((X2 + W2 + 2)) $((Y2 + H2 + 2)) $((X2 + W2 + 102)) $((Y2 + H2 + 62))
wait_for 5 'read -r _ _ w h <<<"$(window_geom Probe)"; (( w - W2 >= 90 && w - W2 <= 110 && h - H2 >= 50 && h - H2 <= 70 ))' || fail "the window did not settle after the resize"
read -r X3 Y3 W3 H3 <<<"$(window_geom Probe)"
assert_near "dragging the corner makes it wider" "$((W3 - W2))" 100 10
assert_near "...and taller" "$((H3 - H2))" 60 10
shot move-resize
summarize_and_exit
