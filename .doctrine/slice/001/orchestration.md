# SL-001 orchestration sketch

A working plan for driving SL-001's phases with `/super-orchestrator` (the
seat) chartering `sub-orchestrator`s that delegate to quotient pi workers
(`/pi-orchestrate`). This file is not a contract: the seat and the
sub-orchestrators update it as the run teaches them. Authority stays with
`plan.toml` (criteria), `design.md` (behaviour) and the user's rulings
(notes.md § Implementation run).

## Shape of the run

Two repositories, nine phases, and a handful of steps that only the user can
take (pushes, home switch, live checks with real credentials). The run is
therefore split into **two unattended legs** with a user gate between them.

```
LEG A (unattended)                                    USER GATE
  C1  PHASE-04 hcom package        (nix-config)  ──┐   ship zmux, home-switch,
  C2  PHASE-09 + PHASE-01          (zmux)          │   uv uninstall hcom,
  C3  PHASE-02                     (zmux)          │   live VH checks (05, 06 EX-6),
  C4  PHASE-03 (+ F-1 re-verify)   (zmux)          ├─▶ push nix-config,
  C5  PHASE-05 code + checks       (nix-config)    │   re-lock dev-envs
  C6  PHASE-06 code + agent gates  (nix-config)  ──┘
                                                       C7  DEC-021 rescope: records,
                                                           PHASE-06 removal, PHASE-07 cut
                                                       LEG B (after the user gate)
                                                         C8  PHASE-08 records sweep
                                                         user: operator host check
                                                         → /audit SL-001
```

- **PHASE-04 first.** It has no zmux dependency, and its failure mode (the
  source build needs a debugging loop → the user takes it over, design §
  Packaging) is best surfaced while the user is still around.
- **Charter sizes.** PHASE-03 and PHASE-06 are heavy (locking/polling/race
  matrix; jail argv + dispatcher + gates): one phase per charter. PHASE-09 is
  small and pairs with PHASE-01. PHASE-02 is small, but sits between two
  heavy phases in the authored order, so it gets its own charter.
- **What "done" means in leg A.** A phase whose remaining criteria are VH
  (human) checks gated on the user's ship/push is code-complete: commit it,
  leave its phase status `in_progress`, and list the open VH ids in the
  hand-back. Do not fake a VH.

## Who does what

| Work | Default | Escalate to | Never |
|---|---|---|---|
| Phase sheet (/phase-plan) | sub-orchestrator itself (it holds the context) | — | pi |
| Tests (red) from EX criteria | pi `implement` | **Sonnet** for PHASE-03 EX-1/EX-2/EX-4 (RV-002 F-1 contract tests, negative controls) and PHASE-06 EX-1/EX-7 (argv order, alias check) | — |
| Code (green) + refactor | pi `implement` | Sonnet after two failed pi passes | — |
| nix-config files outside `~/flakes` (`~/.config/zsh/functions.zsh`, `~/nushell/mod/pi-dev/mod.nu`) | sub-orchestrator or Sonnet (pi cannot see them) | — | — |
| `nix build` / `nix flake check` | sub-orchestrator on the host (no form has nix) | — | pi |
| First-pass code review | pi `judgement` per phase | — | — |
| Trust-boundary review | **Opus**: PHASE-03 (kill only proven instances), PHASE-06 (jail argv, alias check, host-action boundary EX-5) | — | — |
| Doctrine state, commits, notes | sub-orchestrator | — | any worker |
| RV-002 F-1 raiser re-check (PHASE-03 VA-1) | seat, fresh **Opus** after C4 | — | the C4 sub-orchestrator (it built the thing) |

