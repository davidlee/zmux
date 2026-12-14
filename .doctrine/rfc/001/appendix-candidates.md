# RFC-001 appendix: hcom, rhizome and Agent Intercom against R1–R10

Assessed 2026-12-13 (hcom, Agent Intercom: SL-001 research) and 2026-12-14 (rhizome; hcom
liveness). Evidence legend:

- **✓** checked by hand against source, a probe or an incident.
- **c** cited by a pi delegate (file:line), not re-checked.
- **i** inference.

Sources:

- **hcom** 0.7.31, as installed. The source in `~/src/hcom` is at v1.0.0.
- **rhizome** at `~/.local/src/rhizome`, commit `88bbf29`. Go, about 45k lines.
- **Agent Intercom** at `~/.local/src/agentintercom`, commit `4efe404`. Version 0.2.0-rc.

## Matrix

| Req | hcom | rhizome | Agent Intercom |
|---|---|---|---|
| R1 project channel, names, groups | **Meets.** One `HCOM_DIR` per project; names, `--tag` groups, broadcast ✓ | **No.** One namespace per user across all projects; addressing by exact session UUID only, names refused by design ✓ (`docs/reference.md:318-326`) | **Meets.** A scope per project; agent IDs c |
| R2 Claude, Codex, pi | **Meets.** Per-run hooks for all three, and about ten more ✓ | **Meets, with caveats.** All three plus opencode. Runtime verified on macOS only; Codex pinned to CLI 0.163.0 (we run 0.177.3) c | **Partial.** All experimental; verified registry empty c |
| R3 idle wake | **Meets.** Hooks plus PTY injection ✓ (hemo was woken 2026-12-14) | **Partial.** pi and Codex (`codex queue`) yes. Claude needs research-preview channels plus org enablement; otherwise only at the next prompt or tool call ✓ (`docs/reference.md:270-290`) | **Partial.** Claude via inbox socket only under `session start`; Codex experimental and refuses `--no-daemon` (EVD-015); pi pull-only ✓ |
| R4 sandbox-safe sending | **No.** `kill(pid, 0)` liveness ✓ (`src/sys/process.rs:16`); one sandboxed `hcom send` stopped every agent ✓ (ISS-006). Peers can't open from Codex's sandbox ✓ (ISS-005) | **Meets for MCP sends.** Liveness is an OS file lock; a failed probe never prunes ✓ (`internal/channel/registry.go:18-26`). Sends are MCP tool calls, not a shell CLI c. The CLI needs `~/.rhizome/run`, so it fails in a workspace-only sandbox c | **Probably meets.** Loopback HTTP; leases, not PIDs c. Untested |
| R5 open/close peers | **Meets** through the zmux preset ✓ | **No.** None, by design c | **Partial.** `session start` and `agent run` spawn, but as the harness's parent, not via zmx c |
| R6 jail boundary | **No.** Unauthenticated loopback PTY-inject port; relay runs launch, kill and inject for any key holder; executable state in `HCOM_DIR` ✓ (DEC-021, RSK-001, CHR-004) | **Partial.** Token on every call, no injection or spawn c. But the shared per-user token grants full session authority, including reading other sessions' transcripts c | **i, untested.** Per-scope tokens and a written threat model c; needs a loopback daemon that a jail would share or duplicate |
| R7 local only | **Meets.** No daemon for local delivery ✓ | **Meets.** No daemon for messaging; daily update check unless disabled c | **Meets with a daemon.** Always-on daemon plus SQLite; systemd user unit c |
| R8 honest delivery | **Partial.** Undeliverable sends error ✓, but a false "stopped" causes them (ISS-006). Exactly-once across WM restart unverified (IDE-008) | **No for Claude.** A send discarded by Claude counts as delivered ✓ (`docs/reference.md:270-276`). Queues bounded with circuit breakers c | **Best.** Durable inbox, reserve/commit, receipts, redelivery c |
| R9 human surfaces | **Meets.** Line-oriented CLI ✓; outside a session needs `HCOM_DIR` (IMP-014) | **Partial.** No send command in the CLI; humans need an MCP client or a TUI c | **Meets.** `message send`, `inbox --wait`, `--follow` c |
| R10 testable | **Meets.** Scratch `HCOM_DIR` ✓; but writes harness dirs into `HCOM_DIR`'s parent ✓ | **i.** Go tests, smoke scripts c | **Meets.** Throwaway data dir, conformance runner c |

## Per candidate

### hcom

It fits R1, R2, R3 and R5 best, which is why DEC-013 chose it. R4 and R6 are structural:
PID-based liveness, and a PTY-input channel that anything on loopback can reach. The R4 patch
(ISS-006 § Next) is small. R6 needs upstream changes (CHR-004) that may not land. The stopgap
for R4 (Codex escalates every hcom command) depends on the model complying.

### rhizome

A peer-to-peer mesh of `rhizome mcp` servers, one per agent session. Messaging is one feature
alongside transcript observation, session history and host pairing. Its engineering is the best
of the three:

- liveness without PIDs;
- no PTY injection;
- every RPC authenticated;
- peer text marked untrusted;
- bounded queues;
- secret redaction.

These are worth copying. It fails R1 by design (UUID-only, cross-project), R3 for Claude
without research-preview channels, and R5. Its R8 gap for Claude is silent.

### Agent Intercom

A daemon with durable inboxes, scopes, tasks and leases. It has the strongest delivery
semantics (R8) and a clean restart story. Wake is weak everywhere: Claude only as its child,
Codex experimental and incompatible with `--no-daemon`, pi none. No harness is verified. Its
daemon conflicts with ADR-001 unless nix-config owns it as a user service (SL-001 research,
Thread 4).

## What to take from each, if we build our own

- **hcom:** per-run harness hooks for Claude, Codex and pi; the `@name` / `@group-` addressing;
  the zmx terminal preset contract.
- **rhizome:** OS file locks for liveness; delivery through each harness's own entry point;
  peer text wrapped as untrusted; rate limits and circuit breakers.
- **Agent Intercom:** reserve/commit delivery with receipts, for R8.
