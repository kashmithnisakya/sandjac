# 0006: Commands in a container go through Docker's exec

**Status:** built, 31 December 2026

## Context

The first design put a guest agent in every sandbox to run commands and move files. A container already
has a way in: Docker's exec, which gVisor supports. Docker's file copy is no use for a running gVisor
sandbox, which can keep its changes where Docker does not look.

## Decision

- The container driver runs commands with exec, and files are read and written by commands.
- `timeout`, inside the sandbox, ends a command. The server stops listening 10 seconds after that.
- The guest agent waits for the VM driver, which has no other way in. The API stays the same.

## Consequences

- No program of Sandjac's is in a container, and nothing is copied into each one.
- The image needs `timeout`, `sh` and `cat`.
- Code in the sandbox can replace those. It then misleads only whoever reads its own output.
