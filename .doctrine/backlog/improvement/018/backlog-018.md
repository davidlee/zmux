# IMP-018: Keep zp's session list live while it is open

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

zp reads the session list once, when it opens, so the `state` marks (IMP-010) go out of date
while it is on screen. It should follow them. zp is upstream, unforked (DEC-011), so the
change goes upstream, as an opt-in setting.

## Built (2026-12-15)

Branch `refresh` on the fork (`davidlee/zmx-picker`), worktree `~/dev/zmx-picker-refresh`:
one commit on upstream main. No PR yet.

`ZP_REFRESH=N`: every N seconds, fzf's `every(N)` event runs `zp --poll` in the background.
It compares `zmx list` with the last one seen. Only if they differ does it build the new
rows and have fzf reload them. Unset or 0 is off. It needs fzf 0.73 (`every`); upstream
supports 0.51, hence opt-in. Our nixpkgs has 0.75.

## What the prototype showed

- fzf's `--track`, left on, makes Enter attach the wrong session: the cursor stays on the
  tracked row as the query changes. So tracking is set just before a reload and dropped when
  the rows load. Typing also moves the cursor to the best match (`change:first`), because a
  row inserted above leaves the cursor off the top.
- Reloading on every tick lost about 1 Escape in 12: fzf ignores keys while it looks for the
  tracked row. With reloads only on change, and rows built beforehand, 0 in 20 were lost
  near a change.
- If the session under the cursor ends, the cursor moves to the next row.

## Verification

Upstream's suite plus 8 new checks: 61 pass, on Linux, Bash 5.3. shellcheck and shfmt are
clean. Not yet run under macOS's Bash 3.2 (IMP-010 says how).

## Left to do

1. Run the suite under Bash 3.2.
2. Open the upstream PR.
3. Once released upstream, pin the tag in `pkgs/zp`, and update DEC-011, the README and
   the CHANGELOG to match.

Done 2026-12-15: `pkgs/zp` pins the fork's commit and defaults `ZP_REFRESH` to 2.

A mark still shows the label a harness last wrote: an agent that died `working` looks live
(IMP-010, "Left open").
