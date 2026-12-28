#!/bin/bash
# labwc: after a second display comes and goes, the panel is restarted and shows its items.
source "$(dirname "$0")/lib.sh"
source ../lib/testlib.sh
test_begin

rc="$UT_HOME/.config/labwc/rc.xml"
as_ut tee "$rc" >/dev/null <<'XML'
<?xml version="1.0"?><labwc_config><keyboard><default/>
<keybind key="C-A-1"><action name="VirtualOutputAdd" output_name="Virtual-2"/></keybind>
<keybind key="C-A-2"><action name="VirtualOutputRemove" output_name="Virtual-2"/></keybind>
</keyboard></labwc_config>
XML
pkill -HUP -u "$UT" -x labwc
panel_pid() { pgrep -u "$UT" -x xfce4-panel | head -1; }
wait_for 20 'pgrep -u "$UT" -x kanshi >/dev/null' || stop "kanshi did not start with the desktop"
sleep 2   # for kanshi's own start run
old_pid="$(panel_pid)"
inp key ctrl+alt+1; sleep 1; inp key ctrl+alt+2
wait_for 30 '[ -n "$(panel_pid)" ] && [ "$(panel_pid)" != "$old_pid" ]'
assert_eq "the panel is restarted" "$([ "$(panel_pid)" != "$old_pid" ] && echo new)" "new"
wait_for 40 '[[ "$(panel_text)" == *free* && "$(panel_text)" == *date* ]]'
assert_contains "...and shows its memory item" "$(panel_text)" "free"
assert_contains "...and its date item" "$(panel_text)" "date"
wait_for 10 '! pgrep -u "$UT" -f "xfce4-panel -r" >/dev/null'
assert_eq "...and the restart command returns" "$(pgrep -u "$UT" -cf "xfce4-panel -r")" "0"
as_ut rm "$rc"; pkill -HUP -u "$UT" -x labwc
summarize_and_exit
