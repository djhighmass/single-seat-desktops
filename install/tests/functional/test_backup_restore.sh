#!/bin/bash
# FUNCTIONAL TEST -- runs the real backup-user.sh and restore-user.sh
# against scratch $HOME directories. No sudo needed: neither script ever
# touches anything outside $HOME.
#
# No -e: this file runs seven numbered scenarios (B.1-B.7) back to back,
# each ending in its own assert_eq/assert_contains/assert_file_*
# call -- those capture pass/fail themselves and are meant to let every
# later scenario still run (and summarize_and_exit still print a full
# tally) even if an earlier assertion in the sequence didn't hold.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_backup_restore:"

FILES="$(cd ../.. && pwd)/files"
SRC_HOME="$SCRATCH/src-home"
DST_HOME="$SCRATCH/dst-home"
ARCHIVE="$SCRATCH/backup.tar.gz"

setup_customized_home() {
  local home="$1"
  mkdir -p "$home/.config"
  cp "$FILES/../desktops/wayfire/wayfire.ini.tmpl" "$home/.config/wayfire.ini"
  echo "[panel]" > "$home/.config/wf-shell.ini"
  echo "Australia/Brisbane" > "$home/.config/timezone"
  cat > "$home/.config/desktop-settings.conf" <<'EOF'
WANT_TERMINAL=y
WANT_WEATHER=y
WEATHER_LOC='Testville'
WEATHER_LAT='10.0'
WEATHER_LON='20.0'
WANT_CLOCK=y
CLOCK_SPEC='LON:Europe/London'
EOF
  # A tiny fake PNG -- content doesn't matter, only that it round-trips.
  printf '\x89PNG\r\n\x1a\nfaketestimage' > "$home/.config/background.png"
}

use_support   # (the scripts find the settings-file helper through SUPPORT)
# --- B.1: backup contains only source-of-truth files ---
setup_customized_home "$SRC_HOME"
HOME="$SRC_HOME" bash "$FILES/backup-user.sh" "$ARCHIVE" >/dev/null
assert_file_exists "the archive was created" "$ARCHIVE"
HOME="$SRC_HOME" bash "$FILES/backup-user.sh" >/dev/null   # no name given
assert_file_exists "...or under the default name" "$SRC_HOME/single-seat-desktop-backup.tar.gz"

manifest="$(tar -tzf "$ARCHIVE" | sort)"
assert_eq "the archive contains exactly the source-of-truth files, nothing generated" \
  "$manifest" "$(printf './\n./background.png\n./desktop-settings.conf\n./timezone\n')"

# --- B.2 / B.3: restore onto a fresh, differently-located home ---

mkdir -p "$DST_HOME/.config"
cp "$FILES/../desktops/wayfire/wayfire.ini.tmpl" "$DST_HOME/.config/wayfire.ini"
echo "[panel]" > "$DST_HOME/.config/wf-shell.ini"

PATH="$SCRATCH/bin:$PATH"
mkdir -p "$SCRATCH/bin"
cat > "$SCRATCH/bin/desktop-customize.sh" <<EOF
#!/bin/bash
exec bash "$FILES/desktop-customize.sh" "\$@"
EOF
cat > "$SCRATCH/bin/set-background.sh" <<EOF
#!/bin/bash
exec bash "$FILES/set-background.sh" "\$@"
EOF
chmod +x "$SCRATCH/bin/desktop-customize.sh" "$SCRATCH/bin/set-background.sh"

# restore-user.sh calls the real installed paths directly; point those
# at our scratch stand-ins for this test the same way $PATH already
# would in a real install.
sed "s|/usr/local/bin/desktop-customize.sh|$SCRATCH/bin/desktop-customize.sh|; s|/usr/local/bin/set-background.sh|$SCRATCH/bin/set-background.sh|" \
  "$FILES/restore-user.sh" > "$SCRATCH/restore-user.sh"

HOME="$DST_HOME" bash "$SCRATCH/restore-user.sh" "$ARCHIVE" >/dev/null 2>/dev/null

assert_eq "the restored timezone matches the backup" \
  "$(cat "$DST_HOME/.config/timezone")" "Australia/Brisbane"
assert_eq "the restored conf file matches the backup" \
  "$(cat "$DST_HOME/.config/desktop-settings.conf")" "$(cat "$SRC_HOME/.config/desktop-settings.conf")"
assert_contains "restoring re-applied the customization (terminal autostart present)" \
  "$(cat "$DST_HOME/.config/wayfire.ini")" "term1 = "
assert_contains "restoring re-applied the customization (extra clock present)" \
  "$(cat "$DST_HOME/.config/wf-shell.ini")" "command_output_extraclock"
assert_eq "restoring re-applied the background image" \
  "$(cat "$DST_HOME/.config/background.png")" "$(cat "$SRC_HOME/.config/background.png")"

# --- B.4: round-trip idempotency ---
ARCHIVE2="$SCRATCH/backup2.tar.gz"
HOME="$DST_HOME" bash "$FILES/backup-user.sh" "$ARCHIVE2" >/dev/null
assert_eq "backing up the restored account matches the original backup's conf" \
  "$(tar -xzOf "$ARCHIVE2" ./desktop-settings.conf)" "$(tar -xzOf "$ARCHIVE" ./desktop-settings.conf)"

