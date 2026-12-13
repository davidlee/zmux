# IMP-013: Jail network isolation: --unshare-net plus mounted-socket proxy, pasta as fallback

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Mitigates RSK-001. Give network-on jails a private network namespace (bwrap --unshare-net), so
their loopback is their own, and bind in only chosen unix sockets, as the zmx-state relay
already does. Egress then goes through a host HTTP CONNECT proxy that listens on a unix socket
and is exposed in the jail as 127.0.0.1:port by a small forwarder (e.g. socat), with
HTTPS_PROXY set. The proxy can allow-list destinations.

Probes: do claude, codex and pi honour HTTPS_PROXY on every path; what about git over ssh and
other non-HTTP egress.

Fallback: pasta (https://passt.top), a user-mode network stack that gives an unprivileged
namespace transparent egress. It must be configured so the namespace cannot reach the host's
loopback; it has no destination filtering. slirp4netns is the older equivalent.
