# apps/ -- optional applications

Each app is optional. Default settings are a separate per-user step. The
desktop installer (`install/`) doesn't use these scripts; if no terminal is
registered it installs the `terminator` package itself, without its defaults.

```sh
apps/install.sh --list                                      # needs no root
sudo apps/install.sh terminator claude-code google-chrome   # name the ones you want
apps/defaults.sh terminator claude-code                     # as each user
```

Each account needs a readable copy of `apps/`.

| App | Source |
|---|---|
| `terminator` | Debian package `terminator`, which the desktop installer adds if no terminal is registered |
| `lxterminal` | Debian package `lxterminal`, an alternative |
| `updater` | Debian packages `gnome-package-updater` (Package Updater), `package-update-indicator` (a panel icon that opens it) and `adwaita-icon-theme-legacy` (its icon) |
| `gh` | Debian package `gh`, the GitHub command line (`gh auth login` signs in) |
| `claude-code` | Anthropic's apt repository (stable channel), through `extrepo` |
| `claude-desktop` | Anthropic's apt repository, through `extrepo` |
| `google-chrome` | Google's apt repository, through `extrepo` |

Apps are installed in the order named, and the first failure stops the run.

## Updater

The desktop runs the indicator's own `/etc/xdg/autostart` entry, so its icon
appears from the next desktop start. It first checks 3 minutes after starting,
then hourly and when packages change; until a check finds updates, "Install
updates" is greyed out. It is set never to refresh the package lists itself,
which would ask for a password in this desktop's session. apt's daily job does:
the installer turns that on if `APT::Periodic::Update-Package-Lists` is unset,
and warns if it is `0`. The panel's update count is separate and may briefly
disagree.

## Claude Desktop

Under these desktops it warns that secrets aren't protected unless told which
keyring to use. `/usr/local/bin/claude-desktop` starts it with
`--password-store=gnome-libsecret`, from the menu and the terminal. Leave its
start-at-login setting off: that runs the program directly, without it. You may
be asked to create or unlock a keyring password; use a real one.

## Third-party repositories

[`extrepo`](https://packages.debian.org/trixie/extrepo), a Debian package,
supplies these repositories and their keys, checking its catalogue's signature
and each key's checksum; we keep no addresses or keys. All need its
"non-free" policy. The installer enables it in `/etc/extrepo/config.yaml`; it
stays on, for other non-free entries too. If a supplier's key changes, see
`extrepo update` in `man extrepo`.

## Scope

For a **freshly set-up machine**: existing setups aren't merged or repaired.
The guards below cover what the two scripts do, not what apt or package install
scripts do.

- An installed `claude-code`, `claude-desktop` or `google-chrome-stable` package
  is left alone; Claude Desktop's keyring script is still written.
- An existing `extrepo` repository file is used as it is. `extrepo enable`,
  which would rewrite it, isn't run.
- First setup of Chrome's or Claude Desktop's repository overwrites
  `/etc/default/google-chrome` or `/etc/default/claude-desktop` (`extrepo`'s
  10-second warning about this is expected). If the file already exists then,
  the installer stops.
- `/etc/extrepo/config.yaml` is read only when setting up a repository. With a
  `- non-free` line, it isn't changed. Otherwise only the shipped
  `# - non-free` line is uncommented; without that line, the installer stops.
- If setting up a repository, or installing from it, fails (e.g. you had added
  it by hand with a different key setting, which breaks apt), the installer
  removes the repository file and that defaults file, each only if this run
  created it and `dpkg` shows the package as absent or with only config files
  left. The policy change, `extrepo`'s copy of the key and installed packages
  stay.
- `updater` adds two system-wide settings overrides (GTK title bars get
  minimize and maximize buttons, and the indicator doesn't refresh package
  lists; a user's own setting wins) and, if unset, apt's daily list refresh. A
  different file already at one of those paths is left alone.
- `apps/defaults.sh` only creates files. Anything already there is left alone,
  and it says what to change by hand.

## Defaults

`apps/defaults.sh` runs as the user it configures, never root. It configures
the apps you name, skipping any not found on `PATH`:

- **Terminator** gets Ctrl+C to copy selected text. With nothing selected,
  Ctrl+C interrupts as usual; copying clears the selection. Paste stays
  Ctrl+Shift+V. It also asks before closing, and keeps 10000 lines of
  scrollback. Apply these before saving any Terminator preferences: an
  existing config is left alone. If Terminator is open, close all its windows
  and reopen it.
- **LXTerminal** gets 10000 lines of scrollback. It creates its own config on
  first start; once that exists, change it by hand.
- **Claude Code** gets the classic renderer (`"tui": "default"`), so the
  terminal's own scrollback keeps working
  ([docs](https://code.claude.com/docs/en/fullscreen)).

It exits non-zero if a settings file couldn't be written. `backup-user.sh`
doesn't save these defaults, so run `apps/defaults.sh` again after a restore.

## Maintaining

Each app is a folder; both runners list the folders themselves.

- `<app>/install.sh` (required): calls helpers from `lib.sh`, such as
  `apt_install`, `from_extrepo` or `new_file`, and `log`/`warn`/`die` from
  `install/lib/common.sh`. A step that fails must stop the run: the `lib.sh`
  helpers do; otherwise add `|| die`.
- `<app>/defaults.sh` (optional): calls `new_default`, from `defaults.sh`.

Both files are sourced, not run. Names use lowercase letters, digits and
hyphens. For a new app, also add a row to the table above, and tests.

Test with `bash apps/tests/test_apps.sh`, also run by
`install/tests/run.sh functional`. apt, dpkg and extrepo are stubbed; checking
the real ones takes a real install. Installer checks past argument handling, and
the check that defaults refuse root, need root or passwordless sudo. The check
that the installer needs root, and the other defaults checks, need a non-root
user; the one that another user can't read Claude Code's settings also needs
passwordless sudo. Skipped checks are reported. The dev
container (`install/tests/test-in-container.sh`) can run them all.
