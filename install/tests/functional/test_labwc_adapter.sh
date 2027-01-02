#!/bin/bash
# FUNCTIONAL TEST -- the labwc adapter: the startup terminal, weather and extra clocks are applied
# through the real desktop-customize.sh to labwc's autostart and the panel's genmon settings,
# re-applying and turning them off leaves everything else alone, and the setup script writes
# a complete account (with root or passwordless sudo).
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_labwc_adapter:"

FILES="$(cd ../.. && pwd)/files"
ADAPTER_SRC="$(cd ../.. && pwd)/desktops/labwc"
export HOME="$SCRATCH/home"
mkdir -p "$HOME/.config" "$SCRATCH/bin"
use_support labwc
export PATH="$SCRATCH/bin:$PATH"
printf '#!/bin/sh\nexit 0\n' > "$SCRATCH/bin/systemctl"; chmod +x "$SCRATCH/bin/systemctl"
# No panel is found, so the real one (if this runs in a live session) is left alone.
printf '#!/bin/sh\nexit 1\n' > "$SCRATCH/bin/pgrep"; chmod +x "$SCRATCH/bin/pgrep"

export PHONE_MODEL="$SCRATCH/phone-model"   # none, whatever this machine has
export AUTOSTART="$HOME/.config/labwc/autostart" GENMON_DIR="$HOME/.config/xfce4/panel"
CONF="$HOME/.config/desktop-settings.conf"
unset WAYLAND_DISPLAY

# --- not set up yet ---
assert_failure "an account with no labwc files is not ready" -- "$SUPPORT/adapter" apply --ready
mkdir -p "$(dirname "$AUTOSTART")"
printf 'dex --autostart --environment labwc &\nmy-own-program &\n' > "$AUTOSTART"
autostart_before="$(cat "$AUTOSTART")"
assert_success "...and one with an autostart file is" -- "$SUPPORT/adapter" apply --ready
assert_eq "no startup terminal is detected before the choice" "$("$SUPPORT/adapter" apply --detect)" "n"

assert_contains "it lists the phones it knows" "$("$SUPPORT/adapter" apply --phones)" "Pixel 9 Pro XL"

# --- the choices, applied ---
cat > "$CONF" <<'EOC'
WANT_TERMINAL=y
WANT_WEATHER=y
WEATHER_LOC='Testville'
WEATHER_LAT='10.0'
WEATHER_LON='20.0'
WANT_CLOCK=y
CLOCK_SPEC='UTC:Etc/UTC;TOK:Asia/Tokyo'
EOC
cp "$CONF" "$SCRATCH/conf.full"
# answers: no, no, no to the other choices, then yes, and turn the corners off
printf 'n\nn\nn\ny\nn\n' | bash "$FILES/desktop-customize.sh" >/dev/null 2>&1
assert_contains "turning the panel's corner fit off is saved" "$(cat "$CONF")" "PANEL_CORNERS=n"
assert_contains "...with the other choices kept" "$(cat "$CONF")" "CLOCK_SPEC=UTC"
cp "$SCRATCH/conf.full" "$CONF"
out="$(bash "$FILES/desktop-customize.sh" --apply 2>&1)"
assert_eq "applying the choices succeeds" "$?" "0"
assert_eq "a startup terminal is in the autostart file once" "$(grep -c 'x-terminal-emulator' "$AUTOSTART")" "1"
assert_eq "...and detected" "$("$SUPPORT/adapter" apply --detect)" "y"
assert_contains "...and the user's own lines are kept" "$(cat "$AUTOSTART")" "my-own-program &"
assert_contains "the weather item runs the weather helper, its output in <txt>" "$(cat "$GENMON_DIR/genmon-7.rc")" "panel-weather.sh"
assert_contains "...wrapped so the panel shows it" "$(cat "$GENMON_DIR/genmon-7.rc")" "<txt>"
# The panel reads the output as markup: what the helper prints must come out escaped.
printf '#!/bin/sh\necho "Rain & wind <5> it'"'"'s"\n' > "$HOME/.local/bin/panel-weather.sh"
shown="$(eval "$(grep '^Command=' "$GENMON_DIR/genmon-7.rc" | cut -d= -f2-)")"
assert_eq "...and its output is escaped for the panel's markup" "$shown" "<txt>Rain &amp; wind &lt;5&gt; it's </txt>"
# A home with a space in its path: the helper still runs as one command.
SP="$SCRATCH/sp ace"; mkdir -p "$SP/.config/labwc" "$SP/.config/xfce4/panel" "$SP/.local/bin"
: > "$SP/.config/labwc/autostart"
cp "$CONF" "$SP/.config/desktop-settings.conf"
HOME="$SP" GENMON_DIR="$SP/.config/xfce4/panel" AUTOSTART="$SP/.config/labwc/autostart" bash "$FILES/desktop-customize.sh" --apply >/dev/null 2>&1
printf '#!/bin/sh\necho hello\n' > "$SP/.local/bin/panel-weather.sh"
assert_eq "...also from a home whose path has a space" "$(eval "$(grep '^Command=' "$SP/.config/xfce4/panel/genmon-7.rc" | cut -d= -f2-)")" "<txt>hello </txt>"
assert_contains "the extra clocks item runs the clock helper" "$(cat "$GENMON_DIR/genmon-8.rc")" "panel-extraclock.sh"
assert_contains "...with no label" "$(cat "$GENMON_DIR/genmon-8.rc")" "UseLabel=0"

