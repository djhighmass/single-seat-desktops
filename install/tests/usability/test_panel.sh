#!/bin/bash
# The panel: free space, update status, clock, then weather and extra clocks.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

text="$(panel_text)"; echo "  panel reads: $text"
assert_contains "the panel shows free space" "$text" "free"
# OCR sometimes drops the spaces ("uptodate"), so compare without them.
assert_contains "...and the update status" "${text// /}" "uptodate"
now="$(date '+%H:%M')"; before="$(date -d '1 minute ago' '+%H:%M')"
case "$text" in *"$now"*|*"$before"*) pass "...and the local time" ;; *) fail "...and the local time (wanted $now in: $text)" ;; esac

# --- weather (from fake data) and extra clocks, set up the way a user would: the saved choices, applied ---
as_ut bash -c 'cat > ~/.config/desktop-settings.conf' <<'CONF'
WANT_TERMINAL=n
WANT_WEATHER=y
WEATHER_LOC='Testville'
WEATHER_LAT='10.0'
WEATHER_LON='20.0'
WANT_CLOCK=y
CLOCK_SPEC='UTC:Etc/UTC;TOK:Asia/Tokyo'
CONF
as_ut /usr/local/bin/desktop-customize.sh --apply >/dev/null 2>&1
mkdir -p "$SCRATCH/bin"
cat > "$SCRATCH/bin/curl" <<'STUB'
#!/bin/bash
echo '{"current_weather":{"temperature":21.4,"weathercode":1,"is_day":1}}'
STUB
chmod 755 "$SCRATCH/bin" "$SCRATCH/bin/curl"
as_ut env PATH="$SCRATCH/bin:$PATH" bash "$UT_HOME/.local/bin/owf-update-weather.sh"
# the widgets refresh every few seconds
# "21" as a number of its own, not the start of a clock like 21:05.
TEMP='(^|[^0-9:])21([^0-9:]|$)'
panel_has_widgets() { text="$(panel_text)"; grep -Eq "$TEMP" <<<"$text" && [[ $text == *TOK* ]]; }
wait_for 30 panel_has_widgets
echo "  panel reads: $text"
shot panel-widgets
if grep -Eq "$TEMP" <<<"$text"; then pass "the weather widget shows the fake temperature"; else fail "the weather widget shows the fake temperature (in: $text)"; fi
assert_contains "the first extra clock is labelled" "$text" "UTC"
assert_contains "the second extra clock is labelled" "$text" "TOK"
assert_contains "the local clock is still there" "$text" "$(date +%A)"
summarize_and_exit
