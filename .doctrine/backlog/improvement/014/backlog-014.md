# IMP-014: hcom outside a zmx session: derive the project mailbox from the directory

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

hcom has no notion of a project directory: it reads `HCOM_DIR` and defaults to `~/.hcom`.
`hcom-run` sets it for the agents it launches. Inside a zmx session, a bare `hcom` now uses
the session's mailbox through a zsh function (`~/.config/zsh/functions.zsh` `hcom()`,
home repo 058ba851). Outside a session, `hcom-env` refuses ("no zmx session; no mailbox"),
so a terminal in the project directory needs `HCOM_DIR=~/.local/state/hcom/<project>/.hcom`.

Fix: give `hcom-env` a directory fallback when `ZMX_SESSION` is unset, deriving the project
the way `zmx-new --identity` does (one rule, no copy in the wrapper). Then the `hcom()`
function drops its session condition. Touches hcom-env.sh, its tests, and SL-001 design
§ Mailbox identity (hcom-env is session-only today). Found in PHASE-05 VH-1, 2026-12-13.
