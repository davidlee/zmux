# IDE-005: Wrap hcom for zmux agent messaging

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Let Claude Code, Codex and Pi agents in separate zmx sessions discover one
another by project and task and exchange messages. Trial a thin launcher
integration with [hcom](https://github.com/msoutole/hcom), which supplies the
mailbox and harness-specific delivery. zmx continues to own session lifecycle.
Put hcom-specific wiring in the launcher integration that owns it, following
ADR-003 and the README's integrations map.

Try deriving a per-project `HCOM_DIR` and per-task `HCOM_TAG` from existing
zmux metadata. Verify that project keys distinguish unrelated checkouts with the
same name. Define same-project discovery and messaging as the default policy.
`HCOM_DIR` provides namespacing. If the policy must be enforced in jails, test
that bubblewrap exposes only the intended project's hcom state.

The operator's `hcom config terminal` lists presets for tmux, zellij and herdr
among others, with no zmx preset. Start by checking whether an hcom-enabled
harness can run inside an existing zmx session. If hcom needs to open sessions
itself, inspect its custom terminal open/close hooks for a zmx adapter. Probe
only in a short scratch `ZMX_DIR`, with `ZMX_SESSION` unset and a hard timeout
for every probe.

In the trial, check discovery by project and task, message delivery to busy
and idle agents on all three harnesses, and whether delivery reaches an
already-running interactive Codex TUI. If hcom's delivery is insufficient,
evaluate [Agent Intercom](https://github.com/dataforxyz/agent-intercom-pi),
including its [Codex adapter](https://github.com/dataforxyz/agent-intercom-codex).

Try a small shared skill for when to send, when to wait, how to state uncertainty,
and when to end a conversation. Messages can cite Doctrine records and promote
durable findings there. Defer a separate graph memory system.
