# ISS-006: hcom reaps live agents (process_exit) when a Codex agent runs hcom in its sandbox

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

hcom 0.7.31. Codex with `sandbox_mode = "workspace-write"`.

## Incidents

1. **zmux mailbox, SL-001 PHASE-05 VH-2, 2026-12-13 12:53:37.** hcom recorded host agents
   `data` (zmux.2, claude) and `risa` (zmux.3, codex) as `stopped, process_exit` while both
   processes kept running. A later peer could not reach `data` ("No active agent for @data")
   until `hcom start --as data`; risa stayed marked stopped. The original note blamed a peer
   launched with `--terminal tmux`. That was an agent confabulation: tmux is not used.
2. **orrery mailbox, 2026-12-14 00:30:47.** rina (codex, orrery.6) ran
   `hcom send @orrery-hemo --intent ack --reply-to 149 …` (event 163). In the same second hcom
   logged `stopped, by system, process_exit` for rina, hemo and nami (events 164–166). hemo's
   process (orrery.5, launch script pid 568737) kept running. rina re-registered at 00:30:52
   (event 167); its retry at 00:31:05 failed because hemo was marked stopped, so reply 149 was
   never delivered.

## Evidence

- Codex runs shell commands in a sandbox with a private PID namespace: `codex sandbox linux`
  panicked from `thread 'main' (2)`, i.e. the sandboxed process saw itself as PID 2.
- EVD-017: an hcom command run from a private PID namespace reaped every agent on the shared
  mailbox, to the second; without `--unshare-pid` it did not.

## Inference (unconfirmed)

hcom checks each agent's recorded host PID from the caller's PID namespace. Called from inside
Codex's sandbox, no host PID exists, so every agent reads as exited and is reaped, the caller
included. Any hcom command a sandboxed Codex agent runs is therefore destructive to the mailbox.

## Recovery

`hcom start --as <name>` in each reaped agent's session.

Stopgap, observed working 2026-12-14 00:36: tell each Codex agent to run every hcom command
outside the sandbox (escalation request; `auto_review` approves). rina's escalated `hcom send`
(#186) reaped nobody, and hcom delivered it and woke hemo. Fragile: it relies on the model
escalating every time. `~/.codex/rules/hcom.rules` allow-rules do not help; they skip approval
but still run sandboxed (rina's first send matched `prefix_rule(["hcom","send"])`).

Wake caveat, same incident: the woken turn ([9] in hemo's transcript) ended on an unrelated
`doctrine design` revision conflict with no summary, so the user saw no reply and nudged hemo.
That was agent behaviour, not an hcom delivery fault. Unresolved: whether hemo's re-registration
(event 174, 00:36:27) came from rina's `hcom start` or a user nudge.

## Next

- Proposed fix (not started, awaiting go-ahead): carry an hcom patch in the pinned build
  (`~/src/hcom`, `~/flakes/agents`). Record the agent's PID namespace at registration; when the
  caller's namespace differs and `kill(pid, 0)` fails, treat the agent as unknown, not exited.
  Liveness check: `src/sys/process.rs:16` (`~/src/hcom` is at v1.0.0; the installed build is
  0.7.31, so check the reap path there). Also covers jailed agents (EVD-017, DEC-021).
- Requirements and alternatives (rhizome, Agent Intercom, our own mailbox): RFC-001.
- Confirm: on a scratch HCOM_DIR, run one hcom command through `codex sandbox linux` beside two
  hcom-run agents and watch for `process_exit`. Read hcom's pidtrack/instance_lifecycle.
- zmux-side mitigation: run `hcom` outside the Codex sandbox (check whether an allowed exec-policy
  prefix actually runs unsandboxed).
- Upstream report (CHR-004 channel): do not reap when the caller is in a different PID namespace
  from the one the agent registered in.

Related: EVD-017, DEC-021, ISS-005.
