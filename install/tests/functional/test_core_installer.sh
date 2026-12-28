#!/bin/bash
# FUNCTIONAL TEST (needs sudo; requires WF_TESTS_ALLOW_SHARED_BOX=1).
#
# The core installer's account picker lists *every* real account on the
# box (uid >=1000, valid shell, not the host) and selects among them by
# number -- on a machine that also hosts real personal accounts, getting
# that number wrong risks re-provisioning someone's actual desktop. This
# test computes the index carefully and only ever picks its own disposable
# throwaway account, never 'all', but the risk of a bug in this test
# itself touching a real account is real enough that it stays off by
# default. Run it in a disposable VM/container, or explicitly opt in:
#
#   WF_TESTS_ALLOW_SHARED_BOX=1 ./test_core_installer.sh
#
# No -e: assert_failure "a second run creates no backup file" below
# deliberately runs an `ls` that is *expected* to fail (no bak-* file
# should exist yet) and checks that outcome itself -- and every
# assert_*/fail() call here keeps going rather than aborting the file,
# so this still runs all three installer passes and the alias-file
# regression check, then reports a full tally via summarize_and_exit,
# even if one check along the way comes out unexpectedly.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

if [ "${WF_TESTS_ALLOW_SHARED_BOX:-}" != 1 ]; then
  echo "test_core_installer: skipped (set WF_TESTS_ALLOW_SHARED_BOX=1 to run --"
  echo "  see this file's header for why it's off by default on a shared box)"
  exit 0
fi
if [ "$(id -u)" -ne 0 ] && ! sudo -n true 2>/dev/null; then
  echo "test_core_installer: skipped (needs passwordless sudo)"
  exit 0
fi

echo "test_core_installer:"

INSTALL_DIR="$(cd ../.. && pwd)"
TESTUSER="wftest-core-$$"
# Matches the real installer's own default -- logname/$SUDO_USER aren't
# reliable here (e.g. no utmp record in a ttyd-based session), and this
# needs to be an account that actually exists for the awk exclusion and
# the real prompt's default to agree.
HOST_USER="${WF_TEST_HOST_USER:-droid}"
id "$HOST_USER" &>/dev/null || { echo "  skip - host account '$HOST_USER' doesn't exist (set WF_TEST_HOST_USER)"; exit 0; }
HOST_HOME="$(getent passwd "$HOST_USER" | cut -d: -f6)"
ALIASES_FILE="$HOST_HOME/.bash_aliases"
# The pinned runs below switch the machine's adapter; put it back afterwards.
ADAPTER_LINK=/usr/local/lib/desktop-customize/adapter
prev_adapter="$(readlink "$ADAPTER_LINK" 2>/dev/null)"
cleanup() {
  sudo -n rm -rf /usr/local/lib/desktop-customize/desktops/stub
  sudo -n rm -rf "$SCRATCH"   # this trap replaces the one in testlib.sh; the stub run leaves root-owned files in it
  # A machine from before adapters had wayfire; the link must end in /adapter (the installer's shape now,
  # also for a link saved in the older shape, a desktop's folder).
  prev_adapter="${prev_adapter:-desktops/wayfire}"
  sudo -n ln -sfn "${prev_adapter%/adapter}/adapter" "$ADAPTER_LINK"
  # onboard_user() calls loginctl enable-linger, which keeps a systemd
  # --user instance running independent of any login session -- userdel
  # refuses to remove an account still "in use" by it, so it has to be
  # torn down first, not just killed and retried.
  sudo -n loginctl disable-linger "$TESTUSER" >/dev/null 2>&1
  sudo -n loginctl terminate-user "$TESTUSER" >/dev/null 2>&1
  sleep 1
  sudo -n pkill -9 -u "$TESTUSER" >/dev/null 2>&1
  sleep 1
  sudo -n userdel -r "$TESTUSER" >/dev/null 2>&1
  sudo -n rm -f "/etc/sudoers.d/90-$TESTUSER"
  # The installer writes a real alias into the HOST account's own
  # .bash_aliases as part of onboarding -- that's real, shared, persistent
  # state on whatever machine this runs on, not scoped to the throwaway
  # account, so it needs cleaning up here too rather than just deleting
  # the account. Written back with cat >, not mv, so the host keeps
  # owning the file.
  sudo -n bash -c "grep -v -e \"^alias ${TESTUSER}-desktop=\" -e \"^alias ${TESTUSER}-wayfire=\" '$ALIASES_FILE' > '${ALIASES_FILE}.cleanup-tmp' 2>/dev/null && cat '${ALIASES_FILE}.cleanup-tmp' > '$ALIASES_FILE'; rm -f '${ALIASES_FILE}.cleanup-tmp'" 2>/dev/null
}
trap cleanup EXIT

