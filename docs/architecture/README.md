# Architecture

Sandjac is one server on one machine. A caller asks it over HTTP for a sandbox. It keeps a record of
each one, and has a driver start, watch and remove it.

> Dashed parts are planned.

## System

```mermaid
flowchart LR
    caller["Caller"] -- "HTTP + key" --> api
    subgraph server["Sandjac server"]
        api["API"] --> keep["Records, room<br/>and expiry"]
        keep --> pick{"Driver"}
        pick --> fake["Fake driver"]
        pick --> container["Container driver<br/>gVisor, or plain Docker"]
        pick -.-> vm["Firecracker driver"]
    end
    keep --> db[("Records<br/>SQLite")]
    fake --> process["Plain process<br/>no isolation"]
    container --> docker["Docker"]
    docker --> box["Container<br/>one per sandbox"]
    docker --> egress["Egress proxy<br/>one per sandbox"]
    vm -.-> machine["VM"]
    box --> egress
    machine -.-> egress
    egress --> net["Listed<br/>addresses"]
    classDef planned stroke-dasharray: 5 5
    class vm,machine planned
```

## Modules

An arrow points from a module to one it uses. The wires are in [archwire.jac](../../archwire.jac).

```mermaid
flowchart TD
    api["api"] --> keep["core.keep"]
    api --> run["core.run"]
    api --> spec["core.spec"]
    run --> keep
    run --> spec
    run --> pick
    keep --> spec
    keep --> pick["drivers.pick"]
    keep --> base["drivers.base"]
    pick --> fake["drivers.fake"]
    pick --> container["drivers.container"]
    container --> engine["drivers.engine"]
    container --> base
    container --> spec
    pick --> base
    fake --> base
    fake --> spec
    base --> spec
    gate["gate<br/>a separate program"] -. "HTTP" .-> api
    main["egress.main<br/>a separate program"] --> door["egress.door"]
    container -. "starts, in Docker" .-> main
```

| Module | Job |
| --- | --- |
| [api](../../api.jac) | Turns HTTP into calls, and answers into status codes. Refuses unknown fields |
| [core.spec](../../core/spec.jac) | What a caller may ask for, and the checks on it |
| [core.keep](../../core/keep.jac) | Records, room, expiry, recovery, and the threads that call a driver |
| [core.run](../../core/run.jac) | Commands and files in a running sandbox, and how much of their output is kept |
| [drivers.base](../../drivers/base.jac) | What every driver provides |
| [drivers.pick](../../drivers/pick.jac) | Chooses the driver from the environment |
| [drivers.fake](../../drivers/fake.jac) | Runs a command as a plain process, for tests |
| [drivers.container](../../drivers/container.jac) | A sandbox as a container, its two networks and its proxy, in gVisor or plain Docker |
| [drivers.engine](../../drivers/engine.jac) | Docker's own API, over its Unix socket |
| [egress.door](../../egress/door.jac), [egress.main](../../egress/main.jac) | The proxy: a program of its own that reaches only the addresses it is given |
| [gate](../../gate.jac) | Tests the built server from outside, over HTTP, and attacks it from inside a sandbox |

## Inside the server

Requests only read and change records. Threads in the background talk to the driver, and a tick every
second brings the two together ([why](../decisions/0002-record-first-drivers-in-background.md)).

```mermaid
flowchart LR
    request["Request"] -- "reads, changes" --> records[("Records")]
    request -- "create" --> threads["Driver threads<br/>one at a time for a name"]
    tick["Tick<br/>every second"] -- "begins a look or a stop" --> threads
    threads -- "calls" --> driver["Driver"]
    threads -- "leave what they saw" --> work["WORK<br/>in memory"]
    work -- "read by" --> tick
    tick -- "applies it" --> records
```

A command is different: its request waits for it. A thread of its own talks to the driver and hands over
the output in pieces, at most 16 at a time, so a slow reader slows the command and not the server's
memory. At most 32 run at once.

```mermaid
sequenceDiagram
    participant C as Caller
    participant A as Request
    participant T as Command thread
    participant D as Docker
    C->>A: POST /v1/sandboxes/job-1/commands
    A->>A: is it running, and is there a slot?
    A->>T: begin
    T->>D: exec, with the input
    loop as it is made
        D-->>T: output
        T-->>A: a piece
        A-->>C: a piece, if streamed
    end
    T->>D: how did it end?
    T-->>A: exit code
    A-->>C: exit code, and all output if not streamed
```

## Next

- [Lifecycle](lifecycle.md): a sandbox from request to removal
- [Deployment](deployment.md): what runs where, and who is trusted
