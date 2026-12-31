# Decisions

One page for each choice that would be costly to change, or that looks odd without its reason.

| | Decision | Status |
| --- | --- | --- |
| [0001](0001-isolation-is-a-minimum.md) | Isolation is a minimum, and nothing is quietly lowered | Built |
| [0002](0002-record-first-drivers-in-background.md) | Record first, and call drivers in the background | Built |
| [0003](0003-separate-programs.md) | The server, the proxy and the guest agent are separate programs | Built, but for the guest agent |
| [0004](0004-one-way-out.md) | A sandbox's only way out is a proxy | Built for containers |
| [0005](0005-gvisor-before-vms.md) | gVisor runs strangers' code, and plain Docker is for development | Built |
| [0006](0006-commands-through-docker-exec.md) | Commands in a container go through Docker's exec | Built |

To add one, take the next number and use the same headings. A decision that is replaced stays, and links
to the one that replaced it.
