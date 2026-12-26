#!/bin/bash
# FUNCTIONAL TEST -- the wayfire adapter's `apply --background` changes [background]'s image line
# and no other section's.
#
# testlib unsets WAYLAND_DISPLAY, so no wf-background is restarted: the file is what is checked.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_wayfire_background:"

export HOME="$SCRATCH/home"
mkdir -p "$HOME/.config"
use_support
export WFSHELL_INI="$HOME/.config/wf-shell.ini"
# show <ini lines...>: that file, then a new background set on it.
show() {
  printf '%s\n' "$@" > "$WFSHELL_INI"
  "$SUPPORT/adapter" apply --background /new.png >/dev/null 2>&1
}
ini() { cat "$WFSHELL_INI"; }

assert_success "the image line is replaced" -- show '[other]' 'image = /mine.png' '[background]' 'image = /old.png' 'fill_mode = stretch'
assert_eq "...leaving other sections and settings" "$(ini)" \
  "$(printf '%s\n' '[other]' 'image = /mine.png' '[background]' 'image = /new.png' 'fill_mode = stretch')"

show '[background]' 'fill_mode = stretch' '[other]' 'image = /mine.png'
assert_eq "a [background] with no image line gets one" "$(ini)" \
  "$(printf '%s\n' '[background]' 'image = /new.png' 'fill_mode = stretch' '[other]' 'image = /mine.png')"

show '[panel]' 'image = /mine.png'
assert_eq "a file with no [background] gets the section" "$(ini)" \
  "$(printf '%s\n' '[panel]' 'image = /mine.png' '' '[background]' 'image = /new.png')"

rm "$WFSHELL_INI"
assert_success "a missing file is created" -- "$SUPPORT/adapter" apply --background /new.png
assert_contains "...with the image" "$(ini)" "image = /new.png"
assert_contains "outside a session it says when the picture shows" \
  "$("$SUPPORT/adapter" apply --background /new.png)" "the picture is saved -- it shows the next time this desktop starts"

printf '%s\n' '[background]' 'image = /old.png' > "$WFSHELL_INI"
before="$(ini)"
assert_failure "a write that fails is reported" -- bash -c 'ulimit -f 0; "$1" apply --background /new.png' _ "$SUPPORT/adapter"
assert_eq "...keeping the file" "$(ini)" "$before"
assert_eq "...and leaving no temporary file" "$(ls "$WFSHELL_INI"*)" "$WFSHELL_INI"

summarize_and_exit
