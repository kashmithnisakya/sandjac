# Deployment

## Where things run

```mermaid
flowchart LR
    caller["Caller"] -- "HTTPS + key" --> tls
    subgraph trusted["Trusted: one Linux machine, with nothing else on it"]
        tls["Reverse proxy<br/>TLS, yours to add"] -- "127.0.0.1:8000" --> server["sandjac"]
        server --> data[("Records<br/>JAC_SANDJAC_DATA")]
        server -- "Unix socket" --> docker["Docker 28+"]
        proxy["Egress proxy, port 3128<br/>one per sandbox, in runc"]
        subgraph untrusted["Untrusted"]
            box["Sandbox, in gVisor"]
        end
        docker --> box
        docker --> proxy
        box -- "its only way out" --> proxy
    end
    proxy -- "listed addresses only" --> net["Internet"]
```

| Driver | Kernel a sandbox sees | For |
| --- | --- | --- |
| `gvisor` | gVisor's own | Code you do not trust |
| `docker` | The machine's | Development, such as on a Mac |
| `fake` | The machine's, with no isolation at all | Tests |

## Networks

```mermaid
flowchart LR
    box["Sandbox"] --- closed(["Closed network<br/>no gateway, no route out"])
    closed --- proxy["Egress proxy<br/>joined to both"]
    proxy --- out(["The proxy's own network"])
    out --> net["Listed addresses"]
```

- Each sandbox has both networks to itself. One with no `egress` has no network at all.
- The proxy's address is in the sandbox's hosts file as `egress`, and in `HTTP_PROXY` and `HTTPS_PROXY`.
- The proxy runs outside gVisor, where it could not look up names. It is Sandjac's own code, with no
  capabilities, a read-only disk, and 128 MB of memory.
- It never reaches the machine's loopback, link-local or metadata addresses, whatever a rule says.
- Commands run through Docker's exec, with the sandbox's own limits and no more rights than it has.

## Who is trusted

| Who | Trusted | Because |
| --- | --- | --- |
| The machine's administrator | Yes | They own it |
| A caller with the key | Yes | **The key controls every sandbox on the machine** |
| Code in a sandbox | No | Assume it is hostile |

[Design, section 6](../DESIGN.md#6-security) has the threats and the defences.

## Escape tests

[escape/attack.sh](../../escape/attack.sh) runs in a sandbox as root and tries to get out: through the
kernel, devices, Docker's socket, the network, another sandbox and the proxy. The gate then fills the
machine with processes, memory, output and work, kills the server, and checks that nothing is left.

CI runs it on gVisor and on plain Docker for every pull request. It first runs the attacks in a
container left open, [where they must work](../../escape/control.sh): an attack that is broken would
look blocked everywhere.

They cover known mistakes, not unknown bugs in gVisor, Docker or Linux. **Nothing limits a sandbox's
disk**: give Docker a disk of its own.

## Where secrets may be

| | Record | Log | Driver |
| --- | --- | --- | --- |
| File contents | Never | Never | Yes, to start the sandbox |
| Environment values | Never | Never | Yes, and `docker inspect` shows them |
| Egress key digests | Never | Never | Yes, and `docker inspect` shows them |
| A command, its input and its output | Never | Never | Yes |
| The API key | Never | Never | Never |

A record holds a digest of the request that leaves these out.

## Settings

The [README](../../README.md#try-it) lists every environment variable. With no `JAC_DEPLOY_KEY`, every
request is refused. With no `SANDJAC_DRIVER`, no sandbox can be made.
