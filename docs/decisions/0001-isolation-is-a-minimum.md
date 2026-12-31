# 0001: Isolation is a minimum, and nothing is quietly lowered

**Status:** built, 31 December 2026

## Context

Hosts differ. One has only Docker, another has gVisor or KVM. A caller running hostile code must not
learn afterwards that it ran in something weaker than they asked for.

## Decision

```mermaid
flowchart LR
    none["none"] --> container["container"] --> gvisor["gvisor"] --> vm["vm"]
```

- `isolation` is the least the caller accepts, and has no default. A host may give more, never less.
- A limit the driver cannot enforce is refused, and so is a field nobody knows.

## Consequences

- A caller sees an error instead of a false sense of safety.
- `none` had to be a level, so that tests must ask for it by name.
- A caller must change its request to use a weaker host. That is intended.