# --- the same again changes nothing ---
bash "$FILES/desktop-customize.sh" --apply >/dev/null 2>&1
assert_eq "applying twice leaves one startup terminal" "$(grep -c 'x-terminal-emulator' "$AUTOSTART")" "1"

# --- the choices off ---
printf 'WANT_TERMINAL=n\nWANT_WEATHER=n\nWANT_CLOCK=n\n' > "$CONF"
bash "$FILES/desktop-customize.sh" --apply >/dev/null 2>&1
assert_eq "turning them off restores the autostart file exactly" "$(cat "$AUTOSTART")" "$autostart_before"
assert_eq "...and no terminal is detected" "$("$SUPPORT/adapter" apply --detect)" "n"
assert_eq "...and the weather item shows nothing" "$(grep '^Command=' "$GENMON_DIR/genmon-7.rc")" "Command=printf <txt></txt>"
assert_eq "...and so does the extra clocks item" "$(grep '^Command=' "$GENMON_DIR/genmon-8.rc")" "Command=printf <txt></txt>"

# --- a failed write is reported, not hidden ---
printf 'WANT_TERMINAL=n\nWANT_WEATHER=n\nWANT_CLOCK=n\n' > "$CONF"
out="$(GENMON_DIR=/proc/none/genmon bash "$FILES/desktop-customize.sh" --apply 2>&1)"; rc=$?
assert_eq "an apply that cannot write the panel files fails" "$rc" "1"
assert_contains "...and says so, not 'Applied.'" "$out" "Some of it failed"

# --- a running panel that cannot be stopped is not written over ---
# (a process that is not dumpable: its environment cannot be read, even by its owner)
python3 -c 'import ctypes, time; ctypes.CDLL(None).prctl(4, 0); time.sleep(60)' & hidden=$!
wait_hidden() { for _ in $(seq 20); do { : < "/proc/$hidden/environ"; } 2>/dev/null || return 0; sleep 0.1; done; return 1; }
if wait_hidden; then
  mkdir -p "$SCRATCH/bin2"; printf '#!/bin/sh\necho %s\n' "$hidden" > "$SCRATCH/bin2/pgrep"; chmod +x "$SCRATCH/bin2/pgrep"
  before="$(cat "$GENMON_DIR"/genmon-7.rc "$GENMON_DIR"/genmon-8.rc)"
  assert_failure "a panel whose environment cannot be read fails the apply" -- env PATH="$SCRATCH/bin2:$PATH" WANT_TERMINAL=n WEATHER_CMD="" CLOCK_CMD="/x/clock.sh" "$SUPPORT/adapter" apply
  assert_eq "...and leaves the panel files as they were" "$(cat "$GENMON_DIR"/genmon-7.rc "$GENMON_DIR"/genmon-8.rc)" "$before"
