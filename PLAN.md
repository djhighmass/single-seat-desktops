# Plan

## Objective

A fresh Linux Terminal VM becomes a usable desktop quickly from this repo's
install and app scripts, with one Google sign-in (also used for Anthropic and
GitHub). A backup, if there is one, restores personal choices. The desktop is
replaceable: labwc now (expected for about a year), wayfire kept, room for a
third.

## Constraints

- The target features are what the repo already provides, including weather,
  extra clocks and panel volume.
- Desktops needn't match. Shared choices reach each one through its adapter,
  which does only what its desktop supports (wobbly windows: wayfire yes,
  labwc no).
- Debian packages, simple design, never destroy existing data.
- No foot.
- Testing is in Docker, with no real logins. The phone is a daily device:
  don't disrupt it, and set up remote access only when needed.

## Milestones

Aim: one a day, in order. Each change is its own pull request and leaves `main`
working.

| # | Milestone | Status |
|---|---|---|
| 1 | App cleanup | Done |
| 2 | Desktop adapter and usability tests | Done |
| 3 | labwc and quick setup | Done |
| 4a | Settings file name handled once | Done |
| 4b-1 | The installed adapter half: one `adapter` script (`apply`, `session`) | Done |
| 4b-2 | The installer's adapter half: `packages` into `setup`, with stub tests | Done |
| 4c-1 | `WLR_*` into each adapter's `session`; `adapter compositors` for `switch-desktop.sh` | Done |
| 4c-2 | Wayfire-only files (`wayfire.ini.tmpl`, `wf-shell-supervisor.sh`) into the wayfire adapter | Done |
| 4d | Neutral names | Done |
| 5 | Adapter robustness (behaviour fixes) | Done |
| 6 | Phone acceptance | In progress |
| 7 | Later enhancements | Not started |

Milestone 4 is a refactor with no behaviour change, in six pull requests (4a, 4b-1, 4b-2, 4c-1, 4c-2, 4d), one a day.
Each pull request says in its description what is and is not in it.

Milestone 5 fixed how the adapters and the scripts around them behave when something goes wrong.
Done when `adapter apply` reports a failed write and no known fix is left.

### 1. App cleanup

- The installer stops installing foot and grim; grim stays in the development
  image, for screenshots.
  Packages already on a machine are not removed.
- Terminator joins `apps/`, set up so that Ctrl+C copies a selection
  and otherwise interrupts, it asks before closing, and keeps 10000 lines of
  scrollback. LXTerminal stays as an alternative.
- The installer adds Terminator only if no terminal is registered.
- `apps/` adds an updater (Package Updater and a panel icon that opens it). The
  desktop runs standard startup files, so it needs no desktop-specific setup.
  apt's daily job refreshes the package lists; the icon doesn't.
  The panel's update count stays. Synaptic is dropped.
- "Terminal at startup" and Customize Desktop use `x-terminal-emulator`.
  Startup is on or off; the foot size choices go. A saved on/off choice keeps
  working.

Done when: tests pass in Docker; the desktop installer adds neither foot, grim
nor Synaptic; the startup terminal and Customize Desktop work with Terminator
and its settings; the updater's panel icon opens Package Updater.

### 2. Desktop adapter and usability tests

- First, usability tests against the current wayfire desktop.
- Then wayfire moves behind an adapter: packages, initial setup, applying
  choices, starting the session.
- Choices move to a desktop-neutral settings file; existing ones carry over.

Usability tests cover: panel widgets (local and extra clocks, weather from fake
data, memory, updates, volume), menu and launchers, move, resize, minimize,
maximize, restore, close, typing, background, startup terminal, the updater
icon, and Chrome showing a local page.

Not all are covered yet (milestone 7).

Done when: the usability tests pass on wayfire before and after the move;
existing choices carry over; re-applying and restoring them leaves unrelated
settings alone; all tests pass.

### 3. labwc and quick setup

