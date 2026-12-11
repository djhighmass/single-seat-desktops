# shellcheck shell=bash
# Shared helpers for the wayfire multi-user desktop installer.
# Sourced by the numbered install/ scripts and by apps/lib.sh (the optional apps
# layer), so a change here reaches it too.

C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_RED=$'\033[31m'

log()  { echo "${C_GREEN}==${C_RESET} $*"; }
warn() { echo "${C_YELLOW}!!${C_RESET} $*" >&2; }
err()  { echo "${C_RED}!!${C_RESET} $*" >&2; }
die()  { err "$*"; exit 1; }

require_root() {
  [ "$(id -u)" -eq 0 ] || die "run this as root (sudo $0 ...)"
}

pkg_ensure() {
  # pkg_ensure pkg1 pkg2 ... -- installs whichever of the given packages
  # aren't already installed, in one apt-get call.
  local missing=()
  for p in "$@"; do
    dpkg -s "$p" &>/dev/null || missing+=("$p")
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    log "installing packages: ${missing[*]}"
    apt-get update -qq
    apt-get install -y "${missing[@]}"
  fi
}

backup_file() {
  # backup_file /path/to/file -- copies to /path/to/file.bak-<timestamp>
  # only if the file exists and differs from nothing (always backs up
  # an existing file before this installer overwrites it).
  local f="$1"
  [ -e "$f" ] || return 0
  cp -a "$f" "${f}.bak-$(date +%Y%m%d-%H%M%S)"
}

# Home directory and uid lookups that work regardless of who's asking.
user_home() { getent passwd "$1" | cut -d: -f6; }
user_uid()  { id -u "$1"; }

ensure_terminal() {
  # The desktop needs a terminal (Customize Desktop opens in one). Any
  # registered x-terminal-emulator will do; without one, add Terminator.
  command -v x-terminal-emulator >/dev/null && return 0
  pkg_ensure terminator
  if ! command -v x-terminal-emulator >/dev/null; then
    warn "still no terminal is registered -- try: sudo apt-get install --reinstall terminator"
    return 0
  fi
  log "added Terminator, as no terminal was registered. Its settings are per user:"
  log "apps/defaults.sh terminator"
}

ensure_user_dirs() {
  # ensure_user_dirs <user> <home> <relpath>... -- creates each <home>/<relpath>
  # with every component owned by <user> (`install -d -o` owns only the
  # last one), re-owning any root-owned component. Symlinks are left alone.
  # Each component is opened no-follow relative to its already-open parent
  # and chowned by descriptor, so swapping one for a symlink mid-run can't
  # redirect root's chown outside the home. perl-base is Essential.
  local u="$1" home="$2" line
  shift 2
  while IFS= read -r line; do
    case "$line" in
      "repaired "*) log "repairing root-owned ${line#repaired } -> $u" ;;
      *) warn "$line" ;;
    esac
  done < <(perl - "$(id -u "$u")" "$(id -g "$u")" "$home" "$@" <<'PERL'
use strict; use warnings;
use Fcntl qw(O_RDONLY O_DIRECTORY O_NOFOLLOW);
my ($uid, $gid, $home, @rels) = @ARGV;
REL: for my $rel (@rels) {
  my ($dir, $next);
  sysopen($dir, $home, O_RDONLY | O_DIRECTORY) or do { print "$home: $!\n"; next REL };
  my $path = $home;
  for my $part (grep { length } split m{/}, $rel) {
    $path .= "/$part";
    chdir($dir) or do { print "$path: $!\n"; next REL };
    my $created = mkdir($part, 0755);
    unless (sysopen($next, $part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)) {
      print -l $part ? "$path is a symlink -- leaving it and its ownership alone\n" : "$path: $!\n";
      next REL;
    }
    if ($created || (stat($next))[4] == 0) {
      chown($uid, $gid, $next) or do { print "$path: chown: $!\n"; next REL };
      print "repaired $path\n" unless $created;
    }
    $dir = $next;
  }
}
PERL
)
}

write_owned_file() {
  # write_owned_file <user> <path> <mode> <<'EOF' ... EOF
  local u="$1" path="$2" mode="$3"
  local tmp
  tmp="$(mktemp)"
  cat > "$tmp"
  install -o "$u" -g "$u" -m "$mode" "$tmp" "$path"
  rm -f "$tmp"
}
