#!/bin/bash
# FUNCTIONAL TEST -- re-applies desktop-customize.sh several times in a
# row with different choices, checking the *real* resulting wf-shell.ini
# after each pass: exactly one managed block, containing exactly what the
# current settings call for and nothing left over from a previous one.
#
# No -e: assert_* tallies each result and lets the later passes still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_customize_idempotent_block:"

export HOME="$SCRATCH"
mkdir -p "$HOME/.config"
cp ../../desktops/wayfire/wayfire.ini.tmpl "$HOME/.config/wayfire.ini"
echo "[panel]" > "$HOME/.config/wf-shell.ini"
use_support

count_markers() {
  grep -c '^# --- wayfire-customize: begin managed block' "$HOME/.config/wf-shell.ini"
}

# apply_with <y|n: an extra clock> [more saved lines]
apply_with() {
  printf '%s\n' WANT_TERMINAL=n WANT_WEATHER=n "WANT_CLOCK=$1" "CLOCK_SPEC='LON:Europe/London'" "${@:2}" \
    > "$HOME/.config/desktop-settings.conf"
  bash ../../files/desktop-customize.sh --apply >/dev/null 2>&1
}

apply_with y
assert_eq "exactly one managed block after adding a clock" "$(count_markers)" "1"
assert_contains "...holding the clock" "$(cat "$HOME/.config/wf-shell.ini")" "command_output_extraclock"

apply_with n
assert_eq "no block once it is turned off again" "$(count_markers)" "0"
assert_not_contains "the clock lines are actually gone, not just an empty block" \
  "$(cat "$HOME/.config/wf-shell.ini")" "extraclock"

apply_with y
apply_with y
assert_eq "re-applying the same settings twice doesn't duplicate the block" "$(count_markers)" "1"

# A saved file from when there was a Synaptic button still applies; no button.
apply_with y WANT_SYNAPTIC=y
assert_eq "an older file with a Synaptic choice still applies" "$(count_markers)" "1"
assert_not_contains "...adding no button" "$(cat "$HOME/.config/wf-shell.ini")" "synaptic"

# The section a line of wf-shell.ini is in.
section_of() { awk -v want="$1" '/^\[/ { s = $0 } index($0, want) == 1 { print s }' "$HOME/.config/wf-shell.ini"; }

printf '[panel]\n\n[background]\nimage = /x.png\n' > "$HOME/.config/wf-shell.ini"
apply_with y
assert_eq "with a background picked, the clock is still under [panel]" "$(section_of command_output_extraclock)" "[panel]"
assert_eq "...and the picture stays under [background]" "$(section_of image)" "[background]"

# A block an earlier version left at the end of the file moves.
printf '%s\n' '[panel]' '[background]' 'image = /x.png' '# --- wayfire-customize: begin managed block (do not edit by hand) ---' \
  'command_output_extraclock = /old' '# --- wayfire-customize: end managed block ---' > "$HOME/.config/wf-shell.ini"
apply_with y
assert_eq "a misplaced block moves under [panel]" "$(section_of command_output_extraclock)" "[panel]"
assert_eq "...leaving one block" "$(count_markers)" "1"

summarize_and_exit
