# Graphical updates, from Debian: Package Updater, and an indicator that puts an
# icon on the panel to open it (the desktop starts it from the package's own
# /etc/xdg/autostart entry). The icon it asks for is in
# adwaita-icon-theme-legacy. Sourced by apps/install.sh.
apt_install gnome-package-updater package-update-indicator adwaita-icon-theme-legacy
schemas="$APPS_USR/share/glib-2.0/schemas"
# Package Updater draws its own title bar, with only a close button. This changes
# the default for GTK title bars on the whole system; a user's own setting wins.
new_file "$schemas/50_single-seat-window-buttons.gschema.override" \
  $'[org.gnome.desktop.wm.preferences]\nbutton-layout=\':minimize,maximize,close\''
# The indicator is not to refresh the package lists itself ("never"): in this
# desktop's session that asks for a password a few minutes after every start.
new_file "$schemas/50_single-seat-update-indicator.gschema.override" \
  $'[org.guido-berhoerster.code.package-update-indicator]\nrefresh-interval=uint32 4294967295'
glib-compile-schemas "$schemas" || die "could not compile the settings schemas"
# So apt's daily job has to, which Debian leaves off. A choice already made stays.
periodic="$(apt-config dump --format '%v' APT::Periodic::Update-Package-Lists)" || die "could not read apt's settings"
case "$periodic" in
  '') new_file "$APPS_ETC/apt/apt.conf.d/50single-seat-update-lists" 'APT::Periodic::Update-Package-Lists "1";' ;;
  0) warn "apt's daily list refresh is turned off (APT::Periodic::Update-Package-Lists), so the update icon only sees what you refresh yourself, e.g. sudo apt update" ;;
esac
log "updater installed -- the panel icon appears from the next desktop start"
