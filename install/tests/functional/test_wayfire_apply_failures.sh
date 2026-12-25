#!/bin/bash
# FUNCTIONAL TEST -- the wayfire adapter's `apply` exits non-zero when it cannot write one of
# wayfire's files, and still writes the other one.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_wayfire_apply_failures:"

export HOME="$SCRATCH/home"
mkdir -p "$HOME/.config"
use_support

export WAYFIRE_INI="$HOME/.config/wayfire.ini" WFSHELL_INI="$HOME/.config/wf-shell.ini"
printf '[autostart]\n' > "$WAYFIRE_INI"
# A directory can't be edited, even by root (the container runs the tests as root).
mkdir "$SCRATCH/dir"

apply() { env WANT_TERMINAL=y WEATHER_CMD= CLOCK_CMD="$1" "${@:2}" "$SUPPORT/adapter" apply; }

assert_success "nothing to add and no wf-shell.ini is not a failure" -- apply ""

printf '[panel]\n' > "$WFSHELL_INI"
assert_failure "an unwritable wayfire.ini fails the apply" -- apply /x/clock WAYFIRE_INI="$SCRATCH/dir"
assert_contains "...and the panel's file is still written" "$(cat "$WFSHELL_INI")" "/x/clock"

sed -i '/^term1 = /d' "$WAYFIRE_INI"
assert_failure "an unwritable wf-shell.ini fails the apply" -- apply "" WFSHELL_INI="$SCRATCH/dir"
assert_contains "...and the startup terminal is still written" "$(cat "$WAYFIRE_INI")" "term1 = "
assert_failure "a block that cannot be appended fails the apply" -- apply /x/clock WFSHELL_INI="$SCRATCH/none/wf-shell.ini"

# The terminal's log directory cannot be made.
rm -rf "$HOME/.cache"; : > "$HOME/.cache"
assert_failure "a startup terminal that cannot be set up fails the apply" -- apply ""

summarize_and_exit
