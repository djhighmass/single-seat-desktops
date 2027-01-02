#!/bin/bash
# 10-install-wayfire-desktops.sh -- turn already-existing Linux accounts
# into switchable, real-DRM desktops on an Android Linux Terminal
# (Debian/crosvm) box. Run 00-create-users.sh first for any account that
# doesn't exist yet -- this script only wires up accounts that already
# exist, it never creates one.
#
#   sudo ./10-install-wayfire-desktops.sh [--force-new-user-customizations]
#   sudo ./10-install-wayfire-desktops.sh --users=alice,bob [--host=droid] \
#        [--timezone=alice:Europe/Berlin ...] [--force-new-user-customizations]
#
# --users runs with no prompts. The host defaults to droid unless --host
# is given; every named account must be one the interactive picker would
# list (no 'all'); each user's timezone comes from --timezone=USER:TZ or
# the system default. Any invalid value aborts before the system changes.
#
# Model: one "host" account (default droid) stays on weston permanently as
# the stable base. Every other selected account gets its own compositor
# (SEAT_DESKTOP: labwc, the default, or wayfire), switched to one at a time
# via a "<user>-desktop" alias in the host's .bash_aliases, which stops
# weston and starts that user's compositor directly on real hardware. Only one compositor owns the display
# at a time. Security model: see README.md.
#
# This script only sets up the CORE desktop: enough for a working,
# switchable session with a panel, background, policy agent, and app
# menu. It does not ask about a terminal, weather or clocks -- those are personal taste, not core plumbing, so
# every onboarded user gets a "Customize Desktop" entry in their own app
# menu (backed by desktop-customize.sh, which needs no root) to opt into
# whichever of those they personally want, whenever they want. Their
# choices are remembered so they can reapply them later, e.g. after
# --force-new-user-customizations resets their base config.
#
# Safe to re-run: shared steps (packages, seatd, polkit rule, the shared
# tools below, switch-desktop.sh, aliases) and per-user group/linger
# membership are always reapplied -- all idempotent no-ops if already
# done. But a user's core desktop files (wayfire.ini, wf-shell.ini,
# timezone) are only *generated* the first time -- if a user already has
# a ~/.config/wayfire.ini, a re-run leaves it alone rather than
# re-prompting and overwriting it (their desktop-customize.sh choices
# live in a separate file and are untouched either way).
# Pass --force-new-user-customizations to regenerate a user's core files
# anyway (each is backed up with a timestamp before being overwritten); their
# saved desktop-customize.sh choices are applied again on top of the fresh base.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
# shellcheck source=lib/common.sh
source lib/common.sh
# shellcheck source=files/settings-file.sh
source files/settings-file.sh

# The desktop to install: its adapter is in desktops/. The machine has one adapter, so a
# re-run keeps the installed one unless SEAT_DESKTOP says otherwise; a new machine gets labwc.
installed_desktop="$(readlink /usr/local/lib/desktop-customize/adapter 2>/dev/null || true)"   # desktops/<desktop>/adapter (or desktops/<desktop>, from before)
installed_desktop="${installed_desktop%/adapter}"; installed_desktop="${installed_desktop##*/}"
[ -n "$installed_desktop" ] && [ -d "desktops/$installed_desktop" ] || installed_desktop=
# (no link, but switch-desktop.sh is deployed: installed before adapters existed, so wayfire)
[ -n "$installed_desktop" ] || ! [ -f /usr/local/bin/switch-desktop.sh ] || installed_desktop=wayfire
SEAT_DESKTOP="${SEAT_DESKTOP:-${installed_desktop:-labwc}}"
ADAPTER="$PWD/desktops/$SEAT_DESKTOP"
for f in setup adapter; do
  [ -f "$ADAPTER/$f" ] || die "no desktop '$SEAT_DESKTOP' here (missing desktops/$SEAT_DESKTOP/$f)"
done

