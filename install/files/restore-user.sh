#!/bin/bash
# restore-user.sh <archive> -- restores a backup-user.sh archive onto
# this account and re-applies it. Works for rebuilding your own
# environment after a reset, or moving to entirely new hardware --
# nothing in the archive references a username or home path, so it
# doesn't matter if the account name is different from wherever the
# backup came from.
#
# Run the core installer for this account first (it needs the desktop's
# base config already in place to apply preferences on top of).
# Doesn't need root: it only touches your own $HOME and re-invokes
# desktop-customize.sh/set-background.sh, neither of which need it either.

# No -e: `[ -f "$STAGE/timezone" ] && cp ...` below is a bare && with
# no || fallback -- an archive that simply never had a timezone file
# (a normal, expected shape, e.g. from an older backup) makes that
# line's own exit status nonzero. -e would abort the whole restore
# right there instead of moving on to the conf-file and background
# restores that follow, which are each already guarded by a proper if.
set -uo pipefail
rc=0

SUPPORT="${SUPPORT:-/usr/local/lib/desktop-customize}"
# shellcheck source=settings-file.sh
source "$SUPPORT/settings-file.sh" || { echo "no $SUPPORT/settings-file.sh -- run the core installer first" >&2; exit 1; }

ARCHIVE="${1:?usage: restore-user.sh <archive>}"
[ -f "$ARCHIVE" ] || { echo "no such file: $ARCHIVE" >&2; exit 1; }

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
tar -C "$STAGE" -xzf "$ARCHIVE" || { echo "could not read $ARCHIVE -- nothing was restored" >&2; exit 1; }

mkdir -p "$HOME/.config"
[ -f "$STAGE/timezone" ] && cp "$STAGE/timezone" "$HOME/.config/timezone"

# Older archives hold the settings under their old name.
if f="$(saved_settings "$STAGE/desktop-settings.conf" "$STAGE/$OLD_SETTINGS_NAME")"; then
  copy_settings "$f" "$HOME/.config/desktop-settings.conf" &&
    /usr/local/bin/desktop-customize.sh --apply || rc=1
else
  echo "no saved customization in this archive -- leaving current settings as they are"
fi

if [ -f "$STAGE/background.png" ]; then
  /usr/local/bin/set-background.sh --file "$STAGE/background.png" || rc=1
fi

if [ "$rc" -ne 0 ]; then
  echo "restored from $ARCHIVE, but some of it could not be applied (see above)" >&2
  exit 1
fi
echo "restored from $ARCHIVE"
