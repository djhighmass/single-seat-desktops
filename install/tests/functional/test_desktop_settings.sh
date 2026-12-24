#!/bin/bash
# FUNCTIONAL TEST -- the desktop-neutral settings file: choices saved under the old name
# carry over, and applying, re-applying and restoring them leaves every unrelated setting
# in the desktop's own files alone. Through the real desktop-customize.sh, backup-user.sh
# and restore-user.sh.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_desktop_settings:"

FILES="$(cd ../.. && pwd)/files"
export HOME="$SCRATCH/home"
mkdir -p "$HOME/.config" "$SCRATCH/bin"
use_support
export PATH="$SCRATCH/bin:$PATH"
printf '#!/bin/sh\nexit 0\n' > "$SCRATCH/bin/systemctl"; chmod +x "$SCRATCH/bin/systemctl"

INI="$HOME/.config/wayfire.ini" SHELL_INI="$HOME/.config/wf-shell.ini"
OLD="$HOME/.config/wayfire-customize.conf" NEW="$HOME/.config/desktop-settings.conf"
cp "$FILES/../desktops/wayfire/wayfire.ini.tmpl" "$INI"
# Settings of the user's own, in and around the places the adapter writes.
printf '[panel]\nwidgets_left = menu spacing4\nmy_own_setting = keep\n' > "$SHELL_INI"
printf '\n[my-own-section]\nmy_key = keep\n' >> "$INI"
ini_before="$(grep -v '^term1 = ' "$INI")"
shell_before="$(cat "$SHELL_INI")"

# --- carry-over: choices saved under the old name ---
cat > "$OLD" <<'EOC'
WANT_TERMINAL=y
WANT_WEATHER=n
WANT_CLOCK=y
CLOCK_SPEC='LON:Europe/London'
EOC
bash "$FILES/desktop-customize.sh" --apply >/dev/null 2>&1
assert_file_exists "the new settings file is made from the old one" "$NEW"
assert_contains "...with its choices" "$(cat "$NEW")" "CLOCK_SPEC='LON:Europe/London'"
assert_file_exists "...and the old file is left as it was" "$OLD"
assert_eq "the old choices are applied: a startup terminal" "$(grep -c '^term1 = ' "$INI")" "1"
assert_contains "...and the extra clock" "$(cat "$SHELL_INI")" "panel-extraclock.sh"
assert_eq "everything else in wayfire.ini is untouched" "$(grep -v '^term1 = ' "$INI")" "$ini_before"
assert_contains "...and in wf-shell.ini" "$(cat "$SHELL_INI")" "my_own_setting = keep"

# --- first launches at the same moment: each carries the choices over, none fails or leaves a temp file ---
# (each launch gets its own ini files: concurrent applies would race on shared ones)
C="$SCRATCH/concurrent"; mkdir -p "$C"; cp "$OLD" "$C/old.conf"; chmod 640 "$C/old.conf"; pids=()
# A group other than the user's own, so a migrated file with the wrong group would show.
other_group="$(id -Gn | tr ' ' '\n' | grep -vx "$(id -gn)" | head -1)"
[ -n "$other_group" ] && chgrp "$other_group" "$C/old.conf"
for n in 1 2 3 4 5 6; do
  cp "$FILES/../desktops/wayfire/wayfire.ini.tmpl" "$C/wayfire$n.ini"; : > "$C/wf-shell$n.ini"
  CONF="$C/new.conf" OLD_CONF="$C/old.conf" WAYFIRE_INI="$C/wayfire$n.ini" WFSHELL_INI="$C/wf-shell$n.ini" bash "$FILES/desktop-customize.sh" --apply >/dev/null 2>&1 &
  pids+=($!)
done
fails=0; for pid in "${pids[@]}"; do wait "$pid" || fails=$((fails + 1)); done
assert_eq "six launches at once all succeed" "$fails" "0"
assert_contains "...and the settings are carried over" "$(cat "$C/new.conf")" "CLOCK_SPEC='LON:Europe/London'"
# The old file lets its group read it: the migrated one must stay readable by that same group.
assert_eq "...and keeps the old file's group" "$(stat -c %G "$C/new.conf")" "$(stat -c %G "$C/old.conf")"
assert_eq "...which can still read it" "$(stat -c %A "$C/new.conf" | cut -c5)" "r"
assert_eq "...leaving no temp file" "$(ls "$C" | grep -c '^new\.conf\.')" "0"