- labwc adapter (xfce4-panel); labwc becomes the default. Only what labwc forces is
  renamed: the unit (`seat-desktop-<user>`), log and alias (`<user>-desktop`), and
  `set-background.sh` asks the adapter. The rest is milestone 4.
- Separate commits: wayfire full repaint (`-R`, from branch
  `wayfire-full-repaint`); `gh` in `apps/`; a short setup and sign-in guide.

Done when: the usability tests pass on labwc and still pass on wayfire; one
settings file drives both; a new container follows the guide with no manual
file edits.

### 4. Adapter cleanups (4a to 4d)

Each part leaves all tests passing on both desktops. None changes behaviour.

- **4a**: the old settings file name (`wayfire-customize.conf`) is written in one helper
  (`files/settings-file.sh`), used by the customizer, backup, restore and the installer.
  Done when the old name appears in that helper only (and the README, tests, and the old command's shim).
- **4b-1**: `desktops/<d>/apply` and `session` become one installed script, `adapter`
  (`adapter apply ...`, `adapter session`); the installed link points at it. The customizer,
  `set-background.sh`, `switch-desktop.sh` and the installer call it so. A stub adapter test covers the
  shared scripts. Done when no shared script runs `adapter/apply` or `adapter/session`.
- **4b-2**: `packages` becomes a `setup` subcommand; a stub-setup test covers the installer's calls.
  Done when the installer talks to the desktop only through `setup` and `adapter`.
- **4c-1**: each adapter's `session` sets the `WLR_*` variables, and `adapter compositors` names its
  compositor process; `switch-desktop.sh` stops what the installed adapters name. A test runs both
  adapters' `session` against a stub. Done when `switch-desktop.sh` names no `WLR_*` and no compositor.
- **4c-2**: `wayfire.ini.tmpl` and `wf-shell-supervisor.sh` move into `desktops/wayfire/`, installed
  with the wayfire adapter (`wayland-share-check.sh` and `fix-output-mode.sh` stay: the host's weston and
  both desktops use them). Done when no shared file is wayfire's.
- **4d**: neutral names in the remaining scripts, comments and docs.

## Phone acceptance (milestone 6)

Docker has no real system or login services, so these are checked on the phone,
with a recovery path agreed first:

- Switching works, and a failed start returns to weston.
- Installing updates asks for a password; audio and volume work.
- The app menu launches apps (a failure was seen on the phone but not in
  Docker).
- `gh auth login` opens Chrome on this desktop (no real login in Docker).
- labwc on the phone: typed text doesn't redraw badly (wayfire needed `-R`; labwc has
  no such flag), the panel's volume and updater icon work, the panel clock and
  weather match what the usability tests read.
- A work session on the hub has acceptable typing and lag, with no lost keys
  or redrawing text.

The full from-scratch route is checked at the next Terminal app reset, not by
wiping the phone.

Done when the listed checks pass on the phone.

Found on the phone:

- No sound in a desktop: every account runs its own sound server, and only `droid`, logged in on the seat, gets the card.
  Fix: at switch time `droid`'s PulseAudio also listens on a local socket, and the desktop uses it. Done when sound and microphone work in a desktop.
- In full-screen mode the phone's rounded corners hide both ends of the panel (screen captures don't show it).
  Low priority (an external monitor is the normal use). Fix: the labwc panel centred at 86% of the width,
  off unless chosen or the corners can be detected.

## Later enhancements (milestone 7)

- Usability coverage: volume, the updater icon, the Chrome local page. Chrome is not covered: its sandbox
  can't start in the test container.
- Usability harness: shared helpers for reading screen text and finding things on it, instead of fixed
  positions and one-off OCR in each test.
- Tentative, depending on its value: a supervisor for the labwc panel, as wayfire has.

Done when the usability tests cover them, and the supervisor is built or dropped.

## Not in scope

GPU acceleration, building desktops from source, Claude Desktop.
