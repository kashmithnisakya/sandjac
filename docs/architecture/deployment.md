# Deployment

## Today

```mermaid
flowchart LR
    caller["Caller"] -- "HTTP + key<br/>127.0.0.1:8000" --> server
    subgraph machine["One Mac or Linux machine"]
        server["sandjac<br/>one program"]
        server --> data[("Records<br/>JAC_SANDJAC_DATA")]
        server --> process["Commands as plain processes<br/>the same user as Sandjac"]
    end
```

This is for development only: anyone with the key can run anything as Sandjac's user.

## Planned for v0.1

```mermaid
flowchart LR
    caller["Caller"] -- "HTTPS + key" --> tls
    subgraph trusted["Trusted: one Linux machine, with nothing else on it"]
        tls["Reverse proxy<br/>TLS"] --> server["sandjac"]
        server --> data[("Records")]
        server --> docker["Docker"]
        proxy["Egress proxy<br/>one per sandbox"]
        subgraph untrusted["Untrusted"]
            box["Sandbox container"]
        end
        docker --> box
        docker --> proxy
        box -- "its only way out" --> proxy
    end
    proxy -- "listed addresses only" --> net["Internet"]
    classDef planned stroke-dasharray: 5 5
    class tls,docker,proxy,box planned
```

| Who | Trusted | Because |
| --- | --- | --- |
| The machine's administrator | Yes | They own it |
| A caller with the key | Yes | **The key controls every sandbox on the machine** |
| Code in a sandbox | No | Assume it is hostile |

[Design, section 6](../DESIGN.md#6-security) has the threats and the defences.

## Where secrets may be

| | Record | Log | Driver |
| --- | --- | --- | --- |
| File contents, environment values | Never | Never | Yes, to start the sandbox |
| Egress key digests | Never | Never | Yes |
| The API key | Never | Never | Never |

A record holds a digest of the request that leaves these out.

## Settings

The [README](../../README.md#try-it) lists every environment variable. With no `JAC_DEPLOY_KEY`, every
request is refused. With no `SANDJAC_DRIVER`, no sandbox can be made.