sudo -n useradd -m -s /bin/bash "$TESTUSER"

# Same query 10-install-wayfire-desktops.sh uses to build its candidate
# list, so this picks TESTUSER by the same number the real prompt would
# show it at -- never 'all', which would also re-provision every real
# account on the box.
mapfile -t candidates < <(awk -F: -v host="$HOST_USER" \
  '$3>=1000 && $3<60000 && $1!=host && $7 !~ /nologin|false/ {print $1}' /etc/passwd)
index=-1
for i in "${!candidates[@]}"; do
  [ "${candidates[$i]}" = "$TESTUSER" ] && index=$((i + 1))
done
if [ "$index" -lt 0 ]; then
  fail "could not find $TESTUSER in the installer's own candidate list"
  summarize_and_exit
  exit $?
fi

run_installer() {
  # (its checks below are of the wayfire files; sudo drops the environment, so env passes it)
  printf '%s\n%s\n%s\n' "$HOST_USER" "$index" "Etc/UTC" | \
    sudo -n env SEAT_DESKTOP=wayfire bash "$INSTALL_DIR/10-install-wayfire-desktops.sh" "$@" >/dev/null 2>&1
}

run_installer
assert_success "the settings-file helper is installed for the shared scripts" -- test -f /usr/local/lib/desktop-customize/settings-file.sh
assert_contains "apt's daily refresh gets a short random delay" \
  "$(cat /etc/systemd/system/apt-daily.timer.d/single-seat.conf 2>&1)" "RandomizedDelaySec=5min"
assert_success "wayfire.ini was generated for the throwaway account" -- \
  sudo -n test -f "/home/$TESTUSER/.config/wayfire.ini"
before="$(sudo -n cat "/home/$TESTUSER/.config/wf-shell.ini")"

run_installer
after="$(sudo -n cat "/home/$TESTUSER/.config/wf-shell.ini")"
assert_eq "a second run without --force is a true no-op (byte-identical)" "$after" "$before"
assert_failure "a second run creates no backup file (nothing to force-regenerate)" -- \
  sudo -n bash -c 'ls /home/'"$TESTUSER"'/.config/wf-shell.ini.bak-* 2>/dev/null'

run_installer --force-new-user-customizations
assert_success "--force-new-user-customizations leaves a backup behind" -- \
  sudo -n bash -c 'ls /home/'"$TESTUSER"'/.config/wf-shell.ini.bak-* 2>/dev/null'
backup="$(sudo -n bash -c 'cat /home/'"$TESTUSER"'/.config/wf-shell.ini.bak-*')"
assert_eq "the backup actually preserves the pre-force content" "$backup" "$before"

# Stdin is closed, so any prompt would hit EOF and fail the run. --force
# regenerates the timezone.
assert_success "non-interactive run (--users/--host/--timezone, stdin closed) completes" -- \
  sudo -n bash "$INSTALL_DIR/10-install-wayfire-desktops.sh" --force-new-user-customizations \
    --host="$HOST_USER" --users="$TESTUSER" "--timezone=$TESTUSER:America/Chicago" </dev/null
assert_eq "--timezone=USER:TZ is what lands in that user's timezone file" \
  "$(sudo -n cat "/home/$TESTUSER/.config/timezone")" "America/Chicago"
# A second setup of the account (a different desktop, or --force) keeps its timezone unless one is given.
assert_success "a setup run without --timezone completes" -- \
  sudo -n bash "$INSTALL_DIR/10-install-wayfire-desktops.sh" --force-new-user-customizations \
    --host="$HOST_USER" --users="$TESTUSER" </dev/null
