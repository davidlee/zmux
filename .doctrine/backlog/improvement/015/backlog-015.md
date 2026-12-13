# IMP-015: hcom() fails closed: a bare hcom in a session runs nothing when hcom-env cannot name a mailbox

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Found in the SL-001 audit (RV-004). The zsh `hcom()` function (~/.config/zsh/functions.zsh:205-208, nix-config 058ba851) runs `hcom-env -- hcom "$@"` when HCOM_DIR is unset and ZMX_SESSION is set. hcom-env's `die` paths (hcom-env.sh: identity failure, invalid project/identifier, newline in HOME/XDG_STATE_HOME, ensure-lock timeout) exit 1 without exec'ing the command, so `hcom list` and the like do not run at all. hcom-run, by contrast, falls back to running the tool. Fix: on hcom-env failure fall back to `command hcom` (with its one stderr line), or tolerate. Untested inference from code reading.
