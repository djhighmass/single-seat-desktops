# single-seat-desktops

Android's Linux Terminal (crosvm) gives you exactly one virtual seat — one
display path, one set of input devices — with no way to have separate
desktop sessions for different accounts or contexts natively. This
installer works around that constraint on a Debian Linux Terminal VM:
one "host" account stays on weston as the permanent stable base, and
every other onboarded account gets its own real-hardware compositor
(labwc by default; `SEAT_DESKTOP=wayfire` for wayfire), switched to one at a
time via a `<user>-desktop` alias.

## Security model

One human; the accounts are their personas on one device. There is **no
isolation between them**: all get `video`/`render` access, and switching is
authorized by the host account's root access, not by proving you are the
target. Attacks between accounts are out of scope. Don't share the device
with someone you don't trust.

## Requirements

- Debian-based Linux Terminal VM (developed against Debian 13 "trixie").
- A host account that normally owns the display via weston (default
  `droid`, the Terminal app's default account) with working sudo.
- Physical/dock keyboard+mouse+monitor for anything beyond the phone's own
  screen — not required to run the installer itself.

## Usage

```sh
cd install

# 1. Make sure every account you want exists. Skips accounts that
#    already exist without touching them.
sudo ./00-create-users.sh alice bob carol

# 2. Wire up whichever of those accounts you want as desktops.
sudo ./10-install-wayfire-desktops.sh
```

For scripted rebuilds, both take their answers as flags instead:

```sh
sudo ./00-create-users.sh --sudo-level=3 alice   # 1 none, 2 password, 3 passwordless
sudo ./10-install-wayfire-desktops.sh --host=droid --users=alice,bob \
    --timezone=alice:Europe/Berlin --timezone=bob:America/Chicago
```

`--users` makes the core installer ask nothing at all. Each name must be
an account the interactive picker would have listed, and each timezone
must exist under `/usr/share/zoneinfo` (users without one get the system
default); anything invalid aborts the run before it changes anything.
`adduser`'s own password prompt is the one question `00-create-users.sh`
still asks, so passwords never have to live in a script or file. The
interactive timezone prompt re-asks on a name that doesn't exist, since
a misspelled zone silently becomes UTC.

`10-install-wayfire-desktops.sh` sets up the **core desktop only** — enough
for a working, switchable session with a panel, background, policy agent,
and app menu. It deliberately does not ask about a terminal, weather,
or clocks: those are personal taste, not core
plumbing, so every onboarded user gets a **Customize Desktop** entry in
their own app menu to pick whichever of those they personally want,
whenever they want (see below). Concretely, the core installer will:

1. Install prerequisites (the desktop's packages (labwc and xfce4-panel, or
   wayfire and wf-shell), `seatd`,
   `jq`, `curl`, `dex`, `wlr-randr`, `inotify-tools`, plus what the shared tools
   below need — `yad`, `lxpolkit`, `polkitd`, `pkexec`, and Terminator if no
   terminal is registered — installed for everyone up front) and start `seatd`,
   auto-detecting which group it actually runs as rather than assuming
   `video`. It also shortens the random delay of `apt-daily.timer`, so the
   package lists are refreshed on a VM that is not up for long.
2. Install a polkit rule so every user authenticates as themselves
   (`49-self-auth.rules`), and two app-menu tools available to *every*
   onboarded user automatically, system-wide, needing no root to run:
   **Change Background** (a `yad` file-browse dialog) and **Customize
   Desktop** (`desktop-customize.sh`, described below).
3. Ask which existing account is the host (stays on weston).
4. List every other real account and let you pick which to onboard.
5. For each one: group membership, linger, a timezone, and the desktop's minimal
   config (labwc: `autostart` and the panel's layout; wayfire:
   `wayfire.ini`/`wf-shell.ini`) — that's it.
6. Deploy `/usr/local/bin/switch-desktop.sh` and wire a `<user>-desktop`
   alias into the host's `.bash_aliases` for each onboarded account, and a drop-in for
   `weston.service` that skips its start while a desktop has the display.

### Personal customization

Any onboarded user can run `desktop-customize.sh` themselves (no root
needed — from their own app menu's **Customize Desktop** entry, or
directly from a terminal) to pick:

