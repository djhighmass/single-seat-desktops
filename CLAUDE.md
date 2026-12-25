# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

**single-seat-desktops**: an installer (`install/`) that turns existing Linux accounts on a Debian
Linux Terminal VM (Android's Linux Terminal app / crosvm) into switchable,
real-hardware desktops (labwc by default, or wayfire) — one "host" account stays on
weston as the stable base, every other onboarded account gets its own
compositor, switched to one at a time via a `<user>-desktop` alias. One
human, no isolation between accounts: attacks between accounts are out of scope
(see "Security model" in `install/README.md`), so don't flag them or defend against
them; bugs within one account's session or in root helpers are still in scope.

Pure bash + systemd units/config, no build step. `install/README.md` has
the full usage/architecture rationale; read it before making changes —
most non-obvious decisions in this codebase are the product of real,
documented debugging, not arbitrary choices.

`apps/` is a separate, optional layer for applications that are a choice
(terminals, an updater, Claude Code, Chrome): a folder per app, run by a root installer
and a per-user defaults script. Third-party repositories come from Debian's `extrepo`. It is
written for a fresh machine (guards: "Scope" in `apps/README.md`). The desktop
installer does not need it.

`PLAN.md` has the objective, current milestones and when each is done.

## Commands

No build step. There is no repo-wide linter configured; `bash -n
<script>` is the syntax check used throughout (also run automatically by
`test_repo_hygiene.sh`, see below).

```sh
# Run the safe part of the suite (never disruptive)
bash install/tests/run.sh
bash install/tests/run.sh functional   # also runs apps/tests (the optional apps layer)

# Run a single test file directly
bash install/tests/functional/test_customize_terminal.sh

# The one test gated behind an env var (draws from every real account on
# the box; keep off on a shared machine unless you've verified the logic)
WF_TESTS_ALLOW_SHARED_BOX=1 bash install/tests/functional/test_core_installer.sh

# Lists (never runs) the disruptive tests
bash install/tests/run.sh disruptive
```

**No real hardware or Linux Terminal VM handy?** `dev/` has container-based
tooling for developing off-device (a regular Linux laptop, X11 or Wayland):

```sh
# the same suite in a Debian trixie container -- no systemd,
# seatd, or real accounts needed on the host
install/tests/test-in-container.sh

# a full, visible wayfire desktop -- panel, background, app menu -- as
# a window on your own desktop. Auto-detects X11 vs. Wayland; nothing
# to declare. dev-install/dev-restart/dev-customize inside the session
# drive the real installer/desktop-customize.sh against a throwaway
# wftest account.
dev/dev-session.sh
```

Neither changes any install/ script's behavior -- see `dev/Containerfile`
for the systemd/seatd/udev-group shims this needed (no systemd, no real
DRM hardware or GPU vendor driver in a container) and `dev/dev-session.sh`'s
own header for the X11/Wayland detection + uid-remap details.

**Before ever running `install/tests/disruptive/test_switch_desktop.sh`
or manually invoking `/usr/local/bin/switch-desktop.sh` yourself as an
agent**: check `cat /proc/$$/cgroup` first. If it shows a
`seat-desktop-*.service` unit, your own process tree is nested inside a live
desktop session, and `switch-desktop.sh`'s own "stop any other onboarded
user's desktop" step will kill that cgroup — including you, mid-command.
This happened for real in this project's history. Only proceed from a
session that is not nested inside any desktop unit, and even then treat
it as visibly disruptive to whatever is currently on the real display.

## Architecture

**Each desktop sits behind an adapter** (`install/desktops/<desktop>/`:
`setup` (repo only, run by the installer: `setup packages|install|migrate|configured|create`) and `adapter` (installed; `adapter apply`, `adapter session`, `adapter compositors`);
the installer's `SEAT_DESKTOP` picks it, default labwc; installed scripts
find it through `/usr/local/lib/desktop-customize/adapter`).
The shared scripts never write a desktop's files themselves (`set-background.sh` asks `adapter apply --background`).

**Core vs. personal customization are deliberately separate scripts, run
by different people/privilege levels.** `10-install-wayfire-desktops.sh`
(root, run once per account) installs the desktop's packages (applications
are in `apps/`; it adds Terminator only if no terminal is registered), then generates only a
minimal `wayfire.ini`/`wf-shell.ini` (via the adapter's `setup`) — no terminal, weather, clocks, or
launchers. `desktop-customize.sh` (no root, run by the account itself,
any time) layers those personal choices on top: the adapter's `apply` rewrites a single
`term1 =` line in `wayfire.ini` and a marker-delimited block
(`# --- wayfire-customize: begin/end managed block ---`, with its own `[panel]` header)
appended to `wf-shell.ini`. Never hand-edit inside that block or the `term1` line —
regenerate via `desktop-customize.sh --apply` instead, which reads
`~/.config/desktop-settings.conf` as its source of truth.
`backup-user.sh`/`restore-user.sh` back up exactly that conf file (plus
`timezone`/`background.png`) — nothing generated — because everything
else is cheaply re-derived from it.

**The switch mechanism has a hard invocation constraint.**
`switch-desktop.sh` (deployed to `/usr/local/bin`, invoked via a
`<user>-desktop` alias in the host account's `.bash_aliases`) must be run
*directly by the host account*, never sudo'd into, never called from
another account's shell. It calls plain `systemctl --user stop/start
weston...`, which always targets whoever is *actually calling it* — not
a named account. Getting this wrong doesn't fail loudly on its own: it
silently no-ops, weston never releases the seat, and the next desktop
launch is doomed before it starts (seatd correctly refuses the new
client, libseat falls back to an embedded seat backend that needs root
and can't get it as a regular user, hangs a fixed 10s, segfaults). The
script now explicitly checks that weston actually stopped and fails fast
with an actionable message instead of proceeding into that failure — but
the underlying constraint (run it as the host account, directly) still
stands and is not something the script can fully defend itself against.

**Root-launched GUI apps go through `pkexec-wayland`, never plain
`pkexec`.** `pkexec` resets almost the entire environment before exec'ing
as root, including `WAYLAND_DISPLAY`/`XDG_RUNTIME_DIR` — a native-Wayland
GTK app run through plain `pkexec` just fails to show a window with no
obvious error. `pkexec-wayland` (caller-side) +
`pkexec-wayland-helper` (root-side, re-exports the env) +
`local.pkexec-wayland.policy` thread those two values through as plain
arguments instead (pkexec strips environment, not argv). This is generic
— reuse it for any root-needing GUI launcher.

**Testability is threaded through specific env-var overrides, not
general mocking.** `desktop-customize.sh` and `00-create-users.sh` each
have a `main()` guarded by `if [ "${BASH_SOURCE[0]}" = "$0" ]; then main
"$@"; fi` so they can be sourced without executing. `desktop-customize.sh`
reads `CONF`/`OLD_CONF`/`SUPPORT`, and the wayfire adapter `WAYFIRE_INI`/`WFSHELL_INI`,
from the environment with real-path defaults — tests set these to point
at scratch files; production code never sets them.

## Testing philosophy (see `install/tests/README.md` for full detail)

Tests run the *real* script through its *real* CLI entry point, with
real subprocess execution (a stub terminal or `curl` placed first in `PATH`)
and real filesystem state checked afterward — not string-diffs against
source text, and not assertions about implementation details like an
exact file mode. Where a permission genuinely matters, the test checks
the reason it has to be that way (can another onboarded user actually
read this file?), not the literal numeric mode. There are no unit tests at
present; add one only for a genuinely pure, stable computation that would need
disproportionate scaffolding to reach through the real CLI.

`install/tests/.personal_pattern` (gitignored) holds the actual regex of
personal identifiers to scrub before this repo is public;
`test_repo_hygiene.sh` (committed) reads it generically and skips
cleanly if the file is absent. That pattern must never be hardcoded into
a committed file — doing so would defeat the entire point of the check.

Two test tiers by risk: `functional/` needs no live desktop
session and mostly no sudo (a couple do, and skip cleanly if it's
unavailable); `disruptive/` actually calls `switch-desktop.sh` and
visibly takes over the real display — see the invocation-constraint
warning under Commands above before ever running it.
