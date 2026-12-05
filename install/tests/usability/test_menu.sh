#!/bin/bash
# The app menu and its launchers; Terminator takes typed commands.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

click 30 25
wait_for 10 'shot menu; tesseract "$SHOTS/menu.png" - --psm 6 2>/dev/null | grep -q Terminator'
menu="$(tesseract "$SHOTS/menu.png" - --psm 6 2>/dev/null)"
for entry in "Change Bac" "Customize" "Terminator"; do
  assert_contains "the menu lists $entry" "$menu" "$entry"
done

click 453 175   # Terminator
wait_for 15 'window_geom terminator >/dev/null'
assert_eq "its launcher opens Terminator" "$(window_count terminator)" "1"
read -r X Y W H <<<"$(window_geom terminator)"
click $((X + W/2)) $((Y + H/2))
inp type "echo typed-in-terminal > $SCRATCH/out.txt"; inp key Return
wait_for 5 'test -s "$SCRATCH/out.txt"'
assert_eq "a command typed into it runs" "$(cat "$SCRATCH/out.txt" 2>/dev/null)" "typed-in-terminal"
shot terminator
title_button terminator close
# (Its close warning comes from apps/defaults.sh, which this session has not run.)
wait_for 5 'test -z "$(window_geom terminator)"'
assert_eq "its close button closes it" "$(window_count terminator)" "0"
summarize_and_exit
