#!/bin/bash
# labwc: the app menu (searchable) and its launchers; Terminator takes typed commands.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

# The menu is opened once; each search clears the field and types again (opening it a second time
# after Escape does not work reliably).
inp move 640 400; sleep 1   # the button takes a click only after the pointer has come in from outside
click 14 15
wait_for 10 'shot menu; [[ "$(tesseract "$SHOTS/menu.png" - --psm 6 2>/dev/null)" == *Favorites* ]]' || { fail "the menu opens"; summarize_and_exit; }
sleep 1

# menu_search <text> <name> <description>: type a search, and wait for the entry's name or
# description in the result list (read by OCR, which garbles a name now and then).
menu_search() {
  local want_name="$2" want_desc="$3"   # wait_for evaluates its text with its own $1..$3
  inp key ctrl+a; inp type "$1"
  wait_for 10 'shot menu; menu="$(tesseract "$SHOTS/menu.png" - --psm 6 2>/dev/null)"; [[ $menu == *"$want_name"* || $menu == *"$want_desc"* ]]'
}

for entry in "Change|Change Bac|wallpaper" "Customize|Customize Desktop|Startup terminal"; do
  IFS='|' read -r query name desc <<<"$entry"
  if menu_search "$query" "$name" "$desc"; then pass "the menu lists $name"; else fail "the menu lists $name (read: $menu)"; fi
done

if menu_search Termi Terminator "Multiple terminals"; then pass "the menu lists Terminator"; else fail "the menu lists Terminator (read: $menu)"; fi
inp key Return   # the first result, Terminator
wait_for 15 'test "$(window_count terminator)" = 1'
assert_eq "its launcher starts Terminator" "$(window_count terminator)" "1"
# The terminal takes input only once it is up: type again until the command has run.
for _ in 1 2 3 4; do
  inp type "echo typed-in-terminal > $SCRATCH/out.txt"; inp key Return
  wait_for 4 'test -s "$SCRATCH/out.txt"' && break
done
assert_eq "its window is up: a command typed into it runs" "$(cat "$SCRATCH/out.txt" 2>/dev/null)" "typed-in-terminal"
shot terminator
inp key alt+F4   # labwc's own close key
# (Its close warning comes from apps/defaults.sh, which this session has not run.)
wait_for 5 'test "$(window_count terminator)" = 0'
assert_eq "closing the window ends it" "$(window_count terminator)" "0"
summarize_and_exit