else
  echo "  skip - the test process stays readable here (root with ptrace rights)"
fi
kill "$hidden" 2>/dev/null

# --- the background: nothing to restart outside a session, and no failure ---
assert_success "showing a background outside a session is not an error" -- "$SUPPORT/adapter" apply --background "$SCRATCH/none.png"
printf 'fakeimage' > "$HOME/.config/background.png"
assert_contains "...and says when the picture shows" \
  "$("$SUPPORT/adapter" apply --background "$SCRATCH/none.png")" "the picture is saved -- it shows the next time this desktop starts"
assert_success "picking the saved background again works" -- bash "$FILES/set-background.sh" --file "$HOME/.config/background.png"

# --- after a display change the panel is restarted, once for changes that come together ---
printf '#!/bin/sh\necho "$*" >> "%s"\n' "$SCRATCH/panel.log" > "$SCRATCH/bin/xfce4-panel"; chmod +x "$SCRATCH/bin/xfce4-panel"
export XDG_RUNTIME_DIR="$SCRATCH/run"; mkdir -p "$XDG_RUNTIME_DIR"
printf '#!/bin/sh\nexit 0\n' > "$SCRATCH/bin/kanshi"; chmod +x "$SCRATCH/bin/kanshi"
# (so the real panel's settings, if this runs in a live session, are never reached)
printf '#!/bin/sh\nexit 1\n' | tee "$SCRATCH/bin/wlr-randr" > "$SCRATCH/bin/xfconf-query"
chmod +x "$SCRATCH/bin/wlr-randr" "$SCRATCH/bin/xfconf-query"
"$SUPPORT/adapter" watch-displays
"$SUPPORT/adapter" displays-changed
assert_eq "kanshi's own start restarts nothing" "$(cat "$SCRATCH/panel.log" 2>/dev/null)" ""
"$SUPPORT/adapter" displays-changed & sleep 1; "$SUPPORT/adapter" displays-changed; wait
assert_eq "two changes straight after it restart the panel once" "$(cat "$SCRATCH/panel.log")" "-r"
: > "$SCRATCH/panel.log"
"$SUPPORT/adapter" watch-displays
echo 0 > "$XDG_RUNTIME_DIR/displays-watched"   # as if started long ago, with nothing run then
# (a stand-in xfconf-query, to see that the change fits the panel too)
printf '#!/bin/sh\nif [ "${5:-}" = -s ]; then echo "$6" >> "%s"; else case "$4" in */position) echo "p=6;x=0;y=0";; *) echo 100;; esac; fi\n' "$SCRATCH/fit.log" > "$SCRATCH/bin/xfconf-query"
printf '#!/bin/sh\nprintf "  Physical size: 70x150 mm\\n    1008x2244 px, 60 Hz (current)\\n"\n' > "$SCRATCH/bin/wlr-randr"
chmod +x "$SCRATCH/bin/xfconf-query" "$SCRATCH/bin/wlr-randr"
cp "$CONF" "$SCRATCH/conf.kept"; echo PANEL_CORNERS=y > "$CONF"
XDG_STATE_HOME="$SCRATCH/state0" "$SUPPORT/adapter" displays-changed
assert_contains "...and fits the panel to the screen" "$(cat "$SCRATCH/fit.log" 2>/dev/null)" "85"
assert_eq "a first change long after the start restarts it" "$(cat "$SCRATCH/panel.log")" "-r"

