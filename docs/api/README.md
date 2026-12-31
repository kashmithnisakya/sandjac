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
| [`POST /v1/sandboxes/{name}/commands`](#commands) | Runs a command in it | 200 |
| [`PUT /v1/sandboxes/{name}/files`](#files) | Writes a file in it | 200 |
| [`GET /v1/sandboxes/{name}/files`](#files) | Reads a file in it | 200 |
| [`GET /v1/host`](#host) | The driver, and the free room | 200 |

[Design, section 3](../DESIGN.md#3-api) has the requests still to come.

## Create

`PUT /v1/sandboxes/job-1`

```json
{
  "image": "debian:13",
  "isolation": "gvisor",
  "command": ["/bin/sh", "-c", "cat /work/task.txt"],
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
> folder too, so the command above would read `work/task.txt`. It runs no commands afterwards.

## Read

`GET /v1/sandboxes/job-1`

```json
{
  "sandbox": {
    "name": "job-1",
    "state": "ended",
    "driver": "gvisor",
    "isolation": "gvisor",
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

## Commands

`POST /v1/sandboxes/job-1/commands`

```json
{
  "command": ["python3", "-c", "print(1 + 1)"],
  "env": {"LANG": "C.UTF-8"},
  "cwd": "/work",
  "user": "1000:1000",
  "stdin_base64": "",
  "timeout_seconds": 60,
  "stream": false
}
```

| Field | Required | Rule |
| --- | --- | --- |
| `command` | Yes | A program and its arguments. No shell reads them |
| `env` | | As in a create |
| `cwd` | | An absolute path. The image's own if left out |
| `user` | | A name or number, and may have `:` and a group's number. The image's own if left out |
| `stdin_base64` | | Its input, in base64 |
| `timeout_seconds` | | 1 to 3600. 60 if left out |
| `stream` | | `true` sends the output as it is made |

```json
{
  "command": {
    "exit_code": 0, "timed_out": false, "why": "",
    "stdout_base64": "Mgo=", "stderr_base64": "", "truncated": false
  }
}
```

- `exit_code` is `null` if it ran out of time. `truncated` says that more than 1 MiB of either output came,
  and the rest was dropped.
- **Streamed,** the reply is `text/event-stream`: events `stdout` and `stderr` with `data_base64`, then
  one `end` with `exit_code`, `timed_out` and `why`. Nothing is dropped.
- At its time the command and its process group are killed. What it moved to another group goes on until
  the sandbox ends. So does a command whose caller has gone, until its time.
- The image needs `timeout`, and for files `sh` and `cat`. Debian, Ubuntu and Alpine have them.

## Files

`PUT /v1/sandboxes/job-1/files` takes one file, as in a create, and replaces what is there:

```json
{"path": "/work/a.txt", "content_base64": "aGVsbG8K", "mode": "0644", "uid": 1000, "gid": 1000}
```

`GET /v1/sandboxes/job-1/files?path=/work/a.txt&user=1000` answers with its content:

```json
{"file": {"path": "/work/a.txt", "size": 6, "content_base64": "aGVsbG8K"}}
```

- It is written as its `uid`, and read as `user`, the image's own if left out. **Root in a sandbox may
  not pass over a file's mode**, so name the user who may write or read it.
- Missing folders are made. A write that fails leaves the old file.
- A file is read up to 10 MiB. A write is held by the 16 MiB a body may have.

## Host

`GET /v1/host`

```json
{
  "features": {
    "driver": "gvisor", "isolation": "gvisor",
    "disk_limit": false, "pause": false, "commands": true
  },
  "total": {"sandboxes": 64, "memory_mb": 12288},
  "free": {"sandboxes": 63, "memory_mb": 11776}
}
```

`commands` says whether it can run [commands](#commands). `features` is `null` if the host has no driver. Free room counts the memory promised to sandboxes, not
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
| 404 | `no_file` | No file at this path | |
| 409 | `name_taken` | Another request made this name's sandbox | With another name |
| 409 | `busy` | The last sandbox of this name is still being removed | Soon |
| 409 | `ended` | It has ended or is stopping, so it cannot be extended | |
| 409 | `not_running` | It is starting or has ended, so nothing can run in it | Once it is `running` |
| 413 | `too_large` | The file is over 10 MiB | |
| 422 | `file_failed` | This user may not read or write the file, or its disk is full | As another user |
| 422 | `commands_unavailable` | The host's driver runs no commands | On another host |
| 422 | `isolation_unavailable` | The host cannot isolate this well, or has no driver | On another host |
| 422 | `limit_unavailable` | The host cannot enforce this limit | Without it, or on another host |
| 502 | `command_failed` | The driver could not run it. `message` says why | |
| 503 | `full` | No room, or 32 commands are running. Sandjac has no queue | Later |
