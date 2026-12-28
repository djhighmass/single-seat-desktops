#!/bin/bash
# The updater app: after a desktop restart the panel has its icon, and the icon's "Install updates"
# opens Package Updater. Needs the network (apt installs the app). The indicator first checks for
# updates three minutes after it starts, or 30 seconds after PackageKit says the package lists
# changed. It runs late: it leaves an update pending and its icon in the panel.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

# An update that is certainly there: a dummy package with a newer version in a local repository.
repo=/tmp/usability-repo; mkdir -p "$repo"
package() {
  local d; d="$(mktemp -d)"; chmod 755 "$d"; mkdir "$d/DEBIAN"
  printf 'Package: usability-dummy\nVersion: %s\nArchitecture: all\nMaintainer: t <t@localhost>\nDescription: dummy\n' "$1" > "$d/DEBIAN/control"
  dpkg-deb -b "$d" "$repo/dummy_$1.deb" >/dev/null
}
package 1.0; dpkg -i "$repo/dummy_1.0.deb" >/dev/null; rm "$repo/dummy_1.0.deb"; package 2.0
{ dpkg-deb -f "$repo/dummy_2.0.deb"; echo "Filename: ./dummy_2.0.deb"; echo "Size: $(stat -c %s "$repo/dummy_2.0.deb")"
  echo "SHA256: $(sha256sum "$repo/dummy_2.0.deb" | cut -d' ' -f1)"; } > "$repo/Packages"
echo "deb [trusted=yes] file:$repo ./" > /etc/apt/sources.list.d/zz-usability.list

if ! /repo/apps/install.sh updater >/tmp/apps.log 2>&1; then tail -5 /tmp/apps.log; stop "apps/install.sh updater"; fi
desktop_stop; desktop_start; started=$SECONDS
assert_success "the indicator starts with the desktop" wait_for 30 'pgrep -u "$UT" -f package-update-indicator >/dev/null'
sleep 5   # for it to be listening; then refresh as the daily run does
apt-get update >/tmp/refresh.log 2>&1 || { tail -5 /tmp/refresh.log; stop "refreshing the package lists"; }

open_updater() {
  pgrep -u "$UT" -f gpk-update-viewer >/dev/null && return 0
  inp key Escape; click $UPDATER_AT; sleep 2; shot updater-menu; box="$(find_text '^Install')" || return 1
  click_middle "$box"; sleep 3
  pgrep -u "$UT" -f gpk-update-viewer >/dev/null
}
# (stop short of the three minute check, so a refresh that went unheard fails)
opened=n; while [ $((SECONDS - started)) -lt 150 ]; do open_updater && { opened=y; break; }; sleep 8; done
assert_eq "after the refresh, the panel icon's Install updates opens Package Updater" "$opened" "y"
wait_for 40 'text="$(ocr 11 "" $ON_COLOUR)"; [[ $text == *dummy* ]]'
shot updater
assert_contains "...which lists the waiting update" "$text" "dummy"

pkill -u "$UT" -f gpk-update-viewer
summarize_and_exit
