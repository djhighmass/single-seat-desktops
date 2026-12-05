#!/bin/bash
# FUNCTIONAL TEST (needs sudo; creates and deletes a disposable account).
# Runs the real ensure_core_wayfire_ini() as root against an older
# installer's wayfire.ini (plus a term1 line): settings added, nothing
# else changed, still user-owned, second run a no-op, and the result
# loads in a real headless wayfire.
#
# No -e: assertions record failures and keep going.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

INSTALL_DIR="$(cd ../.. && pwd)"

if [ "$(id -u)" -ne 0 ] && ! sudo -n true 2>/dev/null; then
  echo "test_wayfire_ini_migration: skipped (needs passwordless sudo)"
  exit 0
fi

echo "test_wayfire_ini_migration:"

TESTUSER="wftest-ini-$$"
cleanup() { sudo -n userdel -r "$TESTUSER" >/dev/null 2>&1; }
trap 'cleanup; rm -rf "$SCRATCH"' EXIT
sudo -n useradd -m -U "$TESTUSER"
H="$(getent passwd "$TESTUSER" | cut -d: -f6)"
INI="$H/.config/wayfire.ini"

# An earlier installer's output: no foreign-toplevel, no shell supervisor.
TERM1='term1 = sh -c "sleep 5; foot"'
sudo -n -u "$TESTUSER" mkdir -p "$H/.config"
{
  echo "[core]"
  echo "plugins = autostart wayfire-shell resize move grid wobbly decoration place"
  echo
  echo "[autostart]"
  echo "$TERM1"
  echo "fix_output = /usr/local/bin/fix-output-mode.sh"
  echo "polkit_agent = lxpolkit"
  echo
  echo "[move]"
  echo "activate = <alt> BTN_LEFT"
} | sudo -n -u "$TESTUSER" tee "$INI" >/dev/null
before="$(sudo -n cat "$INI")"

funcs="$(source "$INSTALL_DIR/lib/common.sh"; declare -f ensure_core_wayfire_ini backup_file write_owned_file log; declare -p CORE_PLUGIN_ADD CORE_SHELL_CMD CORE_DECORATION_MODE CORE_XDG_CMD)"
migrate() { sudo -n bash -c "$funcs"$'\n'"ensure_core_wayfire_ini '$TESTUSER' '$INI'" >/dev/null 2>&1; }

migrate
after="$(sudo -n cat "$INI")"
plugins="$(grep '^plugins' <<< "$after")"
assert_contains "foreign-toplevel is added to the plugins (the panel's window list needs it)" \
  "$plugins" " foreign-toplevel"
assert_eq "the existing plugins are all still there, in order" \
  "${plugins% foreign-toplevel}" "plugins = autostart wayfire-shell resize move grid wobbly decoration place"
assert_contains "wayfire's own one-shot panel/background autostart is turned off" \
  "$after" "autostart_wf_shell = false"
assert_contains "the supervisor is started instead" \
  "$after" "shell = /usr/local/bin/wf-shell-supervisor.sh"
assert_contains "wayfire draws the title bars, right under [core]" \
  "$after" $'[core]\npreferred_decoration_mode = server\nplugins'
assert_contains "wayfire-customize.sh's term1 line survives" "$after" "$TERM1"
assert_contains "standard startup files are run" \
  "$after" "xdg_autostart = dex --autostart --environment wayfire"
assert_not_contains "...and our earlier lxpolkit line is gone, so it isn't started twice" \
  "$after" "polkit_agent"
assert_eq "nothing else in the file changed" \
  "$(grep -vE '^(plugins|autostart_wf_shell|shell|xdg_autostart|preferred_decoration_mode) =' <<< "$after")" \
  "$(grep -vE '^(plugins|polkit_agent) =' <<< "$before")"
assert_eq "the user still owns their wayfire.ini" "$(sudo -n stat -c %U "$INI")" "$TESTUSER"
assert_eq "the previous version was backed up, once" \
  "$(sudo -n bash -c "ls '$INI'.bak-* 2>/dev/null | wc -l" | tr -d ' ')" "1"
assert_eq "the backup holds the previous version" \
  "$(sudo -n bash -c "cat '$INI'.bak-*")" "$before"

sleep 1   # backup names are second-resolution timestamps
migrate
assert_eq "a second run leaves the file byte-identical" "$(sudo -n cat "$INI")" "$after"
assert_eq "a second run makes no further backup" \
  "$(sudo -n bash -c "ls '$INI'.bak-* 2>/dev/null | wc -l" | tr -d ' ')" "1"

