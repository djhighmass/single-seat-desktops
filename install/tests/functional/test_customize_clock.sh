#!/bin/bash
# FUNCTIONAL TEST -- runs desktop-customize.sh --apply for real to
# generate the extra-clock panel script, then runs *that* generated
# script for real under a forced TZ and checks its actual printed
# output, rather than diffing the generator's source against expected
# text.
#
# No -e: assert_* below tallies each check into pass()/fail() and
# keeps going, so both halves of this file -- clocks enabled, then
# disabled again -- run and get reported by summarize_and_exit even if
# an earlier assertion in the first half didn't hold.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_customize_clock:"

export HOME="$SCRATCH"
mkdir -p "$HOME/.config"
cp ../../desktops/wayfire/wayfire.ini.tmpl "$HOME/.config/wayfire.ini"
echo "[panel]" > "$HOME/.config/wf-shell.ini"
use_support

cat > "$HOME/.config/desktop-settings.conf" <<'EOF'
WANT_TERMINAL=n
WANT_WEATHER=n
WEATHER_LOC=''
WEATHER_LAT=''
WEATHER_LON=''
WANT_CLOCK=y
CLOCK_SPEC='UTC:Etc/UTC;TOK:Asia/Tokyo'
EOF

bash ../../files/desktop-customize.sh --apply >/dev/null 2>/dev/null

assert_file_exists "the extra-clock script was generated" "$HOME/.local/bin/panel-extraclock.sh"
assert_contains "wf-shell.ini's managed block references it" \
  "$(cat "$HOME/.config/wf-shell.ini")" "command_output_extraclock"

out="$(bash "$HOME/.local/bin/panel-extraclock.sh")"
assert_contains "both configured labels appear in the real output" "$out" "UTC"
assert_contains "both configured labels appear in the real output" "$out" "TOK"

# A specific instant in each zone, cross-checked against `date` itself
# rather than a hand-computed expected string, so this doesn't silently
# rot if the output format's spacing changes.
expected_utc="$(TZ=Etc/UTC date +%H:%M)"
assert_contains "the UTC entry shows the real current UTC time" "$out" "$expected_utc"

# --- a label is printed as typed, never run ---
labels=('A"B' "C'D" '$(>ran)' '`>ran`')
spec=""
for l in "${labels[@]}"; do spec+="${spec:+;}$l:Etc/UTC"; done
sed -i '/^CLOCK_SPEC=/d' "$HOME/.config/desktop-settings.conf"
printf 'CLOCK_SPEC=%q\n' "$spec" >> "$HOME/.config/desktop-settings.conf"
bash ../../files/desktop-customize.sh --apply >/dev/null 2>/dev/null
out="$(cd "$SCRATCH" && bash "$HOME/.local/bin/panel-extraclock.sh" 2>&1)"
for l in "${labels[@]}"; do assert_contains "the label $l is shown as typed" "$out" "$l "; done
assert_file_absent "no command in a label is run" "$SCRATCH/ran"

# --- turning clocks back off should remove the script and the block ---
sed -i 's/WANT_CLOCK=y/WANT_CLOCK=n/' "$HOME/.config/desktop-settings.conf"
bash ../../files/desktop-customize.sh --apply >/dev/null 2>/dev/null

assert_file_absent "disabling clocks removes the generated script" "$HOME/.local/bin/panel-extraclock.sh"
assert_not_contains "disabling clocks removes it from wf-shell.ini too" \
  "$(cat "$HOME/.config/wf-shell.ini")" "command_output_extraclock"

# --- at the prompts, a zone the system doesn't have is asked for again ---

# keep terminal and weather, change the clocks: one good entry, a misspelling, a line
# with no zone, a zone directory, then the corrected entry.
out="$(printf '%s\n' n n y y 'UTC Etc/UTC' 'BKK Ais/Bangkok' 'YVR' 'ASIA Asia' 'BKK Asia/Bangkok' '' |
  bash ../../files/desktop-customize.sh 2>&1)"
saved="$(cat "$HOME/.config/desktop-settings.conf")"
assert_contains "a misspelled zone is reported" "$out" "unknown time zone 'Ais/Bangkok'"
assert_contains "...so is a missing one" "$out" "unknown time zone ''"
assert_contains "...and a folder of zones" "$out" "unknown time zone 'Asia'"
assert_contains "the entry before it is kept, and so is the correction" "$saved" 'CLOCK_SPEC=UTC:Etc/UTC\;BKK:Asia/Bangkok'
assert_not_contains "no rejected entry is saved" "$saved" "Ais/"

summarize_and_exit
