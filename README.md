# Sandjac

An open-source sandbox host for running untrusted code, such as AI coding agents, written in
[Jac](https://www.jaseci.org/) with [exojac](https://github.com/exojac/exojac).

> **Status: early.** The API, the records and a fake driver for tests work. Nothing here isolates
> code yet: the Docker driver comes next. Start with the [architecture](docs/architecture/README.md).

## What it will do

- Start, limit and remove sandboxes through a small HTTP API.
- Offer several levels of isolation behind that API: Docker, gVisor and Firecracker VMs.
- Let a sandbox reach only the addresses its caller lists.
- Refuse a request it cannot meet, instead of giving weaker isolation.

## Documentation

[Architecture](docs/architecture/README.md) · [API](docs/api/README.md) ·
[Decisions](docs/decisions/README.md) · [Design and plan](docs/DESIGN.md)

## Plan

| Version | Delivers |
| --- | --- |
| Spike | A Firecracker VM driven from exojac |
| v0.1 | The API and the Docker driver |
| v0.2 | gVisor, escape tests and a Kubernetes guide |
| v0.3 | Commands and files inside a sandbox |
| v0.4 | The Firecracker driver |
| v0.5 | Pause, resume and fast starts |

## Try it

The fake driver runs commands as plain processes on your machine, with **no isolation**. Use it for
development only. Install [exojac](https://github.com/exojac/exojac), then:

```bash
JAC_DEPLOY_KEY=dev SANDJAC_DRIVER=fake SANDJAC_ALLOW_FAKE=1 exojac run sandjac
```

In another terminal:

```bash
curl -X PUT -H 'x-jac-key: dev' http://127.0.0.1:8000/v1/sandboxes/hello -d '{
  "image": "none", "isolation": "none", "expires_in_seconds": 60,
  "limits": {"memory_mb": 64, "cpus": 1, "processes": 8},
  "command": ["/bin/sh", "-c", "sleep 5; exit 3"]}'
```

```bash
curl -H 'x-jac-key: dev' http://127.0.0.1:8000/v1/sandboxes/hello
```

| Variable | Sets | If missing |
| --- | --- | --- |
| `JAC_DEPLOY_KEY` | The API key | Every request is refused |
| `JAC_SANDJAC_LISTEN` | The address it listens on | `127.0.0.1:8000` |
| `JAC_SANDJAC_DATA` | Where records are kept | `.jac/data/sandjac` |
| `SANDJAC_DRIVER` | The driver. Only `fake` so far, which also needs `SANDJAC_ALLOW_FAKE=1` | No sandbox can be made |
| `SANDJAC_MEMORY_MB` | Memory to share among sandboxes | Three quarters of the machine's |
| `SANDJAC_MAX_SANDBOXES` | The most at once | 64 |

## Test

```bash
exojac check sandjac
exojac test
exojac build
```

The gate drives the built server over HTTP. On Linux the names end in `linux-x86_64` or
`linux-aarch64`:

```bash
dist/gate-macos-aarch64 dist/sandjac-macos-aarch64
```

## Thanks

[E2B](https://github.com/e2b-dev/infra) is the reference for the overall shape.

## Licence

[Apache-2.0](LICENSE)
