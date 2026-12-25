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

## Sketch (2026-12-25; awaiting agreement)

### What was found

Evidence, each checked on this machine:

- State reaches a session by three writers, project by one:

  | label | writer | file |
  |---|---|---|
  | `state` working, blocked | `zmx-state`, called by every harness hook | `pkgs/zmx-state/zmx-state.sh` |
  | `state` working, blocked, from a jail | the relay's handler, which repeats `zmx-state`'s set-then-get | `~/flakes/agents/zmx-state-relay.nix` |
  | `state` working, done, failed | the wrapper, around `zmx run` | `pkgs/zmx/wrapper.sh` |
  | `project` | the wrapper, only when it creates a session | `pkgs/zmx/wrapper.sh` |

- Nothing clears `state` today. VOCABULARY allows one delete (a human
  arriving may clear `blocked`), and it is not implemented. So "clear
  `zmux/state` where the label is cleared" has no place to go yet.
- `zmx-state` already holds everything a write needs: `$ZMX_SESSION`, and the
  session's labels, which it reads back with `zmx get .` after its write.
- `orrery set-window-attributes zmx/session=NAME '{}'` with no matching
  window: `refused: orrery: no window has zmx/session=…`, exit 1, 14 ms.
- The `orrery` client is a shell script over `socat` and a socket. Not
  checked: how long it waits when orrery holds the socket and does not answer.
- Label values are tokens from `[a-zA-Z0-9._-]` (VOCABULARY § Tokens), so
  they go into JSON with no escaping.

### Two rules in this repo that bear on it

- ADR-003: the wrapper knows no integration by name.
- README § integrations: "Windows and notifications have no integration
  yet. When they do, it belongs in nix-config, not here." This item says the
  opposite, on RFC-011's ground that the asserter is the party that can keep
  the fact true. Agreeing to the sketch replaces that sentence.

### Shape

```
  harness hook ──▶ zmx-state STATE
                     ├─ zmx set . state=STATE          as now
                     ├─ labels = zmx get .             as now
                     ├─ window_attributes "$labels"    new: project and state
                     │    └─ orrery set-window-attributes
                     │         zmx/session=$ZMX_SESSION
                     │         {"zmux/project":"P","zmux/state":"S"}
                     └─ print labels                   as now
```

- The write lives in `zmx-state`, not in the wrapper, so ADR-003 stands.
- Both keys go on every report. The project does not change, but a window
  opened after the last report has neither, and one call is the same cost.
  A session with no `project` label sends `zmux/state` alone.
- The program is `$ZMX_ORRERY` if set, else `orrery` when it is on PATH,
  else nothing is called. Empty turns it off. This is IMP-020's seam, for
  the same reason: the tests use a stub, and orrery stays out of zmux's
  closure.
- The call is made in the foreground, after the label write, with its output
  discarded and its status ignored. In the foreground because two reports
  close together (working, then blocked) must land in order. Bounded by
  `timeout 1` where `timeout` exists, since a hook must never hang.
- `zmx-state`'s contract is unchanged: exit 0, and the labels on stdout.

### The item's open points, proposed

| point | proposal |
|---|---|
| a terminal not opened by orrery's picker | orrery refuses; nothing is written; the window stays on inference. zmux has no way to name its own window: one Ghostty process holds many. |
| a session attached in several windows | orrery refuses; nothing is written to any of them. |
| a harness that dies | `zmux/state` stays, as the label does (ADR-002). |
| orrery absent or silent | not on PATH: not called. Not running: `socat` fails at once. Not answering: the 1 s bound. |

### Left out, and what it costs

- **The wrapper's `zmx run` bracket.** After a `zmx run` into a session
  that has a window, the label reads `done` or `failed` and the attribute
  still holds the harness's last report. Covering it means the wrapper
  calls out, which ADR-003 would have to allow.
- **Attach.** A window opened on a session already `blocked` has no
  attributes until the harness next reports. Until then orrery infers, as
  today.
- **Jails (IMP-022).** The relay's handler does its own `zmx set`, so a jailed harness
  writes no attribute. The fix is in nix-config: the handler calls the
  host's `zmx-state` in place of repeating it. That also removes a copy of
  the rule. A follow-up there, not part of this change.
- **Clearing.** Nothing clears the label, so nothing clears the attribute.

### Tests

In `tests/zmx-state-command.test.ts`, with a stub `orrery` that records its
argv: a report writes both keys to the session's designator; a session with
no `project` label sends the state alone; no session, a refused value or a
failed `zmx set` call nothing; the program absent, empty, failing or slow
leaves the output and exit status as they are.