- a terminal opened at startup (Debian's `x-terminal-emulator`). For
  Terminator's settings, run `apps/defaults.sh terminator` as the user
- a weather widget (geocoded from a place name you type)
- extra clock widget(s) (repeatable `LABEL TZ` entries — one
  second-timezone clock, or a whole world clock row)
- on labwc, whether the panel stays clear of a phone's rounded corners (on unless turned off)

Each part shows its current setting; Enter keeps it.

Their answers are saved to `~/.config/desktop-settings.conf`, so running
it again re-applies (or lets them change) the same setup — handy for
rebuilding a personal environment from scratch after
`--force-new-user-customizations` resets the core files, or on a fresh
account. `desktop-customize.sh --apply` re-applies saved answers with no
prompts; `--show` prints them. The choices are desktop-neutral: the
desktop's adapter (`desktops/<desktop>/adapter apply`) writes them into that
desktop's own files. Choices saved before this as `wayfire-customize.conf`
are copied to the new file on first run (the old one is left alone), and
`wayfire-customize.sh` still works as the old name.

### Backup and restore

`backup-user.sh [output-file]` bundles the account's source-of-truth
preferences -- `desktop-settings.conf`, `timezone`, and `background.png`
if set -- into one portable archive (default:
`~/single-seat-desktop-backup.tar.gz`). Nothing generated (the weather-fetch script,
the extra-clock script, `wf-shell.ini`'s managed block) is included --
those are derived from the conf file and get rebuilt by re-applying it,
so backing them up too would be redundant and could drift from whatever
templates the installer ships as it evolves.

`restore-user.sh <archive>` restores one onto any onboarded account (core
must already be installed for it) and re-applies it immediately. Nothing
in the archive references a username or home path, so restoring onto a
different account than the backup came from, or onto entirely new
hardware after copying the archive off-device (Google Drive, another
device, wherever), works the same way. Neither script needs root.

Then, **from the host account's own terminal** (not sudo'd into anything):

```sh
alice-desktop   # whichever <user>-desktop alias you set up
```

This stops weston and starts that user's own compositor directly
on the real display, and drops you into a `sudo su - <user>` shell in the
same breath. Exiting that shell does **not** kill the compositor — it
keeps running (that's what `loginctl enable-linger` is for). To switch to
someone else, just run another `*-desktop` alias from the host's terminal.
To go back to the plain shared weston desktop, stop the desktop as the host:
`sudo systemctl stop 'seat-desktop-*.service'`, and Weston starts again. While a desktop has
the display it doesn't start any other way (`switch-desktop.sh` holds a lock).

### After a Terminal app upgrade or reset

An update of Android's Terminal app can leave you with a fresh VM: it shows
"The Linux terminal that you were using is out of date. Please upgrade to
proceed" and the old system is kept read-only at `/mnt/backup`. The app's own
"Restore" option brings back packages but can stall, and it does not recreate
your extra accounts. Rebuilding from this repo plus the backup, in order:

```sh
# 1. accounts (adduser asks for a password; add --sudo-level=3 for passwordless)
sudo ./00-create-users.sh alice bob

# 2. look first, then copy each home back from /mnt/backup
sudo ./05-restore-homes.sh --dry-run
sudo ./05-restore-homes.sh

# 3. the desktops
sudo ./10-install-wayfire-desktops.sh --host=droid --users=alice,bob

# 4. apps
sudo ../apps/install.sh terminator updater

# 5. in each user's own login, from a copy of the repo they can read
apps/defaults.sh terminator     # Terminator's settings
desktop-customize.sh --apply    # if they had saved choices
```

`05-restore-homes.sh` only reads the backup and is a plain copy of each home,
owned by its account. To leave something out, add `--exclude=PATTERN` (an
rsync exclude pattern; repeatable), e.g. `--exclude=.ssh`. A file that already
exists and differs (in size or modification time) is kept as
`<name>.pre-restore-<time>`. An account that does not exist yet, or has no
home directory, is listed and skipped (nothing is created) and the script
exits non-zero, so run it again once that is fixed. Re-install anything the backup restores only as
data (for example your editor or CLI tools) with `apt` afterwards.

## Re-running / idempotency

Safe to re-run any time. What happens on a second run differs by step:

- **Always reapplied** (safe no-ops if nothing changed): package
  installs, `seatd` enablement, the polkit rule, the shared app-menu
  tools, group membership, `loginctl enable-linger`, the deployed
  `switch-desktop.sh`, and the host's `*-desktop` aliases (an earlier `*-wayfire` alias is replaced). Re-running
  picks up any improvements to `files/switch-desktop.sh` without
  touching per-user config.
- **Only generated once**: a user's core `wayfire.ini`, `wf-shell.ini`,
  and timezone file. If a user already has a `~/.config/wayfire.ini`,
  the installer leaves their core desktop exactly as it is rather than
  re-prompting and clobbering it. Their `desktop-customize.sh` choices
  live in a separate file and are never touched by this script either
  way.
- **One exception, always reapplied**: `foreign-toplevel` in `[core]
  plugins`, and `autostart_wf_shell = false` plus `shell =
  wf-shell-supervisor.sh` under `[autostart]`. A re-run adds just these
  to an existing `wayfire.ini` (backing it up first, only if it changes);
  every other line, including `term1`, is left alone.
- **Changing desktops** (`SEAT_DESKTOP`): the adapter is for choosing the desktop you use day to
  day; changing it is rare. The installer makes the change convenient (an account new to that desktop gets its saved
  choices, such as weather and clocks, applied), but a session that is already open keeps running its
  old desktop, and its helpers are not meant to be used across the change. Restart the desktop
  (or the machine) after re-running with a different `SEAT_DESKTOP`. An account that was already set
  up for that desktop keeps its old settings: run `desktop-customize.sh --apply` to bring them up to date.
  Switching to an account that was not set up for the new desktop is refused.

To force a specific reconfiguration pass (e.g. a different timezone),
re-run with:

```sh
sudo ./10-install-wayfire-desktops.sh --force-new-user-customizations
```

This resets the named user(s)' core files — each existing file is backed
up first as `<file>.bak-<timestamp>`, never silently discarded — and
their saved `desktop-customize.sh` choices are applied again on top of the
fresh base.
Close the desktop first: on labwc a running panel's settings daemon writes its
old panel layout back over the reset one when it exits.

## Title bars

wayfire draws every window's title bar (`preferred_decoration_mode =
server`), with minimize, maximize and close buttons and borders to resize
by. Otherwise GTK3 apps draw their own on wayfire, with only a close
button. New users get it from the template; on a re-run it's added to an
existing `wayfire.ini` unless that already sets `preferred_decoration_mode`.

### Typed text looks erased and retyped (wayfire full repaint)

On a Pixel 9 Pro XL, with Wayfire's software renderer on crosvm's virtio-gpu, typing
in a shell or `cat` made the word being typed flicker: erased and retyped on screen
while the text itself arrived correctly. Plain weston did not do it, and neither did
voice typing or another keyboard app change it. Starting Wayfire with `-R` (full-output
repaint) cured it. The wayfire adapter's `session` now passes `-R` (about 0.15 of
one core idle); delete it from the installed
`/usr/local/lib/desktop-customize/desktops/wayfire/adapter` if you don't see the
problem. It looks like a damage / buffer-age problem with partial repaints; seen on one
phone.

### labwc and its panel

labwc is the default desktop. Its panel is xfce4-panel, which keeps its layout in
`~/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml` (written once by the
adapter's `setup`). Its command-output items (updates, memory, weather, extra clocks)
are genmon plugins, which keep their settings in `~/.config/xfce4/panel/genmon-N.rc`,
rewrite them when the panel stops, and show only output wrapped in `<txt>`. So `apply`
stops the panel, writes the weather and clock items (genmon-7, genmon-8; empty when
off), and starts it again. When a display is added or removed, `kanshi` has the panel
restarted, as it can lose items then. To turn that off, comment out the `watch-displays` line
in labwc's `autostart` (the installer adds a deleted one back). The background is `swaybg`,
started from `autostart` and restarted by `set-background.sh` through the adapter.

When the desktop fills a phone's screen, rounded corners would hide the ends of the panel. On a
hand-held screen of exactly a known size (Pixel 6 to 10, not every model; see `phones()` in the
adapter) the panel is shortened by 5 mm at each end, upright or rotated; anywhere else it is full
width. The installer, run interactively, offers to read the phone's model by opening a page in
the phone's browser (Chrome or similar): then a listed
model counts only its own sizes and another make none (delete
`/usr/local/lib/desktop-customize/phone-model` to have it asked again, say on a new phone). Only the Pixel 9 Pro
XL has been checked; `desktop-customize.sh` turns this off. It is done by the same
`watch-displays` line. A panel you have moved from the top is not shortened, and a length of your
own other than 100% is left alone. `dev/phone-screen.py` shows what the glass hides.

## Why some of this looks the way it does

A few non-obvious things this installer bakes in, each the product of
real debugging (see `wayfire-multiuser-desktop-checkpoint.md` in the
parent project for the full history):

- **`loginctl enable-linger` is mandatory, not optional.** Without it,
  `systemd-logind` tears down a user's `/run/user/<uid>` the moment their
  last login session (e.g. the `sudo su - <user>` shell the alias drops
  you into) exits — even though their `wayfire` process itself is still
  running. Already-connected clients (like a terminal launched at
  startup) keep working off their existing socket fd, but anything that
  tries to connect *after* that point (the panel, a newly launched app)
  silently fails with "no wayland display."
- **`switch-desktop.sh` must be run by the host account directly, never
  via `sudo <script>`.** Wrapping the whole script in `sudo` strips the
  host's own systemd `--user` D-Bus session, which is needed to stop and
  restart `weston.socket`/`weston.service`.
- **The compositor is launched via `systemd-run -p PAMName=login`, not plain
  `sudo -u <user> <compositor>`.** A plainly-sudo'd process has no logind
  session at all (`sd_pid_get_session()` on it returns nothing), and
  without one, `pkexec` can't find the target user's own `lxpolkit`
  registered as an authentication agent for that (nonexistent) session.
  It falls back to a text-mode prompt that tries to read from the
  invoking shell's leftover controlling terminal -- which it isn't the
  foreground process group of, so the kernel just parks it forever in
  stopped state. That's what "invalid session for pid" and apps hanging
  when they ask for a password (any `pkexec` GUI tool) turn out to
  be. `-p PAMName=login` gives the session a real id, which is enough for
  `pkexec` to route through the GUI agent instead.
- **A polkit rule (`49-self-auth.rules`) makes every user their own
  admin.** Every onboarded account is in the `sudo` group, so without
  this rule `pkexec` has several valid "admin" identities to choose from
  and asks the caller which one to authenticate as -- confusing on a
  single-seat multi-user box, and exactly what "asks in the terminal what
  user to run as" was.
- **`switch-desktop.sh` stops any other onboarded user's `seat-desktop-*`
  systemd unit (and an old `wayfire-*` one) before starting the new one.** seatd only lets one client
  hold the seat at a time; switching straight from one user's session to
  another's without an explicit handoff step risks the new compositor
  being refused the seat, or leftover state from the old one bleeding
  into the new session.
- **A desktop uses the host's sound server.** The sound card is opened only to
  the host, so at each switch its PulseAudio also listens on
  `/tmp/single-seat-pulse.sock` and the desktop gets `PULSE_SERVER` pointing
  there. If that server restarts, switch again to get sound back.
- **The DRM connector-stabilization wait** exists because this
  environment's display isn't a real EDID-negotiated hardware connector —
  it's virtio-gpu output mirroring whatever Android window currently
  hosts the Terminal app, which can renegotiate mode a few times right as
  an external monitor attaches. Launching a compositor mid-flap crashes
  its early Wayland clients.
- **Root-launched GUI apps go through `pkexec-wayland`, never plain
  `pkexec`.** `pkexec` resets almost the entire environment before
  exec'ing as root -- it only conditionally keeps `DISPLAY`/`XAUTHORITY`
  (and only because the action sets `allow_gui`), never
  `WAYLAND_DISPLAY`/`XDG_RUNTIME_DIR`. A native-Wayland GTK app run this
  way falls back to X11/Xwayland, which doesn't expose a usable
  Xauthority cookie to outside processes here either -- so it fails
  GTK init with "Authorization required" and never shows a window at
  all, with no obvious error at the point you clicked the launcher.
  `pkexec-wayland` threads the caller's `WAYLAND_DISPLAY`/
  `XDG_RUNTIME_DIR` through as plain arguments (pkexec strips
  environment, not argv) via its own polkit action and a small root-side
  helper that re-exports them before exec'ing the real command. It's
  generic -- any root-needing GUI launcher can use it.
- **Core plumbing and personal taste are deliberately separate
  scripts.** The root-run core installer has no opinion on whether you
  want weather or a launcher bar full of icons; `desktop-customize.sh`
  runs as the user it affects, needs no root (optional apps are installed
  separately, from `apps/`), and is exposed the same
  way to every account via a system-wide `.desktop` entry rather than a
  per-user copy — so onboarding a new account doesn't mean re-answering
  someone else's preference questions, and a user can rebuild their own
  setup from `~/.config/desktop-settings.conf` any time without needing
  the installer at all.
- **The panel and background are supervised.** The display is
  virtio-gpu output mirroring an Android window, so every resize, rotate
  or dock reconnects it and kills `wf-panel`/`wf-background`; `wf-panel`
  can also abort in GTK/cairo. wayfire's `autostart_wf_shell` starts them
  only once. `wf-shell-supervisor.sh` restarts them, re-runs
  `fix-output-mode.sh` after a restart, gives up on a crash loop, and
  logs to `~/.cache/wf-shell-supervisor.log`.
- **Display variables are published to the user's activation
  environment.** The compositor runs under `systemd-run`, so the user's service
  manager lacks `WAYLAND_DISPLAY`/`DISPLAY`; `xdg-desktop-portal-gtk`
  then fails and every GTK app waits out a 25s D-Bus timeout at startup.
  On wayfire the supervisor publishes them first (panel start: ~25s → ~0.4s).
- **Standard startup files run through `dex`.** wayfire doesn't read
  `/etc/xdg/autostart` itself; `dex --autostart` in `wayfire.ini` does, so an
  app that ships an entry there needs no desktop-specific setup. `lxpolkit` is
  started this way too.
- **The window list needs `foreign-toplevel`.** Without it the panel's
  window-list widget disables itself, leaving no way to switch windows
  (Super doesn't reach the guest, and no switcher plugin is loaded).
- **`wf-panel`/`wf-background` read `~/.config/wf-shell.ini`, not
  `wayfire.ini`.** They're a separate GTK application (`wf-shell`) with
  their own config file and their own `wf-config` parser; nothing you put
  in `[panel]` inside `wayfire.ini` has any effect.
- **`<alt>` instead of `<super>` for move/resize.** The Super/Meta key
  never reaches the guest at all through this dock/USB-HID/crosvm input
  chain — confirmed with `wev`. This is an Android Linux Terminal quirk,
  not a general Linux desktop assumption.
- **No GPU acceleration is available at all on this hardware/OS
  combination** (Pixel 9-class devices) — Google's Gfxstream passthrough
  for the Linux Terminal app is hard-gated to Pixel 10 only. `pixman`
  (CPU rendering) plus `WLR_NO_HARDWARE_CURSORS=1` and
  `WLR_DRM_NO_ATOMIC=1` is the best available software-rendering path,
  not a workaround for a fixable bug.

## Layout

```
install/
  00-create-users.sh              pre-script: adduser for missing accounts
  10-install-wayfire-desktops.sh  core installer (no personal-taste prompts)
  lib/common.sh                   shared shell helpers
  desktops/<desktop>/             an adapter, labwc (the default) or wayfire (one folder per desktop; the installer's SEAT_DESKTOP picks it):
    setup                         `setup packages` lists its Debian packages, `setup install` installs its root-owned helpers; the rest is its per-user config
                                  (labwc: autostart, panel layout; wayfire: wayfire.ini, wf-shell.ini)
    adapter                       installed on the machine: `adapter apply` writes the neutral choices into them,
                                  restarts the panel, shows a background; `adapter session` starts the
                                  compositor with its `WLR_*` settings and `adapter compositors` names its
                                  process (both used by switch-desktop.sh)
    wayfire only: wayfire.ini.tmpl (core per-user config, minimal) and wf-shell-supervisor.sh
                                  (`setup install` puts it in /usr/local/bin; each wayfire.ini [autostart]
                                  starts it; it keeps wf-panel/wf-background running)
  files/
    switch-desktop.sh             deployed to /usr/local/bin
    weston-switch-lock.conf       deployed to
                                   /etc/systemd/user/weston.service.d/single-seat.conf
    49-self-auth.rules            deployed to /etc/polkit-1/rules.d
    panel-*.sh                    static panel widget scripts (core)
    phone-model.py                run by the installer to ask the phone its model
    desktop-customize.sh          deployed to /usr/local/bin -- run by any
                                   user, for themselves, no root needed
    desktop-customize.desktop     deployed once to
                                   /usr/local/share/applications -- every
                                   user's app menu picks it up automatically
    backup-user.sh                deployed to /usr/local/bin -- CLI only,
                                   no app-menu entry
    restore-user.sh               deployed to /usr/local/bin, same pattern
    owf-update-weather.sh.tmpl    weather fetcher template, deployed to
                                   /usr/local/lib/desktop-customize -- read
                                   by desktop-customize.sh, lat/lon filled
                                   in per user at customize time
    panel-weather.sh              weather panel script, same deployment
    owf-weather.service/.timer    systemd --user units, same deployment
    set-background.sh             deployed to /usr/local/bin -- GUI (yad)
                                   wallpaper picker + restart, shared
    set-background.desktop        deployed once, same pattern as
                                   desktop-customize.desktop
    pkexec-wayland                deployed to /usr/local/bin -- generic
                                   wrapper for launching a root GUI app
                                   without losing the Wayland session
    pkexec-wayland-helper         deployed to /usr/local/bin -- root side
                                   of pkexec-wayland, re-exports the
                                   caller's Wayland env before exec'ing
    local.pkexec-wayland.policy   deployed to /usr/share/polkit-1/actions
    apt-daily-delay.conf          deployed to
                                   /etc/systemd/system/apt-daily.timer.d/single-seat.conf
    portal-timeout.conf           deployed to
                                   /etc/systemd/user/<unit>.d/override.conf
                                   for the three xdg-desktop-portal units
```
