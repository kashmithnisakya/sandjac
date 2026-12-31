# 0004: A sandbox's only way out is a proxy

**Status:** agreed, 31 December 2026. Not built yet.

## Context

Hostile code will try to reach the local network, the cloud's metadata address and other sandboxes.
Firewall rules must block every such path, and one that is forgotten stays open.

## Decision

```mermaid
flowchart LR
    box["Sandbox"] -- "HTTP proxy" --> proxy["Egress proxy"]
    proxy -- "listed" --> ok["Allowed address"]
    proxy -- "not listed: 403" --> no["Refused"]
    box -- "no route" --x net["Anything else"]
```

- A sandbox has no route but the one to its own proxy, which allows only the listed addresses.
- A private address is refused unless the caller marks it `private`.
- A later VM has no network card at all, and reaches the proxy over vsock.

## Consequences

- There is one place to check, and the default is closed.
- Programs that ignore proxy settings have no network.
- Data can still be sent to any listed address: the proxy cannot see inside TLS.
