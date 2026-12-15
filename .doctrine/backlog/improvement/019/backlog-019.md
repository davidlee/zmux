# IMP-019: Open a session in a new terminal window from zp

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Enter in zp attaches in the terminal zp runs in. Ctrl-O should open the session in a new
window instead, and leave zp open.

## Built (2026-12-15)

Branch `window` on the fork (`davidlee/zmx-picker`), one commit on top of `refresh`
(IMP-018). `pkgs/zp` pins it.

`ZP_WINDOW_CMD` is a command that runs its arguments in a new terminal window. Ctrl-O runs
it with `zmx attach` for each marked session, or the highlighted one. Unset, or naming a
command that is not installed, the key is off. It names no terminal, so it can go upstream.

The value is a preference about the terminal, so it is set in nix-config's
`.config/zsh/env.zsh`, not here: `ghostty +new-window -e`, which is Linux only.

- A fzf binding in `FZF_DEFAULT_OPTS` also works, with no change to zp. But sessions created
  from zp inherit the variable, and with it the key, in every fzf.
- The attach runs without `ZMX_SESSION`. A terminal that inherits it would switch that
  session's client rather than use the new window.
- It names `zmx` by absolute path: Ghostty runs the command from its running instance,
  whose PATH is not zp's.

## Verification

Upstream's suite plus 5 new checks: 66 pass, on Linux, Bash 5.3. One real Ghostty window
ran a fake `zmx`, with the session name intact and no `ZMX_SESSION`.

## Left to do

1. Run the suite under Bash 3.2, with IMP-018's.
2. Open the upstream PR, separate from IMP-018's and after it.

Ctrl-O ignores repository rows and typed names. Creating a session in a new window would be
a further change.
