# zmux

A [zmx] with opinions:
- sessions survive a window manager restart
- conventions & automation for naming, creation
- coding harness integration (pi, Claude Code, Codex)
- picker, shell & emacs integration
- Nix-first
- systemd scopes for persistence without a daemon
- don't need a multiplexer, have emacs and a tiling wm.

kind of an ultra-minimalist, unix-centric diy herdr.

warning: don't expect it to work for you out of the box. Not to be confused with other "real" projects called `zmux` like [these](https://github.com/smithersai/zmux) [ones](https://docs.rs/zmux/latest/zmux/).

---

## the parts

### zmx

[neurosnap/zmx](https://zmx.sh/) - the platonic ideal of a terminal multiplexer,
perfected by removing everything except session persistence.

### the wrapper

A shell wrapper installed by Nix overlay **as `zmx`**. Every caller inherits
its conventions: a `<project>.<id>` name becomes `project` and
`id` labels when the wrapper creates the session, the session is born in its
own systemd scope, and `zmx run` brackets its dispatch with
`state=working` then `state=done|failed`. Every other verb and alias
is the real zmx byte for byte.

### the picker

[zp](https://github.com/EarthmanMuons/zmx-picker), an [fzf](https://github.com/junegunn/fzf) picker for zmx.

### the launcher

`zmx-new` runs a command in a new `<identifier>.<nn>` session, so `claude`, `codex` and
the devshell shorthands land in one without being asked. [`zx`](#integrations) is a
thin wrapper over it, which resembles zp.

### the notifications

left to the harnesses themselves; todo, maybe, extra notifications for `blocked` sessions.

### the tiling

Orrery on River arranges the terminal windows. zmx keeps the sessions alive
when their terminal windows go away.

### emacs

[emacs-config](https://github.com/davidlee/emacs-config/blob/main/apps/dl-zmx.el)
wraps [ghostel](https://github.com/dakra/ghostel) and offers some conveniences
for the other tiling window manager.

## opinions

- **Do less**. Remove everything inessential. Do what it does do well.
- **Works for me**. In aid of the above, embeds some assumptions about my own setup.

## design principles

- **A session is named `<prefix>.<id>`**, the prefix being the project unless the
  caller labels it otherwise (`zmx-new` puts the worktree there). The dot is what zmx's own examples
  use, and what its prefix matching suits: `zmx kill 'zmux.*'`.
- **The name is convenience; labels are truth.** The wrapper reads the name once,
  at creation. After that, group by the labels and never parse the name again.
- **Ungrouped and honest beats grouped and wrong.** A session outside the
  convention gets no labels and is shown ungrouped. Nothing guesses its project,
  and the wrapper never relabels an existing session.
- **Refuse, don't rewrite.** The caller's name reaches zmx unchanged. A name with
  an empty part is refused, not repaired.
- **Conform without knowing.** Callers supply a name and nothing else. Labels,
  scope and state are the wrapper's.
- **`state` is intent, not fact.** It is what a dispatcher claimed. zmx's own
  `ended` and `exit_code` are the fact. Show both, and believe neither alone.
- **One fact, one home.** Never repeat `state` in the name, and never re-derive
  `project` from the name once the label exists.
- **Nothing watches.** Labels are written by whoever knows, at the moment they
  know. A stale label costs nothing.
- **Attaching beats durability.** With no usable scope the session still starts,
  as bare zmx.

---

## naming

This section is the summary. The contract is [`VOCABULARY.md`](VOCABULARY.md).

```
zmux-fix.2            the name, passed to zmx unchanged
───┬──── ┬
   │     └── id=2           tells sessions in a project apart
   └─────── project=zmux    the repo's project ID; the worktree is in the name
```

A name holds one dot, and it is the separator. `project` is the unit of grouping. `id` is
either a number (`zmux.1`, the next one up) or a word saying what the session is
for (`zmux.tests`). Use `id` for a purpose known at creation. A session can't be renamed,
so a purpose that emerges later goes in a `role` label: `zmx set zmux.1 role=test-runner`.

Three words say where a session belongs:

| term | meaning | example |
| ---- | ------- | ------- |
| project | the repository, by its directory name with dots folded to `_`: one project, however many worktrees it has | `zmux` |
| identifier | the project, plus `-<worktree>` in a linked worktree | `zmux-fix` |
| name | `<identifier>.<nn>`, `nn` one above the highest in use for that identifier | `zmux-fix.2` |

A part is sanitised the way the wrapper sanitises a name's parts, so the name and its
`project` label always agree: dots to `_`, and every other character outside
`[a-zA-Z0-9_-]` to `-`. A repository named `c++` is `c--`.

The name carries the worktree; the `project` label does not, so every worktree of a repo
groups as one project. `zmx-new` asks git, so a linked worktree is found by git's own
record and not by its path. A worktree's name loses the repository's prefix unless that
would repeat another worktree's: in `repo`, worktrees `fix` and `repo-fix` are `repo-fix`
and `repo-repo-fix`. Outside git, and in a bare or separate git dir, the nearest
directory holding `.git`, `.jj` or `.project`, or the working directory itself, names the
project and the identifier is the project.

Where the shared project registry declares the working directory, the project is the
name declared there, in git or outside it; the worktree is still named as above.
`zmx-new` asks `orrery-project-for --field name DIRECTORY` when that program is on PATH.
`ZMX_PROJECT_FOR` names another program that takes the same arguments, and empty asks
nothing. The registry is optional: a program that is missing or fails, or a name a label
cannot hold as it stands, leaves the rules above in charge, without a message. Asking
takes about 0.3 s of each launch. A session keeps the labels it was created with.

`zmx-new --identity` prints the two values for the working directory, one per line
(`project=zmux`, `identifier=zmux-fix`), and exits. Other tools call it rather than
deriving them again.

What the wrapper does with a name when it creates a session:

| name | outcome |
| ---- | ------- |
| `zmux.tests` | `project=zmux id=tests` |
| `my_repo.1` | `project=my_repo id=1` |
| `zmux` | no labels: ungrouped, still scoped |
| `a b.c d` | `project=a-b id=c-d`: unsafe characters become `-` in the labels only |
| `Zmux.Tests` | `project=Zmux id=Tests`: case is kept |
| `my.repo.1` | refused, exit 2: more than one dot |
| `.hidden`, `p.`, `.` | refused, exit 2: a part is empty |
| `zmux-fix.2`, given `--labels 'project=zmux id=2'` | `project=zmux id=2`: a caller's `project` or `id` wins, and only the missing ones are derived |

A project name that contains a dot has to be folded to `_` by the caller, before
the name is composed. An existing session with a refused name, such as one made
with `ZMX_RAW=1`, can still be reached, and stays unlabelled.

### who names sessions

| caller | name today | labels today | intended |
| ------ | ---------- | ------------ | -------- |
| zp, a repo row | `<repo>.<n>`: dots folded to `_`, `n` one above the highest in use | wrapper | no change. Repo rows need `ZP_ROOT` or path arguments, and the intended setup has neither, so this path is normally unused |
| zp, a typed name | the query as typed | wrapper, if dotted | no change. Type `zmux.tests`, not `tests` |
| `zmx-new` | `<identifier>.<nn>`: the repository found through git, plus `-<worktree>` for a linked one; otherwise the nearest directory holding `.git`, `.jj` or `.project`, or the working directory itself, dots folded to `_`. The project is the shared registry's name where it declares one. `nn` counts per identifier | wrapper, given `project=<project ID> id=<nn>` | `--identity` prints both for other tools |
| `zx` | as `zmx-new`, for a project picked from zoxide | wrapper | no change. This is the normal way to start a session |
| Emacs, a new terminal | `<project>.<n>`, as zp's. Outside a project, the directory's name stands in for `project` | wrapper | no change |
| Emacs, `my/zmx-project` | `<project>.<id>`, with an id you type | wrapper | no change |
| pi-zmx, default | the pi session name: lowercased, whitespace to `-`, anything else outside `[\w-]` stripped | none: it can't hold a dot | nothing planned |
| pi-zmx, `session` parameter | as given, such as `zmux.tests` | wrapper | nothing planned. Agents should pass one |
| `zmx attach` by hand | as given | wrapper, if dotted | no change |

## status

v0.1.4: the wrapper, its argv tests, the overlay, the zp and zmx-new packages, the harness
state plugins and `zmx-state`. See the [changelog](CHANGELOG.md). On an x86_64-linux host, sessions
from zp, Emacs and pi have survived an `emacs.service` restart and a WM restart, and
reattached. On aarch64-darwin the packages build, `nix flake check` passes, and the wrapper
falls back to bare zmx: sessions attach, reattach and get labels, with no scope (CHR-001).
Not yet checked: aarch64-linux, and the Codex hook under a real Codex on macOS.

## install

**Overlay — the intended route.** Everything that calls `zmx` conforms without
knowing:

```nix
{
  inputs.zmux.url = "github:davidlee/zmux";

  nixpkgs.overlays = [inputs.zmux.overlays.default];
  # then, wherever zmx is needed: pkgs.zmx, and pkgs.zp for the picker
}
```

The overlay maps `zmx` to the wrapper and keeps the binary it shadows as
`zmx-unwrapped`:

- `${pkgs.zmx}/bin/zmx` — the wrapper, what callers get
- `${pkgs.zmx-unwrapped}/bin/zmx` — the same zmx nixpkgs ships, unforked,
  upgradeable on its own schedule

**Explicit — no shadowing.** Take the package without the overlay and call it
by path or under another name:

```sh
nix run github:davidlee/zmux -- attach p.i nu
```

Sessions created this way get their labels and their scope; sessions created by
any other `zmx` stay ungrouped, and are displayed ungrouped.

### escape hatches

| what | how |
| ---- | --- |
| one invocation, no rewrites | `ZMX_RAW=1 zmx ...` |
| no scope, ever | `ZMX_LAUNCHER=""` (empty disables; unset means "a scope if one is possible") |
| another supervisor | `ZMX_LAUNCHER="sometool --flag"` (an argv prefix, word-split) |
| the binary, untouched | `${pkgs.zmx-unwrapped}/bin/zmx` |

`ZMX_SESSION_PREFIX` is out of scope: it is applied after the wrapper has
derived labels from the name, so a prefixed session's label and display name
would disagree. Don't set it.

## what only works on a host

The wrapper needs a usable user systemd for durability, and nothing else here
needs one. Where `systemd-run` is absent or cannot reach a user manager, as in a
dev jail, it degrades to bare zmx rather than failing to attach: durability is
never a precondition for attaching.

Durability itself is a manual check, not a test: attach, close the terminal,
reattach (`zmx attach p.i`); restart the window manager or `emacs.service` and
reattach again. A session that survives both is holding its own scope. The argv
and behaviour tests need no host, so `nix flake check` runs them. There is no CI.

## integrations

zmux holds the wrapper, the launcher, the zp package and the pi, Claude Code and Codex state hooks. Everything else that
touches it lives with the tool it belongs to, in the operator's config repos:
[nix-config] (`~/flakes` is its `flakes/` directory) and [emacs-config].

| integration | where it lives |
| ----------- | -------------- |
| the zmux input | [`flakes/flake.nix`][nix-flake] |
| the overlay, applied | [`flakes/hosts.nix`][nix-hosts] |
| zp, installed | [`flakes/features/terminal.nix`][nix-terminal] |
| `zx`, `active-projects`, `claude`, `codex`, `hcom` | [`.config/zsh/functions.zsh`][zsh-functions] |
| `jcl`, `jcx`, `jpi`, `jsh` | `shorthand` in `flakes/dev-envs/flake.nix` |
| Emacs | [`apps/dl-zmx.el`][emacs-zmx] |
| hcom, `hcom-env`, `hcom-run` | [`flakes/agents/`][nix-agents], installed by [`flakes/features/terminal.nix`][nix-terminal] |
| the wrapper in jails | `commonPkgs` in [`flakes/agents/jailed-agents.nix`][nix-jails] |
| pi-zmx | [a fork][pi-zmx-fork] of [`@deevus/pi-zmx`][pi-zmx], pinned in pi's [host][pi-host] and [jail][pi-jail] `settings.json` |
| `blocked` for pi | [`harness/pi/zmx-state.ts`](harness/pi/zmx-state.ts), here, pinned the same way |
| `blocked` for Claude Code | [`harness/claude/`](harness/claude), here, linked and merged into `~/.claude` by hand |
| `blocked` for Codex | [`harness/codex/`](harness/codex), here, linked into `~/.codex` by hand |
| `zmx-state` in jails | the relay in [`flakes/agents/zmx-state-relay.nix`][nix-relay]; the host's is `pkgs.zmx-state`, here |

- **zp** is packaged here as `pkgs.zp`, from our fork while live updates and Ctrl-O wait
  to go upstream (IMP-018, IMP-019). Under the overlay
  its `zmx` is the wrapper, so its sessions get a scope, and labels when their names are dotted. See
  [who names sessions](#who-names-sessions). It marks each session's `state`:
  `◐` working, `🔔` blocked, `●` done, `⊘` failed. Set `ZP_LABEL_MARKS` to change
  the marks (`key=value=mark` entries), or to empty to turn them off.
  While open, it checks for session changes every 2 seconds. Set `ZP_REFRESH` to change
  the interval, or to 0 to turn it off.
  Ctrl-O opens a session in a new window, if `ZP_WINDOW_CMD` names a command that does
  so. [nix-config] sets it to Ghostty's, in `.config/zsh/env.zsh`.
- **`zx`** starts a session in an active project: pick one with fzf, and it attaches
  `<identifier>.<nn>` from that directory. `active-projects` lists zoxide's project
  directories in frecency order. Both are zsh functions, so only zsh can call them.
- **pi-zmx** is a pi extension, not packaged here. The host and jail homes pin the fork
  by commit because upstream reports a timed-out `zmx_run` as a success. It loads on
  pi 1.4.0 and calls whichever `zmx` is on PATH. Its default session name never holds
  a dot, so to get a labelled session an agent passes one in the tool's `session`
  parameter. After a timeout the task runs on, and the wrapper records its `state`
  when it ends.
- **`zmx-new`** is packaged here because zsh and dev-envs both need it. It runs the
  command directly inside a session, without a terminal, for a subcommand or a prompt
  as the first argument, and for `-p`, `--print`, `-v`, `--version`, `-h` or `--help`
  anywhere. A session loses the exit status, and the output of a command that exits at
  once, so it errs towards running directly. That leaves
  `claude "a prompt"` and `codex resume` outside a session. `command claude` skips it.
  With no command inside a session it refuses: zmx can't nest a shell session.
  `ZMX_NEW_RUNNER` adds an argv prefix, word-split like `ZMX_LAUNCHER`, to an
  interactive command only, inside a session too (it then runs directly, with no new
  session); a one-shot or non-terminal command, and a shell session, never see it.
  Unset or empty means none. `--identity` prints the name parts; `--detach CMD…` and
  `--close HANDLE` are for tools that open and close sessions themselves. `--detach`
  creates a session for CMD without attaching, proves creation by an
  `env ZMX_NEW_LAUNCH=<nonce>` prefix on the session's `cmd`, and prints the launch handle
  `NAME@PID-CREATED`; it never applies `ZMX_NEW_RUNNER`, and if it can't prove creation
  within about five seconds or three tries it prints nothing and exits 1. `--close
  NAME@PID-CREATED` kills NAME only while its `pid` and `created` still match: a stale
  handle leaves the session alone and exits 0, a malformed one exits 2. One window is
  accepted: a launch that takes no lock, a human's, can create NAME between the check and
  the kill.
- **hcom** gives agents in one project a shared mailbox, so they can message, wake and
  open each other. `claude` and `codex` set `ZMX_NEW_RUNNER=hcom-run`, so an
  interactive one runs as `hcom TOOL --run-here --go -- ARGS` in its session. The
  mailbox is `${XDG_STATE_HOME:-~/.local/state}/hcom/<project>/.hcom`, named by
  `hcom-env` from the session's `project` label, or from `zmx-new --identity` when the
  session has none. Its tag is the identifier, the session name up to its last dot, so
  `@<identifier>-` reaches a worktree's agents and a broadcast reaches the project.
  `hcom-env --ensure` creates the mailbox, makes a zmux preset hcom's active terminal,
  and warns on stderr when the session is not in a WM-independent scope. Through the
  preset, hcom opens a peer with `zmx-new --detach` and closes it with `zmx-new --close`,
  so peers are ordinary numbered sessions. Outside a session, or when no mailbox can be
  named, `hcom-run` runs the tool without hcom and says so in one line. Inside a
  session, a bare `hcom` uses the session's mailbox. hcom is built from source,
  pinned, with self-update off. It runs on the host only: jailed agents don't join it
  (DEC-021).
- **Emacs** composes the name and nothing else. Its terminals are numbered sessions.
- **Jails** built by `~/flakes` all carry the wrapper, whatever the project's
  `dev-tools` holds. A jail's sessions die with the jail and have no scope. They are
  expected to be invisible to the host's zp, since a jail has its own socket directory.
- **`blocked`** for pi does not need pi-zmx. An interactive pi in a session advertises
  `blocked` at its prompt and `working` when it resumes. Print, JSON and RPC pis leave
  the session alone, since they have nobody behind them. To install it, put
  `pkgs.zmx-state` on PATH and pin `git:github.com/davidlee/zmux@<commit>` in pi's
  `settings.json`. A
  dialog raised mid-run is not seen, and `blocked` stays after pi quits.
- **`blocked`** for Claude Code comes from hooks in `harness/claude/`. An interactive
  Claude in a session advertises `blocked` when its turn ends and `working` when a
  prompt is submitted, and sets the terminal title to match; `-p` delegates leave the
  session alone. A permission dialog is `blocked` too, until the approved tool finishes.
  A turn ended with Esc fires no hook, so it reads `working` until the next prompt. The
  hooks write through `zmx-state`, so they work from a jail too, where a relay carries
  the value to the host's session. To install it, put `pkgs.zmx-state` on PATH, link
  `zmx-state.sh` into `~/.claude/hooks/` and merge `settings.json` into
  `~/.claude/settings.json`. Its `CLAUDE_CODE_DISABLE_TERMINAL_TITLE` stops Claude
  overwriting the title, which also ends generated session titles and Claude's status
  reports to the terminal.
- **`blocked`** for Codex comes from hooks in `harness/codex/`, and reads as for Claude,
  with three differences. Esc fires a hook, so an interrupted turn reads `blocked`. A
  permission dialog reads `working`, since under `auto_review` no human is asked. And
  `codex exec` on a real terminal writes too; a delegate on a pipe doesn't. To install
  it, put `pkgs.zmx-state` on PATH, link `zmx-state.sh` into `~/.codex/hooks/`, copy `hooks.json` to `~/.codex/`, set
  `tui.terminal_title = []` in `config.toml`, and trust the hooks through `/hooks`. That
  setting ends Codex's own titles. Run it as `codex --no-daemon`, as the zsh function
  does: on the shared daemon, hooks run with no session around them, so a plain
  `command codex` advertises nothing.

What each harness has so far:

| | pi | Claude Code | Codex |
| - | -- | ----------- | ----- |
| `state` in a host session | yes | yes | yes |
| a mid-run dialog reads `blocked` | no | yes | no |
| sets the terminal title | no | yes | yes |
| `state` from inside a jail | yes | yes | yes, once trusted through `/hooks` there |
| tools to run commands in a session | pi-zmx | no | no |

Claude can call `zmx` through its shell, but nothing gives it pi-zmx's tools. Whether
that gap is worth closing is an open question: IDE-003.

**Windows.** Under orrery, `zmx-state` also writes a session's `project` and `state`
onto each window that shows it, as the attributes `zmux/project` and `zmux/state`, with
the session's name as `zmx/session`, so that orrery can style, collect or find windows by
them. zmux finds the windows: a session's clients are the `zmx attach` processes that name
it, read from `ps`, and orrery resolves each client's pid to the window it is in
(`process=PID`, orrery IMP-244). A client in no window is nothing to report. When no
client's window is written, orrery is asked for the one window that already holds the tag
`zmx/session=NAME`: one its launcher has just opened, or any under an older orrery. It happens on every harness report and around every `zmx run`.

- `zmx-state --window NAME` does it alone, for a caller that has just opened a window on
  a session.
- `zmx-state --sweep` does it for every session a window shows, and removes the three
  attributes from a window tagged with a session it no longer shows. Nothing else removes
  them, so a caller about to read them, such as a picker, runs it first. It needs `jq`,
  which the package carries.

`ZMX_ORRERY` names another program, or none when empty. Not covered yet: a harness in a
jail (IMP-022), a terminal with splits, whose one window shows several sessions, and
clients of a session of the same name under another `ZMX_DIR`. That lives here because
only the writer of a label can keep its copy true, and only zmux knows how `zmx attach`
is spelt.

Notifications have no integration yet. When they do, it belongs in nix-config, not
here.

## vocabulary

[`VOCABULARY.md`](VOCABULARY.md) is the contract the wrapper implements: the
name form, the sanitiser, the two required labels, the four `state` values and
who writes each, the single-token rule, and the trust boundary zmx itself
provides.

## tests

```sh
just test    # argv assertions against stub binaries, and the harness hooks
just lint    # shellcheck over the wrapper, its fixtures and the harness hooks
nix flake check
```

The argv tests build the wrapper with a stub's path substituted for the real
binary, exactly as the derivation does, so the wrapper has no test-only branch.
No real zmx runs, and no systemd is used.

## files

- `pkgs/zmx/wrapper.sh` — the wrapper: three rewrites, then the real binary.
- `pkgs/zmx/default.nix` — the derivation, with the real binary's absolute path
  substituted so the wrapper can never exec itself.
- `pkgs/zmx-new/` — the launcher and its derivation.
- `pkgs/zmx-state/` — `zmx-state`, what the harnesses write through, and its derivation.
- `pkgs/zp/default.nix` — the zp derivation.
- `harness/` — state plugins, one per harness.
- `package.json` — makes this repo a pi package, so a home can pin it.
- `tests/` — the argv tests, their stub binaries, and the harness hooks' tests.
- `VOCABULARY.md` — the contract.

## licence

MIT: see [`LICENSE`](LICENSE).

## design

The rules that bind new work are ADRs in `.doctrine/adr/`. Other decisions, constraints,
evidence and hypotheses live in `.doctrine/knowledge/`, and open work in
`.doctrine/backlog/`. Where a record disagrees with the zmx source, the source wins.
The `.smut/` store they replaced last existed at commit `42df5ed`.

```sh
doctrine adr list           # the rules
doctrine show ADR-001       # one record: what zmux refuses
doctrine knowledge list     # the reasoning
doctrine backlog list       # open work
```

[zmx]: https://zmx.sh
[pi-zmx]: https://github.com/deevus/pi-zmx
[pi-zmx-fork]: https://github.com/davidlee/pi-zmx
[nix-config]: https://github.com/davidlee/nix-config
[nix-flake]: https://github.com/davidlee/nix-config/blob/main/flakes/flake.nix
[nix-hosts]: https://github.com/davidlee/nix-config/blob/main/flakes/hosts.nix
[pi-host]: https://github.com/davidlee/nix-config/blob/main/.pi/agent/settings.json
[pi-jail]: https://github.com/davidlee/nix-config/blob/main/.local/share/jail.nix/home/agent/.pi/agent/settings.json
[nix-terminal]: https://github.com/davidlee/nix-config/blob/main/flakes/features/terminal.nix
[nix-agents]: https://github.com/davidlee/nix-config/tree/main/flakes/agents
[nix-jails]: https://github.com/davidlee/nix-config/blob/main/flakes/agents/jailed-agents.nix
[nix-relay]: https://github.com/davidlee/nix-config/blob/main/flakes/agents/zmx-state-relay.nix
[zsh-functions]: https://github.com/davidlee/nix-config/blob/main/.config/zsh/functions.zsh
[emacs-config]: https://github.com/davidlee/emacs-config
[emacs-zmx]: https://github.com/davidlee/emacs-config/blob/main/apps/dl-zmx.el
