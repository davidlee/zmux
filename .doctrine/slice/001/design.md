<!-- doctrine:section sec-overview -->
## Overview

### What changes

Today each interactive agent harness (Claude Code, Codex, Pi) runs alone in
its own zmx session. Agents in the same project cannot find or message one
another. After this slice, an interactive harness started from a host
launcher (`claude`, `codex`) joins an **hcom mailbox** shared by everything
in its project. Jailed agents do not join (DEC-021; see Jails). hcom
("hook-comms") is an outside tool. It registers each agent, delivers messages
through the harness's own hooks, and wakes an idle agent when a message
arrives.

One-shot, non-terminal and raw invocations (`claude -p …`, `codex exec …`,
`command claude`) behave exactly as today.

### Why it matters

Several agents often work on one project at once, each in its own session.
Coordination today goes through the human. A per-project mailbox lets agents
ask each other questions, hand work over and report progress. Because zmx
sessions outlive the window manager, it keeps working across a WM restart.

### Where the boundaries sit

Each piece lives with the tool it belongs to (ADR-003). zmux holds no daemon,
relay or roster (ADR-001), so hcom and its state stay outside zmux.

| Piece | Where | Knows hcom by name? |
|---|---|---|
| `zmx` wrapper (session lifecycle, labels, scope) | zmux | no |
| `zmx-new` (names a session, runs a command in it, optional runner prefix, `--identity`) | zmux | no |
| hcom package, `hcom-env` (mailbox from the session), `hcom-run` (host shim) | nix-config `flakes/agents/` | yes |
| host launchers (`claude`, `codex`) | nix-config `.config/zsh/functions.zsh` | no; they name `hcom-run` as a runner |

nix-config is the home repository (`davidlee/nix-config`); `flakes/`,
`nushell/` and `.config/zsh/` are subtrees of it. So the change spans two
repositories: zmux and nix-config.

```mermaid
flowchart LR
  subgraph host[Host]
    fn["claude / codex<br/>(zsh functions)"] --> zn[zmx-new]
    zn -->|"session identifier.nn<br/>labels project, id"| sess[(zmx session)]
    sess -->|"ZMX_NEW_RUNNER=hcom-run"| hr[hcom-run]
    hr --> he[hcom-env]
    hr --> hc1["hcom TOOL"]
    mb[("mailbox<br/>~/.local/state/hcom/&lt;project&gt;/.hcom")]
    hc1 --> mb
  end
  hc1 --> h1[harness]
```

A host launch starts in a zmx session, usually one `zmx-new` creates.
`zmx-new` runs the harness through a runner, `hcom-run`, which derives the
mailbox through `hcom-env` from the session's name and labels (Mailbox
identity covers sessions that predate this slice). The arrow into the mailbox
is file access: hcom keeps its state in an SQLite database under `HCOM_DIR`.

### What stays out

- Jailed agents in hcom (DEC-021; QUE-001): the nix jailed-agents and pox
  stay exactly as before this slice.
- Orrery view integration (IDE-006) and a shared messaging skill.
- Any relay or delivery process beyond hcom's local delivery.

<!-- doctrine:section sec-host-flow -->
## Launch flow on the host

### `zmx-new`: today and target

`zmx-new` (`pkgs/zmx-new/zmx-new.sh`) is a caller of the `zmx` wrapper, not
part of it (ADR-003). It holds the only classification of a harness argv:

- **One-shot**: the first argument is a word (a subcommand or a prompt), or
  any argument is `-p`, `--print`, `-v`, `--version`, `-h` or `--help`.
- **Runs directly**: already in a session (`ZMX_SESSION` set), stdin or stdout
  not a terminal, or one-shot.

This slice adds two things and keeps that classification where it is:

1. **A runner prefix** read from `ZMX_NEW_RUNNER` (DEC-015). It is an argv
   prefix, word-split on purpose like `ZMX_LAUNCHER`. It is applied only to an
   *interactive* argv, decided before the runner is added, so `codex exec`,
   `claude -p` and `--help` never see it.
2. **`--detach`**, which creates a session for a command without attaching
   and prints the session's name. hcom's terminal preset uses it to open peer
   sessions.

| Invocation | Today | Target |
|---|---|---|
| `zmx-new` (no argv), outside a session | shell in a new session | same |
| `zmx-new` (no argv), inside a session | error | same |
| interactive argv, outside a session | `zmx attach NAME argv` | `zmx attach NAME $ZMX_NEW_RUNNER argv` |
| interactive argv, inside a session | `exec argv` | `exec $ZMX_NEW_RUNNER argv` (no nested session) |
| one-shot or non-terminal argv | `exec argv` | same; the runner is not applied |
| `zmx-new --detach CMD…` | — | create NAME running `CMD…` without attaching; print NAME |

