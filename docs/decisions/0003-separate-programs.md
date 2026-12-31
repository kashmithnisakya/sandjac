# 0003: The server, the proxy and the guest agent are separate programs

**Status:** agreed, 31 December 2026. Only the server exists.

## Context

The first design had one program with three modes. exojac keeps records on disk only for a program that
does nothing but serve. One that has an entry of its own and then serves keeps them in memory.

## Decision

Each is a program of its own, built from this project.

## Consequences

- The server's records survive a restart.
- The proxy and the guest agent, which stand next to untrusted code, hold none of the server's code.
- A release is several files, which must be of the same version.
