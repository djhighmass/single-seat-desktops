#!/bin/bash
# Runs as root inside the container: installs the desktop for the session
# account, then runs each usability test file against it.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source lib.sh
session_start || { echo "session did not start" >&2; exit 1; }
rc=0
files=("$@")
if [ $# -eq 0 ]; then
  files=(test_*.sh)
  # labwc: the tests that work as they are, then its own window tests, startup last
  [ "$DESK" = wayfire ] || files=(test_panel.sh lwc_*.sh test_ps_background.sh test_volume.sh test_zy_updater.sh test_zz_startup.sh)
fi
for f in "${files[@]}"; do bash "$f" || rc=1; done
# Keep the screenshots if a directory was given (the desktop user writes them to a folder of its own).
[ -d /shots-out ] && cp "$SHOTS"/*.png /shots-out/ 2>/dev/null
exit $rc