FORCE_CUSTOMIZATIONS=n
NONINTERACTIVE=n
HOST_USER=""
USERS_ARG=""
declare -A TZ_FOR=()
for arg in "$@"; do
  case "$arg" in
    --force-new-user-customizations) FORCE_CUSTOMIZATIONS=y ;;
    --host=*) HOST_USER="${arg#--host=}" ;;
    --users=*) USERS_ARG="${arg#--users=}"; NONINTERACTIVE=y ;;
    --timezone=*:*)
      tzarg="${arg#--timezone=}"
      TZ_FOR["${tzarg%%:*}"]="${tzarg#*:}"
      ;;
    -h|--help)
      grep '^#' "${BASH_SOURCE[0]}" | sed '1d;s/^# \{0,1\}//'
      exit 0
      ;;
    *) echo "unknown argument: $arg (see --help)" >&2; exit 1 ;;
  esac
done

require_root

if [ "$NONINTERACTIVE" != y ] && { [ -n "$HOST_USER" ] || [ "${#TZ_FOR[@]}" -gt 0 ]; }; then
  die "--host/--timezone only apply with --users (non-interactive mode)"
fi

# Asked before anything changes; inside pkg_ensure's arguments a failure would go unnoticed.
DESKTOP_PACKAGES="$("$ADAPTER/setup" packages)" && [ -n "$DESKTOP_PACKAGES" ] ||
  die "desktops/$SEAT_DESKTOP/setup listed no packages -- nothing was changed"

DEFAULT_TZ="$(cat /etc/timezone 2>/dev/null || echo UTC)"

# An unknown zone name silently becomes UTC, so it is rejected up front.
valid_tz() { [ -n "$1" ] && [ -f "/usr/share/zoneinfo/$1" ]; }

if [ "$NONINTERACTIVE" = y ]; then
  for u in "${!TZ_FOR[@]}"; do
    valid_tz "${TZ_FOR[$u]}" || die "--timezone=$u:${TZ_FOR[$u]} -- no such timezone in /usr/share/zoneinfo"
  done
fi

# ------------------------------------------------------------- host user --

if [ "$NONINTERACTIVE" != y ]; then
  read -rp "Host account that stays on weston as the stable base [droid]: " HOST_USER
fi
HOST_USER="${HOST_USER:-droid}"
id "$HOST_USER" &>/dev/null || die "host account '$HOST_USER' doesn't exist -- create it first"

# --------------------------------------------------------- pick accounts --

mapfile -t CANDIDATES < <(awk -F: -v host="$HOST_USER" \
  '$3>=1000 && $3<60000 && $1!=host && $7 !~ /nologin|false/ {print $1}' /etc/passwd)

[ "${#CANDIDATES[@]}" -gt 0 ] || die "no other accounts found -- run 00-create-users.sh first"

SELECTED=()
if [ "$NONINTERACTIVE" = y ]; then
  IFS=, read -ra wanted <<< "$USERS_ARG"
  for w in "${wanted[@]}"; do
    [ -n "$w" ] || continue
    found=n
    for c in "${CANDIDATES[@]}"; do [ "$c" = "$w" ] && found=y; done
    [ "$found" = y ] || die "--users: '$w' isn't an onboardable account (needs uid 1000-59999, a login shell, and not the host)"
    SELECTED+=("$w")
  done
  [ "${#SELECTED[@]}" -gt 0 ] || die "--users: no account names given"
  for u in "${!TZ_FOR[@]}"; do
    found=n
    for w in "${SELECTED[@]}"; do [ "$w" = "$u" ] && found=y; done
    [ "$found" = y ] || die "--timezone given for '$u', who isn't in --users"
  done
