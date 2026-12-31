# Architecture

Sandjac is one server on one machine. A caller asks it over HTTP for a sandbox. It keeps a record of
each one, and has a driver start, watch and remove it.

> **Nothing isolates code yet.** The only driver so far is the fake one, for tests. Dashed parts are
> planned.

## System

```mermaid
flowchart LR
    caller["Caller"] -- "HTTP + key" --> api
    subgraph server["Sandjac server"]
        api["API"] --> keep["Records, room<br/>and expiry"]
        keep --> pick{"Driver"}
        pick --> fake["Fake driver"]
        pick -.-> container["Container driver<br/>v0.1"]
        pick -.-> vm["Firecracker driver<br/>v0.4"]
    end
    keep --> db[("Records<br/>SQLite")]
    fake --> process["Plain process<br/>no isolation"]
    container -.-> box["Container"]
    vm -.-> machine["VM"]
    box -.-> egress["Egress proxy<br/>v0.1"]
    machine -.-> egress
    egress -.-> net["Listed<br/>addresses"]
    classDef planned stroke-dasharray: 5 5
    class container,vm,box,machine,egress,net planned
```

## Modules

An arrow points from a module to one it uses. The wires are in [archwire.jac](../../archwire.jac).

```mermaid
flowchart TD
    api["api"] --> keep["core.keep"]
    api --> spec["core.spec"]
    keep --> spec
    keep --> pick["drivers.pick"]
    keep --> base["drivers.base"]
    pick --> fake["drivers.fake"]
    pick --> base
    fake --> base
    fake --> spec
    base --> spec
    gate["gate<br/>a separate program"] -. "HTTP" .-> api
```

| Module | Job |
| --- | --- |
| [api](../../api.jac) | Turns HTTP into calls, and answers into status codes. Refuses unknown fields |
| [core.spec](../../core/spec.jac) | What a caller may ask for, and the checks on it |
| [core.keep](../../core/keep.jac) | Records, room, expiry, recovery, and the threads that call a driver |
| [drivers.base](../../drivers/base.jac) | What every driver provides |
| [drivers.pick](../../drivers/pick.jac) | Chooses the driver from the environment |
| [drivers.fake](../../drivers/fake.jac) | Runs a command as a plain process, for tests |
| [gate](../../gate.jac) | Tests the built server from outside, over HTTP |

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

## Next

- [Lifecycle](lifecycle.md): a sandbox from request to removal
- [Deployment](deployment.md): what runs where, and who is trusted
