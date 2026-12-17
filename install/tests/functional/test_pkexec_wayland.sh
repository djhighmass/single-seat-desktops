#!/bin/bash
# FUNCTIONAL TEST (needs sudo). Proves the actual mechanism
# pkexec-wayland-helper depends on: given a caller's XDG_RUNTIME_DIR and
# WAYLAND_DISPLAY passed as arguments (not inherited environment -- that
# part is what plain pkexec strips), a process running as root can
# actually connect to the caller's live compositor and not just start.
# Runs a real client (wlr-randr, which only lists outputs) against WHICHEVER
# compositor actually owns the display right now -- droid's weston if nobody's
# switched away from it, or an onboarded user's live seat-desktop-*.service
# otherwise: only one compositor is ever live at a time on this box, and it can
# legitimately be someone's desktop mid-session. It reports "failed to connect"
# when it can't reach one, which is what distinguishes "the env got through"
# from "it didn't", not just whether it happened to exit 0.
#
# Stops short of the interactive polkit password dialog itself, which
# can't be scripted without hardcoding a password.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_pkexec_wayland:"

if [ ! -x /usr/local/bin/pkexec-wayland-helper ]; then
  echo "  skip - pkexec-wayland-helper isn't installed on this system yet"
  exit 0
fi

find_live_compositor_user() {
  local host_user host_uid
  host_user="$(loginctl list-sessions --no-legend 2>/dev/null | awk '$4=="seat0"{print $3; exit}')"
  if [ -n "$host_user" ]; then
    host_uid="$(id -u "$host_user")"
    sudo -n -u "$host_user" env "XDG_RUNTIME_DIR=/run/user/$host_uid" \
      systemctl --user is-active --quiet weston.service 2>/dev/null && { echo "$host_user"; return; }
  fi
  local unit target_user
  unit="$(sudo -n systemctl list-units 'seat-desktop-*.service' 'wayfire-*.service' --no-legend 2>/dev/null | awk '{print $1; exit}')"
  [ -n "$unit" ] || return 1
  target_user="${unit#seat-desktop-}"; target_user="${target_user#wayfire-}"
  target_user="${target_user%.service}"
  echo "$target_user"
}

HOST_USER="$(find_live_compositor_user)"
if [ -z "$HOST_USER" ]; then
  echo "  skip - no live compositor found (neither droid's weston nor any onboarded user's wayfire is active)"
  exit 0
fi
HOST_UID="$(id -u "$HOST_USER")"
SOCKET="$(sudo -n ls "/run/user/$HOST_UID" 2>/dev/null | grep -E '^wayland-[0-9]+$' | head -1)"
if [ -z "$SOCKET" ]; then
  echo "  skip - no live Wayland socket found for $HOST_USER"
  exit 0
fi

NO_COMPOSITOR='failed to connect'

# --- with the env correctly re-exported, a Wayland client should connect ---
# wlr-randr with no arguments only lists the outputs, so nothing on that
# (possibly someone's live) desktop changes.
out="$(sudo -n timeout 3 /usr/local/bin/pkexec-wayland-helper "/run/user/$HOST_UID" "$SOCKET" wlr-randr 2>&1)"
status=$?
assert_not_contains "given the caller's real Wayland env, the client actually connects" \
  "$out" "$NO_COMPOSITOR"
# 124 is timeout's "stopped it". Any other status is fine: a compositor without
# output management makes wlr-randr print a message and fail.
assert_eq "...and it finished, not stopped by the timeout" "$([ "$status" -ne 124 ] && echo yes)" "yes"
assert_eq "...and it printed something" "$([ -n "$out" ] && echo yes)" "yes"

# --- sanity check: the same command with an empty display should fail the same way plain pkexec does ---
out="$(sudo -n timeout 3 /usr/local/bin/pkexec-wayland-helper "/run/user/$HOST_UID" "" wlr-randr 2>&1)"
assert_contains "without a display at all, it fails the same way plain pkexec would" \
  "$out" "$NO_COMPOSITOR"

summarize_and_exit
