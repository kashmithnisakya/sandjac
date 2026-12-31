# 0005: gVisor runs strangers' code, and plain Docker is for development

**Status:** built, 31 December 2026

## Context

Sandjac must run code from strangers. A plain container shares the machine's kernel, so one kernel bug
is a way out. A Firecracker VM has a kernel of its own but needs KVM, a safe way to build disks, and an
agent inside. Both were tried with Flowline's image and agents before this was decided.

| | gVisor | Firecracker |
| --- | --- | --- |
| The agents, git and the proxy | Work | Work |
| Start | As a plain container | 0.8 s |
| Pause and resume | Not planned | 11.5 s to save 2 GB, 0.06 s to resume |
| Needs | Any Linux machine | KVM |

## Decision

- gVisor comes first, through Docker, and is the driver for untrusted code.
- Plain Docker needs `SANDJAC_ALLOW_CONTAINER=1` as well, as the fake driver needs its own.
- Firecracker follows behind the same interface, and must pass the same escape tests.

## Consequences

- The proxy runs outside gVisor, where it could not look up names.
- gVisor's own threads count against Docker's process limit, and reaching that one can end the sandbox.
  So the limit a caller asks for is set inside, and Docker's is twice that and 256 more.
- Disk is not limited until there are VMs.
