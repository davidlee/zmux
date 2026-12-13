# ISS-005: Codex under workspace-write cannot open zmux peers (runtime dir not writable)

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found in SL-001 PHASE-05 VH-2 (2026-12-13). A Codex agent with `sandbox_mode = "workspace-write"`
asked hcom to open a peer through the zmux preset; `zmx-new` failed with
`cannot open the lock: /run/user/1000/zmx-new.lock`. The lock lives in
`${ZMX_DIR:-${XDG_RUNTIME_DIR:-/tmp}}`, and zmx's sockets are in the same runtime directory,
which the sandbox does not let Codex write. Claude agents are unaffected.

Fix options (user's call; trust boundary): add the runtime dir to Codex `writable_roots`
(every sandboxed Codex then reaches every socket there: zmx, gpg, dbus); give zmx/zmx-new a
dedicated `ZMX_DIR` and allow only that; or approve per call. Until then, open peers from a
Claude agent.

**User ruling (2026-12-13):** accepted for now; open peers from Claude agents. Follow-up fix:
move `ZMX_DIR` to a dedicated `/run/user/<uid>/zmux/` (zmx sockets and the `zmx-new` lock),
so Codex `writable_roots` can allow just that directory, not the whole runtime dir.
