#!/bin/bash
# The background: a picture chosen with set-background.sh shows on screen. Runs after test_panel (it changes wf-shell.ini, which stops the panel widgets from showing).
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

# pixel <x> <y>: the colour on screen there, as hex rgb.
pixel() { as_ut grim -g "$1,$2 1x1" -t ppm - | tail -c3 | od -An -tx1 | tr -d ' \n'; }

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
summarize_and_exit
