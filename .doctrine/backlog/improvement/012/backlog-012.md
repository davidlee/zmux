# IMP-012: zmx-new lock fallback in /tmp is shared across users

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found by the Opus trust-boundary review of SL-001 PHASE-03 (charter C4).
`zmx-new --detach/--close` lock `zmx-new.lock` in `ZMX_DIR`, else
`${XDG_RUNTIME_DIR:-/tmp}` (design § --detach step 1, PHASE-03 EX-3). When
neither variable is set, the file is `/tmp/zmx-new.lock`, shared by every user:
another user's file there makes this user's open fail (the call then exits 1
cleanly after the review fix), and calls of different users serialise on one
lock. A per-uid name (e.g. `zmx-new-$(id -u).lock`, which needs `id` or `$UID`)
would fix it but changes the design's file name. Low impact: hosts with a user
session set XDG_RUNTIME_DIR.
