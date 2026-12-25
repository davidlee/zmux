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

## Built in ~/flakes, uncommitted (2026-12-26)

From orrery RFC-013, question 8. `agents/zmx-state-relay.nix`: the handler
checks the value, then runs the host's `zmx-state VALUE` under the 3 s bound,
with the launcher's `ZMX_SESSION`. Its reply is what `zmx-state` prints. The
relay starts when `zmx-state` is on the launching PATH, where it asked for
`zmx` before. The check `agents#checks.….zmx-state-relay` now stubs
`zmx-state`; it was seen to fail first and passes. `agents/README.md` follows.

Since IMP-023 the host's `zmx-state` finds the session's windows from the
host's process table, so nothing of the jail's but the value is used.

Not done: `--window` from a jail still costs a round trip that the handler
refuses. Not checked: a real jail (needs a rebuild), and flakes' whole gate;
the two nix files pass alejandra.
