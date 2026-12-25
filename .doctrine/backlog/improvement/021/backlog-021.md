# IMP-021: Write a session's project and agent state onto its orrery window as attributes zmux/project and zmux/state

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Raised from orrery's RFC-011 (knowledge and policy), 2026-12-25, with the
user's agreement.

## Why

Orrery wants to decorate or collect windows by their agent's state and their
project: highlight or open the ones waiting for input, group a picker by
project. A rule in orrery runs in its WM thread and reads only what orrery
holds, so the fact must be written onto the window ahead of time as an
attribute. RFC-011's position is that an attribute is asserted only by a
party that can keep it true. For a session's project and state that is zmux:
it derives the `project` label, and its harness hooks report `state`.

Orrery's config prototype (`~/.config/orrery/classify.lisp`) reads
`zmux/project` and `zmux/state` first and falls back to inference when they
are absent, which is always today:

- project, from the session name `PROJECT[-WORKTREE].NN`: the worktree
  suffix cannot be told from the project;
- state, from the title mark: the prototype reads only the blocked mark, and
  a title is missing for harnesses that set their own.

## What

Where zmux writes the `project` and `state` labels, also write them to the
session's orrery window:

```sh
orrery set-window-attributes zmx/session=NAME '{"zmux/state": "blocked"}'
```

- Keys: `zmux/project`, `zmux/state`. Values: the label values as they are.
- `zmx/session=NAME` designates the window tagged with the session by
  orrery's zmx picker (the key was `zmx` before orrery CHR-059). Orrery refuses when no window or several match (its DEC-456).
- A null value deletes a key. Clear `zmux/state` where the label is cleared.

## Open

- A terminal not opened through orrery's picker has no `zmx/session` tag, so the
  designator finds nothing. Either zmux tags the window too, which needs a
  way to name its own window, or those windows stay on inference.
- A session attached in several terminals matches several windows.
- zmux has no daemon and state is reported by hooks, so a harness that dies
  leaves `zmux/state` stale. Orrery's RFC-011 (Q4) defers a lifetime per
  write until this proves a nuisance.
- Orrery absent or not answering must cost nothing: no error, no delay.
