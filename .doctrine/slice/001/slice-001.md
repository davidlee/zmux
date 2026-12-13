# Wrap hcom into host interactive launches

## User Impact

An interactive Claude Code or Codex session started from the host launchers
joins an hcom mailbox scoped to its project. Agents in separate zmx sessions
of the same project can find one another by project and task, and exchange
messages, including after a window manager restart. One-shot, non-TTY and raw
invocations behave exactly as today. Jailed agents (`jcl`, `jcx`, `jpi`, pox)
are unchanged and do not join (DEC-021).

## Context

Originates from IDE-005, which holds the launcher sketch, the hcom 0.7.31
scratch-probe evidence and the WM-restart check procedure. Read it first.

[hcom](https://github.com/msoutole/hcom) supplies the mailbox and
per-harness delivery. zmx keeps owning session lifecycle. ADR-003 binds the
shape: the `zmx` wrapper knows no integration by name, and each integration
lives with the tool it belongs to. `zmx-new` is a caller of the wrapper, not
part of it.

Facts established while scoping (verified against the tree):

- `zmx-new` already holds the only argv/TTY classification
  (`pkgs/zmx-new/zmx-new.sh:18-37`): already in a session, no TTY, or a
  one-shot argv runs the command directly.
- The project key is the project directory's basename with dots folded
  (`zmx-new.sh:89-90`). Two unrelated checkouts with the same basename get the
  same `project` label, so a key derived from it alone would not separate
  their mailboxes.
- The host `claude` and `codex` functions call `zmx-new`
  (`~/.config/zsh/functions.zsh:188-194`, nix-config). Bare `pi` does not.
- The systemd scope that should survive a WM restart is applied by the wrapper
  at session creation (`pkgs/zmx/wrapper.sh:92-135`), via `ZMX_LAUNCHER`.
- Nothing in the tree mentions hcom yet.

## Scope & Objectives

1. **Runner seam in `zmx-new`.** A generic, integration-agnostic way to run
   the harness through a runner on the interactive path only. Classification
   happens once, before any runner flags are added, so `codex exec`, print
   mode and help/version stay direct.
2. **hcom host shim** (`hcom-run TOOL ARGS`, DEC-015). Lives with the host
   launch integrations (nix-config), not in the wrapper. Runs inside the
   session, passes harness args after hcom's `--`, keeps Codex's TUI
   `--no-daemon`. hcom comes from one pinned flakes package (DEC-019). The raw
   executable stays the explicit bypass.
3. **hcom `zmux` terminal preset** for hcom-owned spawns (DEC-015): `open`
   is `zmx-new --detach bash {script}`, which creates a session without
   attaching and prints an instance handle `NAME@PID-CREATED` (the session
   name plus the `pid` and `created` that identify that one instance);
   `close` is `zmx-new --close {id}`, which kills NAME only while that
   instance still holds it. Accepted limit: a launch that takes no lock and
   creates NAME between that check and the kill is killed (one `zmx list`
   round trip). `hcom-env --ensure`, which `hcom-run` runs, writes
   the preset into `$HCOM_DIR/config.toml` when absent. The parent's
   `ZMX_SESSION` must not leak into spawned sessions.
4. **Mailbox namespacing** (DEC-014). One `HCOM_DIR` per project label,
   under `${XDG_STATE_HOME:-~/.local/state}/hcom/<project>/.hcom`, with the
   project resolved through git worktrees; `HCOM_TAG` is the identifier
   (`project[-worktree]`), and sessions are named `<identifier>.<nn>`.
   Default policy: discovery and messaging within one project. This needs one
   deliberate wrapper change: caller-given `project` and `id` labels win over
   those derived from the name. The wrapper still names no integration
   (ADR-003). Accepted limits (DEC-014): unrelated checkouts with the same
   basename share a mailbox, and worktrees whose admin names fold to the same
   string (`fix.v2`, `fix_v2`) share an identifier and tag.
5. **Harness compatibility.** Under the chosen layout, real harnesses
   register with hcom and the zmux state hooks (`harness/*`) still fire:
   Claude Code and Codex from the host launchers. Pi has no host launcher.
6. **WM-restart survival.** Sessions on both new-session paths (host
   launch, detached peer) are created in
   the WM-independent scope. `hcom-env --ensure` warns, never refuses, when it
   cannot confirm such a scope for the session it runs in (DEC-016), on every
   path that runs it. Detached peers do not run it; the operator host check
   covers them. That check follows IDE-005's full procedure: delivery before,
   during and after an Orrery restart, idle wake, no loss or duplication.
7. **Jailed agents: out of scope** (DEC-021, 2026-12-13). Added in design,
   then dropped after the jail phase's host-action boundary gate failed
   (`trust-review-phase-06.md`). Jails stay exactly as before this slice,
   `--unshare-pid` included: no hcom closure, no `HCOM_DIR` bind, no
   enrolment. hcom runs on the host only.

## Non-Goals

- Orrery focus/open-view key binding and adapter: IDE-006.
- Jailed agents in hcom (DEC-021; QUE-001, IDE-008).
- A shared messaging skill (when to send, wait, end a conversation).
- Integrating Agent Intercom. Research compared it with hcom (`research.md`
  Thread 4). It stays the recorded fallback if the operator host check fails
  (DEC-013). A switch would re-scope this slice, not extend it.
- Any relay or shared delivery process beyond local delivery.
- Changes to the `zmx` wrapper's integration-agnostic contract (ADR-003).

## Summary

Risks and open questions for research and design:

- **Project key.** Changing `project` derivation touches session naming,
  labels, `zp` and `VOCABULARY.md`. Deriving a separate mailbox key (e.g. from
  the full path) avoids that, but then two facts identify one project.
- **Seam placement.** A runner option on `zmx-new` versus a separate shim
  that calls `zmx-new`. The first keeps classification in one place; it must
  stay free of hcom by name.
- **hcom behaviour.** Scratch probes on 0.7.31 (EVD-016) observed real
  Claude Code and Codex registering, idle wake-up and delivery into a running
  Codex TUI, with the zmux hooks intact. Still unverified: Codex with the real
  `CODEX_HOME` and survival across an Orrery restart. The operator host check
  covers these.
- **`ZMX_SESSION` leak** into hcom-spawned sessions. A probe reproduced it;
  the design closes it by unsetting it in `zmx-new --detach` (EVD-019).
- **Cross-repo change.** The shim and preset land in nix-config, outside this
  repo's tests. Decide what can be tested here with stubs.

Verification intent: argv tests in `tests/run-tests.sh` (stub `hcom` beside
`tests/stubs/harness`) for classification and runner application;
harness-hook tests still green; `just lint` clean; an operator-run host check
recorded as evidence for real-harness registration and WM-restart survival.
Jails: their shorthands' derivations are unchanged by the slice (DEC-021).

## Follow-Ups

- IDE-006: Orrery integration.
- QUE-001, IDE-008: how jailed agents should message (DEC-021).
- RSK-001, IMP-013: hcom's unauthenticated inject port.
- Shared messaging skill.
