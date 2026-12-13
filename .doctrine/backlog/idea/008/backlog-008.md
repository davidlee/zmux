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
