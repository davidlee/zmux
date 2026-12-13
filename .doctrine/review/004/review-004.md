# Review RV-004 — reconciliation of SL-001

Adversarial-review ledger. Structured findings live in the sister
ledger toml; this prose companion carries the reviewer's framing.

## Brief

<!-- Pre-reading + lines of attack: what this review is probing, the invariants
     it must hold the subject to, and where the bodies are likely buried. Seeded
     at `review new`; the reviewer fills it before raising findings. -->

Mode: conformance. Surface: main worktree, zmux `de99897..HEAD` plus nix-config
(sparse checkout of ~, git dir ~/.cfg) commits d20f5088, 88a9617c, c9ff1cb1,
058ba851, a2d0cb92, dc844a33 and the paths they touch.

Lines of attack:
- Landed code in both repos against design.md (locked rev 85, revised to
  DEC-021): names and labels, mailbox identity, hcom-run steps, --detach /
  --close, packaging, durability, security posture, verification.
- Accepted records against code: ADR-003, DEC-014..016, DEC-019 (host only),
  DEC-021 and the superseded DEC-017/018/020 (amended in PHASE-08 VA-1).
- Each phase's exit criteria against evidence (commits, tests, runtime notes).
- Stale jail surfaces (--enrol, JAIL_HCOM_ENROL, config.env, HCOM_TERMINAL)
  left after DEC-021's removal.
- Conformance algebra: `slice conformance 1 --against de99897..HEAD`
  (registry incomplete: PHASE-07 cut, PHASE-04..06 code lives in nix-config).

Standing facts, not defects: PHASE-08 VH-1 (operator host check) deferred by
the user 2026-12-14; RSK-001 accepted by the user 2026-12-14.

## Synthesis

SL-001 landed what the DEC-021-revised design asks for, on the host. zmux
(PHASE-09, 01-03) gives `zmx-new` derived identity, `ZMX_NEW_RUNNER`, and the
instance-handle `--detach`/`--close` that hcom's zmux preset calls; nix-config
(PHASE-04, 05) builds hcom 0.7.31 from source for the host, and `hcom-env` /
`hcom-run` put each interactive `claude`/`codex` in its project mailbox with
the zmux preset active. PHASE-06 built jail enrolment, failed its own
host-action boundary gate (EX-5), and was removed; PHASE-07 was cut (DEC-021).

Evidence run in this audit: zmux `just lint && just test && nix flake check`
green (130 bash + 56 node cases); nix-config checks hcom-env, hcom-run,
jail-zmx-is-wrapper, jailed-agents built green; no stale jail surface
(--enrol, JAIL_HCOM_ENROL, config.env, HCOM_TERMINAL) in code or README. Live:
PHASE-05 VH-1 and VH-2 passed (2026-12-14): registration in the zmux mailbox,
preset chosen by `terminal.active` without `--terminal`, a peer in its own
`zmux.N` and its own `run-*.scope`, state written on turn end, close by handle.

No code finding contradicts a behaviour contract. The drift is in prose: the
design still describes `HCOM_TERMINAL`, "folded" names, a narrower Limit, and
omits the fail-closed rules and some touched paths (F-1..F-4); records lag the
RSK-001 ruling (F-5). Plan criteria that name the old mechanism stay as
written (F-6: immutable).

Consciously accepted:
- PHASE-08 VH-1, the operator host check, is deferred by the user (F-12). Until
  it runs, § Durability's Orrery-restart survival and exactly-once delivery
  are unverified, and DEC-013's fallback cannot trigger. PHASE-08 stays
  in_progress, so /close will stop there.
- RSK-001 accepted: any local process, including a network-on jail, can type
  into a host hcom agent through the unauthenticated inject port. Mitigation:
  IMP-013, CHR-004.
- PHASE-03's review ran on Opus, not Codex (user ruling: Codex unavailable).

Standing follow-ups: IMP-015 (hcom() fails closed), IMP-016 (wire hcom checks
into flakes tests), CHR-005 (nix-config stale comments, scratch copy),
IMP-017 (`doctrine check gate` has no `just gate`); open from the run:
ISS-005, ISS-006, IMP-012, IMP-014, QUE-001.

