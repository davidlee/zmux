# EVD-020: A bwrap jail with its own user namespace cannot read other processes' environments, even sharing the host PID namespace

<!-- Knowledge record body — context, detail, links. The structured, queried
     fields live in the sister `record-NNN.toml`; this prose is free-form and is
     never structurally parsed (the storage rule). -->

## Method

bubblewrap 0.13.1, x86_64-linux, 2026-12-13, during SL-001 drafting (Jails, security posture).
Reader jail: `--ro-bind / / --dev /dev --proc /proc --tmpfs /tmp --unshare-user --unshare-ipc
--unshare-uts`, no `--unshare-pid` (the DEC-017 shape). It ran
`tr '\0' '\n' < /proc/<pid>/environ` against targets holding `SECRET_PROBE` in their environment.

## Results

| Target (same uid) | Result |
|---|---|
| Plain host process | Permission denied |
| Sibling jail, same flags (host PID namespace, own user namespace) | Permission denied |
| Jail with `--unshare-pid` (own PID and user namespace) | Permission denied |

## Inference

With its own user namespace, a jail lacks `CAP_SYS_PTRACE` over processes in other user
namespaces, so the PTRACE_MODE_READ check on `environ` fails even for the same uid. Sharing the
host PID namespace exposes the process list (and likely command lines, which are not
ptrace-checked; not tested), not environments. This holds only for jails that unshare the user
namespace: pox does (`mod.nu`); the nix jail.nix launcher is to be confirmed in the jail phase.

## Caveats

- Plain bwrap, not the jail.nix launcher. `/proc/<pid>/cmdline` and other unchecked files were not
  tested.
