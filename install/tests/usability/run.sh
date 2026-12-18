#!/bin/bash
# run.sh -- usability tests: a real wayfire desktop, set up by the real
# installer, driven with the pointer and keyboard in a container (headless,
# so it needs no display; a render node is passed through).
#
#   ./run.sh [test_file...]     (default: every test_*.sh here)
#   SHOTS_DIR=/some/dir ./run.sh ...   keep the screenshots there
#   DESK=labwc ./run.sh                the same for labwc (default: wayfire)
#
# No -e: the container run's exit status is the result we want to report.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
IMAGE=single-seat-desktops-dev
# shellcheck source=../../../dev/runtime.sh
source "$REPO/dev/runtime.sh"
pick_runtime || exit 2
[ -e /dev/dri/card1 ] || [ -e /dev/dri/card0 ] || { echo "no /dev/dri render device here -- SKIPPED, no usability tests ran"; exit 0; }
build_image "$IMAGE" "$REPO" || exit 2   # layers are cached, so this is quick when nothing changed
shots=(); [ -n "${SHOTS_DIR:-}" ] && { mkdir -p "$SHOTS_DIR"; shots=(-v "$(cd "$SHOTS_DIR" && pwd):/shots-out:z"); }
exec "${RT[@]}" run --rm -e "DESK=${DESK:-wayfire}" --device /dev/dri -v "$REPO:/repo:ro,z" -w /repo/install/tests/usability \
  "${shots[@]}" "$IMAGE" bash /repo/install/tests/usability/in-container.sh "$@"
