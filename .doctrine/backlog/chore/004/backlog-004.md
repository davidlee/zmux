# CHR-004: Raise hcom upstream: inject-port token and receiver-side relay RPC allow-list

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Raise with hcom upstream (https://github.com/aannoo/hcom); see `.doctrine/slice/001/trust-review-phase-06.md`:
- the PTY inject server (src/pty/inject.rs:57) accepts unauthenticated text on loopback: ask
  for a per-instance token (RSK-001);
- the relay control channel runs launch, kill, resume, config_set and term_inject for any PSK
  holder; the capability check is sender-side only (src/relay/control.rs:466-480, :597): ask
  for a receiver-side allow-list, e.g. "accept messages only";
- host hcom trusts executable state in HCOM_DIR (env, integrations/, .tmp/launch, hcom.db
  launch fields).
If these land, IDE-007 (relay devices) becomes viable again.
