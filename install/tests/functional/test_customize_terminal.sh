#!/bin/bash
# FUNCTIONAL TEST -- the startup-terminal choice, through the real
# desktop-customize.sh: the generated term1 line is then run through a real
# shell with a stub x-terminal-emulator in PATH, checking that it is started and
# where its output lands (the line's quoting, as behaviour). Also that files
# saved before the terminal could be any one still mean what they said.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_customize_terminal:"

export HOME="$SCRATCH"
mkdir -p "$HOME/.config"
cp ../../desktops/wayfire/wayfire.ini.tmpl "$HOME/.config/wayfire.ini"
echo "[panel]" > "$HOME/.config/wf-shell.ini"
use_support
CONF="$HOME/.config/desktop-settings.conf"
INI="$HOME/.config/wayfire.ini"

mkdir -p "$SCRATCH/bin"
cat > "$SCRATCH/bin/x-terminal-emulator" <<'STUB'
#!/bin/bash
echo started >> "$HOME/.cache/terminal-started"
echo "stub terminal stdout"
echo "stub terminal stderr" >&2
STUB
chmod +x "$SCRATCH/bin/x-terminal-emulator"

# apply <saved lines...>
apply() {
  printf '%s\n' "$@" WANT_WEATHER=n WANT_CLOCK=n > "$CONF"
  PATH="$SCRATCH/bin:$PATH" bash ../../files/desktop-customize.sh --apply >/dev/null 2>&1
}
terminal_lines() { grep -c '^term1 = ' "$INI"; }

apply WANT_TERMINAL=y
assert_eq "one startup-terminal line is added" "$(terminal_lines)" "1"
# As wayfire's [autostart] would run it, minus the startup delay.
cmd="$(sed -n 's/^term1 = //p' "$INI")"
PATH="$SCRATCH/bin:$PATH" sh -c "${cmd/sleep 5; /}"
assert_eq "...which starts the system's terminal" "$(cat "$HOME/.cache/terminal-started")" "started"
assert_eq "...its stdout in the user's log" "$(cat "$HOME/.cache/terminal-stdout.log")" "stub terminal stdout"
assert_eq "...and its stderr" "$(cat "$HOME/.cache/terminal-stderr.log")" "stub terminal stderr"

apply WANT_TERMINAL=y
assert_eq "re-applying doesn't add a second line" "$(terminal_lines)" "1"
apply WANT_TERMINAL=n
assert_eq "turning it off removes the line" "$(terminal_lines)" "0"

apply WANT_FOOT=y FOOT_SIZE=quarter
assert_eq "an older saved 'yes' still opens a terminal" "$(terminal_lines)" "1"
assert_not_contains "...not foot" "$(grep '^term1 = ' "$INI")" "foot"
apply WANT_FOOT=n FOOT_SIZE=quarter
assert_eq "an older saved 'no' still doesn't" "$(terminal_lines)" "0"

printf '[core]\nplugins = autostart\n' > "$INI"
apply WANT_TERMINAL=y
apply WANT_TERMINAL=y
assert_eq "a wayfire.ini with no [autostart] gets the line under it" "$(grep -A1 '^\[autostart\]' "$INI" | grep -c '^term1 = ')" "1"
assert_eq "...and one section, however often applied" "$(grep -c '^\[autostart\]' "$INI")" "1"
cp ../../desktops/wayfire/wayfire.ini.tmpl "$INI"

# Changing the terminal at the prompts saves the current form.
printf 'WANT_FOOT=n\nFOOT_SIZE=full\n' > "$CONF"
printf 'y\ny\nn\nn\n' | PATH="$SCRATCH/bin:$PATH" bash ../../files/desktop-customize.sh >/dev/null 2>&1
assert_contains "a new answer is saved" "$(cat "$CONF")" "WANT_TERMINAL=y"
assert_not_contains "...without the old keys" "$(cat "$CONF")" "FOOT"

# From the menu the answers come from a terminal, which closes when the script
# exits: it waits for Enter. `script` supplies the terminal.
customize="bash $(cd ../../files && pwd)/desktop-customize.sh"
out="$(printf '\n\n\n\n' | PATH="$SCRATCH/bin:$PATH" timeout 30 script -qec "$customize" /dev/null 2>&1)"
assert_contains "at a terminal, it waits for Enter after the prompts" "$out" "Press Enter to close."
out="$(PATH="$SCRATCH/bin:$PATH" timeout 30 script -qec "$customize --apply" /dev/null </dev/null 2>&1)"
assert_contains "--apply at a terminal finishes" "$out" "Applied."
assert_not_contains "...without waiting" "$out" "Press Enter"

# Enter at every question keeps what's there. With nothing saved, that's
# what the desktop does now.
keep() { printf '\n\n\n' | PATH="$SCRATCH/bin:$PATH" bash ../../files/desktop-customize.sh 2>&1; }
rm -f "$CONF"; cp ../../desktops/wayfire/wayfire.ini.tmpl "$INI"
out="$(keep)"
assert_contains "with nothing saved, no startup terminal is shown as off" "$out" "Startup terminal: off"
assert_eq "...and Enter doesn't add one" "$(terminal_lines)" "0"
apply WANT_TERMINAL=y; rm -f "$CONF"
out="$(keep)"
assert_contains "one the desktop already opens is shown as on" "$out" "Startup terminal: on"
assert_eq "...and Enter keeps it" "$(terminal_lines)" "1"

printf '%s\n' WANT_TERMINAL=y WANT_WEATHER=n "WEATHER_LOC=''" "WEATHER_LAT=''" "WEATHER_LON=''" \
  WANT_CLOCK=y "CLOCK_SPEC='UTC:Etc/UTC;TOK:Asia/Tokyo'" > "$CONF"
cp "$CONF" "$SCRATCH/conf.before"; keep >/dev/null
out="$(keep)"
assert_contains "saved clocks are shown" "$out" "Extra clocks: UTC Etc/UTC, TOK Asia/Tokyo"
saved_choices() { ( source "$1"; echo "$WANT_TERMINAL $WANT_WEATHER $WANT_CLOCK $CLOCK_SPEC" ); }
assert_eq "...and Enter leaves every saved choice as it was" "$(saved_choices "$CONF")" "$(saved_choices "$SCRATCH/conf.before")"

summarize_and_exit
