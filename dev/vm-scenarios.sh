#!/bin/bash
# Switching desktops in the test VM, as the phone's host account does. Run by `vm-test.sh test`;
# against a VM left by `vm-test.sh start`, run it as: VM_TEST=dev/vm-test.sh bash dev/vm-scenarios.sh
#
# No -e: every scenario runs and summarize_and_exit reports the total.
set -uo pipefail
VM_TEST="$(realpath "${VM_TEST:?set VM_TEST to vm-test.sh}")"
source "$(dirname "${BASH_SOURCE[0]}")/../install/tests/lib/testlib.sh"

vm() { "$VM_TEST" ssh "$@"; }
weston() { vm droid 'systemctl --user is-active weston.service'; }
desktop() { vm root "systemctl is-active seat-desktop-$1.service"; }
compositor() { vm root "pgrep -u $1 -x labwc >/dev/null && echo running || echo none"; }
# What a new Terminal tab does: a droid login shell, which starts weston 3 s later.
tab() { vm droid -tt 'bash -ilc "sleep 8"' </dev/null >/dev/null 2>&1 & }
switch_to() { vm droid "setsid -f /usr/local/bin/switch-desktop.sh $1 >>/tmp/switch-desktop.log 2>&1"; }
stop_desktops() { vm root "systemctl stop 'seat-desktop-*.service'"; }

# until <seconds> <wanted output> <command...>; prints what it last saw
until_() {
  local n="$1" want="$2" got=""; shift 2
  for _ in $(seq "$n"); do
    got="$("$@" 2>/dev/null)"
    [ "$got" = "$want" ] && break
    sleep 1
  done
  echo "$got"
}

desktop_up() { # scenario user
  assert_eq "$1: $2's desktop is running" "$(until_ 30 active desktop "$2")" active
  assert_eq "$1: ...its compositor too" "$(until_ 10 running compositor "$2")" running
  sleep 6   # past a late exit of the compositor
  assert_eq "$1: ...still, after a few seconds" "$(desktop "$2")" active
  assert_eq "$1: ...and weston is not" "$(weston)" inactive
}

on_weston() { # scenario
  assert_eq "$1: weston is back" "$(until_ 30 active weston)" active
}

new_tab() { tab; on_weston "$1"; wait; } # scenario

reset() { # back to weston, whatever the last scenario left
  local state
  stop_desktops
  state="$(until_ 10 active weston)"   # the switch script brings it back itself
  vm droid 'pkill -f "[s]witch-desktop.sh"; true'
  [ "$state" = active ] || { tab; until_ 20 active weston >/dev/null; wait; }
}

echo "vm-scenarios:"

new_tab "a Terminal tab after boot"

reset; switch_to alice
desktop_up "a switch" alice
stop_desktops
on_weston "the desktop stopped"

reset; switch_to alice
desktop_up "before a compositor crash" alice
vm root 'pkill -9 -u alice -x labwc'
on_weston "the compositor crashed"

reset; switch_to alice
desktop_up "before a second switch" alice
switch_to bob
desktop_up "a second switch" bob
assert_eq "a second switch: the first desktop stopped" "$(desktop alice)" inactive
stop_desktops
on_weston "after two switches"

reset; switch_to alice
desktop_up "before killing the switch script" alice
assert_success "the switch script is there to kill" -- vm droid 'pkill -9 -f "[s]witch-desktop.sh"'
stop_desktops
new_tab "the switch script was killed: a new tab"

reset; switch_to alice
desktop_up "before a reboot" alice
assert_success "the VM reboots" -- "$VM_TEST" reboot
new_tab "after a reboot: a new tab"

summarize_and_exit
