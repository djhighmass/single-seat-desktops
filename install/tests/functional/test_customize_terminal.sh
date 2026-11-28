#!/bin/bash
# FUNCTIONAL TEST -- the startup-terminal choice, through the real
# wayfire-customize.sh: the generated term1 line is then run through a real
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
cp ../../files/wayfire.ini.tmpl "$HOME/.config/wayfire.ini"
echo "[panel]" > "$HOME/.config/wf-shell.ini"
CONF="$HOME/.config/wayfire-customize.conf"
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
  PATH="$SCRATCH/bin:$PATH" bash ../../files/wayfire-customize.sh --apply >/dev/null 2>&1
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

# Answering the prompts saves the current form: terminal yes, the rest no.
printf 'WANT_FOOT=n\nFOOT_SIZE=full\n' > "$CONF"
printf 'y\nn\nn\n' | PATH="$SCRATCH/bin:$PATH" bash ../../files/wayfire-customize.sh >/dev/null 2>&1
assert_contains "a new answer is saved" "$(cat "$CONF")" "WANT_TERMINAL=y"
assert_not_contains "...without the old keys" "$(cat "$CONF")" "FOOT"

# From the menu the answers come from a terminal, which closes when the script
# exits: it waits for Enter. `script` supplies the terminal.
customize="bash $(cd ../../files && pwd)/wayfire-customize.sh"
out="$(printf 'y\nn\nn\n\n' | PATH="$SCRATCH/bin:$PATH" timeout 30 script -qec "$customize" /dev/null 2>&1)"
assert_contains "at a terminal, it waits for Enter after the prompts" "$out" "Press Enter to close."
out="$(PATH="$SCRATCH/bin:$PATH" timeout 30 script -qec "$customize --apply" /dev/null </dev/null 2>&1)"
assert_contains "--apply at a terminal finishes" "$out" "Applied."
assert_not_contains "...without waiting" "$out" "Press Enter"

summarize_and_exit
