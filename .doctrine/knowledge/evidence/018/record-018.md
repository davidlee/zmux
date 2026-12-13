# EVD-018: hcom delivers to Claude Code and Codex in a jail over a persisted home; state hooks unconfirmed

<!-- Knowledge record body — context, detail, links. The structured, queried
     fields live in the sister `record-NNN.toml`; this prose is free-form and is
     never structurally parsed (the storage rule). -->

## Method

hcom 0.7.31 (`uv tool`), Claude Code 2.1.346 on Haiku 5.5, Codex 0.177.3 on `gpt-6-luna`,
zmx 1.0.2, x86_64-linux, 2026-12-13. A bwrap jail shaped like jailed-agents per DEC-017: `--ro-bind
/ /`, tmpfs `/tmp`, `/run/user/<uid>`, `/run/dbus`, `--unshare-user --unshare-ipc --unshare-uts
--unshare-cgroup-try`, no `--unshare-pid`. A scratch persisted home was bound over `/home/david`,
holding copies of agent_home's `.claude/settings.json`, `.credentials.json`,
`record-turn-end.sh`, `.claude.json`, and `.codex/auth.json`, `hooks.json`, `config.toml` (MCP
servers removed). `zmx-state-claude` and `zmx-state-codex` were scratch shims to zmux's
`harness/*/zmx-state.sh`. `HCOM_DIR=<scratch>/state/hcom/proj/.hcom`, with the scratch dir bound
rw. Each harness ran `hcom TOOL --run-here --go -- ARGS` in its own scratch zmx session (Codex
with `--no-daemon`, Claude with `--dangerously-skip-permissions`). Driven by an agent during SL-001
design.

## Results

| Check | Claude Code | Codex |
|---|---|---|
| Registration from inside the jail | `hira`, after the folder-trust dialog (answered by inject) | `zori` |
| Host-side liveness (`hcom list` from the host, shared PID ns) | Listening until auth failed | Listening throughout |
| Idle wake | The message reached Claude through hcom's `UserPromptSubmit` hook; the turn then failed: "Login reached its time limit", `inactive: failure:authentication_failed` | Woke and ran the command (`codex.txt` written) |
| zmux `state` label | Never set | Never set (TUI showed "2 warnings", not inspected) |
| hcom writes beside `HCOM_DIR` | Nothing: `state/hcom/proj/` held only `.hcom` | same |
| hcom writes into the home's config | None: no hcom entries in `settings.json`, `config.toml` or `hooks.json` | same |

## Inference

- Per-run hooks hold: hcom installs nothing in a shared persisted home, so jails sharing agent_home
  across projects do not collide on hcom config. Binding `HCOM_DIR` itself (not its parent) is
  enough for the mailbox.
- Claude's failure is the copied OAuth credential (dated 2026-11-07, expired), not hcom.
  Refreshing a copied credential may rotate the shared refresh token, so it was not attempted.
- The missing state labels are unexplained. Candidates: the scratch shims, Codex hook trust (the
  "2 warnings"), or hcom's per-run hooks displacing the home's hooks. Not debugged.

## Caveats

- Not a nix jail: no jail.nix closure, no relay, a scratch home rather than agent_home.
- Claude's reply path and busy delivery were not exercised.
