# shellcheck shell=bash
# Where an account's saved desktop choices live, under their current and old file names.
# Sourced by desktop-customize.sh, backup-user.sh, restore-user.sh and the installer.

OLD_SETTINGS_NAME=wayfire-customize.conf   # before the choices were desktop-neutral

# saved_settings NEW OLD: print the saved choices' file (NEW if it exists, else OLD); fail if neither does.
saved_settings() {
  if [ -f "$1" ]; then echo "$1"; elif [ -f "$2" ]; then echo "$2"; else return 1; fi
}

# adopt_old_settings NEW OLD: if only OLD exists, copy it to NEW (OLD stays).
adopt_old_settings() {
  local new="$1" old="$2" tmp
  [ ! -f "$new" ] && [ -f "$old" ] || return 0
  # Rename only after a complete copy (a partial $new would be taken as the saved choices); own temp file per launch.
  tmp="$(mktemp "$new.XXXXXX")" && cp -p "$old" "$tmp" && mv "$tmp" "$new" || { rm -f "${tmp:-}"; echo "could not copy $old to $new" >&2; return 1; }
}
