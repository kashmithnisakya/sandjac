# Sandjac: design

*31 December 2026.* The goals, what is still to be built, and the open questions. For the code as it is
now, read the [architecture](architecture/README.md) and the [API](api/README.md).

Sandjac is an open-source sandbox host, written in Jac with
[exojac](https://github.com/exojac/exojac). A program asks it over HTTP for a sandbox, an
isolated Linux environment to run untrusted code such as a coding agent, and Sandjac starts it,
limits it, controls what it can reach, and removes it.

[E2B](https://github.com/e2b-dev/infra) is the reference for the overall shape.
[Flowline](https://github.com/kashmithnisakya/flowline-neojac) is the first user.

## 1. Goals

| Goal | Meaning |
| --- | --- |
| One small API, several kinds of isolation | The caller's code is the same on Docker, gVisor and Firecracker |
| Closed by default | A sandbox reaches only the addresses its caller lists |
| Never weaker than asked | A limit or an isolation level the host cannot provide is refused, never ignored |
| Easy to run | One program on one Linux machine, with no outside database |
| Generic | No knowledge of Flowline, git, or any AI provider |

**Not goals for version 1:** many machines, a hosted service, billing, a dashboard, GPUs, public
URLs into a sandbox, or compatibility with E2B's SDKs.

## 2. Overview

```mermaid
flowchart LR
    caller["Caller<br/>(Flowline)"] -- "HTTP + key" --> api
    subgraph host["Sandbox host: one Linux machine"]
        api["API"] --> core["Core<br/>records, limits, expiry"]
        core --> driver{"Driver"}
        driver --> c["Container driver<br/>Docker, runc or gVisor"]
        driver --> v["VM driver<br/>Firecracker"]
        c --> box1["Sandbox"]
        v --> box2["Sandbox"]
        box1 --> egress["Egress proxy<br/>one per sandbox"]
        box2 --> egress
    end
    egress -- "listed addresses only" --> net["Internet"]
```

| Part | Job |
| --- | --- |
| **API** | Checks the key and the request |
| **Core** | Keeps records, decides whether there is room, ends expired sandboxes, cleans up after a restart |
| **Driver** | Starts, inspects and stops one kind of sandbox |
| **Egress proxy** | The only way out. Starts from Flowline's `bridge/egress.jac` |
| **Guest agent** | Runs inside the sandbox from v0.3: commands and files, and later the VM's start-up |

These are [separate programs](decisions/0003-separate-programs.md) of one project.

## 3. API

The [API reference](api/README.md) has what is built. Still to come:

| Request | Does | From |
| --- | --- | --- |
| Run a command, stream its output, read and write files | Uses the guest agent | v0.3 |
| `POST /v1/sandboxes/{name}/pause` and `/resume` | VM driver only. Adds the state `paused` | v0.5 |

### What exojac's server means for the API

| Fact | Decision |
| --- | --- |
| An untagged endpoint takes only the deployment key (`x-jac-key`) | Use it as the API key in v0.1 |
| A route can take the whole request and give the whole reply | Every route does, which gives real status codes and allows streaming |
| A request body is at most 16 MiB | Larger files are sent in parts |
| At most 256 calls run at once, and a stream holds one | Limit open streams, and keep room for stop requests |

## 4. Drivers

[drivers/base.jac](../drivers/base.jac) is the interface. `inspect` separates "gone" from "the driver did
not answer", so a Docker hiccup is never read as a dead sandbox.

| | Fake | Container | Container + gVisor | Firecracker |
| --- | --- | --- | --- | --- |
| Isolation level | none | `container` | `gvisor` | `vm` |
| Kernel | host's | host's | gVisor's, in user space | its own |
| Disk limit | no | not by default | not by default | yes |
| Pause and resume | no | no | not planned | v0.5 |
| Needs | nothing | Docker 28+ | Docker 28+, `runsc` | Linux with KVM |
| Used for | tests | trusted teams, Mac development | untrusted code | untrusted code |

The fake driver runs commands as plain processes. It needs `SANDJAC_ALLOW_FAKE=1` as well as
`SANDJAC_DRIVER=fake`, and `/v1/host` reports it.

### 4.1 Container driver (v0.1, gVisor in v0.2)

This is Flowline's `docker_steps`, made generic. It keeps:

- one internal network per sandbox, plus a second one that only its proxy joins;
- all capabilities dropped except those listed, `no-new-privileges`, and memory, CPU and process
  limits;
- files copied in before the start, images never pulled during a start, and labels for cleaning up.

Two changes:

1. **The proxy is reached without Docker's DNS.** Start the proxy, read its address on the internal
   network, and pass `--add-host=egress:<address>` to the sandbox. gVisor is known to have trouble
   with Docker's built-in DNS, so this avoids the question. It works on Docker's normal runtime
   (section 10); gVisor is to be confirmed in v0.2.
2. **`--runtime=runsc`** when `gvisor` is asked for.

Kata Containers could be added the same way. It is left out because Firecracker covers `vm`.

### 4.2 VM driver (v0.4)

```mermaid
flowchart LR
    subgraph vm["Firecracker VM: no network card"]
        work["Workload"] -- "HTTP proxy on 127.0.0.1" --> guest["Guest agent"]
    end
    guest -- "vsock" --> sock["This VM's Unix socket"]
    sock --> proxy["Egress proxy,<br/>this VM's rules"]
    proxy --> net["Listed addresses"]
    core["Core"] -- "vsock: files, start, stop" --> guest
```

**The VM gets no network card.** Everything already leaves through an HTTP proxy, so the guest agent
passes proxy connections to the host over vsock. This removes TAP devices, bridges and firewall
rules, and leaves no other network path to misconfigure. The cost is that programs that ignore proxy
settings have no network, which is also true of Flowline's sandbox today.

- **Disk:** the image becomes a read-only ext4 file, built once per digest. Each sandbox adds its own
  writable disk of `disk_mb`, joined with overlayfs.
- **Start:** the guest agent is the VM's first process. It mounts the disks, receives the files and
  command over vsock, starts the workload as its user, and collects finished processes.
- **Host side:** every VM starts through Firecracker's `jailer`, with its own user, chroot and
  cgroup.
- **Versions:** Firecracker 1.19 with a 6.18 kernel on both sides, pinned by checksum. Firecracker's
  minimum support date for a 6.1 guest passed in September 2026.

### 4.3 Pause, resume and fast starts (v0.5)

| Use | How | Rule |
| --- | --- | --- |
| **Pause** while a person decides | Save memory and disk, end the VM, load it later | Each snapshot is resumed once, then deleted |
| **Fast start** | Save one VM per image after its agent is up, start many from it | Taken before any file, key or workload enters |

- Firecracker's docs call resuming one state more than once insecure unless unique values stay
  unique. That is why the two uses have separate rules.
- A paused snapshot holds the sandbox's secrets. It is kept on an encrypted disk whose key exists only
  in memory, so a host reboot loses paused sandboxes.
- Open connections break on resume. The guest agent corrects the clock, and workloads must reconnect.
- Expiry keeps counting while paused. The caller extends it.
- Snapshots stay on the machine that made them.

## 5. Records and recovery

Built: see the [lifecycle](architecture/lifecycle.md). Two parts wait for a real driver:

- **Each server labels what it makes.** Two servers on one Docker must not remove each other's sandboxes
  as strays.
- **Disk counts as room** once a driver can limit it.

## 6. Security

**Assume the code in a sandbox is hostile.** Callers holding the API key are trusted, and so is the
host's administrator.

| Threat | Defence | What remains |
| --- | --- | --- |
| Escape through the kernel | gVisor or a VM | `container` shares the host's kernel, and `/v1/host` says so |
| Reaching the local network or cloud metadata | No route out but the proxy, which refuses private addresses unless listed | A listed address is reachable |
| Sending data out | The address list | Data can be sent to any listed address, since the proxy cannot see inside TLS |
| One sandbox reaching another | Separate networks, or no network card | |
| Filling the machine | Memory, CPU, process and time limits; disk limits on VMs | Containers have no disk limit: give Docker its own disk |
| Stealing secrets from the host | Not logged, recorded or shown by `docker inspect` | The workload can read what it is given |
| A stolen API key | Private network and TLS | **The key controls every sandbox on the host** |

- **Sandjac effectively has root:** access to Docker is equal to root, and `jailer` needs it. Run it
  on a machine with nothing else on it, and never beside the caller's database.
- **TLS** comes from a reverse proxy in v0.1. Sandjac listens on `127.0.0.1` by default.
- **`env` is visible in `docker inspect`.** Secrets belong in `files`, and the docs must say so.
- **Every driver passes the same escape tests** before release, based on Flowline's sandbox review.
- The repository needs a `SECURITY.md` with a private way to report problems.

## 7. Flowline as the first user

| Flowline today | With Sandjac |
| --- | --- |
| `FLOWLINE_SANDBOX=docker` | Adds `FLOWLINE_SANDBOX=sandjac`, with an address and a key |
| `start_sandbox(job)` | `PUT /v1/sandboxes/{sandbox_name}` with `job.json` as a file |
| `sandbox_alive(name)` | `GET …`, state is `running` |
| `stop_sandbox(name)` | `DELETE …` |
| `way_out(job)` | Becomes the `egress` list |
| Makes the proxy key inside `docker_start` | Still made by Flowline, which sends only its digest in `egress` |
| Rewrites a local address to `host.docker.internal` | Same idea, for a server on the sandbox's own machine |

The bridge, its image, git and the model keys stay in Flowline. Its Docker host stays until Sandjac
has passed the same tests. Flowline on Kubernetes then needs only Sandjac's address and key.

## 8. Repository

```text
sandjac/
  jac.toml  archwire.jac
  api.jac    the HTTP API
  core/      the request's checks; records, room, expiry, recovery
  drivers/   the interface, fake; later container and firecracker
  gate.jac   drives the built server over HTTP
  egress/    the proxy (to come)
  guest/     the agent inside a sandbox (v0.3)
  client/    a small Jac client (v0.3)
  docs/      architecture, API, decisions and this design
```

- **Rules:** exojac's own, as in Flowline: bodies in `impl/`, explanations in `notes/`, wiring in
  `archwire.jac`. exojac bugs are reported upstream, not worked around.
- **Licence:** Apache-2.0. It includes a patent grant and matches E2B and Firecracker.
  Flowline's code is MIT, and its copyright notice moves with whatever is copied. Any code taken from
  E2B keeps its notices.
- **Development on a Mac:** the fake and container drivers. Firecracker needs a Linux machine with KVM.

## 9. Milestones

| Version | Delivers | Done when |
| --- | --- | --- |
| **Spike** | A hand-built Firecracker VM, driven by a small exojac program | It boots, answers over vsock, and an HTTPS request passes through the vsock proxy |
| **v0.1** | API, core, container driver, proxy | A real Flowline run finishes through it; killing Sandjac mid-run leaves nothing behind |
| **v0.2** | gVisor, escape tests, Kubernetes guide | The escape tests pass on gVisor; Flowline in a cluster completes a run |
| **v0.3** | Guest agent: commands, output, files; Jac client | A program can run a command and read its output and files, with no custom image |
| **v0.4** | Firecracker driver | The same driver and escape tests pass, and a disk limit holds |
| **v0.5** | Pause, resume, fast starts | A paused run continues correctly; no secret is found in a fast-start snapshot |

The spike comes first because v0.4 and v0.5 depend on it. If it fails, v0.1 to v0.3 are still useful.

## 10. Checked, and still open

**Checked on 31 December 2026**

- An exojac 0.8.11 program containing Unix socket, vsock and `ioctl` calls **compiles** for Linux on
  x86-64 and ARM, and the ARM one starts on Linux. The calls themselves have not been run.
- The driver interface in section 4 compiles, with a fake driver behind it.
- **Reaching the proxy by address works** on Docker 29 with the normal runtime, using Flowline's bridge
  image: a listed address connected, an unlisted one got `403`, and a direct connection had no route.
- The exojac test program is about 20 MB and dynamically linked to glibc. So **images need glibc**: Debian and
  Ubuntu are fine, Alpine is not.
- Firecracker's vsock and snapshot behaviour above is from its current documentation.

**To find out**

| Question | Where |
| --- | --- |
| Do Claude's and Codex's agents, and the two-user setup, work under gVisor? | v0.2 |
| Can exojac's program be a VM's first process, with the mounts and signals that needs? | Spike |
| Is the vsock proxy fast enough for large git clones? | Spike |
| How fast are cold and snapshot starts? No target is set until measured | v0.4, v0.5 |
| Can CI run Firecracker, or is a dedicated KVM machine needed? | Before v0.4 |

**To decide**

- **The Linux machine** for Firecracker work.