# --- B.5: partial backup (background only) degrades gracefully ---
PARTIAL_HOME="$SCRATCH/partial-home"
mkdir -p "$PARTIAL_HOME/.config"
cp "$FILES/../desktops/wayfire/wayfire.ini.tmpl" "$PARTIAL_HOME/.config/wayfire.ini"
echo "[panel]" > "$PARTIAL_HOME/.config/wf-shell.ini"
printf 'onlyabackground' > "$PARTIAL_HOME/.config/background.png"

PARTIAL_ARCHIVE="$SCRATCH/partial.tar.gz"
HOME="$PARTIAL_HOME" bash "$FILES/backup-user.sh" "$PARTIAL_ARCHIVE" >/dev/null

RESTORE_TARGET="$SCRATCH/restore-target-home"
mkdir -p "$RESTORE_TARGET/.config"
cp "$FILES/../desktops/wayfire/wayfire.ini.tmpl" "$RESTORE_TARGET/.config/wayfire.ini"
echo "[panel]" > "$RESTORE_TARGET/.config/wf-shell.ini"

assert_success "restoring a background-only backup doesn't crash" -- \
  env HOME="$RESTORE_TARGET" bash "$SCRATCH/restore-user.sh" "$PARTIAL_ARCHIVE"
assert_file_absent "a background-only restore doesn't invent a conf file" \
  "$RESTORE_TARGET/.config/desktop-settings.conf"
assert_eq "a background-only restore still applies the image" \
  "$(cat "$RESTORE_TARGET/.config/background.png")" "onlyabackground"

# --- B.6: a failed apply, or a failed background, is reported, not "restored" ---
printf '#!/bin/bash\nexit 1\n' > "$SCRATCH/bin/failing.sh"; chmod +x "$SCRATCH/bin/failing.sh"
for step in desktop-customize set-background; do
  sed "s|$SCRATCH/bin/$step.sh|$SCRATCH/bin/failing.sh|" "$SCRATCH/restore-user.sh" > "$SCRATCH/restore-failing.sh"
  h="$SCRATCH/fail-home-$step"; mkdir -p "$h/.config"   # a base desktop, so only the stubbed step fails
  cp "$FILES/../desktops/wayfire/wayfire.ini.tmpl" "$h/.config/wayfire.ini"; echo "[panel]" > "$h/.config/wf-shell.ini"
  out="$(HOME="$h" bash "$SCRATCH/restore-failing.sh" "$ARCHIVE" 2>&1)"; rc=$?
  assert_eq "a failed $step makes the restore exit 1" "$rc" "1"
  assert_contains "...and says some of it could not be applied" "$out" "could not be applied"
done

# --- B.7: nothing this test produced is anywhere near the repo ---
REPO_ROOT="$(cd ../../.. && pwd)"
assert_not_contains "no backup archive landed inside the repo" \
  "$(find "$REPO_ROOT" -name '*.tar.gz' 2>/dev/null)" "tar.gz"

# --- B.7: a restore that cannot finish leaves the saved choices as they were ---
KEEP_HOME="$SCRATCH/keep-home"
setup_customized_home "$KEEP_HOME"
printf 'WANT_TERMINAL=n\n' > "$KEEP_HOME/.config/desktop-settings.conf"
keep_conf() { cat "$KEEP_HOME/.config/desktop-settings.conf"; }

head -c 100 "$ARCHIVE" > "$SCRATCH/damaged.tar.gz"
out="$(HOME="$KEEP_HOME" bash "$SCRATCH/restore-user.sh" "$SCRATCH/damaged.tar.gz" 2>&1)"; rc=$?
assert_eq "a damaged archive fails the restore" "$rc" "1"
assert_contains "...saying so" "$out" "could not read"
assert_eq "...and keeps the saved choices" "$(keep_conf)" "WANT_TERMINAL=n"

# A cp that runs out of room part way through the settings.
mkdir "$SCRATCH/full"
cat > "$SCRATCH/full/cp" <<EOF
#!/bin/bash
case "\${!#}" in */desktop-settings.conf*) printf 'WANT_' > "\${!#}"; exit 1 ;; esac
exec $(command -v cp) "\$@"
EOF
chmod +x "$SCRATCH/full/cp"
out="$(PATH="$SCRATCH/full:$PATH" HOME="$KEEP_HOME" bash "$SCRATCH/restore-user.sh" "$ARCHIVE" 2>&1)"; rc=$?
assert_eq "settings that cannot be copied fail the restore" "$rc" "1"
assert_eq "...keeping the saved choices" "$(keep_conf)" "WANT_TERMINAL=n"
assert_eq "...with no temporary file left" "$(ls "$KEEP_HOME"/.config/desktop-settings.conf*)" "$KEEP_HOME/.config/desktop-settings.conf"

# A backup's file mode does not open the settings to other accounts.
mkdir "$SCRATCH/wide"
printf 'WANT_TERMINAL=n\n' > "$SCRATCH/wide/desktop-settings.conf"
chmod 666 "$SCRATCH/wide/desktop-settings.conf"
tar -C "$SCRATCH/wide" -czf "$SCRATCH/wide.tar.gz" desktop-settings.conf
HOME="$KEEP_HOME" bash "$SCRATCH/restore-user.sh" "$SCRATCH/wide.tar.gz" >/dev/null 2>&1
assert_eq "restored settings are not opened to others" "$(find "$KEEP_HOME/.config/desktop-settings.conf" -perm /066)" ""

summarize_and_exit
