# CHR-005: nix-config: stale jail wording in agents-host.nix and agents/flake.nix; remove the SL-001 scratch zmx-new copy

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found in the SL-001 audit (RV-004). After DEC-021 (jailed agents leave hcom):
- `~/flakes/overlays/agents-host.nix:3-4` says "host and jails run one hcom build".
- `~/flakes/agents/flake.nix:12` comment, "The zmx wrapper every jail carries" (check against DEC-021 wording).
- Untracked scratch copy `~/flakes/.doctrine/state/zmux-sl001/bin/zmx-new` (2026-12-13, PHASE-05 form workaround) predates the final launcher; remove.
nix-config is a sparse checkout of ~ (git dir ~/.cfg): commit by path.