else
  echo
  echo "Existing accounts available to onboard as desktops:"
  for i in "${!CANDIDATES[@]}"; do printf "  %d) %s\n" "$((i + 1))" "${CANDIDATES[$i]}"; done
  read -rp "Which to include (numbers, space-separated, or 'all'): " -a picks

  if [ "${picks[0]:-}" = "all" ]; then
    SELECTED=("${CANDIDATES[@]}")
  else
    for p in "${picks[@]}"; do
      if ! [[ "$p" =~ ^[0-9]+$ ]]; then
        warn "ignoring invalid pick: $p"
        continue
      fi
      idx=$((p - 1))
      if [ "$idx" -ge 0 ] && [ "$idx" -lt "${#CANDIDATES[@]}" ]; then
        SELECTED+=("${CANDIDATES[$idx]}")
      else
        warn "ignoring out-of-range pick: $p"
      fi
    done
  fi
fi
[ "${#SELECTED[@]}" -gt 0 ] || die "nothing selected"

# ---------------------------------------------------------------- prereqs --

# Everything the core desktop and the shared app-menu tools need, installed up
# front so those never need root at run time. Other apps are in apps/.
#
# polkitd + pkexec, not policykit-1: the latter no longer exists as an
# installable package as of Debian 13 "trixie" (observed on 13.6, still
# true as of the 13.7 point release) -- it's been split into these two.
# Deliberately not building general cross-version package-name fallback
# logic for this (narrow fix for a known case, not broad tolerance) --
# if this specific split ever gets reverted or renamed again, that's the
# next thing to check here.
log "installing shared prerequisites"
# inotify-tools: wayland-share-check.sh waits for weston.socket with inotifywait.
# shellcheck disable=SC2086
pkg_ensure $DESKTOP_PACKAGES seatd jq curl yad dex lxpolkit polkitd pkexec wlr-randr inotify-tools python3
ensure_terminal

command -v curl >/dev/null || die "curl failed to install -- check apt/network and re-run"

systemctl enable --now seatd >/dev/null 2>&1 || true

SEATD_GROUP="video"
if systemctl cat seatd.service &>/dev/null; then
  g="$(systemctl cat seatd.service 2>/dev/null | grep -oP '(?<=-g )\S+' | head -1)"
  [ -n "$g" ] && SEATD_GROUP="$g"
fi
log "seatd runs as -g ${SEATD_GROUP} -- selected users will be added to that group"

log "installing polkit rule: every user authenticates as themselves, not a menu of admins"
install -o root -g root -m 644 files/49-self-auth.rules /etc/polkit-1/rules.d/49-self-auth.rules
systemctl try-restart polkit >/dev/null 2>&1 || true

# xdg-desktop-portal's document-portal backend can't FUSE-mount in this
# environment and fails almost instantly, but the top-level dispatcher
# still burns its full default TimeoutStartSec waiting before reporting
# that failure -- stalling wf-panel/wf-background's own startup by
# 15-25s in the process, since GTK probes the portal on init regardless
# of whether an app actually uses one. This drop-in only shortens how
# long a *failing* start can block things; it doesn't disable portals,
# so anywhere they actually work, nothing changes.
log "shortening the desktop-portal services' start timeout (doesn't disable them)"
for unit in xdg-desktop-portal.service xdg-desktop-portal-gtk.service xdg-document-portal.service; do
  install -d -o root -g root -m 755 "/etc/systemd/user/${unit}.d"
  install -o root -g root -m 644 files/portal-timeout.conf "/etc/systemd/user/${unit}.d/override.conf"
done

log "shortening apt's daily refresh delay, so the update count stays current"
install -d -o root -g root -m 755 /etc/systemd/system/apt-daily.timer.d
install -o root -g root -m 644 files/apt-daily-delay.conf /etc/systemd/system/apt-daily.timer.d/single-seat.conf
systemctl daemon-reload >/dev/null 2>&1 || true
systemctl try-restart apt-daily.timer >/dev/null 2>&1 || true

# ------------------------------------------------------- shared app tools --

