#!/bin/bash
# The updater app: after a desktop restart the panel has its icon, and the icon's "Install updates"
# opens Package Updater. Needs the network (apt installs the app). The indicator first checks for
# updates three minutes after it starts, so this test is slow. It runs late: it leaves an
# update pending and its icon in the panel.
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

if ! /repo/apps/install.sh updater >/tmp/apps.log 2>&1; then tail -5 /tmp/apps.log; fail "apps/install.sh updater"; summarize_and_exit; exit; fi
desktop_stop; desktop_start
assert_success "the indicator starts with the desktop" wait_for 30 'pgrep -u "$UT" -f package-update-indicator >/dev/null'

# The icon is the panel's last item: the screen's right edge.
if [ "$DESK" = wayfire ]; then icon="1255 25"; item="1180 70"; else icon="1268 15"; item="1196 46"; fi
open_updater() {
  pgrep -u "$UT" -f gpk-update-viewer >/dev/null && return 0
  inp key Escape; click $icon; sleep 2; shot updater-menu; click $item; sleep 3
  pgrep -u "$UT" -f gpk-update-viewer >/dev/null
}
opened=n; for _ in $(seq 30); do open_updater && { opened=y; break; }; sleep 8; done
assert_eq "the panel icon's Install updates opens Package Updater" "$opened" "y"
screen_text() { as_ut grim -s 2 "$SHOTS/updater.png" && tesseract "$SHOTS/updater.png" - --psm 11 -c thresholding_method=2 2>/dev/null; }
wait_for 40 'text="$(screen_text)"; [[ $text == *dummy* ]]'
assert_contains "...which lists the waiting update" "$text" "dummy"

pkill -u "$UT" -f gpk-update-viewer
summarize_and_exit
