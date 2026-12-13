# EVD-016: hcom 0.7.31 runs Claude Code and Codex inside zmx without breaking zmux hooks

<!-- Knowledge record body — context, detail, links. The structured, queried
     fields live in the sister `record-NNN.toml`; this prose is free-form and is
     never structurally parsed (the storage rule). -->

## Method

hcom 0.7.31 (`uv tool`, upstream `aannoo/hcom`), zmx 1.0.2 with the wrapper on PATH and
`ZMX_LAUNCHER=` (no scope), Claude Code 2.1.340 on Haiku 5.5, Codex 0.175.0 on `gpt-6-luna`,
x86_64-linux, 2026-12-13. All state was scratch: `ZMX_DIR`, `HCOM_DIR=<scratch>/h/.hcom`, and a
`CODEX_HOME` holding a copy of `auth.json`, the host's `hooks.json` and its `hooks.state`
trusted hashes re-keyed to the scratch path. `ZMX_SESSION` was unset. Claude used the real
`~/.claude`. Each TUI ran under `script -qefc "zmx attach NAME hcom TOOL --run-here --go -- ARGS"`.
Messages were sent with `hcom send --from probe`, and screens were read with `hcom term`.
Driven by an agent during SL-001 design (inq-probe-scope).

## Results

| Check | Result |
|---|---|
| Registration, `--run-here` in a zmx session | Both registered (Codex `lime`, Claude `vura`). The session labels were `project=proj id=N`. |
| zmux state hooks | Both sessions moved `state=working` → `blocked` per turn. Codex ran with `--no-daemon`. |
| `ZMX_SESSION` seen by the harness, `--run-here` | Its own session (`proj.1`, `proj.2`). |
| Idle wake | Idle Codex woke on a message. Idle Claude woke on a peer's reply. |
| Busy delivery | A second message reached Claude during a 20 s tool call and was acted on in the same turn. |
| Peer messaging | Claude → Codex request, Codex → Claude ack, each in its own zmx session. |
| Delivery with no client attached | Codex woke, ran the command and wrote `state`, with `clients=0`. |
| Reattach at a new size | The screen was intact. hcom's PTY reported the new size (28×90). |
| Custom preset | `open` ran a script that backgrounds `zmx attach NAME bash {script} </dev/null` and prints NAME. That created `proj.hcom-<process_id>` with no TTY, labelled `project=proj id=hcom-<uuid>`. |
| `ZMX_SESSION` in a preset session, parent unset | The new session's own name. |
| `hcom kill NAME` | It ran `close` (`zmx kill {id}`) and the session was gone. |
| Side effects | No harness dirs were written beside the scratch `HCOM_DIR`. The host `~/.codex/config.toml` was unchanged. |

## Caveats

- Claude's folder-trust dialog appeared despite `auto_trust_workspace=true` (the default). It
  was answered by `hcom term inject`.
- `{process_id}` is a UUID, so preset session names run to about 45 characters. Watch the
  socket path length with a long `ZMX_DIR`.
- The leak case (parent `ZMX_SESSION` set) was not re-run. IDE-005 reproduced it earlier.
- No systemd scope and no WM restart were tested. That is the operator host check.
- Pi was not exercised.
