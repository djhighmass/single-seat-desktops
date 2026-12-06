#!/bin/bash
# Runs as root inside the container: installs the desktop for the session
# account, then runs each usability test file against it.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source lib.sh
session_start || { echo "session did not start" >&2; exit 1; }
rc=0
files=("$@"); [ $# -eq 0 ] && files=(test_*.sh)
for f in "${files[@]}"; do bash "$f" || rc=1; done
# Keep the screenshots if a directory was given (the desktop user writes them to a folder of its own).
[ -d /shots-out ] && cp "$SHOTS"/*.png /shots-out/ 2>/dev/null
exit $rc
