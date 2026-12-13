# SL-001 notes

## Design surface triage (2026-12-13)

Sources: `slice-001.md` and `research/research.md` (round 1, four threads).

### Constraining governance

- ADR-003: the wrapper knows no integration by name. The hcom shim and
  preset live in nix-config.
- ADR-001: zmux holds no daemon, relay or roster. The messaging tool stays
  outside zmux.
- ADR-002 and DEC-009: each harness writes its own `state`. hcom must not
  become a writer.
- CON-001: survival is guaranteed only for sessions the wrapper creates.
- CON-002: the wrapper degrades silently when no scope is available.
- CON-003: host checks are done by hand.
- CON-004: the jail has no systemd.
- CON-005: output is line-oriented.
- DEC-001 and DEC-002: name form and labels. DEC-003, VOCABULARY § Tokens
  and EVD-009: token rules for label values.
- DEC-011: the integrations map.
- EVD-012 to EVD-015: `ZMX_SESSION` behaviour, the launcher probe, and hook
  preconditions (Codex needs `--no-daemon`).

### Shaping decisions (open; see the inquiry map)

1. Tool choice: hcom first, Agent Intercom as fallback, decided by a
   real-harness probe.
2. Mailbox key and `HCOM_DIR` location.
3. Runner seam shape in `zmx-new`.
4. Owner of the durability (WM-independent scope) check.
5. Home and selection of the terminal preset.
6. Codex in the first cut: whether messaging without idle wake is
   acceptable.
7. Whether bare `pi` gains a host launcher.

### Risks

- hcom's Codex integration (it touches `CODEX_HOME` and the app-server)
  versus `--no-daemon` state hooks.
- A PTY nested inside a PTY (hcom inside zmx): detach, reattach, resize, and
  OSC titles.
- hcom's Claude `--settings` hooks may not coexist with zmux's
  `~/.claude` hooks.
- The cross-repo change is mostly untestable here (CON-003).

### Assumptions

