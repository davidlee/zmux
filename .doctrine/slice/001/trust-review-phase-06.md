# SL-001 PHASE-06 trust review: jailed hcom enrolment

Written 2026-12-13 by the leg-A seat, from the C6 sub-orchestrator's hand-back
and a follow-up relay study. Both reviews were done by Opus subagents reading
the hcom source; C6 re-checked B1 and the `env` claim in source and B2 by probe.
The C6 reviewer's own transcript was not kept, so this is the record. Claims
marked *(unverified)* were not re-checked by the seat.

Source: hcom v0.7.31, the tag `flakes/agents/hcom.nix` builds.
Links below use `H/` = https://github.com/aannoo/hcom/blob/v0.7.31/

## Terms

| Term | Meaning |
|---|---|
| hcom | the agent messaging tool SL-001 integrates (DEC-013) |
| `HCOM_DIR` | hcom's state directory: `hcom.db` (SQLite), `config.toml`, `env`, `integrations/`, `.tmp/` |
| enrolment | PHASE-06's design: a jail joins the host's project mailbox by bind-mounting the host's `HCOM_DIR` (design.md § Jails) |
| host-acted state | anything in `HCOM_DIR` that host-side hcom reads and then *acts on* (runs, launches, injects) |
| EX-5 | PHASE-06 exit criterion: list every such file; make each read-only or accept it |
| B1, B2, M1–M3, m1–m3 | the C6 Opus review's finding ids (B = blocker, M = major, m = minor) |
| pid / net namespace | Linux isolation: a jail with its own pid namespace cannot see or signal host processes; with its own net namespace its `127.0.0.1` is private |
| PTY | the pseudo-terminal an agent's TUI runs in |
| PSK | pre-shared key |
| DEC-017 | decision: hcom-enrolled jails share the host pid namespace (accepted visibility, not signalling) |
| IDE-007 | backlog idea: jails as hcom relay devices (the "broker" route) |

## EX-5: what host hcom trusts in `HCOM_DIR` (gate FAILED)

The design made only `config.toml` and `config.env` read-only. Host hcom
also acts on:

| Path | What the host does with it | Source |
|---|---|---|
| `HCOM_DIR/env` | passthrough env applied to every host launch, "win over everything". `config.env` is legacy; the design protects the wrong file | [H/src/launcher.rs#L465](https://github.com/aannoo/hcom/blob/v0.7.31/src/launcher.rs#L465) |
| `integrations/` | hook/plugin code host agents load; existing digest dirs reused as-is | *(unverified line)* |
| `.tmp/launch/*.sh` | scripts the host executes shortly after writing | *(unverified line)* |
| `hcom.db` `instances.launch_args/tool/directory` | become host argv and cwd on `hcom resume` | *(unverified line)* |
| `hcom.db` `background_log_file`, `pane_id` | host status reads any file / tmux pane into the db | *(unverified line)* |
| `config.toml` relay PSK | readable by the jail (see relay below) | — |
| `.write_test` | jail can truncate a file through a symlink | *(unverified line)* |
| `hcom.db` SQL triggers | not bounded by any bind | — |

**Probe-confirmed:** a host atomic rename over `config.toml` (what
`hcom config set` does) detaches the jail's read-only bind; afterwards the
jail could write `config.toml` and the host saw it.

## Jail-side review findings

- **B1 — inject port reachable from jails.** When hcom wraps an agent in its
  PTY it starts a TCP server on `127.0.0.1` at a random port
  ([H/src/pty/inject.rs#L57](https://github.com/aannoo/hcom/blob/v0.7.31/src/pty/inject.rs#L57));
  text received is typed into the agent's terminal. No token or peer check.
  Network-on jails share the host net namespace (jail.nix `network`
  combinator: `share-ns "net"`), so a jailed agent can scan loopback and
  type into an *unjailed* host claude/codex. Independent of enrolment;
  matters once PHASE-05's `hcom-run` puts host agents under hcom.
- **B2 — read-only binds cannot hold** (follows from EX-5 and the rename
  probe). Opus proposed inverting: private in-jail `HCOM_DIR`, shared db dir.
- **M1 — alias check misses static rw binds** from `extraOptions`
  (dev-envs declared mounts, jail.nix pulse/pipewire).
- **M2 — `HCOM_DIR=$HOME`** with the two config files present passes every
  check. Fixes: refuse `/`, `$HOME` and ancestors; refuse when any mount
  source is at/under `HCOM_DIR`; require mode 0700 and user ownership.
- **M3 — signalling.** An enrolled jail (host pid namespace) can signal any
  of the user's processes (`kill -0` probe succeeded). DEC-017 accepted only
  visibility.
- m1 (moot under B2), m2 (control characters in `HCOM_DIR`, `HCOM_TAG`
  validation), m3 (= EX-5 `env`): deferred to the redesign.
- Found sound: the fallback always gets `--unshare-pid`; the dispatcher's
  marker can only come from the enrolment fragment (bwrap `--clearenv`); the
  dispatcher uses store paths only.

## Relay study (for IDE-007 / the broker option)

- **Transport:** MQTT v5. Default brokers are public third parties (emqx,
  hivemq, test.mosquitto); `--broker mqtt[s]://host:port` selects a private
  one, loopback included. No unix socket.
  [H/src/relay/mod.rs#L29-L33](https://github.com/aannoo/hcom/blob/v0.7.31/src/relay/mod.rs#L29-L33)
- **Auth:** one group PSK; payloads sealed with XChaCha20-Poly1305. No
  per-device keys: any key holder is a full peer.
  [H/src/relay/crypto.rs](https://github.com/aannoo/hcom/blob/v0.7.31/src/relay/crypto.rs)
- **Remote control:** the receiver runs 13 RPC handlers — `launch` (any
  tool/args/cwd), `kill`, `resume`, `config_get`, `config_set` (incl. the
  `terminal` shell template and `auto_approve`), `term_inject`,
  `term_screen`, `transcript`, … —
  [H/src/relay/control.rs#L466-L480](https://github.com/aannoo/hcom/blob/v0.7.31/src/relay/control.rs#L466-L480).
  The capability check runs on the *sender*
  ([#L597](https://github.com/aannoo/hcom/blob/v0.7.31/src/relay/control.rs#L597));
  no receiver allow-list was found.
  **So a jail holding the PSK can run commands on the host. The relay is a
  remote-administration channel, not a mailbox bridge.**
- **Mailbox:** each device keeps its own `hcom.db`; remote instances keep
  their tag, so tag addressing works across devices and DEC-014 (one mailbox
  per project) can hold. *(unverified lines: relay/pull.rs ~L431–L497)*
- **Liveness:** host hcom never checks a remote agent's PID, so a relayed
  jail could keep `--unshare-pid` (removes the EVD-017 reaping problem).
  Not probed.

## Options (for the user's ruling)

| | Option | Bounds | Leaves |
|---|---|---|---|
| a | private in-jail `HCOM_DIR` + shared db dir | config, env, hooks, launch scripts | db fields (launch_args, directory, log paths), B1, M3 |
| b | upstream: receiver allow-list, inject token, db provenance | potentially all | everything until it lands |
| c | drop jailed enrolment for now | EX-5, M3 | jails lose messaging; **B1 remains** |
| d1 | hcom relay as-is | pid, net, filesystem | full remote control of the host — reject |
| d2 | custom messages-only bridge (host side delivers with `hcom send -b --from <name>`) | all but message text | probes: replies/tag-targeting to `--from` senders; how jails address host agents; pasta egress without host loopback |

B1 is separate from the enrolment choice: fix with a jail net namespace
(pasta), an upstream inject token, or accept.
