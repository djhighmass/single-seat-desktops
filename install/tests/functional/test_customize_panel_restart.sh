#!/bin/bash
# FUNCTIONAL TEST (no sudo) -- applying a customization restarts the panel and
# leaves exactly one, whether or not wf-shell-supervisor.sh is looking after it, and
# fails if no new panel stays up.
# Runs the real desktop-customize.sh and supervisor with a stand-in wf-panel.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_customize_panel_restart:"

# The script under test kills every wf-panel it can: never next to a real one.
if pgrep -x wf-panel >/dev/null; then
  echo "  skip - a wf-panel is already running here"
  exit 0
fi

FILES="$(cd ../../files && pwd)"
BIN="$SCRATCH/bin"
export HOME="$SCRATCH"
mkdir -p "$BIN" "$HOME/.config"
cp "$FILES/../desktops/wayfire/wayfire.ini.tmpl" "$HOME/.config/wayfire.ini"
echo "[panel]" > "$HOME/.config/wf-shell.ini"
use_support
printf '%s\n' WANT_TERMINAL=n WANT_WEATHER=n WANT_CLOCK=n > "$HOME/.config/desktop-settings.conf"

# Loops rather than exec'ing sleep, so its process name stays wf-panel.
cat > "$BIN/wf-panel" <<EOF
#!/bin/bash
echo start >> "$SCRATCH/panel.starts"
[ ! -e "$SCRATCH/broken" ] || exit 1
[ ! -e "$SCRATCH/once" ] || { rm "$SCRATCH/once"; sleep 0.5; exit 1; }
while :; do sleep 0.1; done
EOF
chmod +x "$BIN/wf-panel"

starts() { wc -l < "$SCRATCH/panel.starts" | tr -d ' '; }
running() { pgrep -cx wf-panel; }
wait_for_starts() {
  for _ in $(seq 1 50); do [ -f "$SCRATCH/panel.starts" ] && [ "$(starts)" -ge "$1" ] && break; sleep 0.1; done
  sleep 1   # time for an unwanted second panel to show up
}
apply() {
  PATH="$BIN:$PATH" WAYLAND_DISPLAY=wayland-test timeout 20 \
    bash "$FILES/desktop-customize.sh" --apply </dev/null
}

sup="" compositor=""
trap 'kill $sup $compositor 2>/dev/null; pkill -x wf-panel; rm -rf "$SCRATCH"' EXIT

# --- supervised, as on a real desktop --------------------------------

sleep 60 & compositor=$!
LOG="$SCRATCH/supervisor.log" PANEL_CMD="$BIN/wf-panel" BACKGROUND_CMD="sleep 60" \
  FIX_OUTPUT_CMD=true ENV_PUBLISH_CMD=true PORTAL_RESET_CMD=true \
  COMPOSITOR_PID="$compositor" RESTART_DELAY=0.1 bash "$FILES/../desktops/wayfire/wf-shell-supervisor.sh" &
sup=$!
wait_for_starts 1
first="$(pgrep -x wf-panel)"
apply >/dev/null 2>&1
wait_for_starts 2
assert_eq "under the supervisor, one panel is running afterwards" "$(running)" "1"
assert_eq "...restarted once" "$(starts)" "2"
assert_eq "...as a new process" "$([ "$(pgrep -x wf-panel)" != "$first" ] && echo new)" "new"

# A replacement that exits, and then another from the supervisor that stays.
: > "$SCRATCH/once"
assert_success "a second replacement that stays counts" -- apply

kill "$sup" "$compositor" 2>/dev/null
wait "$sup" 2>/dev/null
sup="" compositor=""
pkill -x wf-panel
sleep 0.5

# --- not supervised: the script has to start the new one itself ------

: > "$SCRATCH/panel.starts"
"$BIN/wf-panel" >/dev/null 2>&1 &
wait_for_starts 1
apply >/dev/null 2>&1
wait_for_starts 2
assert_eq "without a supervisor, one panel is running afterwards" "$(running)" "1"
assert_eq "...restarted once" "$(starts)" "2"

# --- a new panel that exits at once ----------------------------------

: > "$SCRATCH/broken"
out="$(apply 2>&1)"; status=$?
assert_eq "a panel that does not come back fails the apply" "$status" "1"
assert_contains "...saying so" "$out" "the panel did not come back"

summarize_and_exit
