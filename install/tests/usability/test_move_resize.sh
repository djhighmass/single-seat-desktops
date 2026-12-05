#!/bin/bash
# Move a window by its title bar and resize it by its corner, with the pointer.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

as_ut yad --title=Probe --text=drag --button=OK:0 --width=300 --height=150 >/dev/null 2>&1 &
wait_for 10 'window_geom Probe >/dev/null'
read -r X Y W H <<<"$(window_geom Probe)"

inp drag $((X + 60)) $((Y + 15)) $((X + 160)) $((Y + 95))
settled Probe
read -r X2 Y2 W2 H2 <<<"$(window_geom Probe)"
assert_near "dragging the title bar moves it right" "$((X2 - X))" 100 10
assert_near "...and down" "$((Y2 - Y))" 80 10
assert_eq "...without changing its size" "${W2}x$H2" "${W}x$H"

# the resize handle: the bottom-right corner, just inside the border
inp drag $((X2 + W2 - 3)) $((Y2 + H2 - 3)) $((X2 + W2 + 97)) $((Y2 + H2 + 57))
settled Probe
read -r X3 Y3 W3 H3 <<<"$(window_geom Probe)"
assert_near "dragging the corner makes it wider" "$((W3 - W2))" 100 10
assert_near "...and taller" "$((H3 - H2))" 60 10
shot move-resize
summarize_and_exit
