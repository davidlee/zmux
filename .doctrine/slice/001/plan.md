# Implementation Plan SL-001: Wrap hcom into host interactive launches

Prose companion to `plan.toml`. Narrative only — no queried data lives here
(the storage rule); the phase list, criteria, verification, and links are
authored in the TOML. Use this for the plan's rationale and sequencing.
<!-- Reference forms: `lib:reference/glossary.md` § reference forms. -->

## Overview

Nine phases across two repositories. PHASE-09 and PHASE-01..03 change zmux and are tested
by its argv suite (`tests/run-tests.sh` with stubs). PHASE-04..06 change
nix-config (`~/flakes`, `~/.config/zsh`) and are tested by flake checks plus
live checks. PHASE-07 is cut (DEC-021). PHASE-08 runs the operator host check
and closes the records.

```
zmux                                  nix-config
PHASE-09 caller labels win ─┐        PHASE-04 hcom package (parallel-safe)
PHASE-01 identity + naming  │                     │
PHASE-02 runner seam        │                     │
PHASE-03 --detach/--close ──┴─ [user: just ship + home switch] ─┤
                                      PHASE-05 hcom-env, hcom-run, zsh launchers
                                      PHASE-06 remove jail enrolment (DEC-021)
                                      PHASE-07 cut (DEC-021)
                     PHASE-08 operator host check + records
```

## Sequencing & Rationale

- **Wrapper contract, then identity.** PHASE-09 (ids are immutable, so the
  split-off phase got a new id and runs first) changes the wrapper so
  caller-given `project`/`id` win, and lands the DEC-002/VOCABULARY revision
  that change forces. PHASE-01 then derives the identity and passes those
  labels. `--detach` names sessions with the same allocator, and `hcom-env`
  calls `zmx-new --identity`, so the later phases build on the final rule.
- **Runner before detach.** The runner seam is the smaller change to the
  classification in `zmx-new.sh` and is what the host launchers need. `--detach`
  is the riskiest zmux change (locking, polling, the nonce proof) and gets a
  phase of its own, which also carries the RV-002 F-1 criterion verbatim
  (PHASE-03 EX-1) and the stub extension it needs.
- **The zmux→nix-config seam is user-gated.** nix-config pins zmux from
  GitHub (`agents/flake.nix`), and `just ship` pushes zmux and bumps that
  lock. Likewise dev-envs pins agents from GitHub. Pushes are the user's, so
  the live checks of PHASE-05 and PHASE-07 wait on a ship/push and home
  switch; authoring and flake checks do not. PHASE-04 (hcom package) has no
  zmux dependency and may run earlier or alongside.
- **Packaging is its own phase** because it has its own fallback: if the
  source build needs a debugging loop, the user takes it over (design §
  Packaging). Isolating it keeps that from blocking the shell tools'
  authoring, though PHASE-05 needs it to finish.
- **Jails: build, gate, then wire** was the original shape: PHASE-06 built the
  maker option as a scratch variant and ran the jail gates, and PHASE-07 would
  have wired the shorthands and pox. The host-action boundary gate failed
  (`trust-review-phase-06.md`), and the user ruled DEC-021: jailed agents do
  not join hcom. PHASE-06 now removes the enrolment code; PHASE-07 is cut,
  its id kept. Building behind a scratch flag first is what made the cut
  clean: no shorthand had changed.
- **Operator host check last**: it needs host agents and a detached peer, so
  every host path must exist.

## Notes

- **Revision for DEC-021 (2026-12-13).** PHASE-06 rescoped (new EX-9, EX-10,
  VA-2, VA-3; EX-2 and VA-1 kept; the original EX-1, EX-3..EX-8, VT-1, VT-2
  and VH-1 retired, never reused). PHASE-07 cut: objective states the cut, no
  criteria. PHASE-05 EX-1 and VT-1 lose `--enrol` and `config.env`. PHASE-08
  drops the jailed agent and sweeps DEC-021 with the superseded DEC-017,
  DEC-018, DEC-020 and the host-only DEC-019.

- **Plan review (Opus, 2026-12-13).** 16 findings, all accepted: PHASE-01
  split (PHASE-09); git/flock/date/sleep build and test plumbing; `--detach`
  never applies the runner; label token form; user-gated ship/push steps;
  overlay wiring; jail entry dispatcher; test seams for `hcom-env`/`hcom-run`;
  `zmx list` format; sharper VT keywords; peer scope check; alias-check
  semantics; `$HOME` with a real git repository.
- **Design gaps filled at plan time** (mechanisms inside the design's stated
  shape, not new decisions): `date` and `sleep` are substituted like `flock`,
  since `zmx-new` is builtins-only (design § Launch flow); host packages reach
  `pkgs` through the agents overlay (`~/flakes/overlays/agents.nix`, missing
  from design § Code impact); the enrolled jail runs hcom through an entry
  dispatcher, because jail.nix's entry is static and runtime args land before
  `--` (design § Nix jailed-agents says what runs, not how).
- **`ZMX_NEW_RUNNER` stays in the session environment (accepted, user,
  2026-12-13).** The zsh functions set it on `zmx-new`'s environment, so the
  session inherits it. No path observes it today: agents' tool shells have no
  terminal, so `zmx-new` runs them directly; `--detach` ignores it (PHASE-03);
  bwrap clears the jail environment; an `hcom-run` session has no human shell.
  It would apply twice only if a process with a terminal inside such a session
  ran `zmx-new` interactively. No code is added for it.

- **Premise check (plan time, 2026-12-13).** Every zmux path and today-claim
  in the design resolved against the tree. nix-config: `makeJailedAgent`
  (`~/flakes/agents/jailed-agents.nix`) has the `foo ? false` option pattern;
  the fake-bwrap harness is in `jailed-agents-test.nix`; the shorthands are
  `shorthand` in `~/flakes/dev-envs/flake.nix` (also builds `jsh`, untouched).
  `--unshare-user` and `--unshare-pid` are jail.nix defaults, not set in
  `jailed-agents.nix`; jail.nix's `share-ns "pid"` combinator removes the
  static `--unshare-pid`, which is the hook for moving it to runtime
  (PHASE-06 EX-4 still verifies it in the real launcher).
- **Shell-tool pattern.** `hcom-env`/`hcom-run` follow the
  `writeShellApplication` + `builtins.readFile ./x.sh` pattern in
  `dev-envs/flake.nix`; their tests follow `git-guard.test.sh`, run from a
  check.
- **Identity tests** use scratch git repositories (real `git worktree`
  layouts, incl. relative `gitdir`) rather than a git stub: the rule depends
  on git's own answers.
- **zmx stub.** It prints names only today. PHASE-03 extends `list` to the real
  line format (tab-separated, `pid`, `created`, `cmd`), scripted by call
  count so a test can make NAME appear with a foreign cmd, or a same-cmd new
  instance, without sleeping. Timeout cases cost the design's 5 s each.
- **VT gate across repositories.** `verify-vt` attributes changes through this
  repository's git, so VT rows naming nix-config files (absolute paths) will
  report UNATTRIBUTABLE even when done; their keywords still gate presence.
  Their evidence is the nix-config commit and its flake checks.
- **Commits.** zmux phases commit here. nix-config phases commit in the home
  repository, staging only the phase's paths (the home tree carries unrelated
  pending edits).
- **Live checks** follow the SL-001 probe rules: cheap models, scratch homes,
  never copy live credentials, clean up scratch zmx sessions; a probe that is
  not straightforward goes to the user. Recipes: mem.pattern.zmux.probing-hcom,
  EVD-016..EVD-020.
