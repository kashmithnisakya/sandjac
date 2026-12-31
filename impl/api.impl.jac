impl said(status: int, body: any) -> Response {
    return Response(
        status=status, ctype="application/json", body=json.dumps(body).encode()
    );
}

impl told(a: Answer) -> Response {
    if a.problem is not None {
        return said(STATUS[a.problem.code], {"problem": encode(a.problem)});
    }
    return said(201 if a.made else 200, {"sandbox": encode(a.sandbox)});
}

impl body_of(asked: Request) -> any {
    try {
        return json.loads(asked.body.decode("utf-8"));
    } except (ValueError, RecursionError) {
        raise CodecError("the request is not JSON");
    }
}

impl unread(given: any, known: any, at: str = "") -> str {
    if isinstance(given, dict) and isinstance(known, dict) {
        for (key, value) in given.items() {
            if key not in known {
                return f"{at}.{key}";
            }
            deeper = unread(value, known[key], f"{at}.{key}");
            if deeper {
                return deeper;
            }
        }
    } elif isinstance(given, list) and isinstance(known, list) {
        for (i, value) in enumerate(given) {
            deeper = unread(value, known[i], f"{at}[{i}]");
            if deeper {
                return deeper;
            }
        }
    }
    return "";
}

impl put_sandbox(asked: Request, name: str) -> Response {
    try {
        given = body_of(asked);
        spec = decode[Spec](given);
        extra = unread(given, encode(spec));
        if extra {
            return told(refused("invalid", f"{extra}: no such field"));
        }
        return told(create(name, spec, int(time.time())));
    } except CodecError as e {
        return told(refused("invalid", str(e)));
    }
}

impl get_sandbox(asked: Request, name: str) -> Response {
    return told(read(name));
}

impl get_sandboxes(asked: Request) -> Response {
    return said(200, {"sandboxes": encode(listed())});
}

impl extend_sandbox(asked: Request, name: str) -> Response {
    try {
        return told(
            extend(name, decode[Extend](body_of(asked)).seconds, int(time.time()))
        );
    } except CodecError as e {
        return told(refused("invalid", str(e)));
    }
}

impl delete_sandbox(asked: Request, name: str) -> Response {
    return told(stop(name));
}

impl get_host(asked: Request) -> Response {
    return said(200, encode(host_view()));
}

impl told_done(d: Done) -> Response {
    if d.problem is not None {
        return said(STATUS[d.problem.code], {"problem": encode(d.problem)});
    }
    if d.command is not None {
        return said(200, {"command": encode(d.command)});
    }
    return said(200, {"file": encode(d.file)});
}

impl post_command(asked: Request, name: str) -> Response {
    try {
        given = body_of(asked);
        c = decode[Command](given);
        extra = unread(given, encode(c));
        if extra {
            return told(refused("invalid", f"{extra}: no such field"));
        }
        if not c.stream {
            return told_done(run_command(name, c));
        }
        problem = command_check(name, c);
        if problem is not None {
            return told_done(Done(problem=problem));
        }
        return Response(ctype="text/event-stream", events=run_events(name, c));
    } except CodecError as e {
        return told(refused("invalid", str(e)));
    }
}

impl put_file(asked: Request, name: str) -> Response {
    try {
        given = body_of(asked);
        f = decode[SandboxFile](given);
        extra = unread(given, encode(f));
        if extra {
            return told(refused("invalid", f"{extra}: no such field"));
        }
        return told_done(write_file(name, f));
    } except CodecError as e {
        return told(refused("invalid", str(e)));
    }
}

impl get_file(asked: Request, name: str) -> Response {
    given = parse_qs(asked.query);
    return told_done(
        read_file(name, given.get("path", [""])[0], given.get("user", [""])[0])
    );
}