An empty or unset `ZMX_NEW_RUNNER` gives today's behaviour in every row.
`zmx-new` never names hcom.

The "inside a session" split is now three-way: no argv (error), interactive
(runner, no new session), one-shot (direct). Today's `runs_directly` merges the
last two; the target separates "is interactive" (terminal on stdin and stdout,
argv not one-shot) from "is in a session".

**`--detach`.** `zmx run` is not usable here: it dispatches a command into a
shell and records `state=working/done/failed` for it, which is a dispatcher's
contract, not an agent session's. `--detach` instead starts the ordinary
wrapped `zmx attach NAME CMD…` in the background, with stdin, stdout and
stderr detached from the caller. The session gets its labels and scope from
the wrapper like any other and has no client attached; EVD-016 observed this
shape working.

`--detach` must return only a session it created, because hcom later closes
what it returns: returning someone else's session would let hcom kill it. Two
opens can pick the same number from `zmx ls`, and an interactive `zmx-new`
cannot take part in a lock, because it execs `zmx attach` before its session
exists. When that happens, the later `zmx attach` joins the earlier session
and its command is dropped.

Proof of creation is the session's command. `zmx list` reports each session's
`cmd` as the full argv of the process that created it, and a joining client
does not change it (EVD-019). Labels cannot serve: a joining
`zmx attach --labels` overwrites them. `CMD…` alone does not identify a
launch: when another launcher creates NAME with the same argv, this launch's
background client joins that session and sees an equal `cmd`. So `--detach`
makes its argv unique. It runs

```
LAUNCH = env ZMX_NEW_LAUNCH=<nonce> CMD…
```

where the nonce is `<zmx-new's PID>-<date +%s%N>`, fixed for the call. No
other launcher produces that `cmd`, whatever argv the caller passed. The
variable is inert: nothing reads it. hcom's generated script path is unique
per launch too, but the contract does not rely on callers for this.