- hcom 0.7.31 is the version under test.
- `HCOM_TERMINAL` env overrides `config.toml` (from hcom's help: "defaults <
  config.toml < env vars").
- zmx sets `ZMX_SESSION` in each new session, so clearing the parent's value
  before hcom runs fixes the leak (EVD-012; to be proven by the probe).

## Review passes (2026-12-13)

RV-002 (Codex sidecar, design revs 60-74) concluded with eight findings, all
repaired. F-1 stays answered under route probe until a plan phase carries its
criterion. The user judged no further pass needed. If one were run, it would
probe:

- the zmx-new `--detach` / `--close` mechanism under real concurrency (two
  `--detach` calls and a human launch racing for one number), against real
  zmx rather than the stub. That is F-1's probe; the plan owns it;
- the jail phase gates (Jails): `--unshare-user` in the real launcher, runtime
  `--unshare-pid`, the host-action boundary in `HCOM_DIR`. These are
  implementation-time live checks, not review questions.

### C2 pi passes (PHASE-09, PHASE-01)
- P09 implement (deepseek-flash, $0.016): wrapper + 5 cases, red→green; clean.
- P01 implement, test writer ($0.036): 17 cases; HOME-repo case built the repo at $HOME/home, not $HOME (would never go green) — fixed by orchestrator. Mutation check found no case folding the *other* admin names; orchestrator added one.
- P01 implement, code + README ($0.044): green first pass; README diagram misaligned, principle/table lines stale — orchestrator fixed.
- P01 judgement review ($0.065): 7 findings; F1 (unsanitised labels break real zmx) confirmed and fixed, F3/F5/F7 fixed, F4/F6 accepted (Autonomy log).
- P01 implement, review fixes ($0.028): green first pass.

### C3 pi passes (PHASE-02)
- P02 implement, test writer ($0.019): 8 cases, red-first; in-session case expected the command name twice (would never go green), which the orchestrator missed at red — the code worker flagged it rather than bending the launcher. Fixed by orchestrator.
- P02 implement, code + README ($0.052): green apart from that test; clean.
- P02 judgement review ($0.026): 6 findings; F3 (header comment) fixed; F4 (glob in runner) and F6 (empty ZMX_SESSION) accepted (Autonomy log); F1/F2 rejected (argv[0] is the command, `zmx-new --help` execs `--help`), F5 rejected (the zmux.1 iteration catches a session-first ordering).
- Orchestrator mutation pass (9 mutants on the launcher, scratch copy): stdin-only and stdout-only tty checks survived; added new-runner-one-end + `on_a_tty` helper; both killed.

### C4 passes (PHASE-03)
- P03 pi implement, stub + fixture ($0.042): stub to spec (record format, list-call visibility, hold FIFO, kill verb); tightened `assert_no_session` to the NAME field; clean.
- P03 pi implement, README + ADR-003 note (cheap, ~20 s): clean.
- P03 **Sonnet** contract tests EX-1/EX-2/EX-4 (16 cases, red for the right reason; verified against its own scratch reference launcher + 5 mutants). Reason: close transcription of criteria and negative controls.
- P03 pi implement, launcher + default.nix + EX-3 lock cases ($0.062): green first pass; chose a shared 50-poll budget across attempts (forced by the late-creation case; matches design step 4).
- P03 **Opus** trust-boundary review (never kill without proof): no wrong-kill path found; M1 tab/newline in CMD → 3 orphan sessions, M2 lock failure ignored, M3 7 surviving mutants (prefix cmd match, first-target final check, no lock in --detach, name prefix, last field wins, lead-dependent parser, no wait); m1 list failure read as absent, m2 malformed handle printable, m3 leak races, m4 step-7 window; nits. Dispositions in the Autonomy log.
- P03 pi implement, review fixes + 17 cases ($0.10): hit the 900 s wall clock while re-running mutants; edits had landed and were green (130 cases), so no continuation. It also bounded stop_client's wait (ALRM timer): a client that ignores TERM made `wait` hang, which is why the "no stop" mutant hung the suite in the first mutation pass.
- Orchestrator mutation passes: pass 1 (12 mutants) left "no lock in --detach" alive and the "no stop" mutant hanging; pass 2 (14 mutants incl. Opus's survivors) killed every one, no hangs. Red want lines checked (prefix-cmd mutant: want attach of zmux.2, got none — the handle of zmux.1 was returned).

### C5 passes (PHASE-05, nix-config)
- P05 pi read, form probe ($0.002): the ~/flakes form cannot reach the zmx-new store path; the orchestrator put a PATH-tooled copy of zmux's zmx-new under ~/flakes/.doctrine/state/zmux-sl001/bin for local runs.
- P05 pi implement, test writer ($0.068): 17 + 6 cases, red on placeholders, fixture self-check; clean. Stub shebangs were `#!/usr/bin/env bash`, absent in the nix sandbox (every labelled case failed in the check): orchestrator fixed (shebang from `$BASH`). Orchestrator tightened stderr line counts.
- P05 pi implement, code + nix wiring ($0.050): green first pass locally; dropped unused `lib` (deadnix); clean.
- P05 pi judgement review ($0.045): 11 findings. F1 (has_preset misses an unterminated last line → second table) fixed + case; F2 (unbounded flock) fixed: `flock -w 10`, timeout exits 1; F6/F7/F8 test gaps closed (tool exit status, spaced HCOM_DIR vs eval, deterministic lock case 14b); rest accepted (Autonomy log).
- Orchestrator mutation pass (12 mutants + 3 after review): all killed but one equivalent (`"$tool" "$@"; exit 0` under set -e). Case 14b as first written asserted after `wait` on the holder and could not fail: caught by its negative control (no-lock mutant), fixed.

### C7 passes (PHASE-06 rescoped by DEC-021)
- P06r pi implement, drop hcom-env --enrol ($0.015, 42 s): clean, within file limits; added a header comment about DEC-021 worded to dodge the grep check (orchestrator removed it). Orchestrator removed the jail-only config.env itself (smaller than a brief) and restored the jail files from 88a9617c.
- No Sonnet/Opus spawns: deletion only, no new contract.

## Harvest
<!-- single-copy: updated in place each harvest; ids only, never restated content -->
fresh-as-of: 2026-12-14 · audit RV-004 concluded; PHASE-05 completed; PHASE-08 VA-1 done, VH-1 deferred by user · 53748ed

### Produced
- PHASE-09, 01, 02, 03 (zmux abb96b6, 83515f7, 5f34e23, 64696dc; F-1 raiser re-check 3703f01); shipped
- PHASE-04 hcom 0.7.31 source package + agents-host overlay (nix-config d20f5088); host switched
- PHASE-05 hcom-env/hcom-run + host launchers (nix-config 88a9617c); terminal.active fix c9ff1cb1; zsh hcom() 058ba851
- PHASE-06 jail enrolment built (a2d0cb92), failed EX-5, removed (dc844a33); PHASE-07 cut — both by DEC-021
- scope/design/plan revised to DEC-021 (e4e8415); design relocked rev 85 (user acts rev 81-84, RV-003 waived)
- trust-review-phase-06.md — EX-5, B1/B2/M1-M3, relay study
- minted: IMP-012 /tmp lock fallback shared; IMP-014 hcom outside a session; ISS-005 Codex workspace-write cannot open peers; ISS-006 false process_exit after tmux launch; RSK-001 jails reach host loopback; IMP-013 jail net isolation; CHR-004 hcom upstream asks; IDE-008 jailed-agent messaging research
- orchestration.md — leg A charters C1-C8 outcomes
- PHASE-08 VA-1 records sweep (1c1d446, c7d2ea9): README hcom entry; DEC-014..021 amended; IDE-005 resolved·promoted
- PHASE-05 VH-2 passed 2026-12-14 (peer own scope, preset via terminal.active); PHASE-05 completed
- RV-004 reconciliation audit, concluded

### Learned
- mem.fact.zmux.hcom-strips-hcom-terminal — preset via terminal.active, not the env var
- mem.fact.zmux.hcom-trusts-every-agent — HCOM_DIR, relay and inject port are host-acting
- mem.pattern.zmux.probing-hcom — scratch setup and traps for hcom probes

### Open
- DEC-021 — jailed agents leave hcom; supersedes DEC-017/018/020; DEC-019 now host-only (reconcile)
- QUE-001 — messaging layer for jailed agents (IDE-008)
- RSK-001 — accepted by user 2026-12-14 (resolved·accepted); DEC-021 + design wording owed (RV-004 F-5)
- PHASE-08 VH-1 — operator host check deferred by user 2026-12-14; PHASE-08 stays in_progress (RV-004 F-12)
- RV-004 brief — design wording F-1..F-5 for /reconcile; follow-ups IMP-015, IMP-016, CHR-005, IMP-017
- design.md wording for reconcile: launch handle / Verification same-argv sentences; § Names and labels "folded and sanitised"; § Mailbox identity step 4 + inq-preset (terminal.active); --detach check-to-kill window (m4) and orphan races (m3); EX-2 overlay wording; flakes/agents/flake.nix:12 comment
- peers misread hcom reply rules (--intent ack without --reply-to) — shared-skill follow-up named in design § Jails security row

## Implementation run

Preflight, 2026-12-13 (seat that sketched orchestration.md). Charters point here.

**User rulings**
- Driver: /super-orchestrator + /pi-orchestrate; orchestration.md is the working sketch.
- Leg A stops after PHASE-06's agent-checkable gates (EX-3, EX-4, EX-5); then the user gate (ship, home-switch, `uv tool uninstall hcom`, live VH checks, nix-config push, dev-envs re-lock).
- Codex unavailable (budget); Opus replaces it for review and critique.
- `ZMX_NEW_RUNNER` stays in the session environment (plan.md Notes).
- The user's README edit was committed (5642580); phases may edit README.md.
- 2026-12-13 (leg A, after C1 park): hcom source build — user chose (a) debug the source build (aws-lc-sys), not the wheel fallback.
- Probe rules: cheap models (Codex gpt-6-luna, Claude Haiku, Pi deepseek-flash); don't debug, hand non-trivial probes to the user; clean up scratch zmx sessions; never copy live credentials into a probe home.

**Host gates** (verified green at d8ab90c)
- zmux: `just lint && just test && nix flake check` (in /home/david/dev/zmux).
- nix-config phase level: `nix build path:/home/david/flakes/agents#checks.x86_64-linux.<check> --no-link --no-write-lock-file`; full: `cd ~/flakes && just gate`.

**quotient forms**
- zmux write form: just, shellcheck, node, git (git-guarded), flock, script, coreutils, curl, network. No nix. `just lint` and `just test` green in the sandbox after d8ab90c (fixture now runs `script` via sh; SHELL is nologin in the sandbox).
- ~/flakes write form: writable; no nix; flock, script, shellcheck, just, jq present (re-probed after relink + `quotient allow`; dev-tools change in home repo 78f54220). Relink recipe: `cd ~/flakes && bin/dev-envs-forms --project path:/home/david/flakes/dev-tools`.
- Invisible to pi: ~/.config/zsh, ~/nushell/mod/pi-dev, and zmux from a ~/flakes run (and vice versa). Edit those yourself or with a Claude worker.

**Other writers' paths (leave alone)**
- zmux: `.doctrine/backlog/idea/005/backlog-005.md` (modified), `.doctrine/backlog/idea/006*` (untracked).
- home repo: `.config/orrery/*`, `.pi/agent/settings.json`.
- home repo (nix-config) is a sparse checkout of ~ with git dir ~/.cfg: commit by path only (`git -C ~/flakes commit -- <paths>`); never `git add -A`.

**Environment warnings**
- `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS` unset: spawns run in the background; parents are woken by notifications.
- `CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH` unset (OK).
- Permission mode is auto: a denied call stalls only that step.

## Autonomy log
<!-- one line per envelope decision: phase · what · why · decided|deferred|escalated -->
- PHASE-04 · hcom injected via ~/flakes/overlays/agents.nix (agentsOverlay composed + hcom), not inside agentsOverlay, which carries the agent CLIs · either satisfies EX-2; keeps host-only packages apart · decided
- PHASE-04 · source build fails beyond the hash fix (aws-lc-sys: `AWS_LC_SYS_USE_SYSTEM=1 requires a system-installed AWS-LC`); parked, phase blocked, draft (hcom.nix with real src/cargo hashes, packages.hcom, overlay) left uncommitted in ~/flakes; terminal.nix not yet edited · EX-3 + charter: no debugging loop, user's call (fix aws-lc-sys or wheel + autoPatchelfHook) · escalated
- PHASE-04 (C1b) · aws-lc + sqlite in buildInputs, pkg-config native: nixpkgs' cargo-setup-hook (cargoUseSystemLibs) exports AWS_LC_SYS_USE_SYSTEM=1 and LIBSQLITE3_SYS_USE_PKG_CONFIG=1, so vendored builds are refused · user ruling (debug source build); seat ruling: linking nixpkgs aws-lc is in-envelope; sqlite is the same hook, same reasoning; nixpkgs convention (rmpd, svix-cli) · decided
- PHASE-04 (C1b) · hcom injected by new ~/flakes/overlays/agents-host.nix, applied in hosts.nix homeModule after llm-agents.overlays.shared-nixpkgs; overlays/agents.nix composes it · plan EX-2 assumed overlays/agents.nix reaches homes; it reaches only legacyPackages, and llm-agents' overlay already carries hcom 0.7.23, which the host profile would have resolved (breaks design's one-version rule) · decided (EX-2 wording for reconcile)
- PHASE-01 · zmx-new sanitises project ID and worktree part with the wrapper's label rule (fold dots, other chars outside [a-zA-Z0-9_-] to -), not fold only as design § Names and labels says · real zmx refuses label values with spaces/`+`, so fold-only would regress session creation in such directories (pi review F1, confirmed by probe) · decided (design wording for reconcile)
- PHASE-01 · $HOME compared by physical path (pwd -P); empty git-dir line falls back · review F3/F7, keeps EX-1's "$HOME is never a project" under symlinks · decided
- PHASE-01 · stale (prunable) worktree admin dirs still count when comparing folded admin names; accepted · git keeps them until prune; design already accepts identifiers changing as worktrees come and go · decided
- PHASE-09 · caller-given empty `project=`/`id=` counts as given (zmx then clears the label); accepted · a caller's explicit labels are the caller's, as with `zmx set` (VOCABULARY § project, id: claims) · decided
- PHASE-02 · ZMX_NEW_RUNNER is word-split with pathname expansion (no `set -f`), as ZMX_LAUNCHER is · design: "word-split like ZMX_LAUNCHER"; parity over a second rule (review F4) · decided
- PHASE-02 · set-but-empty ZMX_SESSION still counts as outside a session · unchanged pre-phase semantics; zmx sets it non-empty (review F6) · decided
- PHASE-02 · test helper `on_a_tty` and a one-end-terminal case added after the mutation pass · the old runs_directly gap carried over; two mutants survived · decided
- PHASE-03 · EN-2 confirmed without a scratch session: host zmx 1.0.2 list format as planned; plus the caller's own line leads with `→ ` when ZMX_SESSION is set, so parsers strip through `name=` · format readable from live sessions; no probe needed · decided
- PHASE-03 · zmx stub models visibility by full-form list call (record FROM field), attach-created records via ZMX_STUB_ATTACH_FROM, held clients via a FIFO · EX-6 call-count model, deterministic without sleeping in the stub · decided
- PHASE-03 · --detach's 50-poll (~5 s) budget is shared by all three attempts, not per attempt · design step 4 "at most 5 seconds"; the lock is held for the whole call · decided
- PHASE-03 · Opus review M1/M2/m1/m2 fixed: CMD with tab/newline is a usage error (zmx list can't carry it, so creation could never be proven); lock failure exits 1 before any zmx call; --close exits 1 when zmx list fails; a cmd match with a malformed pid/created is not returned · fail closed, no change to the kill rules · decided
- PHASE-03 · Opus m3 (leaked sessions on rare races exit 1 with an orphan running CMD) and m4 (--detach's step-7 kill has the same check-to-kill window as --close; design's Limit covers only --close) logged for reconcile, no code · design wording; no wrong kill · deferred
- PHASE-03 · /tmp lock fallback shared across users → IMP-012 · out of scope; changes the design's file name · deferred
- PHASE-05 · EN-2 treated as met for code: PHASE-04 is code-complete (nix-config d20f5088), only its VH-1 (user) open · charter; PHASE-05 needs the store path, not the switch · decided
- PHASE-05 · hcom-env validates the label's project and the identifier before the mismatch line, so an invalid value is one stderr line; hcom-run adds no line of its own when hcom-env fails · EX-2 "one stderr line" · decided
- PHASE-05 · `--enrol` without `-- CMD` is a usage error (exit 2); the CMD form without --enrol unsets an ambient JAIL_HCOM_ENROL · EX-1 "only with -- CMD"; a silent no-op flag would mislead a jail runner · decided
- PHASE-05 · identifier = session name up to its last dot; `zmx get` bounded by `timeout 3`, failure read as unlabelled; ensure lock `flock -w 10`, timeout exits 1 (harness runs unwrapped) · design "up to its dot"; ISS-003-style hangs must not block a harness start (review F2) · decided
- PHASE-05 · scope-check seam is the env var HCOM_ENV_CGROUP (default /proc/self/cgroup); no runtimeInputs (scripts exec the harness with the caller's PATH); flock, hcom, hcom-env by store path, coreutils/timeout from PATH · EX-3 "injectable"; design § Packaging · decided
- PHASE-05 · the hcom-env/hcom-run checks are not wired into `just test`: there they run against agents' own lock (zmux from GitHub, no --identity yet) and would be red until the user ships zmux; flakes/justfile also carries another writer's diff · wire after the ship (user gate) · deferred
- PHASE-05 · ~/.config/zsh/functions.zsh committed hunk-only (`git apply --cached`), leaving another writer's uncommitted codex2 hunk in place · commit by path would have taken their edit · decided
- PHASE-05 · review F3 (no cleanup of the temp file when mv fails), F4 (`$UID` vs `id -u`), F5 (untested empty-output branch in hcom-run), F9 (case 1 name), F11 (identity with a missing line reads as invalid project) accepted; F10 (ambient JAIL_HCOM_ENROL passes through hcom-run into the harness) left for PHASE-06, which owns enrolment · minor, no wrong behaviour on real inputs · decided
- PHASE-06 · EN-1 treated as met for code: PHASE-05 code-complete (nix-config 88a9617c), only its VH-1/VH-2 (user) open · charter · decided
- PHASE-06 · review F10: hcom-run unsets JAIL_HCOM_ENROL in every path (test case 7) · enrolment only on zmx-new's interactive path; a host harness must not pass an ambient one to `jcx exec` · decided
- PHASE-06 · scratch flag lives in dev-envs (`DEV_ENVS_HCOM_SCRATCH=1`, impure), passed via optionalAttrs so the GitHub-locked agents still evaluates; EX-2 holds (devShell and all packages drvPaths identical before/after, overrides project=stub, agents=path) · decided
- PHASE-06 · alias check covers the launch dir (rw), rw workspace deps, the persisted home, /run/postgresql and runtime --bind/--bind-try/--dev-bind/--dev-bind-try sources; unresolvable source counts as a hit; static raw rw binds from callers' extraOptions (dev-envs declared mounts, jail.nix pulse/pipewire) are not seen (Opus M1) · EX-7's enumerated set; full-argv check needs design · escalated (with EX-5)
- PHASE-06 · Sonnet tests had HCOM_DIR equal to the launch-dir label in the ill-formed and symlink-source cases (vacuous via the PWD check); fixed by separate paths; mutation pass then killed 17/17 (m19 equivalent) · decided
- PHASE-06 · agents/hcom-jail-test (real bwrap, no credentials) not wired into `just test`: flakes/justfile carries another writer's diff · wire with PHASE-07 or after the user's justfile edit lands · deferred
- PHASE-06 · EX-5 host-action boundary gate FAILED (Opus, hcom 0.7.31 source): unbounded by binds — `HCOM_DIR/env` (live passthrough, not config.env) and `integrations/` (hook/plugin code host agents load) are host exec; `.tmp/launch` scripts; hcom.db resume launch_args/directory; background_log_file tail exfiltration; relay PSK in config.toml; `.write_test` truncation. Probe-confirmed: a host atomic rename over config.toml detaches the jail's ro-bind, after which the jail writes config.toml. Opus B1: hcom's PTY inject server (127.0.0.1, no auth; verified in pty/inject.rs) is reachable from every network-on jail (share-ns net) — independent of enrolment; M2: HCOM_DIR=$HOME passes the checks; M3: shared PID ns lets a jail signal any user process (beyond DEC-017's visibility) · trust-boundary/design; interrupt tier · escalated
- C7 records · design run regressed locked→reviewing (rev 79, reason cites DEC-021) and the revised design.md adopted (rev 80): `adopt` refuses a locked run and `apply` refuses an edited document, so the edit was set aside, the committed text restored by `git show`, the run regressed, the edit put back, then adopted. Relock needs the user's section reviews (9 sections), an RV-003 disposition and `design-accepted` · the prescribed post-lock path (CLI) · decided; relock escalated (user acts)
- C7 records · PHASE-07 kept as a cut phase (name/objective say "Cut by DEC-021", no criteria) and set `completed` with a note: doctrine has no cut status, and `planned` would hold the rollup · /plan: ids never renumbered or pruned · decided
- C7 records · PHASE-06 rescoped with new ids EX-9, EX-10, VA-2, VA-3; EX-2/VA-1 kept (same meaning); retired ids not reused; PHASE-05 EX-1/VT-1 lose --enrol and config.env · charter + /plan id rules · decided
- C7 records · design § Security posture keeps one jail-related row: hcom's unauthenticated inject port reachable from network-on jails (RSK-001, IMP-013), and § Open risks lists it · DEC-021 consequences name it as not closed; a fact, not new scope · decided
- PHASE-06 (C7) · jail files restored to their 88a9617c content (forward commit writing the old blobs, not `git revert`): jailed-agents.nix, jailed-agents-test.nix, workspace-binds.nix, dev-envs/flake.nix, agents/flake.nix, hcom-run.sh, hcom-tools-test.nix; hcom-jail-test deleted · nothing else touched those files since a2d0cb92 · decided
- PHASE-06 (C7) · PHASE-05's jail-only surface removed too: hcom-env --enrol (now an unknown argument, exit 2), JAIL_HCOM_ENROL export/unset, and the empty config.env (it existed only for a jail's read-only bind; case 12 now asserts the mailbox holds only config.toml) · write less code; DEC-021 · decided
- PHASE-06 (C7) · no `record-delta`: the phase's code is in nix-config (dc844a33); the zmux commit is records only · verify-vt reads nix-config VT rows as UNATTRIBUTABLE anyway (plan.md Notes) · decided
- PHASE-05 · zsh `hcom()` function: a bare `hcom` inside a zmx session runs through `hcom-env` (explicit HCOM_DIR wins; outside a session unchanged); home repo 058ba851; outside-session directory fallback → IMP-014 · user hit `hcom list` showing nothing during VH-1; user asked for it if ~5 lines · decided (seat; design § Mailbox identity/Host launchers mention at reconcile)
- PHASE-05 · terminal.active set by hcom-env; HCOM_TERMINAL export dropped · hcom strips HCOM_TERMINAL from launched tools (launcher.rs:1841), so peers never saw it · decided (design § Mailbox identity step 4 / inq-preset wording for reconcile; nix-config c9ff1cb1)
- PHASE-08 (VA-1) · README hcom entry and DEC wording written by the sub-orchestrator; one pi judgement run fact-checked 11 claims against nix-config (all true; zsh claim verified by hand) · records spanning two repos; a pi form sees one repo · decided
- PHASE-08 (VA-1) · DEC-014/015/016/019 facets amended to the landed code, each marked "Amended 2026-12-14": DEC-014 sanitised not folded, worktree part, hcom-env naming; DEC-015 derivation in hcom-env, terminal.active not HCOM_TERMINAL, unwrapped fallback; DEC-016 no jail runner; DEC-019 host only (title too), overlay replaces llm-agents' hcom, wheel fallback unused · EX-2; wording matches code, no choice changed · decided
- PHASE-08 (VA-1) · DEC-017/018/020 got evidence notes pointing to DEC-021 (DEC-020's host half stands in DEC-015); DEC-021 consequences annotated: DEC-019 revised, home switched with RSK-001 unruled · EX-2 consistency · decided
- PHASE-08 (VA-1) · IDE-005 resolved, resolution `promoted` (no "consumed" value; the idea became SL-001) · decided
- PHASE-08 (VA-1) · facet `consequences` and `evidence` edited as text: `knowledge edit decision --consequences` splits on commas · decided (friction recorded)
- PHASE-08 (VA-1) · nix-config overlays/agents-host.nix header still says "host and jails run one hcom build"; design § hcom-run step 3 still exports HCOM_TERMINAL · code comment / design wording, outside VA-1 · deferred (reconcile)
