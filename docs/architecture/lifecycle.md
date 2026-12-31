# Lifecycle

## States

```mermaid
stateDiagram-v2
    [*] --> starting: create
    starting --> running: the driver started it
    starting --> failed: the driver could not
    starting --> stopping: stop, expiry or restart
    running --> stopping: exit, stop or expiry
    running --> ended: lost
    stopping --> ended: removed
    failed --> [*]: an hour later
    ended --> [*]: an hour later
```

| State | Meaning | Holds room |
| --- | --- | --- |
| `starting` | Recorded, and its driver is starting it | Yes |
| `running` | The driver started it | Yes |
| `stopping` | To be removed. Tried again until the driver says it is gone | Yes |
| `ended` | Removed | No |
| `failed` | Never started. Whatever the driver made is removed | No |

`reason` says why it left `running` or `starting`:

| `reason` | Cause |
| --- | --- |
| `exited` | Its command ended. `exit_code` holds the code, if it is known |
| `stopped` | A caller deleted it |
| `expired` | Its time ran out |
| `lost` | The driver no longer has it |
| `sandjac restarted while it was starting` | Sandjac was killed during the start |
| Anything else | The driver's own reason for a failed start |

A driver that does not answer changes nothing. Only "gone" ends a sandbox.

## From create to removal

```mermaid
sequenceDiagram
    participant C as Caller
    participant A as API
    participant R as Records
    participant T as Driver thread
    participant D as Driver
    C->>A: PUT /v1/sandboxes/job-1
    A->>A: check the request and the room
    A->>R: write the record: starting
    A->>T: begin the start
    A-->>C: 201, starting
    T->>D: start
    D-->>T: started
    Note over R,T: each result reaches the record at the next tick
    T->>R: running
    loop every 2 seconds
        T->>D: inspect
        D-->>T: running
    end
    D-->>T: exited, code 0
    T->>R: stopping
    T->>D: stop
    D-->>T: gone
    T->>R: ended
    C->>A: GET /v1/sandboxes/job-1
    A-->>C: 200, ended, exit code 0
```

The caller reads the state until it is what they wait for. Nothing is pushed to them.

## What a start makes

```mermaid
flowchart LR
    a["Closed network"] --> b["Proxy's network"] --> c["Proxy, until it is ready"] --> d["Container"] --> e["Files"] --> f["Its command"]
```

The first three only if the request has `egress`. Each part carries this server's label and the
sandbox's name, so whatever a failed start or a killed server leaves is found and removed. A sandbox is
`ended` only when all of it is gone.

## How a create is decided

The checks run in this order. The first that matches is the answer.

| | If | Answer |
| --- | --- | --- |
| 1 | The name or the request is not valid | 400 `invalid` |
| 2 | The name has a record, made by the same request | 200, with the sandbox already there |
| 3 | The name has a record, made by another request | 409 `name_taken` |
| 4 | There is no driver, or it isolates less than was asked | 422 `isolation_unavailable` |
| 5 | A disk limit was asked, and the driver cannot enforce one | 422 `limit_unavailable` |
| 6 | There is no room | 503 `full` |
| 7 | A driver call for this name is still running | 409 `busy` |
| 8 | None of these | 201, `starting` |

## After a restart

Records are on disk, but the threads are not. The first ticks settle the difference.

```mermaid
flowchart TD
    up["Sandjac starts"] --> each{"Each live record"}
    each -- "starting" --> cut["Nobody is starting it:<br/>stopping"]
    each -- "running" --> look["Ask the driver"]
    each -- "stopping" --> again["Stop it again"]
    look -- "running" --> kept["Kept"]
    look -- "exited" --> stopping["stopping"]
    look -- "gone" --> lost["ended: lost"]
    look -- "no answer" --> later["Ask again later"]
    up --> sweep["List what the driver has"]
    sweep -- "no live record" --> stray["Removed"]
```

## Times

| What | How often or how long |
| --- | --- |
| Records are brought up to date | Every second |
| A sandbox is looked at, or its stop tried again | At most every 2 seconds |
| Sandboxes with no record are looked for | Every 60 seconds, and at the start |
| A proxy may take to be ready | 15 seconds, or the start fails |
| A command may take | What the caller says, up to 1 hour |
| A finished record is kept | 1 hour |
| The longest a sandbox may be given at once | 24 hours; extending it starts again from now |
