# Quotient notes (zmux)

What has been learned about driving `pi_agent` delegates in this repo. Use it to tune briefs.

## Confinement

- The `read` profile cannot see `~/.local/bin`. Tools installed there, such as hcom
  (`~/.local/bin/hcom` → `~/.local/share/uv/tools/hcom`), are invisible: `which` fails and
  `find /` gets no hits. The delegate also cannot see the orchestrator's scratchpad
  (`/tmp/claude-1000/...`). Run host-tool introspection yourself, or ask the operator to bind
  the path (`quotient allow`). Do not work around the confinement. (2026-12-13, SL-001
  research)

- A new policy root is visible only when it is the run's `cwd`. A run with cwd zmux still
  could not see `~/.local/src` after the operator added it as a root. A run with cwd set to
  the new root could see it, but not zmux's files. For cross-tree work, use the foreign root
  as the cwd and inline a summary of this repo's context, with a fallback clause: "if the
  zmux files are invisible, use this summary". (2026-12-13)
- Make the first step a visibility check that stops the run: "ls PATH; if not visible,
  STOP and answer NOT VISIBLE". A failed run then costs 2 requests and under $0.001.

## Patterns

- `read` recon with a numbered question list, file:line citations, and "answer by request
  ~20" finished in 15 requests for about $0.02. Its claims checked out when verified.
- `pi_agent_wait` with `until: "all"` over two long results overflows the tool-result limit,
  and the output spills to a file. Wait with `until: "any"`, or pull `.result.result` with
  `jq` into `raw/` files straight away.
- A governance thread on deepseek-flash overstated one tension: it treated a sequencing issue
  as a conflict (the `ZMX_SESSION` clear versus the hooks firing). Verify the tensions it
  reports before acting on them.