# Installed once, system-wide -- every onboarded user's app menu picks
# these up automatically (wf-panel's menu widget scans the standard XDG
# application directories), and neither tool needs root to run.
log "installing shared app-menu tools (background picker, desktop customizer)"
install -d -o root -g root -m 755 /usr/local/share/applications
# The helper the commands below source goes in first, so a run that stops partway never leaves
# commands without it.
install -d -o root -g root -m 755 /usr/local/lib/desktop-customize
install -o root -g root -m 644 files/settings-file.sh /usr/local/lib/desktop-customize/settings-file.sh
install -o root -g root -m 755 files/set-background.sh /usr/local/bin/set-background.sh
install -o root -g root -m 755 files/fix-output-mode.sh /usr/local/bin/fix-output-mode.sh
install -o root -g root -m 755 files/wayland-share-check.sh /usr/local/bin/wayland-share-check.sh
"$ADAPTER/setup" install   # the desktop's own root-owned helpers
install -o root -g root -m 644 files/set-background.desktop /usr/local/share/applications/set-background.desktop
install -o root -g root -m 755 files/desktop-customize.sh /usr/local/bin/desktop-customize.sh
install -o root -g root -m 755 files/wayfire-customize.sh /usr/local/bin/wayfire-customize.sh
install -o root -g root -m 644 files/desktop-customize.desktop /usr/local/share/applications/desktop-customize.desktop
rm -f /usr/local/share/applications/wayfire-customize.desktop

# CLI-only (no app-menu entry) -- an occasional operation, not something
# that needs a click-through icon. Neither needs root: they only ever
# touch the calling user's own $HOME.
install -o root -g root -m 755 files/backup-user.sh /usr/local/bin/backup-user.sh
install -o root -g root -m 755 files/restore-user.sh /usr/local/bin/restore-user.sh

# pkexec strips WAYLAND_DISPLAY/XDG_RUNTIME_DIR from anything it runs as
# root, which breaks native-Wayland GUI apps launched this way
# -- see files/pkexec-wayland for the full story. This
# wrapper + helper + policy action fixes it generically, for any
# root-needing GUI tool launched from a panel/menu entry.
install -o root -g root -m 755 files/pkexec-wayland /usr/local/bin/pkexec-wayland
install -o root -g root -m 755 files/pkexec-wayland-helper /usr/local/bin/pkexec-wayland-helper
install -o root -g root -m 644 files/local.pkexec-wayland.policy /usr/share/polkit-1/actions/local.pkexec-wayland.policy

rm -rf /usr/local/lib/wayfire-customize   # the old name of this directory
# Every desktop's adapter is installed, not only the chosen one: switch-desktop.sh asks each for the
# compositor to stop, so a process left by another desktop (or an older install) is still found.
for a in desktops/*/adapter; do
  d="${a%/adapter}"; d="${d##*/}"
  install -d -o root -g root -m 755 "/usr/local/lib/desktop-customize/desktops/$d"
  install -o root -g root -m 755 "$a" "/usr/local/lib/desktop-customize/desktops/$d/"
