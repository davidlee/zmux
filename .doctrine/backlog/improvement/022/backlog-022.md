# IMP-022: A jailed harness writes no window attribute: the relay's handler should call the host's zmx-state

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Left over from IMP-021, 2026-12-25.

The host's `zmx-state` writes a session's `project` and `state` onto its
orrery window. A jailed harness does not reach it: the relay's handler in
`~/flakes/agents/zmx-state-relay.nix` repeats `zmx-state`'s rule (`zmx set`,
then `zmx get`) and never calls it. So a jailed agent's window carries no
`zmux/state`, and orrery leaves it unclassified.

Proposed: the handler runs the host's `zmx-state VALUE` with `ZMX_SESSION`
set, in place of its own two `zmx` calls. One rule, and the window write
comes with it. The handler's 3 s bound on `zmx` then has to cover
`zmx-state`, whose orrery call is bounded to 1 s.

Also there: in a jail the wrapper's `zmx-state --window NAME` (around
`zmx run`) reaches the relay's client, which the handler refuses. It costs
a socket round trip per state write and writes nothing. Either the client
refuses `--window` itself, or the relay learns it.

The change is in nix-config, not here (README § integrations).
