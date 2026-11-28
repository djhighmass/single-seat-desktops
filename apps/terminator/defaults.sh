# Ctrl+C copies selected text and otherwise interrupts (Terminator's smart copy;
# copying clears the selection, so the next Ctrl+C interrupts). Also asks before
# closing, and keeps 10000 lines of scrollback. Sourced by apps/defaults.sh.
new_default terminator "${XDG_CONFIG_HOME:-$HOME/.config}/terminator/config" \
  $'[global_config]\n  clear_select_on_copy = True\n  ask_before_closing = always\n[keybindings]\n  copy = <Primary>c\n[profiles]\n  [[default]]\n    scrollback_lines = 10000' \
  "Terminator: Ctrl+C copies a selection, asks before closing, 10000 lines of scrollback (if it is open, close all its windows and reopen it)" \
  ' -- for these, set clear_select_on_copy = True, ask_before_closing = always, copy = <Primary>c and scrollback_lines = 10000 in it'