done
# The installed scripts find the chosen desktop through this link.
ln -sfn "desktops/$SEAT_DESKTOP/adapter" /usr/local/lib/desktop-customize/adapter
rm -f /usr/local/lib/desktop-customize/desktops/*/{apply,session}   # the files the adapter replaced
install -o root -g root -m 644 files/owf-update-weather.sh.tmpl /usr/local/lib/desktop-customize/owf-update-weather.sh.tmpl
install -o root -g root -m 644 files/panel-weather.sh /usr/local/lib/desktop-customize/panel-weather.sh
install -o root -g root -m 644 files/owf-weather.service /usr/local/lib/desktop-customize/owf-weather.service
install -o root -g root -m 644 files/owf-weather.timer /usr/local/lib/desktop-customize/owf-weather.timer

log "onboarding: ${SELECTED[*]}"

# --------------------------------------------------------- per-user work --

onboard_user() {
  local u="$1" home uid
  home="$(user_home "$u")"
  uid="$(user_uid "$u")"

  echo
  log "--- configuring $u ($home) ---"

  usermod -aG "video,render,${SEATD_GROUP}" "$u"

  loginctl enable-linger "$u"
  for _ in $(seq 1 10); do [ -d "/run/user/$uid" ] && break; sleep 0.5; done
  [ -d "/run/user/$uid" ] || warn "/run/user/$uid didn't appear yet -- it should on next login/reboot"

  # Before the early return below, so re-runs also fix existing homes.
  ensure_user_dirs "$u" "$home" .config .local/bin .local/share .cache
  # Existing wayfire.ini files are otherwise left alone (see the adapter's setup).
  [ "$FORCE_CUSTOMIZATIONS" = y ] || "$ADAPTER/setup" migrate "$u" "$home"

  if [ "$FORCE_CUSTOMIZATIONS" != y ] && "$ADAPTER/setup" configured "$home"; then
    log "$u already has a desktop config -- keeping it (only missing core settings were added)."
    log "(re-run with --force-new-user-customizations to reset $u's core desktop)"
    return
  fi

  # A timezone the account already has (from its other desktop) is the default, not the machine's.
  tz_now="$(cat "$home/.config/timezone" 2>/dev/null || true)"
  valid_tz "$tz_now" || tz_now="$DEFAULT_TZ"
  if [ "$NONINTERACTIVE" = y ]; then
    tz="${TZ_FOR[$u]:-$tz_now}"
  else
    while :; do
      read -rp "Timezone for $u [${tz_now}]: " tz
      tz="${tz:-$tz_now}"
      valid_tz "$tz" && break
      warn "'$tz' isn't in /usr/share/zoneinfo (e.g. America/Chicago, Europe/Berlin, UTC) -- try again"
    done
  fi

  backup_file "$home/.config/timezone"
  printf '%s\n' "$tz" | write_owned_file "$u" "$home/.config/timezone" 644

  install -o "$u" -g "$u" -m 755 files/panel-apt-updates.sh "$home/.local/bin/panel-apt-updates.sh"
  install -o "$u" -g "$u" -m 755 files/panel-apt-updates-tooltip.sh "$home/.local/bin/panel-apt-updates-tooltip.sh"
  install -o "$u" -g "$u" -m 755 files/panel-ram.sh "$home/.local/bin/panel-ram.sh"

  "$ADAPTER/setup" create "$u" "$home"

  # Choices the account saved earlier (weather, clocks, terminal) are applied again: a different
  # desktop's files start empty.
  # (An account that only has the file's old name is included: desktop-customize.sh copies it forward.)
  if saved_settings "$home/.config/desktop-settings.conf" "$home/.config/$OLD_SETTINGS_NAME" >/dev/null; then
    for _ in 1 2 3 4 5 6; do [ -S "/run/user/$uid/bus" ] && break; sleep 0.5; done   # the weather timer needs it
    runuser -u "$u" -- env HOME="$home" XDG_RUNTIME_DIR="/run/user/$uid" /usr/local/bin/desktop-customize.sh --apply </dev/null >/dev/null \
      || warn "$u's saved choices could not be applied -- they can run desktop-customize.sh"
  fi

  # A background picked under the other desktop is shown by this one too.
  if [ -f "$home/.config/background.png" ]; then
    runuser -u "$u" -- env HOME="$home" XDG_RUNTIME_DIR="/run/user/$uid" /usr/local/lib/desktop-customize/adapter apply --background "$home/.config/background.png" </dev/null >/dev/null \
      || warn "$u's saved background could not be applied -- they can pick it again with set-background.sh"
  fi

  log "$u has the core desktop. They can run 'desktop-customize.sh' (or use"
  log "Customize Desktop in their own app menu) to add a startup terminal, weather"
  log "or clocks, on their own terms."
}

for u in "${SELECTED[@]}"; do
  onboard_user "$u"
done

# ------------------------------------------------------------- phone model --
# So the panel is fitted to this phone's screen only. Asked once, for a desktop that does that,
# and only with someone there to see the phone; without it, known screen sizes are matched.
PHONE_MODEL_FILE=/usr/local/lib/desktop-customize/phone-model
if [ "$NONINTERACTIVE" != y ] && [ ! -s "$PHONE_MODEL_FILE" ] && [ -S /run/url_forwarder/url_forwarder.sock ] &&
  [ -n "$("$ADAPTER/adapter" apply --phones 2>/dev/null || true)" ]; then
  read -rp "Open a page on the phone to read its model? [Y/n] " reply
  if [[ "${reply:-y}" =~ ^[Yy] ]]; then
    echo "If the phone asks about opening links, allow it in Android."
    # (a web page needs no root; nobody can't read the repo, so the script comes on stdin)
    if model="$(runuser -u nobody -- python3 - < files/phone-model.py)"; then
      write_owned_file root "$PHONE_MODEL_FILE" 644 <<< "$model"
      log "this phone is a $model"
    else
      warn "the phone didn't say its model -- a re-run asks again"
    fi
  fi
fi

# ------------------------------------------------------- switch-desktop --

log "deploying /usr/local/bin/switch-desktop.sh"
backup_file /usr/local/bin/switch-desktop.sh
install -o root -g root -m 755 files/switch-desktop.sh /usr/local/bin/switch-desktop.sh
install -d -o root -g root -m 755 /etc/systemd/user/weston.service.d
install -o root -g root -m 644 files/weston-switch-lock.conf /etc/systemd/user/weston.service.d/single-seat.conf

# ------------------------------------------------------------- aliases ---

HOST_HOME="$(user_home "$HOST_USER")"
ALIASES_FILE="${HOST_HOME}/.bash_aliases"
touch "$ALIASES_FILE"
backup_file "$ALIASES_FILE"

for u in "${SELECTED[@]}"; do
  line="alias ${u}-desktop='/usr/local/bin/switch-desktop.sh ${u} & disown; sudo su - ${u}'"
  # Filter the old line out and append fresh, rather than sed-replacing it
  # in place -- the alias text contains a literal & (from "... & disown"),
  # which sed's replacement syntax treats as "the whole matched line" if
  # unescaped, splicing the old line into the new one instead of
  # overwriting it, corrupting the line further on every re-run for an
  # already-aliased user.
  tmp_aliases="$(mktemp)"
  # (<user>-wayfire: the old alias name.)
  grep -v -e "^alias ${u}-wayfire=" -e "^alias ${u}-desktop=" "$ALIASES_FILE" > "$tmp_aliases" || true
  mv "$tmp_aliases" "$ALIASES_FILE"
  echo "$line" >> "$ALIASES_FILE"
done
chown "${HOST_USER}:$(id -gn "$HOST_USER")" "$ALIASES_FILE"

# --------------------------------------------------------------- summary --

echo
log "Done. From ${HOST_USER}'s own terminal (not sudo'd into), run:"
for u in "${SELECTED[@]}"; do
  echo "    ${u}-desktop"
done
echo "(An older *-wayfire alias is replaced by *-desktop.)"
echo
log "Each stops weston and starts that user's own compositor on real DRM."
log "Exiting the 'sudo su - <user>' shell it drops you into does NOT kill the compositor"
log "(that's what linger is for) -- run another *-desktop alias to switch again, or go back to"
log "weston with: sudo systemctl stop 'seat-desktop-*.service'"
log "Each onboarded user can run desktop-customize.sh (or use Customize Desktop"
log "in their own app menu) to add a startup terminal, weather or clocks, and Change"
log "Background to pick their own wallpaper. Both of those tools are already installed"
log "for everyone."
