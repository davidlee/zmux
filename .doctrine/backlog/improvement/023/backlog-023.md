# IMP-023: zmx-state finds a session's clients and writes each one's window by process

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Raised 2026-12-26 from orrery RFC-013 (correlation), whose positions on its
questions 1, 3, 5, 6 and 7 the user agreed that day, and from orrery IMP-244,
now built there (`75077743`).

Today `zmx-state` calls `orrery set-zmx-session-attributes NAME JSON`. That
command is the user's orrery config, a prototype: the config reads the process
table and parses the arguments of `zmx attach` to learn which windows show the
session. How `zmx attach` is spelt is zmux's knowledge, and zmux should not
depend on a command orrery does not own.

Orrery now gives two things:

- a window designator `process=PID`: the window whose client is PID or its
  nearest ancestor that has a window; refused when there is none;
- `pid` on every item of `orrery --json windows`.

## Sketch (not yet agreed)

```
zmx-state (hook, or --window NAME)
  clients NAME            the pids of `zmx attach … NAME` processes
  for each client pid:
    orrery set-window-attributes process=PID
      {"zmx/session":NAME, "zmux/project":…, "zmux/state":…}

zmx-state --sweep         (orrery's picker calls it on opening)
  orrery --json windows   each window's pid and attributes
  for each window that holds zmx/session=NAME:
    no client of NAME descends from the window's pid
      → write null to zmx/session, zmux/project, zmux/state
```

- **Clients.** Read from `/proc/*/cmdline`: the session name is the first
  argument after `attach` that is neither `--labels` nor a `KEY=VALUE`. A
  session's server has the same arguments. Under its creating client it
  resolves to the same window; with parent 1 it resolves to none and the write
  is refused, which is nothing to report. Skipping a pid whose parent is also
  a client of the session avoids the second write.
- **`zmx/session` becomes zmux's to keep true.** Written with every report,
  cleared by the sweep. Orrery's `visit-zmx-session` and the picker's mark
  then read the tag and no process table.
- **An older orrery.** Keep the present fallbacks, in order: `process=PID`,
  then `set-zmx-session-attributes`, then the tagged window. Drop the middle
  one once the config's prototype is gone.
- **The hook's time.** One call for each client, each bounded by
  `ORRERY_TIMEOUT=1`, in the foreground so that two reports land in order.

Afterwards, in the user's orrery config: `zmx-clients`, the argv parse,
`set-zmx-session-attributes` and the sweep's test in `report-zmx-windows` go;
the picker calls `zmx-state --sweep`.

Needs: an orrery with IMP-244 deployed. Not covered: jails (IMP-022; RFC-013
question 8), and a terminal with splits.

## Built (2026-12-26); the sketch not yet agreed

The user named this item and promoted orrery's IMP-244 during the session. No
reply agreed the sketch as such, so the points marked "differs" below are
proposals.

### Checked on this machine first

- Before the promotion the live orrery served no `pid` and read `process=N` as
  an attribute key. After it: every window of `orrery --json windows` has a
  `pid`; `set-window-attributes process=PID '{}'` succeeds for a `zmx attach`
  client and for the server under it, and is refused for a server whose parent
  is 1 ("no window has process N").
- A write of a scratch key by `process=PID` landed on this session's own window
  and was removed again.
- Each session's Ghostty window has its own pid here. Firefox's five windows
  share one.
- A window's designator by id is `@ID`. A bare id is `bad-arguments`.
- `ps -eo pid=,ppid=,args=` over 1105 processes: 24 ms.

### What was built

- `pkgs/zmx-state/zmx-state.sh`:
  - `clients NAME`: the pids of the `zmx attach` processes that name the
    session, less any whose parent is one too.
  - `window_attributes` writes `zmx/session`, `zmux/project` and `zmux/state`
    to `process=PID` for each client. When none of those writes succeeds it
    asks `set-zmx-session-attributes`, then `zmx/session=NAME`.
  - `--sweep`: reads `orrery --json windows`, clears the three keys from a
    window tagged with a session it does not show, then writes every session
    that a window shows.
- `pkgs/zmx-state/default.nix`: the package carries `jq`, for the sweep.
- Tests: 9 new in `tests/zmx-state-command.test.ts`, each seen to fail first
  except the three that assert nothing happens. `tests/hook-fixture.ts` puts a
  fake `ps` ahead of PATH, so no test reads the real process table.
- README § integrations, CHANGELOG.

### Differs from the sketch

| sketch | built | why |
|---|---|---|
| clients from `/proc/*/cmdline` | from `ps -eo pid=,ppid=,args=` | one process for the whole table, and it gives the parent too. Arguments arrive joined by spaces, which loses nothing up to the session's name: labels and names hold no space. |
| the sweep only clears | it also writes every session shown | RFC-013's table has a window attached to a session that is already blocked "filled in when the picker opens". Once `zmx-clients` leaves the config, only zmux can do that. |
| a window shows a session when a client descends from its pid | when it is the nearest window around a client | as orrery resolves `process=PID`: a terminal started from a terminal's shell descends from both. |
| the fallbacks send project and state | every write sends `zmx/session` too | one payload. |
| (unsaid) a session with neither label | its tag is written alone | the tag is now zmux's to keep true. Before, nothing was written. |
| (unsaid) a session whose name is not a token of `[a-zA-Z0-9._-]` | written on no window | the name now goes into JSON. |

### Measured

- `--window` for one session with one client, live: 50 ms.
- `--sweep` over the live session (19 windows, 7 sessions shown, 9 clients),
  with the windows query real and the writes logged in place of sent: 0.24 s,
  no window to clear. The real sweep adds one orrery call for each write.

### Not done, not checked

- **The sweep has not run for real.** Its clear was checked only against the
  fake orrery; `@ID` with an empty write was accepted live.
- **Nothing calls `--sweep` yet.** The config's `report-zmx-windows`,
  `zmx-clients`, the argv parse and `set-zmx-session-attributes` are still
  there, and are the user's to remove.
- **The homes run the old package**: `just ship`, then a rebuild.
- **The fallbacks stay** until the config's command is gone. With a current
  orrery they run only when no client is in a window, and then find nothing.
- **Another `ZMX_DIR`.** A client of a session of the same name in another
  namespace counts as a client.
- **Splits**: one window, several sessions; the last report's tag stands, and
  the sweep clears it only when that session has no client there.
- Jails: IMP-022.

### After the config's prototype went (2026-12-26)

The user reloaded an orrery config with no `set-zmx-session-attributes`
(orrery RFC-013, "After the build"), and agreed that the fallback to it goes.
`window_attributes` now asks only for the tagged window when no client's
window is written. One test of the old chain is removed and one rewritten;
README and CHANGELOG follow. The sweep ran live once, through orrery's
`sweep-zmx-windows`: nothing was cleared wrongly, and the window with two
sessions took the tag of the last written.

Agreed by the user the same day: a window with several sessions keeps the
last to report, until that causes a wrong visit or a wrong colour.

Not deployed: `just ship`, then a rebuild.

### Shipped (2026-12-26)

The user shipped it. The installed `zmx-state` has `--sweep` and no call to
`set-zmx-session-attributes`. `zmx-state --sweep`, run by hand, exited 0 and
left each tagged window with its session's state.
