#!/bin/bash
# wayfire-customize.sh -- personal wayfire desktop customization.
#
# Run this as yourself (from your app menu's "Customize Desktop" entry,
# or directly from a terminal) -- it never needs root. Apps it can add a
# button for are installed separately (apps/).
#
# Prompts for a small set of optional extras (an autostart terminal,
# a weather widget, extra clocks) and remembers
# your answers in ~/.config/wayfire-customize.conf, so running it again
# re-applies (or lets you change) the same setup -- handy for rebuilding
# your environment from scratch on a fresh account. Each part shows its
# current setting, and Enter keeps it.
#
#   wayfire-customize.sh          interactive prompts, then applies them
#   wayfire-customize.sh --apply  re-applies saved answers, no prompts
#   wayfire-customize.sh --show   prints saved answers and exits
#
# Core-owned files (wayfire.ini, wf-shell.ini) are only ever touched
# inside a clearly marked block or a single well-known line -- everything
# the core installer put there stays untouched.
#
# WAYFIRE_INI/WFSHELL_INI/CONF/SUPPORT below can be
# overridden by the environment before running or sourcing this file --
# that's for install/tests/ to point at scratch files instead of a real
# $HOME and system, nothing else should ever need to set them.

# No -e: a failing step (say, the weather timer) shouldn't stop the other
# choices from being applied.
set -uo pipefail

WAYFIRE_INI="${WAYFIRE_INI:-$HOME/.config/wayfire.ini}"
WFSHELL_INI="${WFSHELL_INI:-$HOME/.config/wf-shell.ini}"
CONF="${CONF:-$HOME/.config/wayfire-customize.conf}"
SUPPORT="${SUPPORT:-/usr/local/lib/wayfire-customize}"
BEGIN_MARK="# --- wayfire-customize: begin managed block (do not edit by hand) ---"
END_MARK="# --- wayfire-customize: end managed block ---"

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
  # shellcheck disable=SC1090
  [ -f "$CONF" ] && source "$CONF"
  # Older saved files call this WANT_FOOT (their FOOT_SIZE is ignored).
  WANT_TERMINAL="${WANT_TERMINAL:-$WANT_FOOT}"
  # With neither saved, it is whatever the desktop does now.
  if [ -z "$WANT_TERMINAL" ]; then
    WANT_TERMINAL=n
    grep -q '^term1 = ' "$WAYFIRE_INI" 2>/dev/null && WANT_TERMINAL=y
  fi
}

save_conf() {
  {
    echo "WANT_TERMINAL=$WANT_TERMINAL"
    echo "WANT_WEATHER=$WANT_WEATHER"
    echo "WEATHER_LOC=$(printf '%q' "$WEATHER_LOC")"
    echo "WEATHER_LAT=$(printf '%q' "$WEATHER_LAT")"
    echo "WEATHER_LON=$(printf '%q' "$WEATHER_LON")"
    echo "WANT_CLOCK=$WANT_CLOCK"
    echo "CLOCK_SPEC=$(printf '%q' "$CLOCK_SPEC")"
  } > "$CONF"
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
}

apply_wayfire_ini() {
  sed -i '/^term1 = /d' "$WAYFIRE_INI"
  if [ "$WANT_TERMINAL" = y ]; then
    # x-terminal-emulator is Debian's name for whichever terminal is installed.
    local term1_line
    install -d -m 755 "$HOME/.cache"
    term1_line="term1 = sh -c \"sleep 5; x-terminal-emulator > \\\"\$HOME/.cache/terminal-stdout.log\\\" 2> \\\"\$HOME/.cache/terminal-stderr.log\\\"\""
    sed -i "/^\[autostart\]/a ${term1_line//\\/\\\\}" "$WAYFIRE_INI"
  fi
}

