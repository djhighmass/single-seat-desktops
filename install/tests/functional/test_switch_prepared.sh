#!/bin/bash
# FUNCTIONAL TEST -- switch-desktop.sh refuses an account the installer has not prepared for the
# desktop, before it stops anything. `sudo` and `systemctl` are stubs that only record what they were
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
cat > "$SCRATCH/bin/systemctl" <<STUB
#!/bin/bash
echo "systemctl \$*" >> "$SCRATCH/calls"
case "\$*" in *is-active*) exit 1 ;; esac
STUB
chmod +x "$SCRATCH/bin/sudo" "$SCRATCH/bin/systemctl"

switch() { : > "$SCRATCH/calls"; PATH="$SCRATCH/bin:$PATH" ADAPTER="$INSTALL/desktops/$1/adapter" SWITCH_TMP="$SCRATCH" timeout 60 bash "$INSTALL/files/switch-desktop.sh" "$ME" 2>&1; }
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
assert_contains "a prepared account is switched to" "$(cat "$SCRATCH/calls")" "systemd-run"

summarize_and_exit
