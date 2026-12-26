#!/bin/bash
# FUNCTIONAL TEST -- desktop-customize.sh --apply exits non-zero when it cannot write a weather
# or clock helper or set up the weather timer, and still applies the other choices.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_customize_failures:"

export HOME="$SCRATCH/home"
mkdir -p "$HOME/.config" "$SCRATCH/bin"
use_support
printf '[autostart]\n' > "$HOME/.config/wayfire.ini"
# systemctl fails the one command named in FAIL.
# Without the stub the checks below would reach the real user manager.
{ printf '#!/bin/sh\n[ "$2" != "$FAIL" ]\n' > "$SCRATCH/bin/systemctl" && chmod +x "$SCRATCH/bin/systemctl"; } ||
  { echo "cannot install the systemctl stub" >&2; exit 1; }
export PATH="$SCRATCH/bin:$PATH" FAIL=none

# choose <weather y|n> <clock y|n>
choose() {
  printf '%s\n' WANT_TERMINAL=n "WANT_WEATHER=$1" WEATHER_LAT=10.0 WEATHER_LON=20.0 "WANT_CLOCK=$2" CLOCK_SPEC=TOK:Asia/Tokyo \
    > "$HOME/.config/desktop-settings.conf"
  : > "$HOME/.config/wf-shell.ini"
}
apply() { bash ../../files/desktop-customize.sh --apply >/dev/null 2>&1; }
# blocked <message> <path>: with a directory where a file belongs (even root can't write it).
blocked() {
  rm -rf "$HOME/.local" "$HOME/.config/systemd"
  mkdir -p "$2"
  assert_failure "$1" -- apply
  rm -rf "$2"
}

choose n n
FAIL=disable
assert_success "weather off with no timer installed is not a failure" -- apply

choose y y
FAIL=none
assert_success "everything working is a success" -- apply

for FAIL in enable daemon-reload; do
  choose y y
  assert_failure "a failed $FAIL fails the apply" -- apply
  assert_contains "...and the clock is still applied" "$(cat "$HOME/.config/wf-shell.ini")" "command_output_extraclock"
done

choose n n
FAIL=disable
assert_failure "an installed timer that cannot be disabled fails the apply" -- apply
FAIL=none

choose y n
blocked "an unwritable weather script fails the apply" "$HOME/.local/bin/owf-update-weather.sh"

choose y n
rm -rf "$HOME/.config/systemd"; : > "$HOME/.config/systemd"
assert_failure "unit files that cannot be written fail the apply" -- apply
rm -f "$HOME/.config/systemd"

choose n y
blocked "an unwritable clock script fails the apply" "$HOME/.local/bin/panel-extraclock.sh"
choose n n
blocked "a clock script that cannot be removed fails the apply" "$HOME/.local/bin/panel-extraclock.sh"

# Weather wanted, but no coordinates to fetch it for.
choose y y
sed -i '/^WEATHER_L/d' "$HOME/.config/desktop-settings.conf"
assert_failure "weather with no coordinates fails the apply" -- apply
assert_contains "...and the clock is still applied" "$(cat "$HOME/.config/wf-shell.ini")" "command_output_extraclock"

# The choices cannot be saved (a directory, which even root can't write). Enter keeps every choice.
choose n n
rm "$HOME/.config/desktop-settings.conf"; mkdir "$HOME/.config/desktop-settings.conf"
out="$(printf '\n\n\n' | bash ../../files/desktop-customize.sh 2>&1)"; status=$?
assert_eq "choices that cannot be saved fail the run" "$status" "1"
assert_contains "...saying so" "$out" "could not be saved"

# The write itself fails part way (no file may grow): the previous choices stay.
rmdir "$HOME/.config/desktop-settings.conf"
choose y y
before="$(cat "$HOME/.config/desktop-settings.conf")"
out="$(trap '' XFSZ; ulimit -f 0; printf '\n\n\n' | bash ../../files/desktop-customize.sh 2>&1)"
assert_contains "a failed write is reported" "$out" "could not be saved"
assert_eq "...keeping the previous choices" "$(cat "$HOME/.config/desktop-settings.conf")" "$before"
assert_eq "...and leaving no temporary file" "$(ls "$HOME"/.config/desktop-settings.conf*)" "$HOME/.config/desktop-settings.conf"

summarize_and_exit
