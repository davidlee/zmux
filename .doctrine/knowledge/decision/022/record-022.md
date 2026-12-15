# DEC-022: Agent messaging lives outside zmux, in postal; ADR-001 stands

Resolves RFC-001 Next #2. Decided by the user, 2026-12-15.

The mailbox is postal (`~/dev/postal`). zmux does not supersede ADR-001. zmux supplies identity
only: `zmx-new --identity`, session labels, and the instance handle `NAME@PID-CREATED`.

The per-launch postal endpoint (postal DEC-001) is a launcher integration. It lives in
nix-config `flakes/agents`, beside `launch-relay.nix`, as ADR-003 and DEC-011 place
integrations. It is not zmux code.

**Related:** RFC-001; postal RFC-001, RV-001 (F-18), DEC-001.
