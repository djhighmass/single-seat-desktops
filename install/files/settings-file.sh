# shellcheck shell=bash
# Where an account's saved desktop choices live, under their current and old file names.
# Sourced by desktop-customize.sh, backup-user.sh, restore-user.sh and the installer.

OLD_SETTINGS_NAME=wayfire-customize.conf   # before the choices were desktop-neutral

# saved_settings NEW OLD: print the saved choices' file (NEW if it exists, else OLD); fail if neither does.
saved_settings() {
  if [ -f "$1" ]; then echo "$1"; elif [ -f "$2" ]; then echo "$2"; else return 1; fi
}

# copy_settings SRC DST [-p]: DST is replaced only by a complete copy, else it stays as it was.
# Without -p the copy is the owner's alone, whatever mode SRC has.
copy_settings() {
  local tmp   # its own per launch
  tmp="$(mktemp "$2.XXXXXX")" && cp ${3:+"$3"} "$1" "$tmp" && mv -T "$tmp" "$2" || { rm -f "${tmp:-}"; echo "could not copy $1 to $2" >&2; return 1; }
}

# adopt_old_settings NEW OLD: if only OLD exists, copy it to NEW (OLD stays).
# A partial NEW would be taken as the saved choices, hence copy_settings.
adopt_old_settings() {
  [ ! -f "$1" ] && [ -f "$2" ] || return 0
  copy_settings "$2" "$1" -p   # keep who can read it
}
