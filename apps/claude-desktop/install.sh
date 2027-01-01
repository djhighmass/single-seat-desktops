# Claude Desktop. The wrapper, ahead in PATH, picks the keyring (apps/README.md).
# Sourced by apps/install.sh.
# extrepo overwrites /etc/default/claude-desktop when it first enables the repository.
from_extrepo anthropic-claude-desktop claude-desktop "$APPS_ETC/default/claude-desktop"
apt_install gnome-keyring
new_file "$APPS_USR/local/bin/claude-desktop" "#!/bin/sh
exec $APPS_USR/bin/claude-desktop --password-store=gnome-libsecret \"\$@\"" 755
