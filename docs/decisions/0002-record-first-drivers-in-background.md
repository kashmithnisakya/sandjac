# 0002: Record first, and call drivers in the background

**Status:** built, 31 December 2026

## Context

Starting a container or a VM can take seconds, or hang. Sandjac can also be killed at any moment, and
must leave nothing running that it does not know of.

## Decision

- A create writes the record **before** its driver starts, and answers `starting` at once.
- A driver is only called from a thread of its own, one at a time for a name.
- A tick every second compares the records with what the threads saw, and begins what is missing. After
  a restart the same tick does the recovery.

## Consequences

- A slow driver never holds up a request.
- A kill between the record and the start leaves a record to clean up after, not an unknown sandbox.
- Callers must read the state until it changes.
- A change can take a few seconds to show.

[Lifecycle](../architecture/lifecycle.md) shows the result.
