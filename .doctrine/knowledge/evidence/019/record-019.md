# EVD-019: hcom's launch script does not carry ZMX_SESSION; an inherited value stops zmx attach from creating

<!-- Knowledge record body — context, detail, links. The structured, queried
     fields live in the sister `record-NNN.toml`; this prose is free-form and is
     never structurally parsed (the storage rule). -->

## Method

hcom 0.7.31, zmx 1.0.2 with the wrapper, scratch `ZMX_DIR` and `HCOM_DIR`, `ZMX_LAUNCHER=`,
2026-12-13, during SL-001 drafting (section Launch flow on the host).

1. With `ZMX_SESSION=parent.1` exported, `hcom pi --terminal probe --go`, where the `probe`
   preset's `open` copied `{script}` to a file instead of running it.
2. Backgrounded `zmx attach NAME sh -c 'echo "$ZMX_SESSION" > FILE'` twice: once with
   `ZMX_SESSION=parent.1` inherited, once with it unset.

## Results

| Check | Result |
|---|---|
| Generated script (12 lines) | Exports `PATH` (prefixed), `HCOM_DIR`, `HCOM_NAME`, `HCOM_PROCESS_ID`, `HCOM_TOOL` and other `HCOM_*`; no `ZMX_SESSION`. |
| `zmx attach`, parent value inherited | No session created: "cannot connect to session … FileNotFound", exit 1. |
| `zmx attach`, parent value unset | Session created; the command saw `ZMX_SESSION` = its own name. |

## Inference

A peer session opened by an hcom preset gets the parent's `ZMX_SESSION` only through the
environment of the process that runs `zmx attach`. Unsetting it there is necessary (otherwise
creation fails) and sufficient (hcom's script does not restore it). IDE-005's earlier leak
report predates this check; its mechanism was not reproduced.

## Caveats

- No harness ran in the peer; registration in the intended mailbox and state written to the
  peer's own session, launched from inside a parent session, remain a verification item.

## Addendum: proving which launch created a session

Same setup, 2026-12-13.

| Check | Result |
|---|---|
| `zmx print-env NAME VAR` for a variable set only in the creating `zmx attach`'s environment | "environment variable not found": zmx does not track the creator's environment. |
| `zmx attach --labels launch=second NAME …` joining a session created with `launch=first` | Labels became `launch=second`: a joining client overwrites labels, so a label cannot prove creation. |
| `zmx list` after a second client with another command joined | `cmd=bash <first script path>`: `cmd` is the creator's full argv, unchanged by a joiner. |

Inference: comparing `cmd` with the exact argv a launch used proves that launch created the
session, when that argv is unique (hcom's generated script path is unique per launch).

## Addendum: an identity for one session instance

zmx 1.0.2 with the wrapper, scratch `ZMX_DIR`, `ZMX_LAUNCHER=`, `ZMX_SESSION` unset,
2026-12-13, during SL-001 review (RV-002 F-1).

| Check | Result |
|---|---|
| `zmx list` for a session created by `zmx attach pr.1 sleep 300` | `pid=124506 created=1797140788 cmd=sleep 300` (`created` in Unix seconds). |
| Same, after a second client joined with `zmx attach pr.1 sleep 999` | `pid`, `created` and `cmd` unchanged; `clients` 1 → 2. |

Inference: `pid` with `created` names one session instance. A joiner does not change them, and
a later session under the same name, even with the same `cmd`, has a different `pid` or
`created` (a PID is not reused while its process lives, and the earlier instance must be gone
before the name can be created again). `cmd` alone cannot tell two launches of the same argv
apart.
