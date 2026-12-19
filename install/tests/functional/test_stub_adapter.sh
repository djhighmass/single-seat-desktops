#!/bin/bash
# FUNCTIONAL TEST -- the shared scripts (desktop-customize.sh, set-background.sh) talk to the
# installed desktop only through `adapter apply ...`. A stub adapter records each call; no
# real desktop is involved.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_stub_adapter:"

FILES="$(cd ../.. && pwd)/files"
export HOME="$SCRATCH/home"
mkdir -p "$HOME/.config" "$SCRATCH/bin"
use_support
# The stub replaces the desktop's adapter: it logs its arguments and the choices in its environment.
LOG="$SCRATCH/adapter.log"; export LOG
cat > "$SUPPORT/adapter" <<'STUB'
#!/bin/bash
echo "$* | terminal=${WANT_TERMINAL:-} weather=${WEATHER_CMD:-} clock=${CLOCK_CMD:-}" >> "$LOG"
[ "${1:-} ${2:-}" = "apply --detect" ] && echo n
exit 0
STUB
chmod 755 "$SUPPORT/adapter"
export PATH="$SCRATCH/bin:$PATH"
printf '#!/bin/sh\nexit 0\n' > "$SCRATCH/bin/systemctl"; chmod +x "$SCRATCH/bin/systemctl"

printf 'WANT_TERMINAL=y\nWANT_WEATHER=n\nWANT_CLOCK=n\n' > "$HOME/.config/desktop-settings.conf"
assert_success "desktop-customize.sh --apply works against a stub adapter" -- bash "$FILES/desktop-customize.sh" --apply
log="$(cat "$LOG")"
assert_contains "it asks the adapter whether the account is ready" "$log" "apply --ready |"
assert_contains "it hands the choices to the adapter's apply" "$log" "apply | terminal=y weather= clock="

: > "$LOG"
printf 'fake image' > "$SCRATCH/pic.png"
assert_success "set-background.sh --file works against a stub adapter" -- bash "$FILES/set-background.sh" --file "$SCRATCH/pic.png"
assert_contains "it asks the adapter to show the saved picture" "$(cat "$LOG")" "apply --background $HOME/.config/background.png |"

summarize_and_exit
