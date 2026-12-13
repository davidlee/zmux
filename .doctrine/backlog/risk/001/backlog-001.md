# RSK-001: Network-on jails share the host network namespace and reach every localhost service

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

jail.nix's `network` combinator shares the host network namespace (`share-ns "net"`). A
network-on jail's 127.0.0.1 is the host's loopback, so a jailed agent reaches every localhost
service: databases, dev servers, browser debug ports. A concrete case is hcom's PTY inject
server: a random loopback port with no auth that types received text into a host agent's
terminal (hcom v0.7.31 src/pty/inject.rs:57;
https://github.com/aannoo/hcom/blob/v0.7.31/src/pty/inject.rs#L57). Once PHASE-05's hcom-run
wraps host claude and codex (after the home-switch), a jailed agent can type commands into an
unjailed host agent. This holds whether or not the jail uses hcom (DEC-021). It may already
exist with the uv-installed hcom (unverified). The user decides at the home-switch: accept it
for now or hold the switch. Mitigation: IMP-013; CHR-004. Source: `.doctrine/slice/001/trust-review-phase-06.md` § B1.

## Ruling (2026-12-14)

User, in the SL-001 seat session: "accept the risk". Accepted for now; mitigation stays tracked in IMP-013 and CHR-004.
