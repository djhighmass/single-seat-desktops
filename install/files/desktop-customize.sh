#!/bin/bash
# desktop-customize.sh -- personal desktop customization.
#
# Run this as yourself (from your app menu's "Customize Desktop" entry,
# or directly from a terminal) -- it never needs root. Apps it can add a
# button for are installed separately (apps/).
#
# Prompts for a small set of optional extras (an autostart terminal,
# a weather widget, extra clocks, and on labwc your phone, for its screen's
# rounded corners) and remembers your answers in ~/.config/desktop-settings.conf, so running it again
# re-applies (or lets you change) the same setup -- handy for rebuilding
# your environment from scratch on a fresh account. Each part shows its
# current setting, and Enter keeps it.
#
#   desktop-customize.sh          interactive prompts, then applies them
#   desktop-customize.sh --apply  re-applies saved answers, no prompts
#   desktop-customize.sh --show   prints saved answers and exits
#
# The choices are desktop-neutral. The desktop's adapter ($SUPPORT/adapter apply)
# writes them into that desktop's own files, touching only a marked block or a single
# well-known line -- everything the core installer put there stays untouched.
#
# CONF/OLD_CONF/SUPPORT below can be
# overridden by the environment before running or sourcing this file --
# that's for install/tests/ to point at scratch files instead of a real
# $HOME and system, nothing else should ever need to set them.

# No -e: a failing step (say, the weather timer) shouldn't stop the other
# choices from being applied.
set -uo pipefail

CONF="${CONF:-$HOME/.config/desktop-settings.conf}"
SUPPORT="${SUPPORT:-/usr/local/lib/desktop-customize}"
# shellcheck source=settings-file.sh
source "$SUPPORT/settings-file.sh" || { echo "no $SUPPORT/settings-file.sh -- run the core installer first" >&2; exit 1; }
OLD_CONF="${OLD_CONF:-$(dirname "$CONF")/$OLD_SETTINGS_NAME}"
ADAPTER="$SUPPORT/adapter"   # the installer links this to the chosen desktop

confirm() {
  local prompt="$1" default="${2:-y}" reply hint
  hint="y/N"; [ "$default" = y ] && hint="Y/n"
  read -rp "$prompt [$hint] " reply
  reply="${reply:-$default}"
  [[ "$reply" =~ ^[Yy] ]]
}

load_defaults() {
  WANT_TERMINAL="" WANT_FOOT=""
  WANT_WEATHER=n
  WEATHER_LOC=""
  WEATHER_LAT=""
  WEATHER_LON=""
  WANT_CLOCK=n
  CLOCK_SPEC=""
  PANEL_PHONE=""
  # shellcheck disable=SC1090
  [ -f "$CONF" ] && source "$CONF"
  # Older saved files call this WANT_FOOT (their FOOT_SIZE is ignored).
  WANT_TERMINAL="${WANT_TERMINAL:-$WANT_FOOT}"
  # With neither saved, it is whatever the desktop does now.
  if [ -z "$WANT_TERMINAL" ]; then
    WANT_TERMINAL="$("$ADAPTER" apply --detect)"
  fi
}

# Written aside and renamed over, so a failed write keeps the previous choices.
# The subshell: a write killed by a file size limit still reaches the cleanup.
save_conf() {
  local tmp
  tmp="$(mktemp "$CONF.XXXXXX")" &&
    (printf '%s\n' \
      "WANT_TERMINAL=$WANT_TERMINAL" \
      "WANT_WEATHER=$WANT_WEATHER" \
      "WEATHER_LOC=$(printf '%q' "$WEATHER_LOC")" \
      "WEATHER_LAT=$(printf '%q' "$WEATHER_LAT")" \
      "WEATHER_LON=$(printf '%q' "$WEATHER_LON")" \
      "WANT_CLOCK=$WANT_CLOCK" \
      "CLOCK_SPEC=$(printf '%q' "$CLOCK_SPEC")" \
      "PANEL_PHONE=$(printf '%q' "$PANEL_PHONE")" > "$tmp") &&
    mv -T "$tmp" "$CONF" || { rm -f "${tmp:-}"; return 1; }
}

# wants_change <current setting> [question] -- true only on an explicit yes
wants_change() {
  echo
  echo "$1"
  confirm "${2:-Change it?}" n
}

