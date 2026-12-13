# IDE-008: Research: messaging for jailed agents (bridge vs own mailbox vs Agent Intercom)

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Research spike, after SL-001 or in parallel. Answers QUE-001. Context: DEC-021 and `.doctrine/slice/001/trust-review-phase-06.md`.

Compare against four needs: (1) a per-project mailbox (send by name or tag, read, presence);
(2) delivery into a running agent, busy or idle (per-harness hooks or PTY input; hcom's main
value is here: about ten harnesses); (3) liveness, so names free up; (4) a jail boundary:
nothing a jail sends may make the host act.

Candidates:
- (d2) hcom plus a messages-only bridge: a host-side process outside zmux (ADR-001) takes jail
  messages over a mounted unix socket and delivers with `hcom send -b --from <name>`. Probes:
  can `--from` senders be replied to and tag-targeted; how does a jailed agent address host
  agents it cannot see as instances; can jails keep --unshare-pid and --unshare-net.
- Our own mailbox, extending the zmx-state relay path (per-harness hooks for Claude, Codex and
  pi already exist there; state already leaves jails through a mounted socket). Cost: owning
  need (2) for three harnesses. Means revisiting DEC-013 and ADR-001.
- Agent Intercom (DEC-013's named fallback).

Rejected already: hcom relay devices as-is (IDE-007). The relay runs launch, config_set and
term_inject for any PSK holder, with no receiver-side allow-list.

## Carried from SL-001: operator host check (PHASE-08 VH-1)

Moved here by the user at SL-001 close (2026-12-14). Not yet run, so these are
unverified: SL-001 design § Durability (hcom delivery survives a WM restart)
and exactly-once delivery; DEC-013's fallback trigger.

Procedure (SL-001 design § Live checks; IDE-005): scratch `ZMX_DIR` and
`HCOM_DIR`; start `claude` and `codex` from the host launchers (Codex with the
real `CODEX_HOME`); record each zmx, hcom PTY and harness PID, start time and
cgroup with its hcom identity; detach the terminal clients; from a peer outside
the WM scope send distinct messages before, during and after an Orrery restart
(`(orrery:stop)` with River's init loop: Orrery's PID changes, River's does
not). Pass: a running turn continues, an idle recipient wakes, every message is
delivered once (none lost or duplicated; one delivery after the restart is not
enough), Codex wakes; then reattach to the original sessions. On failure,
/consult (DEC-013 fallback).
