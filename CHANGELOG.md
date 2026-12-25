# Changelog

## Unreleased

### Fixed

- `zmx-new` with no command refuses inside a session, on stderr with status 1. It used
  to attempt a nested attach, which fails and leaves you in the outer session (ISS-004).
- The Codex state hook works on macOS, where it did nothing: it finds Codex's terminal
  with `lsof`, as there is no `/proc` (CHR-001).

### Changed

- `zmx-new` names the project as the shared project registry declares it, where
  `orrery-project-for` is on PATH and has a project for the directory. Otherwise it
  derives the project as before. `ZMX_PROJECT_FOR` names another program, or none when
  empty (IMP-020).
- `zmx-state` writes a session's `project` and `state` onto its orrery window, as the
  attributes `zmux/project` and `zmux/state`, where `orrery` is on PATH and a window is
  tagged `zmx/session=NAME`. `zmx-state --window NAME` does that alone and writes no
  label. The wrapper calls it after each `state` it writes around `zmx run`, where
  `zmx-state` is on PATH. `ZMX_ORRERY` names another program, or none when empty
  (IMP-021).
- `zmx-state` writes to every window that shows the session, however it was opened. It
  finds the session's clients, the `zmx attach` processes that name it, and asks orrery
  for each one's window by `process=PID` (orrery IMP-244). It writes the session's name
  too, as `zmx/session`. `zmx-state --sweep` writes every session a window shows and
  clears a window that no longer shows its session. An older orrery is asked as before:
  by its config's `set-zmx-session-attributes`, then for the tagged window. `pkgs.zmx-state`
  now carries `jq` (IMP-023).
- The flake declares `aarch64-linux`, so its packages, overlay and checks evaluate there.
  Not yet built on an aarch64 host.
- `pkgs.zp`: zmx-picker 0.6.0. It lists sessions zmx cannot reach as
  stale, with the reason, and Ctrl-X stops their daemon. It now carries `lsof` and
  `procps` for that.
- `pkgs.zp` marks each session's `state` ahead of its name, with the icons zsh and Emacs use:
  `◐` working, `🔔` blocked, `●` done, `⊘` failed. `ZP_LABEL_MARKS` overrides the marks; empty turns them off.
- `pkgs.zp` follows session changes while it is open, checking every 2 seconds, from our
  fork until it is upstream (IMP-018). `ZP_REFRESH` sets the interval; 0 turns it off.
- `pkgs.zp` opens sessions in new terminal windows with Ctrl-O, where `ZP_WINDOW_CMD` names
  a command for it, such as `ghostty +new-window -e` (IMP-019).

## 0.1.4 - 2026-11-07

### Added

- `zmx-new` runs a command in a new `<project>.<n>` session, or runs it directly where
  a session would lose its output or status. `pkgs.zmx-new`, through the overlay.
- `harness/claude/`: an interactive Claude Code in a session advertises `state=blocked`
  when its turn ends or a permission dialog opens, and `state=working` when it resumes,
  and sets the terminal title to match.
- `harness/codex/`: the same for an interactive Codex, except that a dialog reads
  `working`, since under `auto_review` no human is asked.
- `zmx-state VALUE` writes `working` or `blocked` on the session around it and prints
  its labels. `pkgs.zmx-state`, through the overlay.

### Changed

- The harnesses write through `zmx-state`, so a jail can advertise through its own
  (`flakes:IMP-070`). A host needs `pkgs.zmx-state` on PATH, or they write nothing.

## 0.1.3 - 2026-11-06

### Added

- `zx`, a zsh function in the config repo, starts a session in a project picked from
  zoxide.
- `harness/pi/zmx-state.ts`: an interactive pi in a session advertises `state=blocked`
  at its prompt and `state=working` when it resumes. `package.json` makes this repo a
  pi package, so a home can pin it by commit.

### Changed

- The vocabulary adds `role`, a display label for a purpose that emerges after the name
  was chosen. It says the name is the address and labels describe the session, and that
  `project` and `id` are the wrapper's meaning, not zmx's.

### Removed

- The Emacs plugin and `DL_ZMX_ELISP`. The only copy is now `apps/dl-zmx.el` in the
  Emacs config repo, which composes `<project>.<id>` and folds dots in the project.

## 0.1.2 - 2026-11-06

### Changed

- A name with more than one dot is refused when it would create a session, rather
  than grouped under whatever precedes the first dot. An existing session with such
  a name, or an empty part, stays reachable and unlabelled.
- `project` and `id` keep the case of the name. The vocabulary no longer asks for
  them in lowercase.

## 0.1.1 - 2026-11-06

### Fixed

- A caller terminated mid-run no longer leaves `state=working` for good. The state
  is written when the task ends, from `zmx wait`'s result, because the client's
  status means nothing once its caller's pipes have closed.

## 0.1.0 - 2026-11-05

First release: a shell wrapper installed by overlay as `zmx`.

### Added

- The wrapper: `project` and `id` labels from a `<project>.<id>` name, a systemd
  scope for each session it creates, and `state` around `zmx run`.
- The overlay, with the real binary kept as `zmx-unwrapped`.
- `pkgs.zp`: zmx-picker 0.4.0 from upstream, unforked, calling the wrapper.
- The contract in `VOCABULARY.md`, and argv tests against stub binaries.
- The Emacs plugin, `emacs/dl-zmx.el`.

### Host behaviour

- An unusable launcher falls back to bare zmx: the launcher is probed by running
  it, not by finding it.
- `-d` counts anywhere after the name, as in real zmx.
- `run` creates no session it could not label.
- The package ships what it shadows: completions and the version.

### Known limits

- Not yet checked: a real WM restart, an `emacs.service` restart, aarch64-darwin.
- A TERM sent to the wrapper mid-run leaves `state=working` and orphans the zmx
  client.
- `blocked` has no writer.
