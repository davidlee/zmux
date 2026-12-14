# IDE-006: Orrery integration: focus or open a session's terminal view

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Prototype a key for focusing or opening the terminal view of a session picked
with `zp --print`, which returns the full session name without attaching.
Give each attach window a stable Wayland app ID derived from the zmx namespace
and session name. Use `orrery --json windows` to find the view and
`focus-window` to focus it. Its existing `raise-or-run` covers
windows held by a context. For an orphaned view, use `attach-window` before
focusing it. When no view exists, check that the session is still live and open
a terminal such as `foot --app-id ID zmx attach NAME`.

Put the key binding and adapter in Orrery's config. The WM owns view placement
and focus. zmx owns session lifetime, and hcom delivers messages through the
running harnesses. The Orrery control socket is used when requesting a view.

## Trial (overlaps IDE-005)

In the trial, check discovery by project and task, message delivery to busy
and idle agents on all three harnesses, and whether delivery reaches an
already-running interactive Codex TUI. If hcom's delivery is insufficient,
evaluate [Agent Intercom](https://github.com/dataforxyz/agent-intercom-pi),
including its [Codex adapter](https://github.com/dataforxyz/agent-intercom-codex).

Try a small shared skill for when to send, when to wait, how to state uncertainty,
and when to end a conversation. Messages can cite Doctrine records and promote
durable findings there. Defer a separate graph memory system.

## Related

- IDE-005 — wrap hcom for zmux agent messaging. The trial section above is
  hcom work and may belong there; the Orrery view adapter does not need it.
- Orrery side: the adapter lives in `~/.config/orrery/init.lisp` (orrery's
  "prototype in config" practice), using `raise-or-run`, `attach-window` and
  `focus-window` over the control socket.