prompt_weather() {
  confirm "Weather widget on the panel?" "$WANT_WEATHER" && WANT_WEATHER=y || WANT_WEATHER=n
  if [ "$WANT_WEATHER" = y ]; then
    read -rp "Location name (e.g. 'Surfers Paradise, QLD') [${WEATHER_LOC}]: " loc
    # Another place's coordinates are no default.
    [ -z "$loc" ] || [ "$loc" = "$WEATHER_LOC" ] || WEATHER_LAT="" WEATHER_LON=""
    WEATHER_LOC="${loc:-$WEATHER_LOC}"
    local geo lat lon
    geo="$(curl -s "https://geocoding-api.open-meteo.com/v1/search?count=1&name=$(jq -rn --arg l "$WEATHER_LOC" '$l|@uri')")"
    lat="$(echo "$geo" | jq -r '.results[0].latitude // empty')"
    lon="$(echo "$geo" | jq -r '.results[0].longitude // empty')"
    if [ -z "$lat" ] || [ -z "$lon" ]; then
      echo "couldn't geocode '$WEATHER_LOC' -- enter coordinates manually"
      read -rp "  latitude [${WEATHER_LAT}]: " lat
      read -rp "  longitude [${WEATHER_LON}]: " lon
      lat="${lat:-$WEATHER_LAT}"
      lon="${lon:-$WEATHER_LON}"
    fi
    WEATHER_LAT="$lat"
    WEATHER_LON="$lon"
  fi
}

prompt_clocks() {
  confirm "Extra clock widget(s) for other timezones?" "$WANT_CLOCK" && WANT_CLOCK=y || WANT_CLOCK=n
  if [ "$WANT_CLOCK" = y ]; then
    echo "Entries as 'LABEL TZ' (e.g. 'BKK Asia/Bangkok'), one per line, blank to finish:"
    local entries=() label tzname
    while true; do
      read -rp "  > " label tzname
      [ -z "$label" ] && break
      # date silently shows UTC for a zone it doesn't have.
      if [ ! -f "/usr/share/zoneinfo/$tzname" ]; then
        echo "  unknown time zone '$tzname' -- try again (e.g. Asia/Bangkok)"
        continue
      fi
      entries+=("${label}:${tzname}")
    done
    if [ "${#entries[@]}" -gt 0 ]; then
      CLOCK_SPEC="$(IFS=';'; echo "${entries[*]}")"
    fi
  fi
}

# prompt_phone <"id name" lines>
prompt_phone() {
  local ids=() id name n
  echo "Its rounded corners hide the ends of the panel when the desktop fills the screen."
  echo "  0) none of these (the panel stays full width)"
  while read -r id name; do
    ids+=("$id"); echo "  ${#ids[@]}) $name"
  done <<< "$1"
  while true; do
    read -rp "Number (Enter keeps): " n
    [ -n "$n" ] || return 0
    [ "$n" = 0 ] && { PANEL_PHONE=""; return 0; }
    [[ "$n" =~ ^[1-9][0-9]?$ ]] && [ "$n" -le "${#ids[@]}" ] && break
    echo "  a number from 0 to ${#ids[@]}"
  done
  PANEL_PHONE="${ids[n - 1]}"
}

prompt_answers() {
  local now
  now=off; [ "$WANT_TERMINAL" = y ] && now=on
  if wants_change "Startup terminal: $now"; then
    confirm "Open a terminal when your desktop starts?" "$WANT_TERMINAL" && WANT_TERMINAL=y || WANT_TERMINAL=n
  fi

  now=off; [ "$WANT_WEATHER" = y ] && now="$WEATHER_LOC"
  if wants_change "Weather: $now"; then
    prompt_weather
  fi

  now=off
  if [ "$WANT_CLOCK" = y ] && [ -n "$CLOCK_SPEC" ]; then
    now="${CLOCK_SPEC//;/, }"; now="${now//:/ }"
  fi
  if wants_change "Extra clocks: $now" "Change them?"; then
    prompt_clocks
  fi

  # only a desktop that shortens its panel lists any
  local phones id name
  phones="$("$ADAPTER" apply --phones 2>/dev/null)" || phones=""
  if [ -n "$phones" ]; then
    now=none
    while read -r id name; do [ "$id" != "$PANEL_PHONE" ] || now="$name"; done <<< "$phones"
    if wants_change "Phone, for its screen's corners: $now"; then
      prompt_phone "$phones"
    fi
  fi
}