Codex is out for this run (user's Codex budget is exhausted). Opus replaces
it for critique and review.

## Per-phase notes and failure modes

**PHASE-04 hcom package.** `rustPlatform.buildRustPackage` from upstream at
0.7.31 with `cargoHash`. pi drafts the .nix; the sub-orchestrator iterates the
hash on the host (`nix build ~/flakes/agents#hcom`). Failure mode: build
errors beyond a hash fix → stop, escalate to the user (fallback: wheel +
autoPatchelfHook). Overlay wiring (EX-2) touches `~/flakes/overlays/agents.nix`
or `agentsOverlay`. VH-1 (switch, `uv tool uninstall`) is the user's.
*C1 outcome (2026-12-13): parked, phase `blocked`.* Hashes resolve (src
`sha256-l4BM…`, cargo `sha256-L7Ca…`), then aws-lc-sys's build script
panics: `AWS_LC_SYS_USE_SYSTEM=1 requires a system-installed AWS-LC`. The
user takes it over. Draft is uncommitted in `~/flakes` (`agents/hcom.nix`,
`agents/flake.nix` packages.hcom, `overlays/agents.nix` composes
agentsOverlay + hcom); `features/terminal.nix` not yet edited. PHASE-05
EN-2 waits on this; C2–C4 (zmux) do not. The agents input of the top flake
is locked from GitHub: host evaluation sees agents edits only through the
justfile's `tree_override` (gate, switch), never the plain lock.
*C1b outcome (2026-12-13): built, phase `in_progress` awaiting VH-1.* Root
cause: nixpkgs' `cargoUseSystemLibs` (cargo-setup-hook.sh) exports
`AWS_LC_SYS_USE_SYSTEM=1` and `LIBSQLITE3_SYS_USE_PKG_CONFIG=1` for every
Rust build; fix is `buildInputs = [aws-lc sqlite]`, `pkg-config` native (2
build attempts). `hcom --version` = 0.7.31; wrapper sets
HCOM_DISABLE_UPDATE=1. Overlay finding: `overlays/agents.nix` reaches only
`legacyPackages`; homes use `llm-agents.overlays.shared-nixpkgs`, which has
its own hcom 0.7.23. New `overlays/agents-host.nix` is applied last in
`homeModule`; all three homes resolve the built store path. nix-config
d20f5088. Gate: treefmt, isolation and tests green except
`bin/dev-checkouts-test` (expects `orrery`; another writer's work).
PHASE-05 can follow the same overlay for hcom-env/hcom-run (its EX-5).

**PHASE-09 + PHASE-01.** Wrapper token form first (EX-1: drop the derived
key when the caller gives it). Then identity: scratch git repositories in the
fixture (`git -c user.name=t -c user.email=t@t commit`), relative `gitdir`
worktrees (`git worktree add --relative-paths` exists in git ≥ 2.48), real git
at `$HOME`. Failure modes: tests that pass on the host's git config but not
in the fixture's empty HOME; `nix flake check` lacking git (EX-4 adds it).
`git` in the pi form is `git-guarded`: if the guard refuses fixture
operations, turn it off in that fixture's env (`GIT_GUARD=off`) since a
fixture repo is not the user's repo; record it.

*C2 outcome (2026-12-13): PHASE-09 abb96b6, PHASE-01 83515f7, both
completed.* Learned for later zmux phases: `GIT_GUARD=off` was not needed (the
guard passes fixture init/commit/worktree once HOME and config are isolated);
tests/run-tests.sh now has `fixture_git`/`fixture_repo`/`fixture_worktree`,
`assert_identity`, and launcher runs set `GIT_CEILING_DIRECTORIES=$work`.
zmx-new name parts are sanitised with the wrapper's label rule (design says
fold only: reconcile). `doctrine slice verify-vt` reports UNATTRIBUTABLE until
`doctrine slice record-delta 001 PHASE-NN --commit <sha>` runs. A cheap
mutation pass on the launcher (sed a guard out, run the suite) found one
missing case; worth repeating for PHASE-02/03. Real zmx refuses label values
outside `[a-zA-Z0-9_.-]`.

**PHASE-02.** Small. Watch the in-session split: no argv inside a session is
still an error.

*C3 outcome (2026-12-13): PHASE-02 5f34e23, completed.* For C4: read the
red-phase *want* lines, not only that the new cases fail: the test writer's
in-session case expected an impossible argv, and red looked right. Test
helpers now include `on_a_tty CMDLINE` (a pty around any shell line, e.g. with
a redirect). The mutation pass (sed a guard out in a scratch copy of tests/ +
pkgs/, run the suite) again found a gap; repeat it for --detach/--close.
`doctrine slice verify-vt 001` takes the slice only, no phase argument.

**PHASE-03.** The riskiest zmux phase. EN-2 first: confirm the `zmx list`
line format on the host (`zmx list | cat -A`). The stub is driven by call
count (EX-6). `@date@`/`@sleep@`/`@flock@` substitutions in `default.nix`
and `setup()`. Timeout cases cost 5 s each in real time: accept. Opus
reviews "never kills without proof" before commit. After C4, the seat runs
the F-1 raiser re-check.

*C4 outcome (2026-12-13): PHASE-03 64696dc, phase `in_progress` (only VA-1
open).* EN-2 held, plus one fact: real zmx leads the caller's own session
line with `→ ` when ZMX_SESSION is set, so the parser strips through
`name=`. The stub models visibility by full-form list call (record FROM
field, ZMX_STUB_ATTACH_FROM, a FIFO-held client); tests/run-tests.sh has 37
--detach/--close/lock cases (about 15-20 s of real-time timeouts). Opus found
no wrong-kill path, but 7 mutants survived Sonnet's contract tests; pi added
17 cases and fail-closed fixes, and a second mutation pass killed all 14
mutants. For later phases: pi's 900 s wall clock is too short for a run that
re-runs the suite per mutant (do mutation passes yourself); run-tests.sh has
no case filter. Reconcile: design's Limit should also cover --detach's
step-7 kill, and name the leak races (orphan session, exit 1).

**PHASE-05.** Authoring and flake checks need nothing from the user. Test
seams (EX-3): fake hcom argument, injectable cgroup path, zmx stub, real
zmx-new from the zmux input (the agents flake pins zmux from GitHub, so
checks see the *pushed* zmux; until the user ships, override with
`--override-input zmux path:/home/david/dev/zmux` for local checks only,
never in a committed lock). VH-1/VH-2 wait for the user gate.

*C5 outcome (2026-12-13): nix-config 88a9617c, phase `in_progress` (VH-1,
VH-2 open).* `agents/hcom-env.sh`, `hcom-run.sh`, their `.nix`, tests
(`hcom-env.test.sh` 18 cases, `hcom-run.test.sh` 6) run by
`hcom-tools-test.nix` as checks `hcom-env`/`hcom-run`; `nix flake check` on
agents green with the zmux override. Homes resolve both through
`overlays/agents-host.nix`. For C6: the runner is
`hcom-env --ensure --enrol -- <launcher>`; it exports HCOM_DIR, HCOM_TAG and
JAIL_HCOM_ENROL=1, unsets an ambient JAIL_HCOM_ENROL without --enrol, closes
its lock fd before exec, adds nothing to PATH, and exits 1 (one line) when it
cannot name a mailbox (no session, bad token, lock timeout 10 s). hcom-run
does not unset JAIL_HCOM_ENROL (review F10): PHASE-06 decides whether the
host shim should. Stub scripts in check sandboxes need a real shebang
(`$BASH`), not `/usr/bin/env`. The checks are not in `just test` yet (red
against agents' GitHub-locked zmux until the ship): user gate item.

**PHASE-06.** Scratch variant behind an impure env flag; shorthands
untouched (EX-2: compare drvPaths). Dispatcher for the entry (jail.nix's
entry is static). Gates EX-3 and EX-4 are checkable by an agent from the
generated launcher script and a run of the scratch variant with no
credentials; EX-5 (host-action boundary) is an Opus reading of hcom's
source/behaviour; EX-6 (Claude replies + state in a real jail) needs real
credentials → user gate. If EX-4 fails (jail.nix cannot do runtime
`--unshare-pid`): interrupt, /consult (IDE-007's route).

*C6 outcome (2026-12-13): nix-config a2d0cb92, phase `blocked` on EX-5.*
Code + tests landed inert (no shorthand enrols; scratch via
`DEV_ENVS_HCOM_SCRATCH=1 --impure`). EX-1/7/8 fake-bwrap cases green, 17/17
mutants killed; EX-2 drvPaths identical; EX-3/EX-4 pass in a real bwrap
(`agents/hcom-jail-test`: enrolled shares host pid ns, keeps user ns,
config.toml read-only; non-enrolled gets its own pid ns). EX-5 FAILED: hcom
0.7.31 trusts much more of HCOM_DIR than config.toml (`env`, `integrations/`,
`.tmp/launch`, hcom.db resume rows, …), a host rename detaches the ro-binds
(probed), and hcom's unauthenticated 127.0.0.1 PTY inject server is reachable
from any network-on jail. Leg B cannot start PHASE-07 until the user rules
(/consult: invert the bind design to a private HCOM_DIR + shared db dir, give
enrolled jails their own netns, upstream auth, or drop jailed enrolment;
IDE-007). The inject-server exposure also bears on PHASE-05's host rollout
(home-switch puts host agents under hcom). EX-6 untouched.

*C7 outcome (2026-12-13): DEC-021 rescope; PHASE-06 `completed`, PHASE-07
cut (`completed`, no work).* Records revised: slice-001.md (objective 7 out
of scope, User Impact, non-goals, follow-ups; links to DEC-021 and QUE-001),
design.md (§ Jails reduced to "unchanged, and why"; enrolment contract, pox,
jail posture rows and jail risks removed; inject-port row kept as
RSK-001/IMP-013), plan.toml/plan.md (PHASE-06 rescoped with new ids, PHASE-07
cut in place, PHASE-05 EX-1/VT-1 and PHASE-08 adjusted). The design run went
locked → reviewing (rev 79) and adopted the revision (rev 80); it relocks
only on the user's acts (section reviews, RV-003 disposition,
`design-accepted`). nix-config dc844a33 removes a2d0cb92's enrolment code
(jail files back to their 88a9617c content) and PHASE-05's jail-only surface
(hcom-env --enrol, JAIL_HCOM_ENROL, config.env). EX-2: dev-envs drvPaths
identical to drvpaths-before.txt; agents `nix flake check` green with the
zmux override (hcom-env 18, hcom-run 6 cases); `just gate` green except the
known `bin/dev-checkouts-test` (orrery), rest run by hand. Cost: one pi run,
$0.015.

**PHASE-07.** Cut by DEC-021; nothing to do.

**PHASE-08 (leg B, after the user gate).** EN-1 needs only PHASE-09 and
PHASE-01..06 complete plus the user's ship and home switch: PHASE-04 VH-1 and
PHASE-05 VH-1/VH-2 close first (user). Then the records sweep (VA-1) by Opus
or the sub-orchestrator: README hcom entry, DEC-014/015/016, DEC-019 as host
only, DEC-021 with the superseded DEC-017/018/020, IDE-005 consumed, and the
stale design wording listed in notes § Harvest → Open. The operator host
check (VH-1, host agents and a detached peer, no jailed agent) is the
user's. The hcom-env/hcom-run checks join `just test` after the ship (C5).

## Probe and live-check rules (user)

Cheap models only (Codex gpt-6-luna, Claude Haiku, Pi deepseek-flash via the
gateway). Don't debug a probe; hand anything not straightforward to the
user. Recipes: mem.pattern.zmux.probing-hcom, EVD-016..EVD-020. Clean up
scratch zmx sessions. Never copy live credentials into a probe home.

## Envelope (on top of /super-orchestrator's defaults)

- **Interrupt**: any `git push`, `just ship`, `home-switch`, flake lock
  committed with a path/override input, `uv tool uninstall`, live harness
  runs with real credentials; editing DEC/ADR substance; touching the
  user's pending files (zmux: IDE-005, IDE-006, README's pending edit;
  home repo: `.config/orrery/*`, `.pi/agent/settings.json`).
- **Decide, log, continue**: VT keyword/test_file fixes; splitting a phase
  (append ids); test helpers; `GIT_GUARD=off` in fixtures; the stale
  design.md wording already listed in notes (fix only at reconcile).
- **README conflict**: zmux `README.md` has the user's uncommitted edit, and
  PHASE-09/01/02/03 each owe README changes. Resolved at preflight (see
  notes.md § Implementation run); otherwise defer README edits to PHASE-08.

## Gates

| Repo | Phase-level (sub-orchestrator, host) | Full (before leg handback) |
|---|---|---|
| zmux | `just lint && just test` | `+ nix flake check` |
| nix-config | `nix build path:/home/david/flakes/agents#checks.x86_64-linux.<check>` for the checks the phase touches | `cd ~/flakes && just gate` |

pi workers in zmux can run `just lint` and `just test` (once the SHELL
fixture fix lands; see notes). pi workers in `~/flakes` cannot run nix;
they write, the sub-orchestrator checks.

## Commits

- zmux: `git commit <paths>`, one or more per phase, message `SL-001
  PHASE-NN: …`.
- home repo (`~`, git dir `~/.cfg`, holds `~/flakes`, `~/.config/zsh`,
  `~/nushell`): local commits only, paths only; same message form. Never
  push.

## Hand-back expectations (each charter)

Commits (sha + subject); phase statuses; open VH ids and what the user must
do for each; every Sonnet/Opus spawn with its reason; pi cost; autonomy-log
lines added; anything parked.
