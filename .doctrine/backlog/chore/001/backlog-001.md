# CHR-001: Check the kit on aarch64-darwin

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Migrated from the smut records `brief-v2` and `tk-flakes-wire`; `README.md` still says "Not
yet checked: aarch64-darwin".

The flake declares `aarch64-darwin`, but everything so far ran on x86_64-linux. Check on
Draupnir:

- `pkgs.zmx` and `pkgs.zp` build. `just isolation` evaluates Draupnir's home, but evaluating
  is not building.
- The wrapper degrades to bare zmx, since there is no user systemd (CON-002):
  attach works, and sessions get labels.

Update the README's status section with the result.

## 2026-12-22: `nix flake check` on Draupnir

Draupnir is aarch64-darwin (`uname -s` is `Darwin`) with no Linux builder, so it says
nothing about aarch64-linux. The tree was sent over a zmx session's ssh with `zmx write`
and checked in `/tmp/zmux-check`.

### Result

With the stopgaps below, `nix flake check --keep-going` exits 0 on aarch64-darwin, and
`wrapper-tests` reports 108 passed, 0 failed, 22 skipped. Every package builds, `pkgs.zp`
included, with its own tests. The wrapper's degraded attach on a real Mac is still
unchecked.

Without the stopgaps two checks fail. Both causes are Linux assumptions:

1. **`harness-tests`, 19 cases** (node's test runner).
   - `harness/codex/zmx-state.sh` finds Codex's terminal through `/proc/$PPID/fd/1`.
     macOS has no `/proc`, so the hook exits 0 and does nothing: no `state` label and no
     title for Codex. A product gap, not only a test gap.
   - `tests/codex-state.test.ts` gives the hook a terminal with util-linux's
     `script -qec`. BSD `script` rejects that, the hook never runs, and the cases fail
     with `ENOENT` on the captured `stdout` file.
   - The Claude cases put `HOME` under `/var/folders`, which macOS resolves to
     `/private/var`. `harness/advertise.sh` compares `$PWD` with `$HOME`, so `~` is
     never substituted. Only the tests see this: a real macOS `$HOME` is not a symlink.
2. **`wrapper-tests`, 22 cases**, all `zmx-new` launcher cases that run on a terminal.
   `on_a_tty` in `tests/run-tests.sh` calls util-linux's `script -qefc`. On the Mac the
   BSD `script` is found and fails with `illegal option -- f`. nixpkgs' darwin
   util-linux does not ship `script`: it was on the `nix shell` PATH and BSD `script`
   still ran.

Also suspect, though it fails no case: `is_running` in `tests/run-tests.sh` reads
`/proc/$pid/status`. On the Mac it always answers "not running", so `reap_clients` never
kills a held client, and a case's clients may outlive it (CON-004).

### Stopgaps to unwind

- `flake.nix`: `harness-tests` is in `checks` only when
  `pkgs.stdenv.hostPlatform.isLinux`. Remove the `lib.optionalAttrs` once the hooks and
  their tests run on the Mac, or are dropped there on purpose.
- `tests/run-tests.sh`: `on_a_tty` exits `$skip` (77) when `script -V` does not name
  util-linux, and `run_case` counts that as a skip. Remove `tty_script`, the skip branch
  and the `skipped` counter once the launcher's terminal cases have a portable terminal
  (for example `expect`, which `pkgs.zp`'s tests already use on darwin).

To check: on Linux the suite must still report `0 skipped`. A fake BSD-style `script`
first on PATH reproduces the Mac's 108/22 split on Linux.

## 2026-12-22, later: degraded attach checked, stopgaps removed

### Degraded attach, on Draupnir with real zmx 1.0.2

Method: the flake's `pkgs.zmx` in a scratch `ZMX_DIR`, with `ZMX_SESSION` unset, no
`systemd-run` on PATH, and `expect` as the terminal.

| Step | Observed |
|---|---|
| `attach probe.1 /bin/sh` | the shell answers, with `ZMX_SESSION=probe.1` |
| client killed, then `attach probe.1` | the same shell: a variable set before is still there |
| `get probe.1` | `id=1 project=probe` |
| `run probe.2 echo hi`, then `run probe.2 false` | status 0, `state=done`; status 1, `state=failed` |
| `kill` both | the list is empty, and no process is left |

### Stopgaps removed

- Codex hook: `harness/codex/zmx-state.sh` finds its parent's stdout with `lsof` where there
  is no `/proc`. Linux still uses `/proc`.
- Tests: `tests/on-a-tty.exp` replaces `script` in both suites; `is_running` uses `ps`; the
  scratch `HOME` is resolved. `harness-tests` is a check on every system again, and the skip
  machinery is gone. `dev-tools` gains `expect` and `ps`.
- The suites need the dev shell on a Mac: macOS has no `flock`, and its own `expect`
  (Tcl 8.5) garbles 4-byte characters such as the title's bell.

Result on aarch64-darwin: `nix flake check` passes; `run-tests.sh` 130 passed, 0 failed; hook
tests 56 passed, 0 failed; lint clean.

### Not checked

- The suites on Linux since this change. A check of each Linux system evaluates; none was built.
- The Codex hook under a real Codex on macOS. Its tests use a stand-in for Codex.

### Also seen

zmx writes to a regular file from offset 0: in `(echo A...; zmx ls) > f`, `zmx ls` overwrites the
echoed text. Capture zmx through a pipe.
