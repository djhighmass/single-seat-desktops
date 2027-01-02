# Test suite

```
./run.sh              the same as functional (never disruptive)
./run.sh functional   (also runs ../../apps/tests, the optional apps layer's test)
./run.sh disruptive   lists the disruptive tests -- run one yourself
```

## Philosophy

Tests are purpose-driven: does X actually fulfill Y by doing Z. Almost
everything here runs the *real* script through its *real* CLI entry
point (`desktop-customize.sh --apply`, `00-create-users.sh`,
`10-install-wayfire-desktops.sh`), with real subprocess execution (a
stub terminal or `curl` to observe real behavior) and real file-system state
checked afterward -- not string-diffs against expected source text, and
not assertions about implementation details like an exact file mode.
Where a permission genuinely matters, the test checks the reason it has
to be that way (can another onboarded user actually read this file?),
not the literal numeric mode.

**There are no unit tests at present.** The bar for adding one: a genuinely
pure, stable contract where testing it end-to-end would need
disproportionate scaffolding for what it's checking. The default is
functional, precisely so that refactoring an internal implementation
doesn't force rewriting the tests that cover it.

A couple of functional tests still extract a small function out of a
script (`install_nopasswd_sudoers` in `00-create-users.sh`) -- not to
dodge testing real behavior, but to dodge an *unrelated* dependency
(`adduser`'s interactive password/GECOS prompts) that has nothing to do
with the bug being guarded against. The extracted code is still real,
still called with real arguments, still exercised through real
`visudo`/`usermod`/file-install calls.

Nothing a test produces -- generated configs, screenshots, backup
archives -- ever lands in the repo. Everything runs against a
`mktemp -d` scratch directory, discarded on exit.

## Layout

```
lib/testlib.sh           shared assert helpers + scratch-dir setup
functional/               real scripts, real execution, mostly no sudo
../../apps/tests/         the optional apps layer's test; run.sh runs it with functional/
disruptive/               real switch-desktop.sh calls -- never auto-run
usability/                a real wayfire or labwc desktop in a container, driven with a pointer and keyboard
../../dev/vm-scenarios.sh real switches in a local VM (dev/vm-test.sh test)
.personal_pattern         gitignored -- see test_repo_hygiene.sh
```

## Usability tests

`usability/run.sh` (not part of `run.sh`; needs a container runtime and `/dev/dri`) runs
the real installer, starts headless wayfire with its panel, and drives it:
`inputd.py` holds a virtual keyboard and pointer open (wlrctl and wtype cannot:
their devices vanish, so a headless desktop never gives windows keyboard focus),
`grim` takes screenshots, `tesseract` reads the panel and menu, and wayfire's IPC
reports window state. `SHOTS_DIR=dir` keeps the screenshots. A `known problem`
line is behaviour that is wrong today; it does not fail the run.
`test_volume.sh` uses a real PulseAudio with a null device (real sound is checked
on the phone). `test_zy_updater.sh` needs the network, to install the `updater` app.

`DESK=labwc usability/run.sh` runs labwc instead (default wayfire; the installer gets
`SEAT_DESKTOP`). labwc cannot be asked where a window is, so `lib_labwc.sh` replaces
the wayfire helpers: the tests' window is `probe.py`, a magenta window with labwc's
title bar, found by colour in a screenshot (the `lwc_*.sh` tests), and the title-bar
buttons are at measured offsets. The panel, background and startup tests are shared.

## Implemented

- **functional/test_customize_terminal.sh** -- `desktop-customize.sh --apply`
  generates the `[autostart]` term1 line; the line is then *actually
  executed* through a real shell against a stub `x-terminal-emulator`,
  checking that it starts and where its real stdout/stderr landed. Also that
  a `wayfire.ini` with no `[autostart]` gets one, that older saved
  choices (`WANT_FOOT`) still apply, that only the
  interactive run waits for Enter at the end, and that Enter at every
  question keeps the current settings.
- **functional/test_customize_panel_restart.sh** -- `desktop-customize.sh
  --apply` leaves exactly one panel, with and without the real supervisor
  (stand-in `wf-panel`; skips if a real one is running), and fails if no new panel stays up.
- **functional/test_customize_failures.sh** -- `desktop-customize.sh --apply` exits non-zero
  when a weather or clock helper cannot be written, the weather timer cannot be set up or weather
  has no coordinates, and still applies the other choices; so does a run that cannot save them, which keeps the
  previous ones.
- **functional/test_customize_weather.sh** -- generates the per-user
  weather fetcher, then runs *that* generated script for real against a
  stub `curl`. Covers both the happy path and the jq-null-handling
  regression (a response missing `current_weather` must leave prior data
  untouched, not write a bogus 0°C reading). A new location that cannot be
  looked up does not take the old one's coordinates.
- **functional/test_customize_clock.sh** -- generates the extra-clock
  script, runs it for real under a forced TZ, checks output against
  `date` itself rather than a hand-computed string. Also covers turning
  clocks back off (script and wf-shell.ini entry both actually removed),
  that a label with quotes or `$(...)` is printed, not run, and that the prompts ask again for a
  time zone the system doesn't have.
- **functional/test_customize_idempotent_block.sh** -- re-applies with
  different combinations of extras repeatedly; checks the real
  `wf-shell.ini` never ends up with a duplicated or stale managed block.
  Also that a saved file with the old Synaptic choice still applies.
- **functional/test_ensure_terminal.sh** -- the installer adds Terminator only
  when no `x-terminal-emulator` is registered.
- **functional/test_restore_homes.sh** -- runs `05-restore-homes.sh`'s real
  copy logic against scratch directories (no sudo): everything copied,
  `--exclude` honoured, differing files kept as
  `.pre-restore-<time>`, dry run writes nothing, the backup is never
  modified, and the CLI refuses a missing backup or unknown option.
- **functional/test_labwc_adapter.sh** -- the labwc adapter through the real
  `desktop-customize.sh`: the startup terminal in labwc's autostart and the weather and
  clock items in the panel's genmon settings are applied, re-applied and turned off, the
  user's own lines are kept, and (as root) `setup create` writes a complete account.
- **functional/test_wayfire_apply_failures.sh** -- the wayfire adapter's `apply` exits non-zero
  when it cannot write one of wayfire's files, and still writes the other; a failed write keeps the
  panel's earlier items. Also that an interrupted `setup create` is not counted as configured.
- **functional/test_wayfire_background.sh** -- the wayfire adapter's `apply --background` sets
  `image =` in `[background]` only, adds it when missing, and a failed write keeps the file.
- **functional/test_switch_prepared.sh** -- `switch-desktop.sh` (with stub `sudo` and `systemctl`)
  refuses an account not prepared for the desktop, before it stops anything.
- **functional/test_adapter_session.sh** -- each adapter's `session` run against a stub `stdbuf`:
  it starts its compositor with the software-rendering `WLR_*` settings (over a stale
  `WLR_BACKENDS`), and `compositors` names the process.
- **functional/test_wayfire_full_repaint.sh** -- checks the wayfire adapter's `session`
  starts wayfire with `-R` (text and syntax only; the real launch is the
  disruptive test).
- **functional/test_backup_restore.sh** -- runs the real
  `backup-user.sh`/`restore-user.sh` against scratch `$HOME` directories
  (no sudo needed, neither script touches anything outside `$HOME`).
  Covers the archive containing only source-of-truth files and nothing
  generated, restoring onto a fresh/differently-located home and having
  it actually re-apply (terminal autostart, extra clock, background image all
  present afterward, not just files copied), round-trip idempotency, and
  a partial (background-only) backup degrading gracefully instead of
  crashing. Also that a damaged archive or a failed copy keeps the saved
  choices.
- **functional/test_pkexec_wayland.sh** (needs sudo) -- proves the actual
  mechanism against the host's already-running weston: given the
  caller's real `XDG_RUNTIME_DIR`/`WAYLAND_DISPLAY` passed as arguments, a
  process running as root can connect to the caller's compositor. Uses
  `wlr-randr`'s "failed to connect" message to tell a real connection apart
  from a failed one, not just an exit code.
- **functional/test_create_users_sudoers.sh** (needs sudo; creates and
  deletes a disposable account) -- the sudoers write-order fix: a failing
  `visudo` must never leave a file in `/etc/sudoers.d/`, and a passing
  one must install something `visudo` itself accepts.
- **functional/test_user_dirs_ownership.sh** (needs sudo; creates and
  deletes a disposable account) -- every directory `ensure_user_dirs`
  creates is the user's: they can create under `~/.local/share` on a
  fresh home and on one with a root-owned `~/.local`, and a symlink is
  never chowned through.
- **functional/test_fix_output_mode.sh** -- the real
  `fix-output-mode.sh` against a stub `wlr-randr`: it keeps the preferred
  mode's orientation (portrait or landscape), and picks the largest mode
  overall when none is marked preferred.
- **functional/test_wf_shell_supervisor.sh** -- the real supervisor
  against stub panel/background commands and a `sleep` standing in for
  the compositor: a client that exits is restarted and the output mode
  re-applied, a crash-looping one is given up on, nothing restarts once
  the compositor is gone, the compositor is found when it isn't the
  supervisor's ancestor, and only the display variables actually set
  get published (through a stub, never the real user's environment).
- **functional/test_wayfire_ini_migration.sh** (needs sudo; creates and
  deletes a disposable account) -- an earlier installer's `wayfire.ini`
  gains the newer core settings (including wayfire-drawn title bars, in
  a new `[core]` if there is none, and never overriding an explicit
  `preferred_decoration_mode`), keeps everything else (including a
  `term1` line), stays user-owned, is backed up once, is untouched by a
  second run, and still loads under a real headless wayfire.
- **functional/test_noninteractive_validation.sh** (needs sudo) -- a
  misspelled timezone, an unknown or host account, a stray `--timezone`,
  or a bad `--sudo-level` each abort with a reason before any package
  install or `adduser`. The success path is in `test_core_installer.sh`
  (gated).
- **functional/test_repo_hygiene.sh** -- sweeps the actual publish
  surface (git-tracked + untracked-but-not-ignored files, from the repo
  root down) for personal identifiers, plus a syntax check on every
  published `.sh` file. The identifier pattern lives in the gitignored
  `install/tests/.personal_pattern` (one `grep -E` pattern, e.g.
  `'alice|bob|alice@example\.com'`), never in a committed file -- with no
  such file present, that half of the check is skipped rather than
  silently checking nothing.
- **functional/test_core_installer.sh** (needs sudo; requires
  `WF_TESTS_ALLOW_SHARED_BOX=1` -- off by default because the account
  picker draws from *every* real account on the box, and a bug in this
  test itself could touch a real one) -- idempotent second run
  (byte-identical, no backup created), `--force-new-user-customizations`
  backing up correctly, a package list that fails or is empty stopping
  the installer, all against a disposable throwaway account whose
  index in the installer's own candidate list is computed by exact
  username match, never `'all'`. **Actually run against this project's
  own shared box** (explicit go-ahead given, index verified by hand
  first) -- caught a real bug on the first run: `policykit-1` no longer
  exists as an installable package on this Debian version (split into
  `polkitd`+`pkexec`), which aborted the whole installer under `set -e`
  before it ever reached per-user provisioning. Fixed in
  `10-install-wayfire-desktops.sh`; passes cleanly now.
- **disruptive/test_switch_desktop.sh** (needs sudo, visibly takes over
  the real display -- **never run by an agent except with explicit,
  per-run confirmation, and only when it's first confirmed the agent's
  own session isn't nested inside any live wayfire session** -- otherwise
  only a human, from the host account's own terminal) -- basic switch +
  real logind session, the rapid-double-switch race (regression test for
  the generation-token fix), the switch log's cross-user permission
  isolation, and the forced-crash-triggers-rollback path. **Actually run**
  against a real onboarded `wftest` account, and found two more real bugs
  in the process (both fixed):
  - `switch-desktop.sh` must run as the host account directly -- its own
    documented precondition -- because `systemctl --user stop
    weston...` targets whoever is actually *calling* the script, not
    some named host account. Running it as the wrong user makes that
    call a silent no-op: weston never releases the seat, so the next
    wayfire launch is doomed before it starts -- seatd correctly refuses
    the new client, libseat falls back to its embedded seat backend
    (needs root, can't get it as a regular user), and it hangs for a
    fixed 10s before segfaulting. This is almost certainly what actually
    caused the "wayfire exits after ~10s/93s for no clear reason" mystery
    seen several times earlier in this project's history, now that it's
    fully explained rather than shrugged off as environment flakiness.
    `switch-desktop.sh` now explicitly checks that weston actually
    stopped and fails fast with an actionable message instead of
    proceeding into that failure mode.
  - The switch log's `umask 077` protection (cross-user unreadability)
    had an edge case: `/tmp`'s sticky bit means only a file's *original*
    owner can overwrite it, so a stale log left by a run under the wrong
    user (exactly the scenario above) silently blocked the correct
    user from ever writing their own log at all. Fixed by having
    `switch-desktop.sh` clear its own log and generation-token files
    (via `sudo -n rm`) before writing them, rather than assuming it can
    always just open them for writing.

## Not yet covered (see the earlier design notes below for shape)

- Screenshot-based visual checks (panel position, window overlap) --
  `grim` + direct visual inspection, not yet scripted.
- Sequential 10x switch cycling for zombie/failed-unit accumulation.
- Portal-timeout regression measurement (wayfire-start to
  panel-layer-shell-configure gap).
- Weather's live geocoding API call (deliberately not exercised --
  `--apply` mode never geocodes, only the interactive prompt does).

## Backup & restore

Implemented (`install/files/backup-user.sh`, `restore-user.sh`) and
covered by `functional/test_backup_restore.sh` above.
