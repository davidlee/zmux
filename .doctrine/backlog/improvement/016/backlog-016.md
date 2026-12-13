# IMP-016: Wire the hcom-env and hcom-run checks into the flakes test recipe

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found in the SL-001 audit (RV-004); deferred in SL-001's autonomy log (PHASE-05). The nix checks `agents#checks.x86_64-linux.hcom-env` and `.hcom-run` (nix-config) pass, but `~/flakes` `just test` does not run them. Blocked then on zmux not yet shipped (now shipped e4e8415) and on another writer's uncommitted flakes/justfile diff.
