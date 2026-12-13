# Implementation Plan SL-001: Wrap hcom into host interactive launches

Prose companion to `plan.toml`. Narrative only — no queried data lives here
(the storage rule); the phase list, criteria, verification, and links are
authored in the TOML. Use this for the plan's rationale and sequencing.
<!-- Reference forms: `lib:reference/glossary.md` § reference forms. -->

## Overview

Eight phases across two repositories. PHASE-01..03 change zmux and are tested
by its argv suite (`tests/run-tests.sh` with stubs). PHASE-04..07 change
nix-config (`~/flakes`, `~/.config/zsh`, `~/nushell/mod/pi-dev`) and are tested
by flake checks plus live checks. PHASE-08 runs the operator host check and
closes the records.

```
zmux                                  nix-config
PHASE-01 identity + labels ─┐         PHASE-04 hcom package (parallel-safe)
PHASE-02 runner seam        │                     │
PHASE-03 --detach/--close ──┴── zmux input bump ──┤
                                      PHASE-05 hcom-env, hcom-run, zsh launchers
                                      PHASE-06 jail option (scratch) + jail gates
                                      PHASE-07 shorthands + pox (pox cuttable)
                     PHASE-08 operator host check + records
```

## Sequencing & Rationale

- **Identity first.** `--detach` names sessions with the same allocator, and
  `hcom-env` calls `zmx-new --identity`. Doing PHASE-01 first means the later
  zmux phases build on the final naming rule, and the DEC-002/VOCABULARY
  revision lands with the wrapper contract change that forces it.
- **Runner before detach.** The runner seam is the smaller change to the
  classification in `zmx-new.sh` and is what the host launchers need. `--detach`
  is the riskiest zmux change (locking, polling, the nonce proof) and gets a
  phase of its own, which also carries the RV-002 F-1 criterion verbatim
  (PHASE-03 EX-1) and the stub extension it needs.
- **The zmux→nix-config seam.** nix-config gets `zmx-new` through its `zmux`
  flake input. PHASE-05's entrance criterion requires zmux PHASE-01..03
  committed and that input bumped. PHASE-04 (hcom package) has no zmux
  dependency and may run earlier or alongside.
- **Packaging is its own phase** because it has its own fallback: if the
  source build needs a debugging loop, the user takes it over (design §
  Packaging). Isolating it keeps that from blocking the shell tools'
  authoring, though PHASE-05 needs it to finish.
- **Jails: build, gate, then wire.** Per the slice brief, PHASE-06 builds the
  maker option as a scratch variant behind an impure environment flag and runs
  the four jail gates. Only PHASE-07 changes the shorthands. A failed
  `--unshare-pid` gate stops the slice for /consult (IDE-007's route).
- **pox last within PHASE-07**, so cutting it leaves nothing half-done.
- **Operator host check last**: it needs a host agent, a jailed agent and a
  detached peer, so every path must exist.

## Notes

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
  line format with `pid`, `created` and `cmd`, scriptable per case so a test
  can make NAME appear with a foreign cmd, or a same-cmd new instance.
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
