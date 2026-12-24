#!/bin/bash
# FUNCTIONAL TEST -- each desktop's adapter starts its own compositor with its own WLR_* settings
# (switch-desktop.sh no longer sets them), and names the compositor process it starts.
# `stdbuf` is a stub that records what it was asked to run and the environment it got.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_adapter_session:"

DESKTOPS="$(cd ../.. && pwd)/desktops"
mkdir -p "$SCRATCH/bin" "$SCRATCH/home"
cat > "$SCRATCH/bin/stdbuf" <<'STUB'
#!/bin/bash
echo "run: $*"
echo "WLR_BACKENDS=$WLR_BACKENDS WLR_RENDERER=$WLR_RENDERER WLR_NO_HARDWARE_CURSORS=$WLR_NO_HARDWARE_CURSORS WLR_DRM_NO_ATOMIC=$WLR_DRM_NO_ATOMIC"
STUB
chmod +x "$SCRATCH/bin/stdbuf"

for desk in wayfire labwc; do
  out="$(PATH="$SCRATCH/bin:$PATH" HOME="$SCRATCH/home" WLR_BACKENDS=x11 bash "$DESKTOPS/$desk/adapter" session 2>&1)"
  assert_contains "$desk: the session runs its compositor" "$out" "-eL $desk"
  assert_contains "$desk: it sets the software-rendering environment itself, over a stale one" "$out" \
    "WLR_BACKENDS=drm,libinput WLR_RENDERER=pixman WLR_NO_HARDWARE_CURSORS=1 WLR_DRM_NO_ATOMIC=1"
  assert_eq "$desk: it names its compositor process" "$(bash "$DESKTOPS/$desk/adapter" compositors)" "$desk"
done

summarize_and_exit
