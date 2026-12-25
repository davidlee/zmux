# Resolve zmx-new project naming from the shared project registry when available

## Context

User, 2026-12-24, in Orrery SL-053 design inquiry: projects should have a lowercase name, defaulting to the last directory name of their root, with an override for disambiguation. The user wants zmux to consult the shared project registry before naming sessions. Orrery will ship an independent project library and JSON/TOML exports (Orrery DEC-459/460/464). This implements the naming consumer opportunity while preserving the optional dependency boundary. DEC-010 in this repo anticipated one shared project list.

## Shape

`pkgs/zmx-new/zmx-new.sh:148-177` currently derives `project` and `identifier` from git's main directory and worktree identity or the fallback marker/directory rule. `--identity` is the shared resolver; the session launch uses these values to label and name new sessions. Add the registry lookup at that seam, ahead of path-derived project naming, using the exported project's canonical name and identity contract once Orrery SL-053 settles it. Preserve git linked-worktree recognition, identifier suffix and collision treatment, explicit caller choices, and existing session labels/names. A missing/unreadable registry, unsupported format, or unregistered path must retain the existing derivation. No dependency on a running Orrery session or Lisp image.

Check how nested declared roots and linked worktree paths map to the shared registry, and whether project ID versus name is used for grouping versus the session prefix, against the finalized Orrery contract. Keep lookup optional under the usual XDG path; verify independent scratch fixtures for matched roots, overrides, a linked worktree, and the absent/malformed/unmatched fallback. Use existing zmx-new identity tests in `tests/run-tests.sh`; do not touch the live session namespace.

## Sequencing

Wait for the Orrery SL-053 registry naming and export contract before implementing the consumer. The user requested this as a follow-up change in zmux, not a hard dependency of Orrery. The design must account for both current literal session naming and existing labels as the authority once a session exists. The old one-list idea IDE-002 remains broader than this specific naming integration.

## Sketch (2026-12-25, from Orrery ISS-081; awaiting agreement)

### What changed since this item was written

- Orrery now ships `orrery-project-for [PATH]` (Orrery ISS-081). It prints
  the declared project that holds PATH as one line of JSON and exits 0; it
  prints nothing and exits 1 when there is none or the declarations do not
  load. It reads the declaration file itself and resolves a linked git
  worktree or secondary jj workspace to the main checkout. About 0.3 s.
- **This departs from "no dependency on a Lisp image" above.** The user
  ruled on 2026-12-25 that other programs call a command, not read the
  export and apply the rule themselves, so that the rule exists once. No
  running Orrery is needed; `sbcl` is, inside the command's package.

### Shape

```
  identity()
    ├─ registry_project     ask the command for $PWD   ── found ──▶ project
    │                        (absent, exit 1, or an       │
    │                         unusable answer: skip)      ▼
    ├─ git_identity         as now, but the project it names is the
    │                        registry's when there is one; the worktree
    │                        part is still git's
    └─ markers / $PWD       as now
```

- Only `project` changes source. The identifier's worktree part, numbering,
  collisions, `--detach` and `--close` are untouched.
- The command is optional: `$ZMX_PROJECT_FOR` if set, else
  `orrery-project-for` when it is on PATH, else nothing is asked. It is not
  substituted at build time, which would put `sbcl` in zmux's closure.
- An answer is used only if it is already a name part (`name_part` leaves it
  unchanged and it is not empty). Anything else falls back, silently.
- A session keeps the labels it was created with.

### Open: which field is the project

zmux has one rule for the name prefix and the `project` label, and a label
holds only `[a-zA-Z0-9_-]`. The registry has two fields:

| field | registry's rule | fits a zmux label |
|---|---|---|
| `id` | any text without control characters, up to a length bound | no, in general |
| `name` | `[a-z0-9_-]`, unique across the registry | yes, always |

Orrery ISS-081's sketch said "id for identity, name for prefixes". For zmux
that would split the one rule in two and still need the id sanitised.
Proposed instead: zmux uses `name` for both. Names are unique, so they
identify a project as well as ids do; Orrery's zmx picker filter (Orrery
IMP-211) then compares its project's name, not its id, with the label.

### Tests (in `tests/run-tests.sh`, with a stub command; no real zmx)

A matched path; a linked worktree (project from the registry, worktree part
from git); the command absent; exit 1; an answer that is not a name part;
a path with no git and a registry match.

## Agreed and built (2026-12-25)

The user agreed that zmux uses the registry's `name` for both the label and
the prefix. Orrery gained `orrery-project-for --field name`, which prints the
name alone, since `zmx-new` has no JSON parser.

- `pkgs/zmx-new/zmx-new.sh`: `registry_project`, asked once in `identity`;
  `git_identity` takes the project it found. Nothing else changed.
- `tests/run-tests.sh`: nine cases under "the project the shared registry
  declares", against a stub program. They failed before the change (five of
  them; the four fallback cases pass either way) and pass after.
- README and CHANGELOG.

Not done:

- No run against the real `orrery-project-for`: it is not installed on this
  machine's PATH yet. The stub takes the arguments the real program was
  tried with in Orrery.
- `hcom-env` and other callers of `--identity` get the new project with no
  change of their own; not exercised.
- A session created before this change keeps its old `project` label, so
  one repository can show two labels until the old sessions end.

Tried afterwards against the real program (Orrery's flake package, built but
not installed, named through `ZMX_PROJECT_FOR`), with `--identity` only, so
no zmx call: in `~/dev/orrery/src` and in a jj workspace of it the project is
`orrery` and the identifier is unchanged (`orrery`, `orrery-sl-054`); in
`~/dev/orrery.el`, which the registry does not declare, and in `/tmp`, the
answer is today's (`orrery_el`, `tmp`). The declared name there is `Orrery`,
which the registry lowercases; the label gets `orrery`.