assert_eq "...and keeps the account's own timezone, not the machine's" \
  "$(sudo -n cat "/home/$TESTUSER/.config/timezone")" "America/Chicago"

# Regression test: the alias text contains a literal `&` (from
# "... & disown"), which sed's replacement syntax treats as "insert
# the whole matched line here" if unescaped -- a sed-replace-in-place
# alias writer would corrupt the line a little more on every re-run
# for the same user instead of just updating it. Four runs above
# exercises exactly that; this checks the real, shared host file
# actually came out clean.
# An alias under the old name (<user>-wayfire) is replaced by the new one on the next run.
sudo -n bash -c "echo \"alias ${TESTUSER}-wayfire='/usr/local/bin/switch-desktop.sh ${TESTUSER} & disown; sudo su - ${TESTUSER}'\" >> '$ALIASES_FILE'"
run_installer
assert_eq "an old <user>-wayfire alias is gone after a re-run" \
  "$(sudo -n grep -c "^alias ${TESTUSER}-wayfire=" "$ALIASES_FILE")" "0"

alias_lines="$(sudo -n grep -c "^alias ${TESTUSER}-desktop=" "$ALIASES_FILE")"
assert_eq "exactly one alias line for the throwaway user after 4 runs, not a growing pile" \
  "$alias_lines" "1"
assert_eq "the alias line is well-formed, not nested/duplicated" \
  "$(sudo -n grep "^alias ${TESTUSER}-desktop=" "$ALIASES_FILE")" \
  "alias ${TESTUSER}-desktop='/usr/local/bin/switch-desktop.sh ${TESTUSER} & disown; sudo su - ${TESTUSER}'"
assert_eq "the host still owns its .bash_aliases after the installer rewrote it" \
  "$(sudo -n stat -c %U "$ALIASES_FILE")" "$HOST_USER"

# Changing the desktop: the account's saved choices are applied to the new desktop's files.
# (This installs labwc on the box, so it is for a container or a throwaway machine.)
sudo -n -u "$TESTUSER" bash -c "printf 'WANT_CLOCK=y\nCLOCK_SPEC=UTC:Etc/UTC\n' > ~/.config/desktop-settings.conf"
# (a machine that never had the wayfire adapter, as one from before adapters existed)
sudo -n rm -rf /usr/local/lib/desktop-customize/desktops/wayfire
printf '%s\n%s\n%s\n' "$HOST_USER" "$index" "Etc/UTC" | \
  sudo -n env SEAT_DESKTOP=labwc bash "$INSTALL_DIR/10-install-wayfire-desktops.sh" >/dev/null 2>&1
assert_eq "installing one desktop installs every adapter, so switch-desktop.sh finds the other one's compositor" \
  "$(/usr/local/lib/desktop-customize/desktops/wayfire/adapter compositors)" "wayfire"
assert_contains "a saved clock choice is applied to the new desktop" \
  "$(sudo -n cat "/home/$TESTUSER/.config/xfce4/panel/genmon-8.rc" 2>&1)" "panel-extraclock.sh"

# ...also when they were saved under the old file name.
sudo -n -u "$TESTUSER" bash -c "mv ~/.config/desktop-settings.conf ~/.config/wayfire-customize.conf; rm -f ~/.config/xfce4/panel/genmon-6.rc ~/.config/xfce4/panel/genmon-8.rc"
printf '%s\n%s\n%s\n' "$HOST_USER" "$index" "Etc/UTC" | \
  sudo -n env SEAT_DESKTOP=labwc bash "$INSTALL_DIR/10-install-wayfire-desktops.sh" >/dev/null 2>&1
assert_contains "...and under the old file name" \
  "$(sudo -n cat "/home/$TESTUSER/.config/xfce4/panel/genmon-8.rc" 2>&1)" "panel-extraclock.sh"
assert_success "...which is carried over to the new file name" -- sudo -n test -f "/home/$TESTUSER/.config/desktop-settings.conf"

# A background picked under one desktop is shown by the other one after the change.
sudo -n -u "$TESTUSER" bash -c "printf x > ~/.config/background.png; rm -f ~/.config/wayfire.ini ~/.config/wf-shell.ini"
printf '%s\n%s\n%s\n' "$HOST_USER" "$index" "Etc/UTC" | \
  sudo -n env SEAT_DESKTOP=wayfire bash "$INSTALL_DIR/10-install-wayfire-desktops.sh" >/dev/null 2>&1
