#!/bin/bash
# labwc: the app menu (searchable) and its launchers; Terminator takes typed commands.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

# menu_search <text> <name> <description>: open the menu on its own, type a search, and wait for the
# entry's name or description in the result list (read by OCR, which garbles a name now and then).
menu_search() {
  inp move 640 400; sleep 1   # the button takes a click only after the pointer has come in from outside
  click 14 15
  wait_for 10 'shot menu; [[ "$(tesseract "$SHOTS/menu.png" - --psm 6 2>/dev/null)" == *Favorites* ]]'
  sleep 1
  inp type "$1"
  wait_for 10 'shot menu; menu="$(tesseract "$SHOTS/menu.png" - --psm 6 2>/dev/null)"; [[ $menu == *"$2"* || $menu == *"$3"* ]]'
}

for entry in "Change|Change Bac|wallpaper" "Customize|Customize Desktop|Startup terminal"; do
  IFS='|' read -r query name desc <<<"$entry"
  if menu_search "$query" "$name" "$desc"; then pass "the menu lists $name"; else fail "the menu lists $name (read: $menu)"; fi
  inp key Escape; sleep 1
done

if menu_search Termi Terminator "Multiple terminals"; then pass "the menu lists Terminator"; else fail "the menu lists Terminator (read: $menu)"; fi
inp key Return   # the first result, Terminator
wait_for 15 'test "$(window_count terminator)" = 1'
assert_eq "its launcher opens Terminator" "$(window_count terminator)" "1"
sleep 2
inp type "echo typed-in-terminal > $SCRATCH/out.txt"; inp key Return
wait_for 5 'test -s "$SCRATCH/out.txt"'
assert_eq "a command typed into it runs" "$(cat "$SCRATCH/out.txt" 2>/dev/null)" "typed-in-terminal"
shot terminator
inp key alt+F4   # labwc's own close key
# (Its close warning comes from apps/defaults.sh, which this session has not run.)
wait_for 5 'test "$(window_count terminator)" = 0'
assert_eq "closing it closes it" "$(window_count terminator)" "0"
summarize_and_exit
