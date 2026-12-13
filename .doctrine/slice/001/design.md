<!-- doctrine:section sec-overview -->
## Overview

### What changes

Today each interactive agent harness (Claude Code, Codex, Pi) runs alone in
its own zmx session. Agents in the same project cannot find or message one
another. After this slice, an interactive harness started from a host
launcher (`claude`, `codex`) or from a jail shorthand (`jcl`, `jcx`, `jpi`,
`pox`) joins an **hcom mailbox** shared by everything in its project. hcom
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
| hcom package, `hcom-env` (mailbox from the session), `hcom-run` (host shim), jail maker's hcom option | nix-config `flakes/agents/` | yes |
| `dev-envs` shorthands (`jcl`, `jcx`, `jpi`) | nix-config `flakes/dev-envs/` | yes |
| host launchers (`claude`, `codex`) | nix-config `.config/zsh/functions.zsh` | no; they name `hcom-run` as a runner |
| `pox` thin jail | nix-config `nushell/mod/pi-dev/` | yes |

nix-config is the home repository (`davidlee/nix-config`); `flakes/`,
`nushell/` and `.config/zsh/` are subtrees of it. So the change spans two
repositories: zmux and nix-config.

```mermaid
flowchart LR
  subgraph host[Host]
    fn["claude / codex<br/>(zsh functions)"] --> zn[zmx-new]
    sh["jcl / jcx / jpi<br/>(dev-envs)"] --> zn
    zn -->|"session identifier.nn<br/>labels project, id"| sess[(zmx session)]
    sess -->|"host: ZMX_NEW_RUNNER=hcom-run"| hr[hcom-run]
    sess -->|"jail shorthand:<br/>ZMX_NEW_RUNNER=hcom-env --ensure --enrol"| he[hcom-env]
    he -->|"exec, HCOM_DIR, HCOM_TAG,<br/>JAIL_HCOM_ENROL=1"| jl[jail launcher]
    hr --> he
    hr --> hc1["hcom TOOL"]
    mb[("mailbox<br/>~/.local/state/hcom/&lt;project&gt;/.hcom")]
    hc1 --> mb
  end
  subgraph jail[Jail: bwrap, shares host PID namespace]
    hc2["hcom TOOL"] --> h2[harness]
  end
  jl -->|"bwrap; HCOM_DIR bound rw,<br/>config.toml, config.env ro"| hc2
  hc2 --> mb
  hc1 --> h1[harness]
```

The diagram shows the two entry paths of the host launchers and the nix
jails converging on one mailbox per project; pox enters differently and is
covered in the Jails section. Both paths shown start in a zmx session, usually
one `zmx-new` creates. On the
host, `zmx-new` runs the harness through a runner, `hcom-run`. For a jail shorthand
the runner is `hcom-env` itself: it derives the mailbox on the host and execs
the jail launcher, which starts the jail where hcom and the harness run
together. Both derive the mailbox the same way, through
`hcom-env`, from the session's name and labels (Mailbox identity covers
sessions that predate this slice). The arrows into the mailbox are file
access: hcom keeps its state in an SQLite database under `HCOM_DIR`.

### What stays out

- A private PID namespace for hcom-enabled jails (IDE-007).
- zmux state labels from pox (IMP-011).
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
sees its own name. `--detach` with no command is a usage error.

**The launch handle.** A name alone does not identify a launch for long.
Numbers are "one above the highest in use", so once a peer session ends its
number can be taken by the next launch, a human's included. A close that
arrives later by name alone would kill that launch. `cmd` alone is not enough
either: two `--detach` calls with the same argv produce the same `cmd`. So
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
3. NAME absent: nothing to close. Exit 0.
4. NAME present with the same `pid` and `created`: `zmx kill NAME`, exit with
   its status.
5. NAME present with another `pid` or `created`: the name now belongs to
   another instance. Leave it, print one line on stderr, exit 0.