# --- on a phone's full screen the panel is shortened, clear of the corners ---
printf '#!/bin/sh\ncat "%s"\n' "$SCRATCH/randr" > "$SCRATCH/bin/wlr-randr"
cat > "$SCRATCH/bin/xfconf-query" <<EOF
#!/bin/sh
f="$SCRATCH/\$(basename "\$4")"
case "\$4" in */position) [ "\${5:-}" != -s ] || [ ! -e "$SCRATCH/stuck" ] || exit 1 ;; esac
if [ "\${5:-}" = -s ]; then echo "\$6" > "\$f"; else cat "\$f"; fi
EOF
chmod +x "$SCRATCH/bin/wlr-randr" "$SCRATCH/bin/xfconf-query"
screen() { printf '  Physical size: %s mm\n  Modes:\n    800x500 px\n    %s px, 60.0 Hz (preferred, current)\n' "$1" "$2" > "$SCRATCH/randr"; }
fitted() { "$SUPPORT/adapter" watch-displays; echo "$(cat "$SCRATCH/length") $(cat "$SCRATCH/position")"; }
export XDG_STATE_HOME="$SCRATCH/state"
echo 100 > "$SCRATCH/length"; echo 'p=6;x=0;y=0' > "$SCRATCH/position"
rm "$CONF"
screen 300x190 1920x1200; assert_eq "on a monitor the panel is left as it is" "$(fitted)" "100 p=6;x=0;y=0"
screen 70x150 1008x1865;  assert_eq "...and in a window on the phone" "$(fitted)" "100 p=6;x=0;y=0"
screen 70x140 1008x2122;  assert_eq "...even one nearly the screen's size" "$(fitted)" "100 p=6;x=0;y=0"
screen 300x520 1080x2400;  assert_eq "...and on a monitor with a phone's pixels" "$(fitted)" "100 p=6;x=0;y=0"
screen 70x150 1008x2244;  assert_eq "on the phone's full screen it is shorter, and centred" "$(fitted)" "85 p=9;x=0;y=0"
screen 150x70 2244x1008;  assert_eq "...by less of its width in landscape" "$(fitted)" "93 p=9;x=0;y=0"
screen 300x190 1920x1200; assert_eq "...and full width again on a monitor" "$(fitted)" "100 p=9;x=0;y=0"
echo 100.000000 > "$SCRATCH/length"
screen 70x150 1008x2244;  assert_eq "a full width stored as a double is fitted too" "$(fitted)" "85 p=9;x=0;y=0"
echo 85 > "$SCRATCH/length"; echo 85 > "$XDG_STATE_HOME/panel-length"
echo PANEL_CORNERS=n > "$CONF"
screen 70x150 1008x2244;  assert_eq "turned off, the full width comes back" "$(fitted)" "100 p=9;x=0;y=0"
rm "$CONF"
screen 65x145 1080x2400;  assert_eq "another listed phone is fitted too" "$(fitted)" "84 p=9;x=0;y=0"
screen 70x150 1344x2992;  assert_eq "...and one set to full resolution" "$(fitted)" "85 p=9;x=0;y=0"
echo "Pixel 9" > "$PHONE_MODEL"
screen 70x150 1008x2244;  assert_eq "a known model counts only its own screen sizes" "$(fitted)" "100 p=9;x=0;y=0"
screen 65x145 1080x2424;  assert_eq "...which are fitted" "$(fitted)" "84 p=9;x=0;y=0"
echo "Galaxy S25" > "$PHONE_MODEL"
assert_eq "...another make gets the full width" "$(fitted)" "100 p=9;x=0;y=0"
echo "Pixel 10 Pro" > "$PHONE_MODEL"
assert_eq "...and a Pixel that isn't listed goes by the screen's size" "$(fitted)" "84 p=9;x=0;y=0"
rm "$PHONE_MODEL"
echo 60 > "$SCRATCH/length"
screen 70x150 1008x2244;  assert_eq "a length of one's own is left alone" "$(fitted)" "60 p=9;x=0;y=0"
echo 84 > "$SCRATCH/length"
screen 300x190 1920x1200; assert_eq "...also when it later equals one the fit once set" "$(fitted)" "84 p=9;x=0;y=0"
printf '%s\n' 'Virtual-1 "a"' '  Physical size: 300x190 mm' '    1920x1200 px, 60 Hz (current)' \
  'Virtual-2 "b"' '  Physical size: 70x150 mm' '    1008x2244 px, 60 Hz (current)' > "$SCRATCH/randr"
