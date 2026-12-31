# API

Every request needs the deployment's key in the `x-jac-key` header. Bodies are JSON. Times are seconds
since 1970.

| Request | Does | Success |
| --- | --- | --- |
| [`PUT /v1/sandboxes/{name}`](#create) | Creates a sandbox, or answers the one already there | 201 new, 200 there |
| [`GET /v1/sandboxes/{name}`](#read) | Its state | 200 |
| [`GET /v1/sandboxes`](#read) | All of them, by name | 200 |
| [`POST /v1/sandboxes/{name}/extend`](#extend) | Moves its expiry | 200 |
| [`DELETE /v1/sandboxes/{name}`](#delete) | Stops and removes it | 200 |
| [`GET /v1/host`](#host) | The driver, and the free room | 200 |

[Design, section 3](../DESIGN.md#3-api) has the requests still to come.

## Create

`PUT /v1/sandboxes/job-1`

```json
{
  "image": "debian:13",
  "isolation": "none",
  "command": ["/bin/sh", "-c", "cat work/task.txt"],
  "env": {"LANG": "C.UTF-8"},
  "files": [{"path": "/work/task.txt", "content_base64": "aGVsbG8K", "mode": "0400"}],
  "limits": {"memory_mb": 512, "cpus": 1, "processes": 64},
  "expires_in_seconds": 600
}
```

It answers at once with `starting`. [Read](#read) the sandbox until it is `running` or has ended.

| Field | Required | Rule |
| --- | --- | --- |
| `image` | Yes | An image's name, up to 255 characters |
| `isolation` | Yes | The least you accept: `none`, `container`, `gvisor` or `vm` |
| `limits.memory_mb` | Yes | 16 or more |
| `limits.cpus` | Yes | More than 0, up to 1024 |
| `limits.processes` | Yes | 1 or more |
| `limits.disk_mb` | | Refused if the driver cannot enforce it |
| `expires_in_seconds` | Yes | 1 to 86400 |
| `command` | | Empty means the image's own |
| `env` | | Names are letters, digits and `_`, and do not start with a digit |
| `files[].path` | Yes | Absolute, with no empty part, `.` or `..`. No two files share one |
| `files[].content_base64` | Yes | Base64 |
| `files[].mode` | | Octal. `0600` if left out |
| `files[].uid`, `files[].gid` | | 0 if left out |
| `capabilities` | | Among `SETUID`, `SETGID`, `SETPCAP` and `KILL` |
| `egress[].address` | Yes | A host and a port, such as `example.com:443`. No two rules share one |
| `egress[].private` | | `true` permits an address on a private network |
| `egress[].key_sha256` | | 64 lowercase hex digits: only a holder of that key may use the address |

- **The name is yours:** 1 to 63 of `a-z`, `0-9` and `-`, starting with a letter or digit.
- **Repeating a create is safe.** The same request gets the sandbox already there, even one that has
  ended. File contents, environment values and egress keys are not compared.
- **A name is free again** an hour after its sandbox ends, when its record goes.
- **An unknown field is refused,** so a misspelled limit is never taken for no limit.
- **The body is at most 16 MiB.**

> **The fake driver** ignores `image`, `capabilities`, `egress`, the files' owners, and every limit but
> the expiry. It needs a `command`, which starts in the sandbox's own folder. Files go under that
> folder too, so the command above reads `work/task.txt` where a real sandbox would read
> `/work/task.txt`.

## Read

`GET /v1/sandboxes/job-1`

```json
{
  "sandbox": {
    "name": "job-1",
    "state": "ended",
    "driver": "fake",
    "isolation": "none",
    "made_at": 1798701271,
    "expires_at": 1798701871,
    "reason": "exited",
    "exit_code": 0,
    "ended_at": 1798701276
  }
}
```

`GET /v1/sandboxes` answers `{"sandboxes": [...]}`. [Lifecycle](../architecture/lifecycle.md#states)
explains `state` and `reason`. `isolation` is what the sandbox got, which may be more than was asked.
`exit_code` and `ended_at` are `null` until they are known.

## Extend

`POST /v1/sandboxes/job-1/extend`

```json
{"seconds": 600}
```

It now expires that many seconds **from now**, 1 to 86400, so this can also shorten its time. An unknown
field is ignored here.

## Delete

`DELETE /v1/sandboxes/job-1`

It answers with `stopping`, and the sandbox is removed soon after. It is safe to repeat. The record stays
for an hour.

## Host

`GET /v1/host`

```json
{
  "features": {"driver": "fake", "isolation": "none", "disk_limit": false, "pause": false},
  "total": {"sandboxes": 64, "memory_mb": 12288},
  "free": {"sandboxes": 63, "memory_mb": 11776}
}
```

`features` is `null` if the host has no driver. Free room counts the memory promised to sandboxes, not
what they use.

## Errors

```json
{"problem": {"code": "full", "message": "this host has no room for the sandbox now"}}
```

| Status | `code` | Meaning | Try again |
| --- | --- | --- | --- |
| 400 | `invalid` | The request is wrong. `message` says how | After changing it |
| 403 | exojac's own reply | The key is missing or wrong | With the right key |
| 404 | `not_found` | No sandbox of this name | |
| 409 | `name_taken` | Another request made this name's sandbox | With another name |
| 409 | `busy` | The last sandbox of this name is still being removed | Soon |
| 409 | `ended` | It has ended or is stopping, so it cannot be extended | |
| 422 | `isolation_unavailable` | The host cannot isolate this well, or has no driver | On another host |
| 422 | `limit_unavailable` | The host cannot enforce this limit | Without it, or on another host |
| 503 | `full` | No room now. Sandjac has no queue | Later |
