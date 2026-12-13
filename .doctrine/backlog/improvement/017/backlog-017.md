# IMP-017: Configure doctrine check gate: zmux has no just gate recipe

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found in the SL-001 audit (RV-004). `doctrine check gate` is unconfigured, so it runs `just gate`, which zmux's justfile lacks ("justfile does not contain recipe `gate`"). The project gate in use is `just lint && just test && nix flake check`. Add a `gate` recipe, or configure the cadence in doctrine.toml.