# --- the old name works too, and a later change goes to the new file only ---
printf 'WANT_TERMINAL=n\nWANT_WEATHER=n\nWANT_CLOCK=n\n' > "$NEW"
bash "$FILES/wayfire-customize.sh" --apply >/dev/null 2>&1
assert_eq "the old command name still applies" "$(grep -c '^term1 = ' "$INI")" "0"
assert_eq "turning choices off restores wf-shell.ini exactly" "$(cat "$SHELL_INI")" "$shell_before"
assert_eq "...and wayfire.ini" "$(cat "$INI")" "$ini_before"
assert_contains "the old file is not rewritten" "$(cat "$OLD")" "WANT_TERMINAL=y"

# --- backup and restore: new files, and archives made before the rename ---
printf 'WANT_TERMINAL=y\nWANT_WEATHER=n\nWANT_CLOCK=y\nCLOCK_SPEC=%q\n' 'BKK:Asia/Bangkok' > "$NEW"
bash "$FILES/backup-user.sh" "$SCRATCH/new.tar.gz" >/dev/null 2>&1
assert_contains "a backup holds the settings under the new name" "$(tar -tzf "$SCRATCH/new.tar.gz")" "desktop-settings.conf"

rm -f "$NEW"
bash "$FILES/backup-user.sh" "$SCRATCH/old.tar.gz" >/dev/null 2>&1
assert_contains "a backup of only an old file holds it under the new name" "$(tar -tzf "$SCRATCH/old.tar.gz")" "desktop-settings.conf"
assert_not_contains "...not the old" "$(tar -tzf "$SCRATCH/old.tar.gz")" "wayfire-customize.conf"

mkdir "$SCRATCH/pre"; cp "$OLD" "$SCRATCH/pre/wayfire-customize.conf"; tar -C "$SCRATCH/pre" -czf "$SCRATCH/pre.tar.gz" .
rm -f "$NEW" "$OLD"; printf 'unrelated = 1\n' >> "$INI"
cp "$FILES/desktop-customize.sh" "$SCRATCH/bin/desktop-customize.sh"
sed "s#/usr/local/bin/desktop-customize.sh#$SCRATCH/bin/desktop-customize.sh#; s#/usr/local/bin/set-background.sh#true#" "$FILES/restore-user.sh" > "$SCRATCH/restore.sh"
bash "$SCRATCH/restore.sh" "$SCRATCH/pre.tar.gz" >/dev/null 2>&1
assert_file_exists "restoring an archive from before the rename makes the new file" "$NEW"
assert_eq "...and applies it" "$(grep -c '^term1 = ' "$INI")" "1"
assert_contains "...leaving unrelated settings alone" "$(cat "$INI")" "unrelated = 1"
assert_contains "...in both files" "$(cat "$SHELL_INI")" "my_own_setting = keep"

# --- --show and a mistyped option only read ---
rm -f "$NEW"; printf 'WANT_TERMINAL=y\n' > "$OLD"
assert_contains "--show prints choices saved under the old name" "$(bash "$FILES/desktop-customize.sh" --show 2>&1)" "WANT_TERMINAL=y"
bash "$FILES/desktop-customize.sh" --bogus >/dev/null 2>&1
assert_eq "...and neither it nor a mistyped option creates the new file" "$(test -e "$NEW" && echo made || echo none)" "none"

# --- the installer stops at the start for a desktop it has no adapter for ---
out="$(SEAT_DESKTOP=nonesuch bash "$FILES/../10-install-wayfire-desktops.sh" --users=nobody 2>&1)"; rc=$?
assert_contains "an unknown desktop is refused, saying so" "$out" "no desktop 'nonesuch'"
assert_eq "...with a failure status" "$([ "$rc" -ne 0 ] && echo failed || echo ok)" "failed"

# --- a background that cannot be written is reported ---
assert_failure "wayfire: a background that cannot be written fails" -- \
  env -u WAYLAND_DISPLAY WFSHELL_INI=/proc/none/wf-shell.ini "$SUPPORT/adapter" apply --background "$SCRATCH/none.png"

summarize_and_exit