echo 100 > "$SCRATCH/length"; assert_eq "only the first display counts" "$(fitted)" "100 p=9;x=0;y=0"
echo 'p=0;x=504;y=900' > "$SCRATCH/position"
screen 70x150 1008x2244;  assert_eq "a panel moved elsewhere is not shortened" "$(fitted)" "100 p=0;x=504;y=900"
echo 85 > "$SCRATCH/length"; echo 'p=9;x=0;y=0' > "$SCRATCH/position"; echo 85 > "$XDG_STATE_HOME/panel-length"
: > "$SCRATCH/randr";      assert_eq "a screen that can't be read changes nothing" "$(fitted)" "85 p=9;x=0;y=0"
echo 100 > "$SCRATCH/length"; echo 'p=6;x=0;y=0' > "$SCRATCH/position"; : > "$SCRATCH/stuck"
screen 70x150 1008x2244;  assert_eq "a panel that can't be centred is not shortened" "$(fitted)" "100 p=6;x=0;y=0"
rm "$SCRATCH/stuck"
assert_eq "...and is fitted the next time" "$(fitted)" "85 p=9;x=0;y=0"
echo 100 > "$SCRATCH/length"
flock "$XDG_STATE_HOME/panel-length.lock" sleep 2 & sleep 0.5
"$SUPPORT/adapter" fit-panel & sleep 0.5
assert_eq "a fit waits while another is running" "$(cat "$SCRATCH/length")" "100"
wait
assert_eq "...and then runs" "$(cat "$SCRATCH/length")" "85"
mv "$SCRATCH/conf.kept" "$CONF"
unset XDG_STATE_HOME
rm "$SCRATCH/bin/xfce4-panel" "$SCRATCH/bin/kanshi" "$SCRATCH/bin/wlr-randr" "$SCRATCH/bin/xfconf-query"

# --- customizing alone does not make an account "configured" (only setup's own files count) ---
P="$SCRATCH/partial"; mkdir -p "$P/.config/labwc" "$P/.config/xfce4/panel"
: > "$P/.config/labwc/autostart"; : > "$P/.config/xfce4/panel/genmon-8.rc"
assert_failure "autostart and the customization's panel files are not a finished setup" -- "$ADAPTER_SRC/setup" configured "$P"

# --- setup: a complete account (needs root, to own the files as the user) ---
SUDO=(); [ "$(id -u)" -eq 0 ] || SUDO=(sudo -n)
U="$(id -un)"   # the setup script gives files to the user and the group of the same name
if ! "${SUDO[@]}" true 2>/dev/null || ! getent group "$U" >/dev/null; then
  echo "  (skipped: the setup script's checks need root or passwordless sudo, and a group named like the user)"