RENDER_NODE=/dev/dri/renderD128
if [ -r "$RENDER_NODE" ] && command -v wayfire >/dev/null; then
  # Without the startup-files line: dex would run this machine's own autostart
  # entries.
  sudo -n cat "$INI" | sed '/^xdg_autostart[ =]/d' > "$SCRATCH/migrated.ini"
  # Scratch HOME/runtime/bus: keep the autostarted supervisor away from
  # the real account.
  out="$(timeout 4 env HOME="$SCRATCH" XDG_RUNTIME_DIR="$SCRATCH" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=$SCRATCH/no-bus" \
    WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_RENDER_DRM_DEVICE="$RENDER_NODE" \
    WAYFIRE_CONFIG_FILE="$SCRATCH/migrated.ini" wayfire 2>&1)"
  assert_not_contains "the migrated file loads under a real wayfire without plugin errors" \
    "$out" "Failed to load plugin"
else
  echo "  skip - no readable $RENDER_NODE or wayfire not installed (headless load check)"
fi

# A hand-edited file: indented keys and trailing comments, which wayfire
# accepts.
HAND="$H/.config/hand-edited.ini"
{
  echo "[core]"
  echo "  plugins = autostart wayfire-shell move  # trimmed"
  echo
  echo "[autostart]   # my startup apps"
  echo "  shell = wf-panel"
  echo "polkit_agent = lxpolkit"
} | sudo -n -u "$TESTUSER" tee "$HAND" >/dev/null
sudo -n bash -c "$funcs"$'\n'"ensure_core_wayfire_ini '$TESTUSER' '$HAND'" >/dev/null 2>&1
hand="$(sudo -n cat "$HAND")"
assert_contains "the plugin goes before a trailing comment, not inside it" \
  "$hand" "plugins = autostart wayfire-shell move foreign-toplevel  # trimmed"
assert_eq "a commented [autostart] header is found, not duplicated" \
  "$(grep -c '^\[autostart\]' <<< "$hand")" "1"
assert_not_contains "an indented old shell line is replaced" "$hand" "shell = wf-panel"
assert_contains "the header's comment is kept" "$hand" "[autostart]   # my startup apps"

# Title bars: an explicit choice is kept (and costs no backup); a file with
# no [core] section gets one.
bak_count() { sudo -n bash -c "ls '$1'.bak-* 2>/dev/null | wc -l" | tr -d ' '; }
migrate_file() { sudo -n bash -c "$funcs"$'\n'"ensure_core_wayfire_ini '$TESTUSER' '$1'" >/dev/null 2>&1; }

CSD="$H/.config/explicit-mode.ini"
{
  echo "[core]"
  echo "  preferred_decoration_mode = client  # I like CSD"
  echo "plugins = autostart foreign-toplevel"
  echo
  echo "[autostart]"
  echo "autostart_wf_shell = false"
  echo "shell = /usr/local/bin/wf-shell-supervisor.sh"
  echo "xdg_autostart = dex --autostart --environment wayfire"
  echo "polkit_agent = another-agent"
} | sudo -n -u "$TESTUSER" tee "$CSD" >/dev/null
csd_before="$(sudo -n cat "$CSD")"
migrate_file "$CSD"
assert_eq "an explicit preferred_decoration_mode is left as is" "$(sudo -n cat "$CSD")" "$csd_before"
assert_eq "...and an unchanged file is not backed up" "$(bak_count "$CSD")" "0"

NEW="$H/.config/new-account.ini"
sudo -n -u "$TESTUSER" tee "$NEW" < ../../files/wayfire.ini.tmpl >/dev/null
migrate_file "$NEW"
assert_eq "a new account's file needs no update on a re-run" "$(sudo -n cat "$NEW")" "$(cat ../../files/wayfire.ini.tmpl)"
assert_eq "...so none is backed up" "$(bak_count "$NEW")" "0"

NOCORE="$H/.config/no-core.ini"
printf '[move]\nactivate = <alt> BTN_LEFT\n' | sudo -n -u "$TESTUSER" tee "$NOCORE" >/dev/null
migrate_file "$NOCORE"
assert_contains "a missing [core] section is added with the setting" "$(sudo -n cat "$NOCORE")" \
  $'[core]\npreferred_decoration_mode = server'
assert_eq "...the file stays user-owned" "$(sudo -n stat -c %U "$NOCORE")" "$TESTUSER"

summarize_and_exit
