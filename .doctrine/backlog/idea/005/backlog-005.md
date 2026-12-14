# IDE-005: Wrap hcom for zmux agent messaging

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Let Claude Code, Codex and Pi agents in separate zmx sessions discover one
another by project and task and exchange messages. Trial a thin launcher
integration with [hcom](https://github.com/msoutole/hcom), which supplies the
mailbox and harness-specific delivery. zmx continues to own session lifecycle.
Put hcom-specific wiring in the launcher integration that owns it, following
ADR-003 and the README's integrations map.

Try deriving a per-project `HCOM_DIR` and per-task `HCOM_TAG` from existing
zmux metadata. Verify that project keys distinguish unrelated checkouts with the
same name. Define same-project discovery and messaging as the default policy.
`HCOM_DIR` provides namespacing. If the policy must be enforced in jails, test
that bubblewrap exposes only the intended project's hcom state.

## Launcher sketch

Keep the current interactive launch path. The host zsh functions for
`claude` and `codex` already call `zmx-new`. The installed bare `pi` goes
straight to Pi, and the devshell shorthands `jpi`, `jcl`, and `jcx` all
call `zmx-new` before their jail launchers.

| Entry | Terminal owner | Harness invocation |
| --- | --- | --- |
| Interactive host launch from outside a session | `zmx-new` creates and attaches to the usual `<project>.<n>` | `hcom TOOL --run-here --go -- ARGS…` inside the new session |
| Interactive host launch inside a session | The existing zmx session | hcom runs there and inherits its `ZMX_SESSION` |
| One-shot, non-TTY, or explicit raw invocation | The caller | Run the harness directly |
| Explicit hcom request for a new session | The custom hcom `zmux` preset | The preset creates one `<project>.hcom-<process_id>` and runs hcom's generated runner inside it |

Keep the argv and TTY checks in one place. A candidate seam is a generic
interactive runner option on `zmx-new`. It receives the original harness
argv for classification and applies the runner once it selects the interactive
path. The hcom-specific shim belongs with the host launch integrations. It
passes harness args after hcom's `--`, reaches the executable directly, and
keeps Codex's TUI `--no-daemon` flag. Classify before adding launcher flags so
`codex exec`, print mode, and help/version keep their direct behavior. Keep
the raw executable as the explicit bypass and start with the host launchers.

Use the custom terminal preset for hcom-owned spawns. It passes hcom's runner
script directly to `zmx attach` with its stdin closed, emits the created session
name, and closes it by the hcom process ID in the name. Clear the parent's
`ZMX_SESSION` before launching hcom in this mode. A scratch probe reproduced
hcom forwarding the old value into the new session when it was only cleared
inside the adapter. This must also be handled before turning on spawning
directly from a wrapped agent.

Scratch tests with hcom 0.7.31 and a Pi stub exercised both paths. The
`--run-here` launch stayed in the sole zmx session, preserved `ZMX_SESSION`,
and gave the stub a TTY. The preset opened two sessions and `hcom kill` closed
both with process-ID matching. For further zmx probes, unset `ZMX_SESSION`,
use a short scratch `ZMX_DIR`, and give each call a hard timeout.

Before making this the default, verify that the real harnesses register and
their zmux state hooks still fire with the chosen `HCOM_DIR` layout. Keep the
jailed shorthands on their current path until the harness can run with hcom
inside its existing jail boundary and see only its project's mailbox.

## Window manager restart

A window manager restart must leave active hcom channels usable, with the same
agent identities and no need to reconnect or reattach. Both new-session paths
must create the session through the wrapped `zmx attach` on the host. Its
launcher puts zmx in a transient user systemd scope before the daemon forks.
Start hcom's PTY and the harness inside that session so their delivery endpoints
inherit the same scope. Keep `ZMX_DIR` and `HCOM_DIR` stable across the restart.
Local delivery must work with the terminal client detached.

Check the scope before enrolling an agent into this durable launch path. An
existing session keeps the scope it acquired at creation, so `ZMX_SESSION`
alone is insufficient. Require a session scope independent of the WM for
existing sessions and a successful scoped launch for new ones. The wrapper
can fall back to a bare launch when user systemd is unavailable or
`ZMX_LAUNCHER` is empty. Surface that condition before starting an agent
whose channel is expected to survive the restart. Keep the first trial local.
Any later relay or shared delivery process also needs a lifetime independent
of the WM.

Orrery is the current WM, running under River. Its River init script restarts
Orrery on exit while River stays up. EVD-007 is historical evidence for zmx
survival under Umbriel. The hcom scratch probes used the launch paths with the
scope launcher disabled.

Verify hcom in an operator-run host check with a scratch `ZMX_DIR` and
`HCOM_DIR`. Exercise both entry paths and each enabled harness. Record the
zmx, hcom PTY, harness, and any delivery-helper PIDs, start times, and cgroups
alongside their hcom identities. With the terminal clients detached, send
distinct messages from a peer outside the WM scope before, during, and after
an Orrery restart. Use `(orrery:stop)` with the River init restart loop and
verify that Orrery's PID changes while River's stays the same. Check that a
running turn continues, an idle recipient can wake, and delivery completes
without loss or duplication. Then reattach to the original sessions.

## Optional Orrery integration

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

In the trial, check discovery by project and task, message delivery to busy
and idle agents on all three harnesses, and whether delivery reaches an
already-running interactive Codex TUI. If hcom's delivery is insufficient,
evaluate [Agent Intercom](https://github.com/dataforxyz/agent-intercom-pi),
including its [Codex adapter](https://github.com/dataforxyz/agent-intercom-codex).

Try a small shared skill for when to send, when to wait, how to state uncertainty,
and when to end a conversation. Messages can cite Doctrine records and promote
durable findings there. Defer a separate graph memory system.
