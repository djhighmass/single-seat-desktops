#!/bin/bash
# FUNCTIONAL TEST -- the wayfire adapter's session script starts wayfire with the
# full-repaint flag. The script execs the compositor, so this checks its text and
# syntax; the real launch is covered by disruptive/test_switch_desktop.sh.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_wayfire_full_repaint:"

SESSION="$(cd ../.. && pwd)/desktops/wayfire/session"
body="$(cat "$SESSION")"

assert_success "the session script parses" bash -n "$SESSION"
assert_contains "it starts wayfire with -R (full repaint)" "$body" "exec stdbuf -oL -eL wayfire -R"

summarize_and_exit