assert_contains "a background saved under the other desktop is set on the new one" \
  "$(sudo -n cat "/home/$TESTUSER/.config/wf-shell.ini" 2>&1)" "image = /home/$TESTUSER/.config/background.png"

# A machine from before the entry point (the link points at the desktop's folder, with apply and
# session files in it): a re-run keeps its desktop and moves it to the entry point.
sudo -n bash -c "cd /usr/local/lib/desktop-customize && ln -sfn desktops/wayfire adapter && touch desktops/wayfire/apply desktops/wayfire/session"
printf '%s\n%s\n%s\n' "$HOST_USER" "$index" "Etc/UTC" | \
  sudo -n bash "$INSTALL_DIR/10-install-wayfire-desktops.sh" >/dev/null 2>&1
assert_eq "a re-run keeps the desktop an older install linked and points at its adapter" \
  "$(readlink /usr/local/lib/desktop-customize/adapter)" "desktops/wayfire/adapter"
assert_eq "...and removes the files the adapter replaced" \
  "$(ls /usr/local/lib/desktop-customize/desktops/wayfire)" "adapter"

# The installer talks to a desktop only through its `setup` (packages, install, migrate, configured, create) and
# its `adapter`. A stub desktop records the calls; a copy of the installer finds it in its own folder.
STUBINST="$SCRATCH/install"; STUBLOG="$SCRATCH/setup.log"
cp -r "$INSTALL_DIR" "$STUBINST"
mkdir -p "$STUBINST/desktops/stub"
cat > "$STUBINST/desktops/stub/setup" <<'STUB'
#!/bin/bash
echo "$*" >> "$STUBLOG"
case "${1:-}" in
  packages) echo jq ;;
  configured) [ -f "$STUBLOG.configured" ] ;;
esac
STUB
# The adapter is a real one: the installer publishes it to the machine, where other accounts' tools use it.
cp "$INSTALL_DIR/desktops/wayfire/adapter" "$STUBINST/desktops/stub/adapter"
chmod 755 "$STUBINST/desktops/stub/setup"
stub_run() {
  printf '%s\n%s\n%s\n' "$HOST_USER" "$index" "Etc/UTC" | \
    sudo -n env SEAT_DESKTOP=stub STUBLOG="$STUBLOG" bash "$STUBINST/10-install-wayfire-desktops.sh" "$@" >/dev/null 2>&1
}
stub_run
assert_contains "the installer asks the desktop for its packages" "$(sudo -n cat "$STUBLOG")" "packages"
assert_contains "...has it install its own root-owned helpers" "$(sudo -n cat "$STUBLOG")" "install"
assert_contains "...lets it migrate the account's files" "$(sudo -n cat "$STUBLOG")" "migrate $TESTUSER /home/$TESTUSER"
assert_contains "...asks whether the account is configured" "$(sudo -n cat "$STUBLOG")" "configured /home/$TESTUSER"
assert_contains "...and has it create the files when not" "$(sudo -n cat "$STUBLOG")" "create $TESTUSER /home/$TESTUSER"
sudo -n rm -f "$STUBLOG"; sudo -n touch "$STUBLOG.configured"
stub_run
assert_eq "a configured account is not created again" "$(sudo -n grep -c '^create' "$STUBLOG")" "0"
# A package list that fails or is empty stops the installer before it does anything else.
for body in 'echo jq; exit 1' 'exit 0'; do
  printf '#!/bin/bash\necho "$*" >> "$STUBLOG"\n%s\n' "$body" > "$STUBINST/desktops/stub/setup"
  sudo -n rm -f "$STUBLOG"
  stub_run; status=$?
  assert_eq "a package list that does '$body' fails the installer" "$status" "1"
  assert_eq "...before any other step" "$(sudo -n cat "$STUBLOG")" "packages"
done
# Put the machine's own adapter back now, so nothing else is left using the stub's folder.
sudo -n ln -sfn desktops/wayfire/adapter "$ADAPTER_LINK"; sudo -n rm -rf /usr/local/lib/desktop-customize/desktops/stub

summarize_and_exit
