# ISS-006: hcom marked live host agents stopped (process_exit) after a tmux peer launch

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Seen in SL-001 PHASE-05 VH-2, 2026-12-14, hcom 0.7.31, mailbox `~/.local/state/hcom/zmux/.hcom`.
At 12:53:37 hcom recorded host agents `data` (zmux.2, claude) and `risa` (zmux.3, codex) as
`stopped, process_exit` while both processes kept running. 7 s earlier risa had launched a tmux
peer (`zero`, via `--terminal tmux`; it stopped at 12:53:47). A later peer could not reach
`data` ("No active agent for @data") until `hcom start --as data`; risa stayed marked stopped.
Inference, unconfirmed: hcom's liveness tracking for the tmux launch marked the wrong instances
as exited. Next: reproduce on a scratch HCOM_DIR (tmux launch beside two hcom-run agents),
read hcom's pidtrack/instance_lifecycle, decide upstream report (CHR-004 channel) vs zmux-side
mitigation. Related: EVD-017 (hcom liveness by PID).
