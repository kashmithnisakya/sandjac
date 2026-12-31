# Sandjac

An open-source sandbox host for running untrusted code, such as AI coding agents, written in
[Jac](https://www.jaseci.org/) with [exojac](https://github.com/exojac/exojac).

> **Status: early.** Sandboxes run in gVisor through Docker, with a proxy as their only way out, and the
> [escape tests](docs/architecture/deployment.md#escape-tests) pass. No outside review has been done.
> Start with the [architecture](docs/architecture/README.md).

## What it does

- Starts, limits and removes sandboxes through a small HTTP API.
- Runs commands in them, and reads and writes their files.
- Offers several levels of isolation behind that API: Docker and gVisor now, Firecracker VMs later.
- Lets a sandbox reach only the addresses its caller lists.
- Refuses a request it cannot meet, instead of giving weaker isolation.

## Documentation

[Architecture](docs/architecture/README.md) · [API](docs/api/README.md) ·
[Decisions](docs/decisions/README.md) · [Design and plan](docs/DESIGN.md)

## Plan

| Step | Delivers | |
| --- | --- | --- |
| 1 | The Docker driver, with gVisor | Built |
| 2 | The egress proxy | Built |
| 3 | Escape tests | Built |
| 4 | Flowline on Sandjac | Built, in Flowline's repository |
| 5 | Commands and files inside a sandbox | Built |
| 6 | The Firecracker driver | |
| 7 | Pause, resume and fast starts | |

## Try it

You need [exojac](https://github.com/exojac/exojac), Docker 28 or later and, for `gvisor`,
[gVisor](https://gvisor.dev/docs/user_guide/install/) set up as Docker's runtime `runsc`. Build the
proxy's image first, with `linux-aarch64` on an ARM machine:

```bash
exojac build egress --target linux-x86_64
docker build -f docker/egress.Dockerfile --build-arg PROGRAM=dist/egress-linux-x86_64 -t sandjac-egress .
docker pull debian:13-slim
```

Then start the server:

```bash
JAC_DEPLOY_KEY=dev SANDJAC_DRIVER=gvisor exojac run sandjac
```

On a Mac there is no gVisor. `SANDJAC_DRIVER=docker SANDJAC_ALLOW_CONTAINER=1` runs plain containers,
which share the kernel: **for development only, never for a stranger's code**. Ask for
`"isolation": "container"` below.

In another terminal:

```bash
curl -X PUT -H 'x-jac-key: dev' http://127.0.0.1:8000/v1/sandboxes/hello -d '{
  "image": "debian:13-slim", "isolation": "gvisor", "expires_in_seconds": 600,
  "limits": {"memory_mb": 256, "cpus": 1, "processes": 64},
  "command": ["sleep", "600"]}'
```

Once it is `running`, run a command in it:

```bash
curl -X POST -H 'x-jac-key: dev' http://127.0.0.1:8000/v1/sandboxes/hello/commands -d '{
  "command": ["uname", "-a"], "stream": true}'
```

```bash
curl -H 'x-jac-key: dev' http://127.0.0.1:8000/v1/sandboxes/hello
```

| Variable | Sets | If missing |
| --- | --- | --- |
| `JAC_DEPLOY_KEY` | The API key | Every request is refused |
| `JAC_SANDJAC_LISTEN` | The address it listens on | `127.0.0.1:8000` |
| `JAC_SANDJAC_DATA` | Where records are kept | `.jac/data/sandjac` |
| `SANDJAC_DRIVER` | The driver: `gvisor`, `docker` (also needs `SANDJAC_ALLOW_CONTAINER=1`) or `fake` (also needs `SANDJAC_ALLOW_FAKE=1`) | No sandbox can be made |
| `SANDJAC_EGRESS_IMAGE` | The egress proxy's image | `sandjac-egress` |
| `SANDJAC_INSTANCE` | A name for this server, if two share one Docker | Its data's folder |
| `DOCKER_HOST` | Docker's socket, as `unix://<path>` | Docker Desktop's, else `/var/run/docker.sock` |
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

With a driver and the attack script it tests real sandboxes, and attacks one from inside:

```bash
dist/gate-linux-x86_64 dist/sandjac-linux-x86_64 gvisor escape/attack.sh
```

`SANDJAC_TEST_DOCKER=1 exojac test drivers/container.jac` tests the driver alone.

## Thanks

[E2B](https://github.com/e2b-dev/infra) is the reference for the overall shape.

## Licence

[Apache-2.0](LICENSE)
