# IDE-007: hcom relay devices for jailed agents

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

hcom has remote devices (`hcom <tool> --device <name>`, "launch on a remote relay device").
Each jail could be a device with its own mailbox, bridged by hcom's relay. That would let jails keep
a private PID namespace (`--unshare-pid`) while still messaging host agents on the project mailbox.

Context: SL-001 found that host-side hcom reaps a jailed agent whose PID lives in a private
namespace (EVD-017). SL-001 drops `--unshare-pid` in hcom-enabled jails for now. This idea is the
route back to a private namespace.

Unknowns: how hcom's relay transports messages (network, broker, auth); whether DEC-014's
one-mailbox-per-project holds across devices; ADR-001 (zmux holds no relay) puts any relay
outside zmux.

**2026-12-13 finding (SL-001 PHASE-06):** the relay as-is is a remote-administration channel,
not a mailbox bridge. Any PSK holder can launch, kill, resume, config_set and term_inject on a
peer; there is no receiver-side allow-list (hcom v0.7.31 src/relay/control.rs:466-480, :597).
Superseded as a route by IDE-008 (research), unless CHR-004 lands upstream. See `.doctrine/slice/001/trust-review-phase-06.md` § Relay study.
