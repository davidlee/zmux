# IMP-011: zmx-state relay for the pox jail

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

pox (`~/nushell/mod/pi-dev/mod.nu`) mounts a tmpfs over `/run/user/<uid>`, so Pi's
`harness/pi/zmx-state.ts` cannot reach zmx and the session gets no `state` label. This predates
hcom. The nix jails solve it with the zmx-state relay (flakes:agents/zmx-state-relay.nix over
launch-relay.nix, IMP-070), which is nix build-time code nushell cannot call.

Shape: flakes exports a small launcher package that starts the listener, binds its socket dir
read-only at `/run/zmx-state`, and puts the jail's `zmx-state` client first on PATH; pox calls it
before `bwrap`. Do not bind the zmx socket dir instead: a whole zmx client escapes the jail.

Context: SL-001 (inq-pox-state) gave pox hcom only and left state out of scope (2026-12-13).