apply_wfshell_ini() {
  sed -i "/^${BEGIN_MARK}\$/,/^${END_MARK}\$/d" "$WFSHELL_INI"
  install -d -m 755 "$HOME/.local/bin"

  local extra=""

  if [ "$WANT_WEATHER" = y ] && [ -n "$WEATHER_LAT" ] && [ -n "$WEATHER_LON" ]; then
    sed "s|__LAT__|${WEATHER_LAT}|; s|__LON__|${WEATHER_LON}|" "$SUPPORT/owf-update-weather.sh.tmpl" > "$HOME/.local/bin/owf-update-weather.sh"
    chmod 755 "$HOME/.local/bin/owf-update-weather.sh"
    install -m 755 "$SUPPORT/panel-weather.sh" "$HOME/.local/bin/panel-weather.sh"

    install -d -m 755 "$HOME/.config/systemd/user"
    install -m 644 "$SUPPORT/owf-weather.service" "$HOME/.config/systemd/user/owf-weather.service"
    install -m 644 "$SUPPORT/owf-weather.timer" "$HOME/.config/systemd/user/owf-weather.timer"
    systemctl --user daemon-reload
    systemctl --user enable --now owf-weather.timer

    extra+="
command_output_weather = ${HOME}/.local/bin/panel-weather.sh
command_output_period_weather = 60
command_output_icon_weather = weather-few-clouds-symbolic
command_output_icon_size_weather = 0
command_output_icon_position_weather = left
"
  else
    systemctl --user disable --now owf-weather.timer >/dev/null 2>&1 || true
  fi

  if [ "$WANT_CLOCK" = y ] && [ -n "$CLOCK_SPEC" ]; then
    local clock_fmt="" e label tzname entries
    IFS=';' read -ra entries <<< "$CLOCK_SPEC"
    for e in "${entries[@]}"; do
      label="${e%%:*}"
      tzname="${e#*:}"
      clock_fmt+="\"${label} \$(TZ=${tzname} date +%H:%M)  \" "
    done
    {
      echo '#!/bin/bash'
      echo "printf '%s' $clock_fmt"
    } > "$HOME/.local/bin/panel-extraclock.sh"
    chmod 755 "$HOME/.local/bin/panel-extraclock.sh"

    extra+="
command_output_extraclock = ${HOME}/.local/bin/panel-extraclock.sh
command_output_period_extraclock = 30
command_output_icon_extraclock =
command_output_icon_size_extraclock = 0
command_output_icon_position_extraclock = left
"
  else
    rm -f "$HOME/.local/bin/panel-extraclock.sh"
  fi

  if [ -n "$extra" ]; then
    {
      echo "$BEGIN_MARK"
      echo "$extra"
      echo "$END_MARK"
    } >> "$WFSHELL_INI"
  fi
}

restart_panel_if_running() {
  if [ -n "${WAYLAND_DISPLAY:-}" ] && pgrep -x wf-panel >/dev/null 2>&1; then
    # wf-shell-supervisor.sh restarts its own panel; starting one here too
    # would leave two. Checked before the kill, while the parent is known.
    local supervisor supervised=n
    supervisor="$(pgrep -d, -f 'wf-shell-supervisor\.sh')"
    pgrep -P "${supervisor:-0}" -x wf-panel >/dev/null && supervised=y
    pkill -x wf-panel
    [ "$supervised" = y ] || ( wf-panel & disown ) 2>/dev/null
  else
    echo "(wf-panel isn't running in this session, or WAYLAND_DISPLAY isn't set -- restart it yourself, or just switch desktops, to see panel changes.)"
  fi
}

main() {
  [ -f "$WAYFIRE_INI" ] || { echo "no $WAYFIRE_INI -- run the core installer for this account first" >&2; exit 1; }

  load_defaults

  local mode=prompt
  case "${1:-}" in
    --show)
      [ -f "$CONF" ] && cat "$CONF" || echo "no saved customization yet -- run wayfire-customize.sh"
      exit 0
      ;;
    --apply) mode=apply ;;
    "") mode=prompt ;;
    *) echo "usage: wayfire-customize.sh [--apply|--show]" >&2; exit 1 ;;
  esac

  if [ "$mode" = prompt ]; then
    prompt_answers
    save_conf
  fi

  if [ "$mode" = apply ] && [ ! -f "$CONF" ]; then
    echo "no saved customization yet -- run wayfire-customize.sh without --apply first" >&2
    exit 1
  fi

  apply_wayfire_ini
  apply_wfshell_ini

  echo
  echo "Applied. Panel changes take effect now; the autostart-terminal change"
  echo "applies next time this desktop starts."
  restart_panel_if_running
  # Opened from the menu, the window closes when this exits: let it be read.
  if [ "$mode" = prompt ] && [ -t 0 ]; then
    read -rp "Press Enter to close."
  fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