## Reconciliation Brief

### Per-slice (direct edit)
- F-1 design.md § hcom-run step 3: replace "Exports HCOM_TERMINAL=zmux" with
  hcom-env --ensure making the zmux preset active via `[terminal] active` in
  config.toml (hcom strips HCOM_TERMINAL). § Mailbox identity --ensure step 4
  and the Ownership table: --ensure writes the preset when absent and sets
  `terminal.active`. § Host launchers: add the zsh `hcom()` function (inside a
  session with no HCOM_DIR, a bare hcom goes through hcom-env).
- F-2 design.md § Names and labels: "folded" -> sanitised (dots to `_`, other
  characters outside `[a-zA-Z0-9_-]` to `-`), and "folded and sanitised"
  wording; the launch-handle and § Verification same-argv sentences; § Limit:
  extend to --detach's step-7 check-to-kill window (m4) and name the orphan
  races (m3, exit 1 with an orphan running CMD).
- F-3 design.md § Launch flow: CMD with tab/newline is a usage error (exit 2);
  lock failure exits 1 before any zmx call; --close exits 1 when `zmx list`
  fails; a cmd match with malformed pid/created is not returned. § Names and
  labels step 3: $HOME (physical path) is never a project.
- F-4 `doctrine slice selector add 1 flake.nix design-target` (load-bearing;
  drop the scope-relevant row if the registry refuses a duplicate). Mirror in
  design.md § Code impact: zmux flake.nix test inputs; nix-config
  overlays/agents-host.nix and its hosts.nix wiring, agents/hcom-tools-test.nix
  and its test scripts, ~/.config/zsh/functions.zsh hcom().
- F-5 design.md § Security posture row and § Open risks row: RSK-001 accepted
  by the user 2026-12-14; mitigation IMP-013, CHR-004.

### Governance/spec (REV)
- F-5 DEC-021 consequences: replace "(2026-12-14: home switched with no ruling
  yet; RSK-001 stays open.)" and "The user decides at the home-switch" with
  "RSK-001 accepted by the user 2026-12-14; mitigation IMP-013, CHR-004" -> REV
  modify.

## Reconciliation Outcome

User confirmed the proposed edits 2026-12-14 ("yes").

### Direct edits applied
- design.md § hcom-run steps 2-3, preset block, § Host launchers (hcom()),
  § Mailbox identity --ensure step 4, Ownership table: terminal.active, no
  HCOM_TERMINAL (F-1).
- design.md § Names and labels, Code impact, Governance DEC-014 row, Open
  risks, Verification: "folded" -> sanitised, fold_dots -> name_part; launch
  handle and § Verification --close sentence corrected (the nonce makes each
  launch's cmd unique; --close has only the handle); § Limit extended to
  --detach step 7 (m4) and the orphan races (m3) (F-2).
- design.md § Launch flow --detach/--close and § Names and labels step 3:
  fail-closed rules and $HOME rule (F-3).
- `doctrine slice selector add 1 flake.nix --intent design-target` (upsert
  from scope-relevant); design.md § Code impact rows for zmux flake.nix,
  nix-config agents-host.nix + hosts.nix, hcom-tools-test.nix and tests,
  hcom() (F-4). Conformance --against de99897..HEAD: no undeclared code path.
- design.md § Security posture and § Open risks: RSK-001 accepted (F-5).

### Governance records
- DEC-021 consequences (knowledge record, edited in place: REV cannot target
  a DEC): "RSK-001 accepted by the user 2026-12-14; mitigation IMP-013,
  CHR-004" (F-5). REV-001 was opened for this, found inapplicable, and
  abandoned with no rows.

### Follow-up / tolerated
- F-7 IMP-015, F-8 IMP-016, F-9 CHR-005, F-10 IMP-017.
- F-6, F-11, F-12, F-13 tolerated with rationale on the ledger. F-12: PHASE-08
  VH-1 deferred by the user; PHASE-08 stays in_progress.

Design run: still locked at rev 85; design.md now differs from its baseline
(post-lock reconcile edit). RV-003 was already STALE.

Reconcile pass complete — handoff to /close.
