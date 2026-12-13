# EVD-017: hcom runs Pi inside a bwrap jail only without a private PID namespace

<!-- Knowledge record body — context, detail, links. The structured, queried
     fields live in the sister `record-NNN.toml`; this prose is free-form and is
     never structurally parsed (the storage rule). -->

## Method

hcom 0.7.31 (`uv tool`), Pi 1.10.0 on the gateway default (`llm-gateway/deepseek-flash`),
zmx 1.0.2 with the wrapper, `ZMX_LAUNCHER=`, x86_64-linux, 2026-12-13. A pox-style bwrap jail
(`~/nushell/mod/pi-dev/mod.nu` flags: `--ro-bind / /`, tmpfs `/tmp`, `/run/user/<uid>` and
`/run/dbus`, `--unshare-user --unshare-ipc --unshare-uts --unshare-cgroup-try`) ran
`hcom pi --run-here --go` inside a scratch zmx session. The scratch dir holding `ZMX_DIR` and
`HCOM_DIR` was bound rw at the same path, as was `~/.pi/agent`. Host-side `hcom list`, `hcom send
--from probe` and `zmx get` ran outside the jail against the same `HCOM_DIR`. Driven by an agent
during SL-001 design (inq-pox-hcom).

## Results

| Run | Check | Result |
|---|---|---|
| 1, `--unshare-pid` | Registration from inside the jail | `hamo` registered, status `listening`. |
| 1 | Host-side liveness | 20 s after launch hcom logged `stopped by system, reason process_exit`. The jail (`bwrap … hcom pi`) was still running. |
| 2, no `--unshare-pid` | Registration | `lofe` registered, `listening`. |
| 2 | Host-side liveness | Still listening after two host `hcom list` calls, 25 s and 40 s after launch. |
| 2 | Idle wake | A message from the host woke idle Pi. Pi ran the command (`pong.txt` written in cwd). |
| 2 | zmux state | `state=working` during the turn, `state=blocked` after it settled. |

## Inference

Run 1's reap coincides to the second with the first host `hcom list` (03:00:09). hcom most likely
checks an agent's recorded PID against the caller's PID namespace, and a jail's private namespace
makes that PID unknown on the host. Any host-side hcom command on the shared mailbox would reap it.

## Caveats

- The probe bound the scratch `ZMX_DIR` into the jail, so `zmx-state` reached zmx directly. Real
  jails reach it through the zmx-state relay (flakes:agents/zmx-state-relay.nix); that path is
  proven separately (IMP-070), but not with hcom.
- Only a pox-style jail was tried, not a nix jailed-agent (persisted home, nix closure).
- Without `--unshare-pid`, the jail's `/proc` shows the host's processes, so a jailed agent can
  read the environment of every same-uid host process.
- Claude Code and Codex were not run in a jail.
