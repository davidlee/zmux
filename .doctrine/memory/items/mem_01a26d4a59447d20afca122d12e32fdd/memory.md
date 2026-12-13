Proven 2026-12-13 (EVD-016). Pairs with [[mem.pattern.zmux.probing-real-zmx]].

- Scratch everything: `ZMX_DIR`, `HCOM_DIR=<scratch>/h/.hcom` (hcom writes harness hook dirs
  into the *parent* of HCOM_DIR), `ZMX_LAUNCHER=`, `unset ZMX_SESSION`. Even `hcom --help`
  creates `$HCOM_DIR/.tmp`.
- Codex on a scratch `CODEX_HOME`: copy `auth.json` and `hooks.json`, and copy the
  `[hooks.state."…/hooks.json:<event>:0:0"] trusted_hash` rows from `~/.codex/config.toml`
  re-keyed to the scratch path, or Codex asks to trust the hooks. Hook commands use
  `~/.codex/hooks/…`, so they still resolve.
- Launch: `script -qefc "zmx attach NAME hcom TOOL --run-here --go -- ARGS" LOG &`. Drive and
  read with `hcom send @name --from probe -- …`, `hcom term NAME --clean`, `hcom events`,
  `zmx get NAME`. Replies to an external `--from` sender bounce; read the screen instead.
- Claude's folder-trust dialog appears despite `auto_trust_workspace`; answer with
  `hcom term inject NAME $'\e[B'` then `--enter`.
- Detach by killing the `script` clients by PID (`pgrep -x script` + cmdline check). Never
  `pkill -f 'zmx attach …'`: it matches the probing shell's own command line and kills it.
- quotient pi delegates cannot see `~/.local/bin/hcom` (confinement); run hcom probes yourself.
