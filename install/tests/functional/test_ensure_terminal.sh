#!/bin/bash
# FUNCTIONAL TEST -- the installer's terminal step (ensure_terminal, in
# lib/common.sh): Terminator is added only when no x-terminal-emulator is
# registered. The real function runs with a PATH holding only what the case
# provides, and a pkg_ensure that records instead of installing.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh || exit 1

echo "test_ensure_terminal:"

mkdir -p "$SCRATCH/none" "$SCRATCH/has"
printf '#!/bin/sh\n' > "$SCRATCH/has/x-terminal-emulator"
chmod +x "$SCRATCH/has/x-terminal-emulator"

# asked_for <PATH>: what ensure_terminal asked to have installed
asked_for() {
  : > "$SCRATCH/asked"
  ( source ../../lib/common.sh
    pkg_ensure() { echo "$*" >> "$SCRATCH/asked"; }
    PATH="$1"; ensure_terminal ) >/dev/null
  cat "$SCRATCH/asked"
}

assert_eq "with no registered terminal, Terminator is added" "$(asked_for "$SCRATCH/none")" "terminator"
assert_eq "with one registered, nothing is" "$(asked_for "$SCRATCH/has")" ""
ln -s "$SCRATCH/missing" "$SCRATCH/none/x-terminal-emulator"
assert_eq "a registration pointing at nothing counts as none" "$(asked_for "$SCRATCH/none")" "terminator"

summarize_and_exit