**Limit.** `zmx kill` acts on a name, so one window remains: the instance ends
and a launch that takes no lock (a human's) creates NAME between step 4's
check and its kill. That kill would hit the new session. The window lasts one
`zmx list` round trip; it is accepted and listed in Governance impact. Outside
it, a stale handle never closes another instance.

### `hcom-run`: the host shim

`hcom-run TOOL [ARGS…]` lives in nix-config beside the host launchers. It
always runs inside the session `zmx-new` created or found. In order:

1. Requires `ZMX_SESSION`. Without it there is no identity to derive, so it
   prints one line on stderr and execs `TOOL ARGS…` unchanged (the harness
   still works, outside the mailbox).
2. Runs `hcom-env --ensure` (Mailbox identity), which derives `HCOM_DIR` and
   `HCOM_TAG`, creates the directory and writes the zmux preset if absent.
   Exports both values. If `hcom-env` finds no identity, behave as in step 1.
3. Exports `HCOM_TERMINAL=zmux`.
4. (The scope check of Durability runs inside `hcom-env --ensure`.)
5. `exec hcom TOOL --run-here --go -- ARGS…`.

`--run-here` keeps hcom in the current terminal (the session) rather than
opening a new one; `--go` skips hcom's confirmation prompt. Harness flags
pass after `--` untouched, so Codex keeps `--no-daemon`.

The preset `hcom-env --ensure` writes:

```toml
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

`command claude` and `command codex` stay the raw bypass. Bare `pi` gets no
host function: Pi runs jailed (Jails).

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
| **project ID** | folded basename of the repository's main directory, found through git worktrees | `nemesis` |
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
   - project ID = `fold_dots(basename(main dir))`
   - If the git dir differs from the common dir, this is a linked worktree.
     Its **admin name** is the git dir's basename, the name under
     `<common>/worktrees/`, which git keeps unique within a repository. The
     worktree part is the admin name with a leading `<project ID>-` removed,
     then folded, unless the folded result is empty or equals another
     worktree's folded admin name; then it is the folded admin name.
   - identifier = project ID, or `<project ID>-<worktree part>`.
3. **Anything else** (not a git repository, a jj or `.project` directory, a
   bare repository, a separate git directory, git missing or failing):
   today's rule. project ID = identifier = `fold_dots(basename(project dir))`,
   with the project directory found by the existing markers. No worktree
   grouping.

Examples, for repository `repo` with worktrees `fix`, `repo-fix` and
`repo-docs`:

| Worktree admin name | Stripped, folded | Another folded admin name? | identifier |
|---|---|---|---|
| `fix` | — | — | `repo-fix` |
| `repo-fix` | `fix` | yes | `repo-repo-fix` |
| `repo-docs` | `docs` | no | `repo-docs` |

With worktrees `fix_v2` and `repo-fix.v2` instead, `repo-fix.v2` strips and
folds to `fix_v2`, which is `fix_v2`'s folded admin name. So it keeps its
whole admin name: identifiers `repo-fix_v2` and `repo-repo-fix_v2`.

Folding can merge names git keeps apart: admin names `fix.v2` and `fix_v2`
both fold to `fix_v2`. Comparing folded forms keeps stripping from adding a
collision, so identifiers are distinct within a repository **except** for
worktrees whose admin names fold to the same string. Those share an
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

`hcom-env [--ensure] [--enrol] [-- CMD…]`, in nix-config, turns a session
into a mailbox. Without `-- CMD…` it prints the two values. With it, it exports
them and execs `CMD…`, like `env`; `--enrol` also exports `JAIL_HCOM_ENROL=1`,
the one signal a jail launcher acts on (Jails). That form is a runner for
`ZMX_NEW_RUNNER`, so it runs only on `zmx-new`'s interactive path.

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
operation, so a host start and a jail start in the same project cannot both
write the preset or start against a partial file:

1. `mkdir -p` the project directory `…/hcom/<project>` (mode 0700).
2. Take an exclusive `flock` on `…/hcom/<project>/ensure.lock`.
3. `mkdir -p "$HCOM_DIR"` (mode 0700).
4. Create `$HCOM_DIR/config.env` empty if absent (a jail binds it read-only,
   so it must exist). If `$HCOM_DIR/config.toml` has no `[terminal.presets.zmux]` table: write
   its current contents (if any) plus the preset to a temporary file in
   `$HCOM_DIR`, then `mv` it over `config.toml`. The rename publishes a
   complete file in one step.
5. Release the lock, then print the two lines.

`hcom-run` and the jail shorthands' runner both use `hcom-env --ensure`, so
`config.toml` and `config.env` exist before a jail binds them read-only (DEC-018). hcom itself writes
`config.toml` only through `hcom config`, which nothing in this design calls.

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
| `$HCOM_DIR/config.toml` | `hcom-env --ensure` (preset only, when absent) | read-only inside jails (DEC-018) |
| `$HCOM_DIR/config.env` | nobody (created empty) | read-only inside jails: environment values outrank `config.toml`, so it could set `HCOM_TERMINAL` to a host command |

EVD-018 showed hcom writes nothing beside `HCOM_DIR` and nothing into a
harness's home configuration, so these are the only paths a mailbox owns.

<!-- doctrine:section sec-jails -->
## Jails

Two jail kinds run agents. The **nix jailed-agents** (`flakes/agents/jailed-agents.nix`,
reached through the `dev-envs` shorthands `jpi`, `jcl`, `jcx`) are the primary
target. **pox** (`nushell/mod/pi-dev`) is a thin bubblewrap jail for Pi and the
first thing to cut if scope must shrink. Both follow the same contract.

### The contract for an hcom-enabled jail

**When to enrol.** Only on `zmx-new`'s interactive path. The jail shorthands
set `ZMX_NEW_RUNNER='hcom-env --ensure --enrol --'`, so for an interactive
launch the launcher runs with `HCOM_DIR`, `HCOM_TAG` and `JAIL_HCOM_ENROL=1`
already exported, derived on the host (DEC-020). `jcx exec …`, print mode,
`--help` and non-terminal calls get no runner, so no signal, and keep today's
jail. The launcher enrols iff `JAIL_HCOM_ENROL=1`; it unsets that variable
before bubblewrap, so nothing the agent starts inherits it. An ambient
`HCOM_DIR` (for example from an hcom agent that runs `jcx exec`) is ignored
and not passed into a non-enrolled jail.

**Not enrolled:** the jail is exactly today's, `--unshare-pid` included.

**Enrolled:** two checks on the host, then additions to bubblewrap.

1. `HCOM_DIR` must not lie under any path the jail mounts read-write (the
   project directory, read-write workspace deps). Otherwise the jail could
   reach the mailbox's config through that alias, so print one stderr line and
   start the jail not enrolled.
2. `$HCOM_DIR/config.toml` and `$HCOM_DIR/config.env` must exist (the runner's
   `--ensure` made them).

| Addition | Why |
|---|---|
| no `--unshare-pid` (enrolled launches only) | host-side hcom checks an agent's PID; a private namespace gets it reaped (DEC-017, EVD-017) |
| `--unshare-user` kept | with its own user namespace the jail cannot read other processes' environments (EVD-020) |
| `--bind $HCOM_DIR $HCOM_DIR` | the mailbox at its host path, so host and jail name one database |
| `--ro-bind` of `config.toml` and `config.env` over it, after the line above | both are host-executed configuration; the jail must not rewrite them (DEC-018) |
| `--setenv HCOM_DIR …`, `--setenv HCOM_TAG …` | values from the runner |
| hcom in the jail's closure | the shared flakes package (DEC-019) |
| run `hcom <harness> --run-here --go -- <args>` instead of `<harness> <args>` | hcom must run where the harness runs, since its per-run hooks load in the harness process |

Everything else stays: other namespaces, the persisted home, hidden paths,
the zmx-state relay. The mailbox binds are runtime arguments, so they follow
the persisted-home bind and land on top of it: inside the jail, the host's
mailbox path shows the host's mailbox, not the persisted home's.

```mermaid
flowchart LR
  subgraph hostside[Host, inside the zmx session]
    E["runner: hcom-env --ensure --enrol"] -->|"1: HCOM_DIR, HCOM_TAG,<br/>JAIL_HCOM_ENROL=1"| L[jail launcher]
    R[zmx-state relay listener]
  end
  subgraph j[Jail: user, ipc, uts namespaces; host PID namespace]
    H["hcom harness --run-here --go"] --> A[harness]
    A -->|state hooks| C[zmx-state client]
  end
  MB[("HCOM_DIR rw<br/>config.toml ro")]
  L -->|"2: bwrap + binds + setenv"| H
  H --- MB
  C -->|socket| R
```

The runner derives the mailbox on the host (1) and the launcher starts
bubblewrap with the binds (2). Inside, hcom and the harness share the mailbox with host
agents; state still leaves through the existing relay, not through hcom.

**Peers from inside a jail are not supported.** The jail has no access to the
host zmx socket (the nix jails ship a `zmx` executable, but only the narrow
state relay reaches the host), so hcom's zmux preset (`zmx-new --detach …`)
fails there. A jailed agent can
message any agent in its project but cannot open new ones; it asks a host
agent or the human.

**Directory as hcom sees it.** Nix jails mount the project at
`/workspace/<basename>`, so hcom records that path for jailed agents. Host-side
hcom features keyed on directory, and `hcom r`/`hcom f` (resume, fork) across
the jail boundary, do not follow jailed agents; their transcripts live in the
persisted home under jail paths. Messaging is unaffected. Accepted.

### Nix jailed-agents

`makeJailedAgent` gains `hcom ? false`. When true:

- the jail's package set gains the hcom package;
- `--unshare-pid` moves from the static bubblewrap line to the runtime
  arguments, added on every launch that is not enrolled, so the fallback jail
  is unchanged;
- a runtime fragment (`add-runtime`, as the zmx-state relay does) performs
  the enrolment checks and appends the binds and `--setenv`s to
  `RUNTIME_ARGS` when `JAIL_HCOM_ENROL=1`;
- the harness starts as `hcom <tool> --run-here --go -- …` when enrolled,
  with `<tool>` from the jail's agent (`claude`, `codex`, `pi`); `--no-daemon`
  from `jcx` passes through.

`dev-envs` builds `jpi`, `jcl`, `jcx` with `hcom = true` and the runner above:
`jcl` becomes `ZMX_NEW_RUNNER='hcom-env --ensure --enrol --' zmx-new <jcl-direct>`.

**Gates before the shorthands default to hcom**, in the jail phase (the
host-action boundary gate also holds for pox, before `--with hcom` is used
against a real shared mailbox):

- the real launcher keeps `--unshare-user` (EVD-020 tested plain bwrap);
- jail.nix can move `--unshare-pid` to runtime as above;
- the host-action boundary: every file in `HCOM_DIR` that host-side hcom
  reads as configuration or acts on (beyond `config.toml` and `config.env`,
  e.g. launch requests in `hcom.db`) is listed and either made read-only or
  recorded as accepted;
- the real-jail check of Claude replies and `state` labels (EVD-018).

### pox

pox gains an opt-in exposure flag, `--with hcom`, in IDE-009's opt-in style.
The flag is itself the enrolment signal: a human typed it. With it, `pox` calls
`hcom-env --ensure` and performs the same contract in nushell: the alias check,
the three binds, the two `--setenv`s, no `--unshare-pid`, and
`hcom pi --run-here --go -- <args>` inside. pox gets hcom from the host's
`PATH` (its jail sees the host toolset read-only).

- **In a session** (`zmx-new pox --with hcom`, or `pox --with hcom` typed in a
  session's shell): Pi joins the project mailbox.
- **Standalone** (no `ZMX_SESSION`): `--with hcom` prints one stderr line and
  runs pox as today, without hcom.
- **State:** pox has no zmx-state relay, so its session gets no `state` label,
  as today (IMP-011).

### Security posture

| Exposure | Bound by | Residual |
|---|---|---|
| A jailed agent rewrites the preset to run commands on the host | `config.toml` read-only (DEC-018) | other host-acted state in `HCOM_DIR` (e.g. launch requests in `hcom.db`), to be checked in implementation |
| A jailed agent reads or writes every message in its project | inherent: the mailbox is the feature | no message filtering; agents treat messages as data (shared-skill follow-up) |
| A jailed agent sees the host's processes in `/proc` | accepted in DEC-017 | the process list and likely command lines are visible. Environments are not: with its own user namespace a jail cannot read another process's `environ`, even sharing the host PID namespace (EVD-020). So gateway keys in agents' environments stay private. Both jail kinds must keep `--unshare-user`; confirm jail.nix does in the jail phase. |

<!-- doctrine:section sec-durability -->
## Durability

Sessions survive a window-manager restart only when the wrapper created them
in their own systemd user scope (`run-*.scope` under `user@<uid>.service`),
via `ZMX_LAUNCHER`. The wrapper degrades silently when no scope is usable
(CON-002), and an existing session keeps the scope it was made with (CON-001).
An agent whose session sits in the WM's own scope loses its mailbox presence
when the WM restarts.

`hcom-env --ensure` performs DEC-016's check, so every enrolment path gets it:
`hcom-run` on the host, and the jail shorthands' runner, which runs on the
host before bubblewrap. It reads `/proc/self/cgroup`. If the path is not a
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

The operator host check (CON-003) confirms survival end to end, with a host
agent, a jailed agent and a detached peer. It follows IDE-005's full
procedure: messages before, during and after an Orrery restart, a running turn
that continues, an idle recipient that wakes, and no message lost or
duplicated (Verification).

<!-- doctrine:section sec-packaging -->
## Packaging

hcom is one flakes package, built from source and shared by the host and the
jails (DEC-019). Today it is an imperative `uv tool` install in `~/.local/bin`,
which no nix jail can see, and two hcom versions writing one database would
risk its schema.

| Artefact | Where | Built how | Used by |
|---|---|---|---|
| `hcom` | `flakes/agents/hcom.nix`, exposed as `packages.hcom` beside `dirge` and `zerostack` | `rustPlatform.buildRustPackage` from upstream `aannoo/hcom` at a pinned tag (0.7.31 to start), with `cargoHash`; wrapped with `HCOM_DISABLE_UPDATE=1` | host profile (`features/terminal.nix`, beside `zmx-state`), jail closures, pox through the host `PATH` |
| `hcom-env`, `hcom-run` | `flakes/agents/`, `writeShellApplication` | shell; `hcom` by store path; `zmx`, `zmx-new` from the caller's `PATH` | host profile, jail shorthands' runner |

`hcom-env` and `hcom-run` take `zmx` and `zmx-new` from the caller's `PATH`,
not by store path, for the zmx-state relay's reason: the session's daemon is
the host's, and zmx's socket is an unstable interface. They name `hcom` by
store path, so host and jail run the same build.

**One hcom version per live mailbox.** Every path resolves the same build:
`hcom-run` and the jails by store path, `pox` and manual `hcom` commands
through the host profile's `PATH`, which holds the same package. A running
agent keeps the executable it started with, so a version change is an
operator event:

- **First activation.** The package pins the version the uv install runs
  (0.7.31). Switch the host profile, check `command -v hcom` resolves to the
  store path, then `uv tool uninstall hcom`. One version throughout, so no
  agent needs restarting.
- **Later upgrades.** Bump the tag and hashes, then quiesce: end the agents in
  every mailbox (`hcom list` empty), switch the profile, rebuild the dev-envs,
  and start agents again. Mixed versions writing one database are not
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
| `pkgs/zmx-new/zmx-new.sh` | Split "interactive" from "in a session"; apply `ZMX_NEW_RUNNER` on the interactive path, inside or outside a session; `--detach` (lock, `cmd` proof made exact by an `env ZMX_NEW_LAUNCH=<nonce>` prefix, bounded wait, launch handle `NAME@PID-CREATED`, nothing printed on failure); `--close HANDLE` (kills NAME only while its `pid` and `created` still match); `--identity`; git-based project ID, worktree part (folded comparison) and identifier; pass `--labels "project=… id=…"` to the wrapper. |
| `pkgs/zmx-new/default.nix` | Substitute `@git@` and `@flock@` beside `@zmx@`. |
| `pkgs/zmx/wrapper.sh` | `attach_labels`: caller-given `project` and `id` win over those derived from the name (today ours win). |
| `tests/run-tests.sh`, `tests/stubs/` | New cases for the above (Verification); a `git` stub or scratch repositories for identity; the `zmx` stub learns `list` output with `cmd=`. |
| `VOCABULARY.md` | The name form stays `<prefix>.<id>` for every caller; `zmx-new`'s prefix is the identifier and its id a number; the `project` label may differ from the prefix; caller-given labels win. |
| `README.md` | Naming table and "who names sessions" for worktrees; integrations section for hcom; `zmx-new` runner, `--detach`, `--identity`. |
| `.doctrine/adr/003…` | A note: `zmx-new` gains a runner seam, `--detach` and `--identity`, all integration-agnostic. |

### nix-config

| Path | Change |
|---|---|
| `flakes/agents/hcom.nix` (new) | The hcom package (Packaging). |
| `flakes/agents/hcom-env.sh`, `hcom-run.sh` and their `.nix` (new) | The two shell tools (Launch flow, Mailbox identity, Durability). |
| `flakes/agents/flake.nix` | Expose `packages.hcom`, `packages.hcom-env`, `packages.hcom-run`; checks for them. |
| `flakes/agents/jailed-agents.nix` | `hcom ? false`: package, runtime `--unshare-pid` for non-enrolled launches, enrolment fragment (alias check, binds, `--setenv`), harness command via `hcom`. |
| `flakes/agents/jailed-agents-test.nix` | Fake-bwrap cases for enrolled and non-enrolled argv. |
| `flakes/dev-envs/flake.nix` | `jpi`, `jcl`, `jcx`: `hcom = true` and the `hcom-env --ensure --enrol --` runner, after the jail gates pass. |
| `flakes/features/terminal.nix` | Host profile gains `hcom`, `hcom-env`, `hcom-run`. |
| `.config/zsh/functions.zsh` | `claude()` and `codex()` set `ZMX_NEW_RUNNER=hcom-run` on the TUI path. |
| `nushell/mod/pi-dev/mod.nu` | `--with hcom` exposure flag. |

The run's design-target selectors record the zmux paths; nix-config paths are
outside this repository's tree and are listed here only.

<!-- doctrine:section sec-governance -->
## Governance impact and open risks

### Records and documents to revise

| Record | Change | Why |
|---|---|---|
| ADR-003 | note | `zmx-new` gains a runner seam, `--detach` and `--identity`; all name no integration |
| DEC-002, VOCABULARY | revise, scoped | The one-dot form `<prefix>.<id>` stays the rule for every caller, including names such as `zmux.tests`. Two changes: the `project` label is derived from the prefix only when the caller passes none, because the wrapper now lets a caller-given `project` and `id` win; and the prefix is no longer always the project. `identifier.nn` (identifier prefix, numeric id) is `zmx-new`'s allocation convention, not a rule for other callers (DEC-014). |
| README | revise | naming, `zmx-new` options, an hcom integration entry |
| DEC-015 | refined by DEC-020; amended | derivation moves from `hcom-run` into `hcom-env`; the preset closes through `zmx-new --close {id}` with an instance handle (`NAME@PID-CREATED`) |
| DEC-014 | amended | worktree part compared in folded form; worktrees whose admin names fold equal share an identifier |
| DEC-016 | refined here | the check runs in `hcom-env --ensure`; wording says what it establishes |
| DEC-017 | amended | consequence corrected by EVD-020 |
| IDE-005 | consumed | this slice implements it |

### Open risks

| Risk | Where it is handled |
|---|---|
| Other host-acted state in `HCOM_DIR` (e.g. launch requests in `hcom.db`) | jail gate; pox too |
| Claude replies and `state` labels in a real jail unproven (EVD-018) | jail gate |
| jail.nix may not allow `--unshare-pid` at run time | jail gate; else IDE-007's route |
| hcom upstream changes behaviour on a bump | quiesce-and-upgrade rule; probes repeat on bump |
| A human launch racing a peer open drops the human's command | accepted; same as today's human-launch race |
| A peer's name reused before hcom closes it | instance handle; `--close` checks `pid` and `created`. A lock-free launch creating NAME between check and kill (one `zmx list` round trip) is still killed: accepted |
| Worktree admin names that fold equal (`fix.v2`, `fix_v2`) share an identifier and tag | accepted; numbering keeps session names unique |
| Same-basename repositories share a mailbox | accepted in DEC-014 |
| Separate-git-dir and bare repositories get no worktree grouping | accepted fallback |
| Jailed agents' transcripts not followable from the host | accepted |
| Jailed agents cannot open peers | accepted; IDE-007 would revisit |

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
  with a human launch's `cmd` and when it reports the **same `cmd`** with a
  new `pid` and `created` (two `--detach` calls with one argv); an absent
  NAME exits 0 without `zmx kill`; a malformed handle exits 2.
- `--identity` and naming: plain repository; linked worktree with absolute
  and with relative `gitdir`; `<project>-` stripping and the collision case
  (`fix` and `repo-fix`); the folded comparison (`fix_v2` and `repo-fix.v2`
  get distinct identifiers); the accepted fold collision (`fix.v2` and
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
  `config.env` created empty; the scope warning wording.
- `jailed-agents-test.nix` (fake bwrap): enrolled argv has no `--unshare-pid`,
  keeps `--unshare-user`, binds `HCOM_DIR` then `config.toml` and `config.env`
  read-only, sets both variables, runs `hcom <tool> --run-here --go --`;
  non-enrolled argv has `--unshare-pid` and the plain harness; an ambient
  `HCOM_DIR` without the enrol signal changes nothing; `HCOM_DIR` under a
  read-write mount is refused.
- The hcom package builds; `dev-envs` evaluates.
- The jail maker's hcom option first builds as a scratch variant, selected
  by an impure environment flag, before any shorthand is wired to it (slice
  brief).

### Live checks (CON-003: by hand, recorded as evidence)

- **Jail phase gates** (Jails): `--unshare-user` in the real launcher;
  runtime `--unshare-pid`; the host-action boundary in `HCOM_DIR` (also before
  pox's `--with hcom` meets a real mailbox); Claude replies and `state` labels
  for Claude and Codex in a real jail.
- **Peer from inside a parent session**: its own `ZMX_SESSION`, registration
  in the intended mailbox with the intended tag, `state` written to its own
  session.
- **Operator host check**: the full procedure in IDE-005 ("Verify hcom in an
  operator-run host check"), with a host agent, a jailed agent and a detached
  peer. In short: scratch `ZMX_DIR` and `HCOM_DIR`; both entry paths and
  each enabled harness; record the zmx, hcom PTY and harness PIDs, start
  times and cgroups with their hcom identities; detach the terminal clients;
  send distinct messages from a peer outside the WM scope **before, during
  and after** an Orrery restart (`(orrery:stop)` with River's init loop;
  Orrery's PID changes, River's does not). It passes only if a running turn
  continues, an idle recipient wakes, and every message is delivered once,
  with none lost or duplicated; then reattach to the original sessions. One
  message delivered after the restart is not enough. Includes Codex wake
  with the real `CODEX_HOME` (inq-codex).

