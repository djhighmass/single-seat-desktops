#!/bin/bash
# The background: a picture chosen with set-background.sh shows on screen. Runs after test_panel (it replaces the saved choices and the background).
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin


python3 - "$SCRATCH/red.png" <<'PY'
import struct, sys, zlib
w = h = 64
raw = b"".join(b"\x00" + b"\xff\x00\x00" * w for _ in range(h))
def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))
PY
chmod 644 "$SCRATCH/red.png"
as_ut /usr/local/bin/set-background.sh --file "$SCRATCH/red.png" >/dev/null 2>&1
wait_for 10 '[ "$(pixel 640 360)" = ff0000 ]'
assert_eq "the chosen picture is on screen" "$(pixel 640 360)" "ff0000"
assert_file_exists "...and kept as the user's background" "$UT_HOME/.config/background.png"

# Choices applied after a background was picked still reach the panel.
as_ut bash -c 'printf "%s\n" WANT_TERMINAL=n WANT_WEATHER=n WANT_CLOCK=y "CLOCK_SPEC=PAR:Europe/Paris" > ~/.config/desktop-settings.conf'
as_ut /usr/local/bin/desktop-customize.sh --apply >/dev/null 2>&1
wait_for 30 '[[ $(panel_text) == *PAR* ]]'
text="$(panel_text)"
assert_contains "an extra clock added after the background shows on the panel" "$text" "PAR"
assert_contains "...beside the panel's own items" "$text" "free"
summarize_and_exit
