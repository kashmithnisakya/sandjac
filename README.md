# Sandjac

An open-source sandbox host for running untrusted code, such as AI coding agents, written in
[Jac](https://www.jaseci.org/) with [exojac](https://github.com/exojac/exojac).

> **Status: design stage.** Nothing here runs a sandbox yet. Start with the
> [design](docs/DESIGN.md).

## What it will do

- Start, limit and remove sandboxes through a small HTTP API.
- Offer several levels of isolation behind that API: Docker, gVisor and Firecracker VMs.
- Let a sandbox reach only the addresses its caller lists.
- Refuse a request it cannot meet, instead of giving weaker isolation.

## Plan

| Version | Delivers |
| --- | --- |
| Spike | A Firecracker VM driven from exojac |
| v0.1 | The API and the Docker driver |
| v0.2 | gVisor, escape tests and a Kubernetes guide |
| v0.3 | Commands and files inside a sandbox |
| v0.4 | The Firecracker driver |
| v0.5 | Pause, resume and fast starts |

## Develop

Install [exojac](https://github.com/exojac/exojac), then:

```bash
exojac check sandjac
exojac run sandjac
```

## Thanks

[E2B](https://github.com/e2b-dev/infra) is the reference for the overall shape.

## Licence

[Apache-2.0](LICENSE)
