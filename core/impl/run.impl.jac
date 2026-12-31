impl no(code: str, message: str) -> Done {
    return Done(problem=Problem(code=code, message=message));
}

impl closed_to(name: str) -> Problem | None {
    got = read(name);
    if got.problem is not None {
        return got.problem;
    }
    if got.sandbox is None or got.sandbox.state != "running" {
        return Problem(code="not_running", message="the sandbox is not running");
    }
    d = driver();
    if d is None or not d.features().commands {
        return Problem(
            code="commands_unavailable",
            message="this host cannot run a command in a sandbox",
        );
    }
    return None;
}

impl do_run(
    name: str, moved: threading.Transfer[Command], out: Queue[tuple[str, bytes]]
) {
    end = {"exit_code": None, "timed_out": False, "why": "the driver failed"};
    try {
        d = driver();
        if d is not None {
            got = d.run(name, moved.take(), out);
            end = {
                "exit_code": got.exit_code,
                "timed_out": got.timed_out,
                "why": got.why,
            };
        }
    } except Exception as e {
        log().warning(f"sandbox {name}: a command raised {type(e).__name__}");
    } finally {
        SLOTS.release();
    }
    try {
        out.put(("end", json.dumps(end).encode()), timeout=SPARE_SECONDS);
    } except Exception as e {
        log().warning(f"sandbox {name}: nobody read a command's end");
    }
}

impl begun(name: str, c: &Command) -> Queue[tuple[str, bytes]] {
    out = Queue[tuple[str, bytes]](PIECES_WAITING);
    threading.Thread(
        target=do_run,
        args=(name, threading.Transfer[Command](command_copied(c)), out),
        name="command",
        daemon=True,
    ).start();
    return out;
}

impl next_piece(out: Queue[tuple[str, bytes]], seconds: float) -> tuple[str, bytes] {
    try {
        return out.get(timeout=seconds);
    } except Empty {
        return ("end", b'{"exit_code": null, "timed_out": true, "why": "no answer"}');
    }
}

impl gathered(
    out: Queue[tuple[str, bytes]], seconds: float, most: int
) -> tuple[CommandView, bytes] {
    held: dict[str, bytearray] = {"stdout": bytearray(), "stderr": bytearray()};
    cut = False;
    while True {
        (kind, data) = next_piece(out, seconds);
        if kind == "end" {
            told: dict[str, any] = json.loads(data);
            view = CommandView(
                exit_code=told["exit_code"],
                timed_out=bool(told["timed_out"]),
                why=str(told["why"]),
                stderr_base64=base64.b64encode(bytes(held["stderr"])).decode(),
                truncated=cut,
            );
            return (view, bytes(held["stdout"]));
        }
        room = most - len(held[kind]);
        cut = cut or len(data) > room;
        held[kind].extend(data[:room]);
    }
}

impl command_check(name: str, c: &Command) -> Problem | None {
    wrong = command_problem(c);
    if wrong {
        return Problem(code="invalid", message=wrong);
    }
    shut = closed_to(name);
    if shut is not None {
        return shut;
    }
    if not SLOTS.acquire(blocking=False) {
        return Problem(code="full", message="this host runs its most commands now");
    }
    return None;
}

impl run_command(name: str, c: &Command) -> Done {
    problem = command_check(name, c);
    if problem is not None {
        return Done(problem=problem);
    }
    (view, said) = gathered(
        begun(name, c), c.timeout_seconds + SPARE_SECONDS, MOST_OUTPUT
    );
    if view.exit_code is None and not view.timed_out {
        return no("command_failed", view.why or "the command could not be run");
    }
    view.stdout_base64 = base64.b64encode(said).decode();
    return Done(command=view);
}

impl run_events(name: str, c: Command) -> Iterator[bytes] {
    out = begun(name, c);
    while True {
        (kind, data) = next_piece(out, c.timeout_seconds + SPARE_SECONDS);
        text = data.decode()
            if kind == "end"
            else json.dumps({"data_base64": base64.b64encode(data).decode()});
        yield f"event: {kind}\ndata: {text}\n\n".encode();
        if kind == "end" {
            return;
        }
    }
}

impl read_file(name: str, path: str, user: str) -> Done {
    wrong = file_problem(SandboxFile(path=path, content_base64=""));
    if wrong {
        return no("invalid", wrong);
    }
    c = Command(command=["sh", "-c", READ, "sh", path, str(MOST_FILE)], user=user);
    problem = command_check(name, c);
    if problem is not None {
        return Done(problem=problem);
    }
    (view, said) = gathered(
        begun(name, c), c.timeout_seconds + SPARE_SECONDS, MOST_FILE
    );
    if view.exit_code == NO_FILE {
        return no("no_file", "there is no file at this path");
    }
    if view.exit_code == BIG_FILE or view.truncated {
        return no("too_large", f"a file is read up to {MOST_FILE} bytes");
    }
    if view.exit_code != 0 {
        return no("file_failed", "the file could not be read as this user");
    }
    return Done(
        file=FileView(
            path=path, size=len(said), content_base64=base64.b64encode(said).decode()
        ),
    );
}

impl write_file(name: str, f: SandboxFile) -> Done {
    wrong = file_problem(f);
    if wrong {
        return no("invalid", wrong);
    }
    size = len(base64.b64decode(f.content_base64));
    c = Command(
        command=["sh", "-c", WRITE, "sh", f.path, f.mode, str(size)],
        user=f"{f.uid}:{f.gid}",
        stdin_base64=f.content_base64,
    );
    problem = command_check(name, c);
    if problem is not None {
        return Done(problem=problem);
    }
    (view, _) = gathered(begun(name, c), c.timeout_seconds + SPARE_SECONDS, 0);
    if view.exit_code != 0 {
        return no("file_failed", "the file could not be written as this user");
    }
    return Done(file=FileView(path=f.path, size=size));
}