# The weather and clock helpers belong to no desktop; the adapter only learns their
# panel commands. Returns 1 if any of it failed, after trying the rest.
make_helpers() {
  local rc=0
  WEATHER_CMD="" CLOCK_CMD=""
  install -d -m 755 "$HOME/.local/bin"

  if [ "$WANT_WEATHER" = y ] && [ -n "$WEATHER_LAT" ] && [ -n "$WEATHER_LON" ]; then
    { sed "s|__LAT__|${WEATHER_LAT}|; s|__LON__|${WEATHER_LON}|" "$SUPPORT/owf-update-weather.sh.tmpl" > "$HOME/.local/bin/owf-update-weather.sh" &&
      chmod 755 "$HOME/.local/bin/owf-update-weather.sh" &&
      install -m 755 "$SUPPORT/panel-weather.sh" "$HOME/.local/bin/panel-weather.sh" &&
      install -d -m 755 "$HOME/.config/systemd/user" &&
      install -m 644 "$SUPPORT/owf-weather.service" "$HOME/.config/systemd/user/owf-weather.service" &&
      install -m 644 "$SUPPORT/owf-weather.timer" "$HOME/.config/systemd/user/owf-weather.timer"; } || rc=1
    { systemctl --user daemon-reload && systemctl --user enable --now owf-weather.timer; } ||
      { echo "could not start the weather timer" >&2; rc=1; }
    WEATHER_CMD="$HOME/.local/bin/panel-weather.sh"
  else
    [ "$WANT_WEATHER" != y ] ||
      { echo "no coordinates for the weather -- run desktop-customize.sh, answer y to changing the weather and enter them" >&2; rc=1; }
    # With no timer installed there is nothing to disable, so that failure is expected.
    if ! systemctl --user disable --now owf-weather.timer >/dev/null 2>&1 &&
      [ -f "$HOME/.config/systemd/user/owf-weather.timer" ]; then
      echo "could not stop the weather timer" >&2; rc=1
    fi
  fi

  if [ "$WANT_CLOCK" = y ] && [ -n "$CLOCK_SPEC" ]; then
    local clock_fmt="" e label tzname entries quoted
    IFS=';' read -ra entries <<< "$CLOCK_SPEC"
    for e in "${entries[@]}"; do
      label="${e%%:*}"
      tzname="${e#*:}"
      # The label is quoted so the script prints it and never runs it.
      printf -v quoted '%q' "$label "
      clock_fmt+="$quoted\"\$(TZ=${tzname} date +%H:%M)  \" "
    done
    { printf '%s\n' '#!/bin/bash' "printf '%s' $clock_fmt" > "$HOME/.local/bin/panel-extraclock.sh" &&
      chmod 755 "$HOME/.local/bin/panel-extraclock.sh"; } || rc=1
    CLOCK_CMD="$HOME/.local/bin/panel-extraclock.sh"
  else
    rm -f "$HOME/.local/bin/panel-extraclock.sh" || rc=1
  fi
  return $rc
}

main() {
  [ -f "$ADAPTER" ] && [ -x "$ADAPTER" ] || { echo "no desktop adapter in $SUPPORT -- run the core installer first" >&2; exit 1; }
  "$ADAPTER" apply --ready || exit 1
  local mode=prompt
  case "${1:-}" in
    --show)
      # Read-only: the old file is read as it is, not copied.
      if f="$(saved_settings "$CONF" "$OLD_CONF")"; then cat "$f"; else echo "no saved customization yet -- run desktop-customize.sh"; fi
      exit 0
      ;;
    --apply) mode=apply ;;
    "") mode=prompt ;;
    *) echo "usage: desktop-customize.sh [--apply|--show]" >&2; exit 1 ;;
  esac

  # Choices saved before the settings were desktop-neutral carry over (the old file stays).
  adopt_old_settings "$CONF" "$OLD_CONF" || exit 1
  load_defaults

  local rc=0
  if [ "$mode" = prompt ]; then
    prompt_answers
    # They still apply to this run.
    save_conf || { echo "your choices could not be saved to $CONF" >&2; rc=1; }
  fi

  if [ "$mode" = apply ] && [ ! -f "$CONF" ]; then
    echo "no saved customization yet -- run desktop-customize.sh without --apply first" >&2
    exit 1
  fi

  make_helpers || rc=1
  echo
  WANT_TERMINAL="$WANT_TERMINAL" WEATHER_CMD="$WEATHER_CMD" CLOCK_CMD="$CLOCK_CMD" "$ADAPTER" apply || rc=1
  if [ "$rc" = 0 ]; then
    echo "Applied. The autostart-terminal change applies next time this desktop starts."
  else
    echo "Some of it failed (see above)." >&2
  fi
  # Opened from the menu, the window closes when this exits: let it be read.
  if [ "$mode" = prompt ] && [ -t 0 ]; then
    read -rp "Press Enter to close."
  fi
  return $rc
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
