#!/bin/bash
# set-background.sh [--file <path>] -- change the desktop wallpaper.
#
# With no arguments, opens a GUI file-browse dialog (yad). With --file,
# applies the given image directly, skipping the dialog -- used by
# restore-user.sh to apply a backed-up wallpaper without a human clicking
# through a picker, and is also what makes this script's apply logic
# testable at all without driving a GUI dialog.
#
# Either way: copies the image to ~/.config/background.png and has the
# desktop's adapter show it (apply --background).

# No -e: `picked="$(yad ...)"` below exits nonzero when the user just
# clicks Cancel -- a normal, expected outcome, not an error -- and the
# very next line (`[ -z "$picked" ] && exit 0`) is what's meant to
# handle that cleanly. -e would abort on the assignment itself first,
# before that intended check ever runs.
set -uo pipefail

BG="$HOME/.config/background.png"

if [ "${1:-}" = "--file" ]; then
  picked="${2:?usage: set-background.sh --file <path>}"
else
  picked="$(yad --file-selection --title="Choose a background image" \
    --file-filter="Images | *.png *.jpg *.jpeg *.bmp *.webp" \
    --width=800 --height=600 2>/dev/null)"
fi
[ -z "$picked" ] && exit 0
[ -r "$picked" ] || { echo "can't read '$picked'" >&2; exit 1; }

[ "$picked" -ef "$BG" ] || cp "$picked" "$BG" || { echo "can't save the picture to $BG" >&2; exit 1; }

# The desktop's adapter shows it (and restarts whatever only reads the image at startup).
"${SUPPORT:-/usr/local/lib/desktop-customize}/adapter" apply --background "$BG" || { echo "the picture is saved, but the desktop could not show it" >&2; exit 1; }