### Amended after orrery's reply (2026-12-25; still awaiting agreement)

From the orrery session that raised this item (postal message `e21218d1`).
A peer's information, not the user's agreement.

- **The bound.** The `orrery` client bounds its own wait with
  `ORRERY_TIMEOUT`, in seconds, default 10 (checked in the installed
  script, lines 7 and 27). The call sets `ORRERY_TIMEOUT=1`. This replaces
  `timeout 1`, so nothing depends on `timeout` being on PATH.
- **Attach is no longer "infers, as today".** Orrery reports that the user
  rejected inference from titles, so a window with no `zmux/*` keys will be
  unclassified. A window opened on a session that is already `blocked` is
  the one a "waiting agents" view most needs. Proposed addition:

  ```
  zmx-state --window NAME     read NAME's labels, write them to its window;
                              write no label; print nothing; exit 0
  ```

  Orrery's launcher calls it after its spawn claim has tagged the window.
  zmux stays the asserter, and the launch is the trigger. It is the same
  `window_attributes` function the report uses, given a session name, so it
  adds an argument form and no second rule. A session with no `state` label
  sends the project alone.
- **The project's value stays the label's.** Orrery asked for the registry's
  id as well. A label holds `[a-zA-Z0-9_-]` and an id is any text, so an id
  cannot be a label (IMP-020's ruling). Where the registry declares the
  project, the label is the registry's `name`, which is unique there, so
  orrery can map it to the id. Where it does not (`orrery_el`), there is no
  id to send.
- **Several windows.** A fact about a session is true of every window that
  shows it, so writing to all matches would be right. That is orrery's
  change (a designator names one window, its DEC-456). Until it exists,
  nothing is written.

## Agreed and built (2026-12-25)

The user agreed in three steps:

- the README's sentence on window integration is replaced ("yeah");
- the orrery session that raised this item acts for the user in shaping the
  design, so its points above stand as the user's;
- the wrapper's `zmx run` bracket is covered by a call to `zmx-state`, with
  a note on ADR-003 ("take the first - call zmx-state from the wrapper,
  update the ADR").

Built:

- `pkgs/zmx-state/zmx-state.sh`: `window_attributes SESSION LABELS`, called
  after a report's label write, and alone by `--window NAME`. The program is
  `$ZMX_ORRERY`, else `orrery` on PATH; the call carries `ORRERY_TIMEOUT=1`.
- `pkgs/zmx/wrapper.sh`: `write_state NAME VALUE` replaces the three
  `zmx set … state=` lines of `do_run`, and calls `zmx-state --window NAME`
  where `zmx-state` is on PATH. So a session the wrapper creates for a run
  gets its project on the window with the first `working`.
- Tests: 15 new in `tests/zmx-state-command.test.ts`, 4 new cases in
  `tests/run-tests.sh` (`run-window*`). Each failed before its change, except
  the ones that assert nothing happens. `tests/hook-fixture.ts` now puts a
  fake `orrery` ahead of PATH in every harness test, so none can reach a
  real window.
- ADR-003 (a dated note), README § integrations, CHANGELOG.

Checked against the real `orrery` client, with a session name no window
has: malformed attributes are refused as `bad-arguments` before the window
is looked for, and the shape `zmx-state` sends gets past that to `refused:
no window has zmx/session=…`. So the client accepts the shape.

Not done, not checked:

- **No write onto a real window.** No window in the live session carries
  `zmx/session` (orrery's report), and none was made for this.
- **Attach.** `zmx-state --window NAME` exists, and nothing calls it on
  attach. Orrery's launcher cannot yet run a command once its window is
  tagged (orrery IMP-243).
- **Jails (IMP-022).** The relay's handler in `~/flakes/agents/zmx-state-relay.nix`
  still does its own `zmx set`, so a jailed harness writes no attribute. In
  a jail the wrapper's call reaches the relay's `zmx-state`, which refuses
  `--window` as it refuses any value but `working` and `blocked`: one
  socket round trip per state write, and nothing written. Not measured.
- **Several windows on one session**: refused by orrery until its IMP-242.
- **`$ZMX_SESSION` as the tag's value.** A report uses `$ZMX_SESSION` for
  the designator. That it equals the name orrery tagged is assumed from
  orrery's launcher clearing `ZMX_SESSION_PREFIX`; not observed.
- **A terminal not opened by orrery's picker**, and **clearing**: as the
  sketch says.
- The homes still run the old packages: `just ship`, then a rebuild.
