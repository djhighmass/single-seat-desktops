# Claude Desktop, from Anthropic's apt repository. Under these desktops it doesn't pick a
# keyring itself, so a claude-desktop earlier in PATH (the menu entry names no path) says
# which. Sourced by apps/install.sh.
# extrepo overwrites /etc/default/claude-desktop when it first enables the repository.
from_extrepo anthropic-claude-desktop claude-desktop "$APPS_ETC/default/claude-desktop"
apt_install gnome-keyring
new_file "$APPS_USR/local/bin/claude-desktop" "#!/bin/sh
exec $APPS_USR/bin/claude-desktop --password-store=gnome-libsecret \"\$@\"" 755