1. Take an exclusive lock (`flock`, substituted at build time like the
   wrapper's path) on `zmx-new.lock` in `ZMX_DIR`, else in
   `${XDG_RUNTIME_DIR:-/tmp}`. It serialises `--detach` calls with each other.
2. Choose the next number; NAME must not exist.
3. Start the background `zmx attach NAME LAUNCH` and note its PID.
4. Poll `zmx list` for NAME, for at most 5 seconds.
5. NAME appears with `cmd` equal to `LAUNCH`: release the lock, print the
   launch handle (below), exit 0.
6. NAME appears with another `cmd`: another launcher created it first. Stop
   only this launch's background client (by PID), never the session, and go
   back to step 2. At most three attempts.
7. Timeout, or attempts exhausted: stop only the background client. Then, if
   NAME exists and its `cmd` equals `LAUNCH`, it is this launch's late creation:
   kill it. Otherwise leave it. Release the lock, print nothing, and exit 1
   with one line on stderr.

No step kills a session without that proof. An interactive launch that loses
the race to a peer open is the existing human-launch race: its command is
dropped and the human lands in the peer's session, as two human launches can
do today. Its session is never closed by hcom, because `--detach` never
returns a name it did not prove.

`--detach` unsets `ZMX_SESSION` before step 3. EVD-019 shows why this is both
needed and enough: an inherited value stops `zmx attach` from creating at all,
and hcom's generated script does not export `ZMX_SESSION`, so the new session
sees its own name. `--detach` with no command is a usage error, and so is a
`CMD…` word that holds a tab or a newline: `zmx list` cannot carry it, so
creation could never be proved (exit 2, before the lock and before any `zmx`
call). A lock that cannot be opened or taken exits 1, again before any `zmx`
call.

A `cmd` match whose `pid` or `created` is not a number is not returned. The
session is this launch's own, so it is ended as in step 7.

**The launch handle.** A name alone does not identify a launch for long.
Numbers are "one above the highest in use", so once a peer session ends its
number can be taken by the next launch, a human's included. A close that
arrives later by name alone would kill that launch. `cmd` alone is not enough
either: `--close` receives only the handle, so it has no launch `cmd` to
compare, and a later launch, a human's included, may carry any `cmd`. So
`--detach` prints a handle naming one session *instance*:

```
NAME@PID-CREATED      e.g.  zmux-docs.4@124506-1797140788
```

PID and CREATED are the `pid` and `created` (Unix seconds) that `zmx list`
reported for NAME in step 5. A joining client changes neither, and any later
session under the same name has a different pair, whatever its command
(EVD-019). NAME is a label token and never holds `@`, so the handle splits at
its last `@`.

`zmx-new --close HANDLE` closes only that instance:

1. A handle that does not parse: usage error, exit 2.
2. Take the `--detach` lock, so no `--detach` can reuse NAME meanwhile.
3. NAME absent: nothing to close. Exit 0. If `zmx list` itself fails, NAME's
   state is unknown: leave it, print one line on stderr, exit 1. A lock that
   cannot be opened or taken also exits 1, before any `zmx` call.
4. NAME present with the same `pid` and `created`: `zmx kill NAME`, exit with
   its status.
5. NAME present with another `pid` or `created`: the name now belongs to
   another instance. Leave it, print one line on stderr, exit 0.

**Limit.** `zmx kill` acts on a name, so one window remains: the instance ends
and a launch that takes no lock (a human's) creates NAME between step 4's
check and its kill. That kill would hit the new session. The window lasts one
`zmx list` round trip; it is accepted and listed in Governance impact. Outside
it, a stale handle never closes another instance.

`--detach`'s step 7 has the same window between its `cmd` check and
`zmx kill`; it is accepted likewise. Two rare races leave a session behind:
one that appears after step 7's check, or whose check fails, keeps running
`CMD…` while `--detach` exits 1. The proof rule is why: nothing is killed
without it, so a missed session is left rather than a wrong one killed.

### `hcom-run`: the host shim

`hcom-run TOOL [ARGS…]` lives in nix-config beside the host launchers. It
always runs inside the session `zmx-new` created or found. In order:

1. Requires `ZMX_SESSION`. Without it there is no identity to derive, so it
   prints one line on stderr and execs `TOOL ARGS…` unchanged (the harness
   still works, outside the mailbox).
2. Runs `hcom-env --ensure` (Mailbox identity), which derives `HCOM_DIR` and
   `HCOM_TAG`, creates the directory and makes the zmux preset hcom's active
   terminal (`[terminal] active = "zmux"` in `config.toml`). Exports both
   values. If `hcom-env` finds no identity, behave as in step 1.
3. Exports no `HCOM_TERMINAL`: hcom strips it from the tools it launches, so
   `terminal.active` is the setting that counts.
4. (The scope check of Durability runs inside `hcom-env --ensure`.)
5. `exec hcom TOOL --run-here --go -- ARGS…`.

`--run-here` keeps hcom in the current terminal (the session) rather than
opening a new one; `--go` skips hcom's confirmation prompt. Harness flags
pass after `--` untouched, so Codex keeps `--no-daemon`.

The terminal setting `hcom-env --ensure` writes, when absent:

```toml
[terminal]
active = "zmux"

[terminal.presets.zmux]
binary = "zmx"
open = "zmx-new --detach bash {script}"
close = "zmx-new --close {id}"
```

hcom substitutes `{script}` with the launch script it generated. It takes
`{id}` from the first line the open command prints, here the launch handle,
and passes it back to close (hcom's own preset help, 0.7.31).

### Host launchers

The zsh functions in nix-config (`~/.config/zsh/functions.zsh`) set the runner
per call, so nothing else in the shell sees it:

```zsh
claude() { ZMX_NEW_RUNNER=hcom-run zmx-new claude "$@" }
codex() {
  case ${1-} in
    '' | -*) ZMX_NEW_RUNNER=hcom-run zmx-new codex --no-daemon "$@" ;;
    *) zmx-new codex "$@" ;;
  esac
}
```

```zsh
hcom() {
  if [[ -z ${HCOM_DIR-} && -n ${ZMX_SESSION-} ]]; then hcom-env -- hcom "$@"
  else command hcom "$@"; fi
}
```

Inside a session with no `HCOM_DIR`, a bare `hcom` goes through `hcom-env`
and uses the session's project mailbox; an explicit `HCOM_DIR` wins. Outside
a session it is plain `hcom`.

`command claude` and `command codex` stay the raw bypass. Bare `pi` gets no
host function: Pi runs jailed, and jails stay out of hcom (Jails).

### Sequence

The first exchange shows a host launch; the second, hcom opening a peer
session through the preset.

```mermaid
sequenceDiagram
  actor U as user
  participant F as claude()
  participant N as zmx-new
  participant Z as zmx wrapper
  participant R as hcom-run
  participant E as hcom-env
  participant H as hcom
  participant C as Claude Code
  U->>F: claude
  F->>N: ZMX_NEW_RUNNER=hcom-run, argv claude
  N->>N: interactive, not in a session
  N->>Z: attach identifier.nn hcom-run claude
  Z->>R: in session (ZMX_SESSION set, labels, scope)
  R->>E: hcom-env --ensure (name + labels)
  E-->>R: HCOM_DIR, HCOM_TAG (dir, preset, scope check)
  R->>H: exec hcom claude --run-here --go --
  H->>C: PTY, per-run hooks
  Note over H,C: later, an agent asks hcom for a peer
  H->>N: preset open: zmx-new --detach bash script
  N->>N: lock, choose identifier.mm, unset ZMX_SESSION
  N->>Z: attach identifier.mm env ZMX_NEW_LAUNCH=nonce bash script (background)
  N->>N: wait until it exists with exactly that cmd (5 s max), unlock
  N-->>H: prints identifier.mm@pid-created (becomes id)
```

In the peer session the script hcom wrote runs the new agent with
`HCOM_DIR` exported in the script itself (EVD-019); it does not pass through
`hcom-run` again. Verification includes an end-to-end peer launched from
inside a parent session: its own `ZMX_SESSION`, registration in the intended
mailbox, and state written to its own session.

<!-- doctrine:section sec-mailbox -->
## Mailbox identity

### Names and labels (DEC-014)

Three facts identify where an agent belongs:

| Term | Meaning | Example (repo `nemesis`, worktree dir `nemesis-ide-013`) |
|---|---|---|
| **project ID** | sanitised basename of the repository's main directory, found through git worktrees | `nemesis` |
| **identifier** | project ID, plus `-<worktree>` for a linked worktree | `nemesis-ide-013` |
| **session name** | `<identifier>.<nn>` | `nemesis-ide-013.2` |

The session's labels are `project=<project ID>` and `id=<nn>`. The name
carries the worktree; the `project` label groups every worktree of a repo.

**Deriving them (owned by `zmx-new`).** `zmx-new` asks git, whose path is
substituted at build time like the wrapper's:

1. `git rev-parse --path-format=absolute --git-common-dir` and `--git-dir`,
   from the working directory.
2. **Supported layout:** git answers and the common dir's basename is `.git`
   (an ordinary repository, its linked worktrees recorded with absolute or
   relative `gitdir`). The main directory is the common dir's parent.
   - project ID = `name_part(basename(main dir))`
   - If the git dir differs from the common dir, this is a linked worktree.
     Its **admin name** is the git dir's basename, the name under
     `<common>/worktrees/`, which git keeps unique within a repository. The
     worktree part is the admin name with a leading `<project ID>-` removed,
     then sanitised, unless the sanitised result is empty or equals another
     worktree's sanitised admin name; then it is the sanitised admin name.
   - identifier = project ID, or `<project ID>-<worktree part>`.
3. **Anything else** (not a git repository, a jj or `.project` directory, a
   bare repository, a separate git directory, git missing or failing):
   today's rule. project ID = identifier = `name_part(basename(project dir))`,
   with the project directory found by the existing markers. No worktree
   grouping. `$HOME` is never a project, even when it is a repository: git's
   answer for it is dropped, and the marker search stops there.

Examples, for repository `repo` with worktrees `fix`, `repo-fix` and
`repo-docs`:

| Worktree admin name | Stripped, sanitised | Another sanitised admin name? | identifier |
|---|---|---|---|
| `fix` | — | — | `repo-fix` |
| `repo-fix` | `fix` | yes | `repo-repo-fix` |
| `repo-docs` | `docs` | no | `repo-docs` |

With worktrees `fix_v2` and `repo-fix.v2` instead, `repo-fix.v2` strips and
sanitises to `fix_v2`, which is `fix_v2`'s sanitised admin name. So it keeps its
whole admin name: identifiers `repo-fix_v2` and `repo-repo-fix_v2`.

Sanitising can merge names git keeps apart: admin names `fix.v2` and `fix_v2`
both become `fix_v2`. Comparing sanitised forms keeps stripping from adding a
collision, so identifiers are distinct within a repository **except** for
worktrees whose admin names sanitise to the same string. Those share an
identifier: the same `@<identifier>-` tag reaches both, and their sessions
share one number sequence, so names stay unique. Nothing else depends on the
identifier being distinct, and git cannot be asked to avoid the case, so it is
accepted rather than worked around (Governance impact).

Admin names are assigned when a worktree is added, so removing one
worktree can change another's identifier for sessions started later; existing
sessions keep their names.

`zmx-new` names the session `<identifier>.<next nn>` and passes
`--labels "project=<project ID> id=<nn>"` to the wrapper, which keeps
caller-given `project` and `id` and derives them from the name only when none
are given (a wrapper contract change; see Governance impact). Numbering
counts per identifier, as today it counts per name prefix.

`zmx-new --identity` prints the two derived values for the working directory,
one per line (`project=<project ID>`, `identifier=<identifier>`), and exits.
It is the one implementation of this rule that other tools call.

### `hcom-env`

`hcom-env [--ensure] [-- CMD…]`, in nix-config, turns a session
into a mailbox. Without `-- CMD…` it prints the two values. With it, it exports
them and execs `CMD…`, like `env`.

**Input.** `ZMX_SESSION`, and the session's labels from `zmx get`.

**Rule.**

1. No `ZMX_SESSION`: no identity. Exit 1 with one stderr line; the caller
   runs the harness without hcom.
2. The directory's identity: run `zmx-new --identity` in the current
   directory, giving a project ID and an identifier.
3. project = the session's `project` label if it has one, else the
   directory's project ID. Labels are the truth for grouping (VOCABULARY), so
   a caller-given project, such as an orchestrator's, is honoured.
4. identifier = the session name up to its dot if the name is dotted, else
   the directory's identifier. An undotted, unlabelled session therefore
   takes both values from the directory and still joins its mailbox.
5. Mismatch: if the label's project differs from the directory's project ID,
   print one stderr line naming both and the mailbox chosen (the label's),
   then continue. This is reported as a mismatch, not as a cause: it can come
   from a session created before this slice in a linked worktree, a
   deliberate caller label, or a `cd` before launch.

**Output.** Two lines on stdout, `KEY=VALUE`, values unquoted:

```
HCOM_DIR=/home/u/.local/state/hcom/nemesis/.hcom
HCOM_TAG=nemesis-ide-013
```

`HCOM_DIR` is `${XDG_STATE_HOME:-$HOME/.local/state}/hcom/<project>/.hcom`.
`HCOM_TAG` is the identifier. Project and identifier are label tokens
(`[a-zA-Z0-9._-]`); a `HOME` or `XDG_STATE_HOME` containing a newline is
refused. Callers read the lines with `IFS== read`, never `eval`.

**`--ensure`.** After deriving, make the mailbox ready, as one serialised
operation, so two starts in the same project cannot both
write the preset or start against a partial file:

1. `mkdir -p` the project directory `…/hcom/<project>` (mode 0700).
2. Take an exclusive `flock` on `…/hcom/<project>/ensure.lock`.
3. `mkdir -p "$HCOM_DIR"` (mode 0700).
4. If `$HCOM_DIR/config.toml` lacks `terminal.active` or the
   `[terminal.presets.zmux]` table: write its current contents (if any) plus
   what is missing to a temporary file in `$HCOM_DIR`, then `mv` it over
   `config.toml`. A `terminal.active` already set stands. The rename
   publishes a complete file in one step.
5. Release the lock, then print the two lines.

`hcom-run` uses `hcom-env --ensure`. hcom itself writes `config.toml` only
through `hcom config`, which nothing in this design calls.

### Addressing

hcom prefixes an agent's name with its tag: `HCOM_TAG=nemesis-ide-013` gives
names like `nemesis-ide-013-fira`.

- `@nemesis-ide-013-` reaches every agent in that worktree.
- A broadcast reaches the whole project, because the project has one mailbox.
- Projects never see each other. Two unrelated repositories with the same
  basename share a mailbox; DEC-014 accepts this.

### Ownership of the mailbox directory

| Path | Written by | Notes |
|---|---|---|
| `$HCOM_DIR/` | hcom (database, logs, `.tmp`) | created by `hcom-env --ensure` |
| `$HCOM_DIR/config.toml` | `hcom-env --ensure` (preset and `terminal.active`, when absent) | |

EVD-018 showed hcom writes nothing beside `HCOM_DIR` and nothing into a
harness's home configuration, so these are the only paths a mailbox owns.

<!-- doctrine:section sec-jails -->
## Jails

Jails are unchanged by this slice (DEC-021). The nix jailed-agents
(`flakes/agents/jailed-agents.nix`, reached through the `dev-envs`
shorthands `jpi`, `jcl`, `jcx`) and pox (`nushell/mod/pi-dev`) keep today's
bubblewrap jail, `--unshare-pid` included. They get no hcom in their closure,
no `HCOM_DIR` bind and no enrolment. A jailed agent cannot message other
agents.

Why: the design that came before (DEC-017, DEC-018, DEC-020, now superseded)
bound `HCOM_DIR` into the jail with `config.toml` and `config.env` read-only.
Its host-action boundary gate failed (`trust-review-phase-06.md`).
Host-side hcom acts on much more of `HCOM_DIR` than those two files: the
`env` passthrough, `integrations/`, `.tmp/launch` scripts and launch fields in
`hcom.db`. A host-side atomic rename also detaches the read-only bind. hcom's
relay is no safer: it carries launch and configuration commands with no
receiver allow-list. hcom trusts every agent, and jails exist because agents
are not fully trusted. How jailed agents should message is open research
(QUE-001, IDE-008).

### Security posture

| Exposure | Bound by | Residual |
|---|---|---|
| An agent reads or writes every message in its project | inherent: the mailbox is the feature | no message filtering; agents treat messages as data (shared-skill follow-up) |
| hcom's PTY inject server (127.0.0.1, no authentication) lets any local process type into a host hcom agent, including a jail that shares the host network namespace | not bound by this slice | RSK-001, accepted by the user 2026-12-14; mitigation IMP-013, CHR-004 |

<!-- doctrine:section sec-durability -->
## Durability

Sessions survive a window-manager restart only when the wrapper created them
in their own systemd user scope (`run-*.scope` under `user@<uid>.service`),
via `ZMX_LAUNCHER`. The wrapper degrades silently when no scope is usable
(CON-002), and an existing session keeps the scope it was made with (CON-001).
An agent whose session sits in the WM's own scope loses its mailbox presence
when the WM restarts.

`hcom-env --ensure` performs DEC-016's check, so `hcom-run` gets it. It reads `/proc/self/cgroup`. If the path is not a
transient `run-*.scope` under `user@<uid>.service`, it prints one line on
stderr saying it could not confirm a WM-independent scope for the session, so
its hcom channel may not survive a WM restart, and that a custom
`ZMX_LAUNCHER` can cause this. Then it continues. It never refuses: failing to
attach is worse than failing to be durable (CON-002). This refines DEC-016's
location from `hcom-run` to the shared `hcom-env`.

**Detached peers are the exception.** A peer that hcom opens through the zmux
preset runs hcom's generated script, not `hcom-env`, so it gets no check. Its
session is still created by the wrapper's `zmx attach` through
`zmx-new --detach`, with `ZMX_LAUNCHER` inherited from the opening agent, so it
should land in its own scope like any other. Verification covers it
explicitly.

```
hcom-env: could not confirm a WM-independent scope for session nemesis.3; its hcom channel may not survive a WM restart (a custom ZMX_LAUNCHER can cause this)
```

The operator host check (CON-003) confirms survival end to end, with host
agents and a detached peer. It follows IDE-005's full
procedure: messages before, during and after an Orrery restart, a running turn
that continues, an idle recipient that wakes, and no message lost or
duplicated (Verification).

<!-- doctrine:section sec-packaging -->
## Packaging

hcom is one flakes package, built from source (DEC-019; since DEC-021 the
host is its only user). Today it is an imperative `uv tool` install in
`~/.local/bin`, and two hcom versions writing one database would risk its
schema.

| Artefact | Where | Built how | Used by |
|---|---|---|---|
| `hcom` | `flakes/agents/hcom.nix`, exposed as `packages.hcom` beside `dirge` and `zerostack` | `rustPlatform.buildRustPackage` from upstream `aannoo/hcom` at a pinned tag (0.7.31 to start), with `cargoHash`; wrapped with `HCOM_DISABLE_UPDATE=1` | host profile (`features/terminal.nix`, beside `zmx-state`) |
| `hcom-env`, `hcom-run` | `flakes/agents/`, `writeShellApplication` | shell; `hcom` by store path; `zmx`, `zmx-new` from the caller's `PATH` | host profile |

`hcom-env` and `hcom-run` take `zmx` and `zmx-new` from the caller's `PATH`,
not by store path, for the zmx-state relay's reason: the session's daemon is
the host's, and zmx's socket is an unstable interface. They name `hcom` by
store path, so every launch runs the profile's build.

**One hcom version per live mailbox.** Every path resolves the same build:
`hcom-run` by store path, manual `hcom` commands through the host profile's
`PATH`, which holds the same package. A running
agent keeps the executable it started with, so a version change is an
operator event:

- **First activation.** The package pins the version the uv install runs
  (0.7.31). Switch the host profile, check `command -v hcom` resolves to the
  store path, then `uv tool uninstall hcom`. One version throughout, so no
  agent needs restarting.
- **Later upgrades.** Bump the tag and hashes, then quiesce: end the agents in
  every mailbox (`hcom list` empty), switch the profile, and start agents
  again. Mixed versions writing one database are not
  supported, because hcom's schema migration behaviour is unverified.
  `HCOM_DISABLE_UPDATE=1` stops hcom changing itself in between.

**Fallback.** If the source build does not go through without a debugging
loop, the user takes it over. The alternative is packaging the published
manylinux wheel's binary with `autoPatchelfHook`, pinned by hash. The rest of
the design does not change: callers see one `hcom` either way.

<!-- doctrine:section sec-code-impact -->
## Code impact

Two repositories: zmux and nix-config (the home repository, which holds
`flakes/`, `nushell/` and `.config/zsh/`).

### zmux

| Path | Change |
|---|---|
| `pkgs/zmx-new/zmx-new.sh` | Split "interactive" from "in a session"; apply `ZMX_NEW_RUNNER` on the interactive path, inside or outside a session; `--detach` (lock, `cmd` proof made exact by an `env ZMX_NEW_LAUNCH=<nonce>` prefix, bounded wait, launch handle `NAME@PID-CREATED`, nothing printed on failure); `--close HANDLE` (kills NAME only while its `pid` and `created` still match); `--identity`; git-based project ID, worktree part (sanitised comparison) and identifier; pass `--labels "project=… id=…"` to the wrapper. |
| `pkgs/zmx-new/default.nix` | Substitute `@git@` and `@flock@` beside `@zmx@`. |
| `pkgs/zmx/wrapper.sh` | `attach_labels`: caller-given `project` and `id` win over those derived from the name (today ours win). |
| `tests/run-tests.sh`, `tests/stubs/` | New cases for the above (Verification); a `git` stub or scratch repositories for identity; the `zmx` stub learns `list` output with `cmd=`. |
| `VOCABULARY.md` | The name form stays `<prefix>.<id>` for every caller; `zmx-new`'s prefix is the identifier and its id a number; the `project` label may differ from the prefix; caller-given labels win. |
| `flake.nix` | Test inputs: `git` (the launcher's tests build repositories and worktrees) and `util-linux` (`flock`, for the `--detach`/`--close` lock). |
| `README.md` | Naming table and "who names sessions" for worktrees; integrations section for hcom; `zmx-new` runner, `--detach`, `--identity`. |
| `.doctrine/adr/003…` | A note: `zmx-new` gains a runner seam, `--detach` and `--identity`, all integration-agnostic. |

### nix-config

| Path | Change |
|---|---|
| `flakes/agents/hcom.nix` (new) | The hcom package (Packaging). |
| `flakes/agents/hcom-env.sh`, `hcom-run.sh` and their `.nix` (new) | The two shell tools (Launch flow, Mailbox identity, Durability). |
| `flakes/agents/flake.nix` | Expose `packages.hcom`, `packages.hcom-env`, `packages.hcom-run`; checks for them. |
| `flakes/features/terminal.nix` | Host profile gains `hcom`, `hcom-env`, `hcom-run`. |
| `flakes/overlays/agents-host.nix`, `flakes/hosts.nix` | Host-only overlay: `hcom`, `hcom-env`, `hcom-run` from the agents flake, applied after llm-agents' overlay so its `hcom` is replaced. `hosts.nix` adds it to the home module's overlays. |
| `flakes/agents/hcom-tools-test.nix`, `hcom-env.test.sh`, `hcom-run.test.sh` | Flake checks that run the two tools' behaviour tests against a fake `hcom`. |
| `.config/zsh/functions.zsh` | `claude()` and `codex()` set `ZMX_NEW_RUNNER=hcom-run` on the TUI path; `hcom()` routes a bare `hcom` through `hcom-env` inside a session. |

The run's design-target selectors record the zmux paths; nix-config paths are
outside this repository's tree and are listed here only. Jails
(`flakes/agents/jailed-agents.nix`, `flakes/dev-envs/`, `nushell/mod/pi-dev/`)
do not change (DEC-021).

<!-- doctrine:section sec-governance -->
## Governance impact and open risks

### Records and documents to revise

| Record | Change | Why |
|---|---|---|
| ADR-003 | note | `zmx-new` gains a runner seam, `--detach` and `--identity`; all name no integration |
| DEC-002, VOCABULARY | revise, scoped | The one-dot form `<prefix>.<id>` stays the rule for every caller, including names such as `zmux.tests`. Two changes: the `project` label is derived from the prefix only when the caller passes none, because the wrapper now lets a caller-given `project` and `id` win; and the prefix is no longer always the project. `identifier.nn` (identifier prefix, numeric id) is `zmx-new`'s allocation convention, not a rule for other callers (DEC-014). |
| README | revise | naming, `zmx-new` options, an hcom integration entry |
| DEC-015 | refined by DEC-020 (since superseded); amended | derivation moves from `hcom-run` into `hcom-env`; the preset closes through `zmx-new --close {id}` with an instance handle (`NAME@PID-CREATED`) |
| DEC-014 | amended | worktree part compared in sanitised form; worktrees whose admin names sanitise equal share an identifier |
| DEC-016 | refined here | the check runs in `hcom-env --ensure`; wording says what it establishes |
| DEC-017, DEC-018, DEC-020 | superseded by DEC-021 | jailed agents do not join hcom (Jails) |
| DEC-019 | revise at reconcile | "shared by host and jails" now means host only (DEC-021) |
| IDE-005 | consumed | this slice implements it |

### Open risks

| Risk | Where it is handled |
|---|---|
| hcom's unauthenticated inject port reachable from network-on jails | RSK-001, accepted by the user 2026-12-14; mitigation IMP-013, CHR-004 |
| hcom upstream changes behaviour on a bump | quiesce-and-upgrade rule; probes repeat on bump |
| A human launch racing a peer open drops the human's command | accepted; same as today's human-launch race |
| A peer's name reused before hcom closes it | instance handle; `--close` checks `pid` and `created`. A lock-free launch creating NAME between check and kill (one `zmx list` round trip) is still killed: accepted |
| Worktree admin names that sanitise equal (`fix.v2`, `fix_v2`) share an identifier and tag | accepted; numbering keeps session names unique |
| Same-basename repositories share a mailbox | accepted in DEC-014 |
| Separate-git-dir and bare repositories get no worktree grouping | accepted fallback |
| Jailed agents cannot message other agents | accepted (DEC-021); QUE-001 |

<!-- doctrine:section sec-verification -->
## Verification

### zmux: argv tests (`tests/run-tests.sh`, stubs)

Behaviour, asserted on the argv the stubs receive:

- `zmx-new` with `ZMX_NEW_RUNNER` set: interactive outside a session gives
  `zmx attach NAME <runner> argv`; interactive inside a session execs
  `<runner> argv`; one-shot (`codex exec`, `claude -p`, `--help`) and
  non-terminal argv exec the argv with no runner; unset runner keeps every
  existing case green.
- `--detach`: prints `NAME@PID-CREATED` for the created session and exits 0;
  prints nothing and exits 1 when the session never appears; when the stub
  reports NAME with another `cmd`, stops only its own client and moves to the
  next number, including when that `cmd` is the caller's same `CMD…` without
  this call's `ZMX_NEW_LAUNCH` nonce (a same-argv launcher created NAME first);
  the attach argv is `env ZMX_NEW_LAUNCH=<nonce> CMD…`; never calls `zmx kill` on a session whose `cmd` is not its
  own; unsets `ZMX_SESSION` for the attach.
- `--close`: kills NAME when its `pid` and `created` match; **name reuse**
  leaves the new instance alone and exits 0, both when the stub reports NAME
  with a human launch's `cmd` and when it reports the same `cmd` with a new
  `pid` or a new `created` (the handle alone decides); an absent
  NAME exits 0 without `zmx kill`; a malformed handle exits 2.
- `--identity` and naming: plain repository; linked worktree with absolute
  and with relative `gitdir`; `<project>-` stripping and the collision case
  (`fix` and `repo-fix`); the sanitised comparison (`fix_v2` and `repo-fix.v2`
  get distinct identifiers); the accepted sanitising collision (`fix.v2` and
  `fix_v2` share `repo-fix_v2`, and their sessions take consecutive numbers);
  separate git dir and bare repository fall back;
  non-git, `.jj` and `.project` directories keep today's rule.
- Wrapper: caller-given `project`/`id` win; derived labels when none given.
- The harness-hook suite (`node --test` over `tests/*.test.ts`, run by
  `just test`) stays green.
- `just lint` clean.

### nix-config

- `hcom-env` (shell tests): label precedence; unlabelled and undotted
  sessions take the directory's values; mismatch prints one line; no
  `ZMX_SESSION` exits 1; output lines parse with `IFS== read`; two concurrent
  `--ensure` calls leave one complete `config.toml` with one zmux table;
  the scope warning wording.
- The hcom package builds; `dev-envs` evaluates, and its shorthands'
  derivations are unchanged by the slice (DEC-021: jails unchanged).

### Live checks (CON-003: by hand, recorded as evidence)

- **Peer from inside a parent session**: its own `ZMX_SESSION`, registration
  in the intended mailbox with the intended tag, `state` written to its own
  session.
- **Operator host check**: the full procedure in IDE-005 ("Verify hcom in an
  operator-run host check"), with host agents (Claude Code and Codex) and a
  detached peer. In short: scratch `ZMX_DIR` and `HCOM_DIR`; each enabled
  harness from the host launchers; record the zmx, hcom PTY and harness PIDs, start
  times and cgroups with their hcom identities; detach the terminal clients;
  send distinct messages from a peer outside the WM scope **before, during
  and after** an Orrery restart (`(orrery:stop)` with River's init loop;
  Orrery's PID changes, River's does not). It passes only if a running turn
  continues, an idle recipient wakes, and every message is delivered once,
  with none lost or duplicated; then reattach to the original sessions. One
  message delivered after the restart is not enough. Includes Codex wake
  with the real `CODEX_HOME` (inq-codex).