else
  H="$SCRATCH/account"; mkdir -p "$H/.config"
  assert_failure "an account with no labwc files is not configured" -- "$ADAPTER_SRC/setup" configured "$H"
  assert_success "creating the account's files succeeds" -- "${SUDO[@]}" "$ADAPTER_SRC/setup" create "$U" "$H"
  assert_success "...and it is then configured" -- "$ADAPTER_SRC/setup" configured "$H"
  assert_contains "its autostart starts the panel" "$(cat "$H/.config/labwc/autostart")" "xfce4-panel"
  assert_contains "...and the standard startup entries" "$(cat "$H/.config/labwc/autostart")" "dex --autostart --environment labwc"
  assert_eq "its panel layout is well-formed XML" "$(python3 -I -c "import sys,xml.etree.ElementTree as E; E.parse(sys.argv[1]); print('ok')" "$H/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml")" "ok"
  for id in 5 6 7 8; do
    assert_file_exists "the panel's command-output item $id has its settings" "$H/.config/xfce4/panel/genmon-$id.rc"
  done
  assert_contains "the updates item runs the user's own helper" "$(cat "$H/.config/xfce4/panel/genmon-5.rc")" "$H/.local/bin/panel-apt-updates.sh"
  assert_contains "its autostart watches the displays" "$(cat "$H/.config/labwc/autostart")" "adapter watch-displays &"
  assert_contains "...which restarts the panel on a change" "$(cat "$H/.config/kanshi/config")" "adapter displays-changed"

  O="$SCRATCH/older"; mkdir -p "$O/.config/labwc"
  printf 'xfce4-panel &' > "$O/.config/labwc/autostart"   # no newline at the end
  "${SUDO[@]}" "$ADAPTER_SRC/setup" migrate "$U" "$O"; "${SUDO[@]}" "$ADAPTER_SRC/setup" migrate "$U" "$O"
  assert_eq "an earlier setup gains the watch, once" "$(grep -c '^[^ ]*adapter watch-displays &$' "$O/.config/labwc/autostart")" "1"
  assert_file_exists "...with its settings" "$O/.config/kanshi/config"
  assert_contains "...keeping what it had" "$(cat "$O/.config/labwc/autostart")" "xfce4-panel &"

  "${SUDO[@]}" sed -i '/watch-displays/d' "$O/.config/labwc/autostart"   # as if stopped before this line
  echo '# edited' | "${SUDO[@]}" tee -a "$O/.config/kanshi/config" >/dev/null
  "${SUDO[@]}" "$ADAPTER_SRC/setup" migrate "$U" "$O"
  assert_contains "...and a run that stopped half way is finished by the next" "$(cat "$O/.config/labwc/autostart")" "watch-displays"

  assert_contains "...without rewriting its settings" "$(cat "$O/.config/kanshi/config")" "# edited"

  two="$(cat "$H/.config/kanshi/config"; printf 'profile {\n    output * enable\n    output * enable\n    exec /usr/local/lib/desktop-customize/adapter displays-changed\n}')"
  printf '%s\n' "$two" | "${SUDO[@]}" tee "$O/.config/kanshi/config" >/dev/null
  "${SUDO[@]}" "$ADAPTER_SRC/setup" migrate "$U" "$O"
  assert_eq "an earlier setup's profile for two displays is removed" "$(cat "$O/.config/kanshi/config")" "$(cat "$H/.config/kanshi/config")"
  printf '%s\n# mine\n' "$two" | "${SUDO[@]}" tee "$O/.config/kanshi/config" >/dev/null
  "${SUDO[@]}" "$ADAPTER_SRC/setup" migrate "$U" "$O"
  assert_eq "...unless the file has been edited" "$(cat "$O/.config/kanshi/config")" "$two"$'\n# mine'

  K="$SCRATCH/runs-own"; mkdir -p "$K/.config/labwc"
  echo 'kanshi -c mine &' > "$K/.config/labwc/autostart"
  "${SUDO[@]}" "$ADAPTER_SRC/setup" migrate "$U" "$K"
  assert_eq "someone's own running kanshi gets no second one" "$(cat "$K/.config/labwc/autostart")" "kanshi -c mine &"

  N="$SCRATCH/new-own"; mkdir -p "$N/.config/kanshi"; printf 'mine\n# exec adapter displays-changed\n' > "$N/.config/kanshi/config"
  "${SUDO[@]}" "$ADAPTER_SRC/setup" create "$U" "$N"
  assert_eq "a new setup leaves someone's own kanshi settings, a commented-out command of ours among them" \
    "$(cat "$N/.config/kanshi/config")" $'mine\n# exec adapter displays-changed'
  assert_not_contains "...and does not start the watch" "$(cat "$N/.config/labwc/autostart")" "watch-displays"

  W="$SCRATCH/own"; mkdir -p "$W/.config/labwc" "$W/.config/kanshi"
  : > "$W/.config/labwc/autostart"; echo mine > "$W/.config/kanshi/config"
  "${SUDO[@]}" "$ADAPTER_SRC/setup" migrate "$U" "$W"
  assert_eq "someone's own kanshi settings are left alone" "$(cat "$W/.config/kanshi/config" "$W/.config/labwc/autostart")" "mine"

  assert_eq "its files belong to the user" "$(stat -c %U "$H/.config/labwc/autostart" "$H/.config/xfce4/panel/genmon-7.rc" | sort -u)" "$U"
fi

summarize_and_exit
