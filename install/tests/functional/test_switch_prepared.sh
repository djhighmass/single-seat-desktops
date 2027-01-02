#!/bin/bash
# FUNCTIONAL TEST -- switch-desktop.sh refuses an account the installer has not prepared for the
# desktop, before it stops anything, and points the desktop at its own sound server.
# `sudo`, `systemctl` and `pactl` are stubs that only record what they were
# asked (every step that would touch a session goes through them), so nothing is switched; the
# script's files go to the scratch folder, not /tmp.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_switch_prepared:"

INSTALL="$(cd ../.. && pwd)"
ME="$(id -un)"
mkdir -p "$SCRATCH/bin" "$SCRATCH/home"
cat > "$SCRATCH/bin/sudo" <<STUB
#!/bin/bash
echo "sudo \$*" >> "$SCRATCH/calls"
case "\$*" in
  *"apply --ready") exec env HOME="$SCRATCH/home" "\${@: -3}" ;;
  *is-active*) exit 1 ;;
esac
STUB
# Each systemctl call is recorded with whether weston could start then, by the drop-in's own test.
condition="$(sed -n 's/^ExecCondition=//p' "$INSTALL/files/weston-switch-lock.conf")"
cat > "$SCRATCH/bin/systemctl" <<STUB
#!/bin/bash
echo "systemctl \$* weston=\$(${condition//%t/$SCRATCH} && echo startable || echo locked)" >> "$SCRATCH/calls"
case "\$*" in *is-active*) exit 1 ;; esac
STUB
cat > "$SCRATCH/bin/pactl" <<STUB
#!/bin/bash
echo "pactl \$*" >> "$SCRATCH/calls"
[ ! -e "$SCRATCH/no-sound-server" ]
STUB
chmod +x "$SCRATCH/bin/sudo" "$SCRATCH/bin/systemctl" "$SCRATCH/bin/pactl"

switch() { : > "$SCRATCH/calls"; PATH="$SCRATCH/bin:$PATH" ADAPTER="$INSTALL/desktops/$1/adapter" SWITCH_TMP="$SCRATCH" XDG_RUNTIME_DIR="$SCRATCH" timeout 60 bash "$INSTALL/files/switch-desktop.sh" "$ME" 2>&1; }
stopped() { grep -c ' stop ' "$SCRATCH/calls"; }

for desk in labwc wayfire; do
  out="$(switch "$desk")"; status=$?
  assert_eq "$desk: an unprepared account is refused" "$status" "1"
  assert_contains "$desk: ...saying what to run" "$out" "run the core installer for this account first"
  assert_eq "$desk: ...before anything is stopped" "$(stopped)" "0"
done

mkdir -p "$SCRATCH/home/.config/labwc"
: > "$SCRATCH/home/.config/labwc/autostart"
switch labwc >/dev/null
calls="$(cat "$SCRATCH/calls")"
assert_contains "a prepared account is switched to" "$calls" "systemd-run"
assert_contains "while it has the display weston can't be started" "$calls" \
  "stop weston.socket weston.service weston=locked"
assert_contains "...and it can once the switch rolls back" "$calls" \
  "start weston.socket weston.service weston=startable"
assert_contains "the sound server is shared" "$calls" "load-module module-native-protocol-unix socket=$SCRATCH/"
assert_contains "...and the desktop is pointed at it" "$calls" "PULSE_SERVER=unix:$SCRATCH/"

: > "$SCRATCH/no-sound-server"
switch labwc >/dev/null
calls="$(cat "$SCRATCH/calls")"
assert_contains "without a sound server the switch still happens" "$calls" "systemd-run"
assert_contains "...saying there is no sound" "$(cat "$SCRATCH"/switch-desktop-*.log)" "no sound"
assert_not_contains "...and the desktop is not pointed anywhere" "$calls" "PULSE_SERVER"

summarize_and_exit
