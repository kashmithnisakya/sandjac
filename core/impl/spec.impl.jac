impl is_name(name: str) -> bool {
    return re.fullmatch("[a-z0-9][a-z0-9-]{0,62}", name) is not None;
}

impl is_address(text: str) -> bool {
    try {
        parts = urlsplit("//" + text);
        return bool(parts.hostname)
            and parts.port is not None
            and parts.port > 0
            and parts.username is None
            and not parts.path
            and "?" not in text
            and "#" not in text
            and re.search("\\s", text) is None;
    } except ValueError {
        return False;
    }
}

impl limits_problem(limits: Limits) -> str {
    if limits.memory_mb < 16 {
        return "limits.memory_mb is at least 16";
    }
    if not (limits.cpus > 0.0 and limits.cpus <= 1024.0) {
        return "limits.cpus is more than 0 and at most 1024";
    }
    if limits.processes < 1 {
        return "limits.processes is at least 1";
    }
    if limits.disk_mb < 0 {
        return "limits.disk_mb is not negative";
    }
    return "";
}

impl file_problem(f: SandboxFile) -> str {
    parts = f.path.split("/");
    if (
        not f.path.startswith("/")
        or "\0" in f.path
        or len(parts) < 2
        or any([p in ("", ".", "..") for p in parts[1:]])
    ) {
        return "a file's path is absolute, with no empty part, '.' or '..'";
    }
    if re.fullmatch("0?[0-7]{3}", f.mode) is None {
        return "a file's mode is three octal digits, such as 0400";
    }
    if f.uid < 0 or f.gid < 0 or f.uid > 2147483647 or f.gid > 2147483647 {
        return "a file's uid and gid are from 0 to 2147483647";
    }
    try {
        base64.b64decode(f.content_base64, validate=True);
    } except ValueError {
        return "a file's content_base64 is base64";
    }
    return "";
}

impl reach_problem(r: Reach) -> str {
    if not is_address(r.address) {
        return "an egress address is a host and a port, such as example.com:443";
    }
    if r.key_sha256 and re.fullmatch("[0-9a-f]{64}", r.key_sha256) is None {
        return "an egress key_sha256 is 64 lowercase hex digits";
    }
    return "";
}

impl env_problem(env: dict[str, str]) -> str {
    for (key, value) in env.items() {
        if re.fullmatch("[A-Za-z_][A-Za-z0-9_]*", key) is None or "\0" in value {
            return "env's names are letters, digits and '_', and its values hold no NUL";
        }
    }
    return "";
}

impl command_problem(c: &Command) -> str {
    if not c.command or not c.command[0] or any(["\0" in p for p in c.command]) {
        return "command starts with a program, and holds no NUL";
    }
    if c.cwd and (not c.cwd.startswith("/") or "\0" in c.cwd) {
        return "cwd is an absolute path";
    }
    if (
        c.user
        and re.fullmatch("([0-9]{1,10}|[a-z_][a-z0-9_-]{0,31})(:[0-9]{1,10})?", c.user)
            is None
    ) {
        return "user is a name or a number, and may have ':' and a group's number";
    }
    if c.timeout_seconds < 1 or c.timeout_seconds > LONGEST_COMMAND {
        return "timeout_seconds is from 1 to " + str(LONGEST_COMMAND);
    }
    try {
        base64.b64decode(c.stdin_base64, validate=True);
    } except ValueError {
        return "stdin_base64 is base64";
    }
    return env_problem(c.env);
}

impl command_copied(c: &Command) -> own Command {
    return Command(
        command=[p for p in c.command],
        env={k: v for (k, v) in c.env.items()},
        cwd=c.cwd,
        user=c.user,
        stdin_base64=c.stdin_base64,
        timeout_seconds=c.timeout_seconds,
        stream=c.stream,
    );
}

impl spec_problem(spec: &Spec) -> str {
    if re.fullmatch("[A-Za-z0-9][A-Za-z0-9._/:@-]{0,254}", spec.image) is None {
        return "image is the name of an image";
    }
    if spec.isolation not in ISOLATIONS {
        return "isolation is one of " + ", ".join(ISOLATIONS);
    }
    if spec.expires_in_seconds < 1 or spec.expires_in_seconds > LONGEST_SECONDS {
        return "expires_in_seconds is from 1 to " + str(LONGEST_SECONDS);
    }
    problem = limits_problem(spec.limits);
    if problem {
        return problem;
    }
    if any(["\0" in part for part in spec.command])
        or (spec.command and not spec.command[0])
    {
        return "command starts with a program, and holds no NUL";
    }
    problem = env_problem(spec.env);
    if problem {
        return problem;
    }
    for c in spec.capabilities {
        if c not in CAPABILITIES {
            return "capabilities are among " + ", ".join(CAPABILITIES);
        }
    }
    for f in spec.files {
        problem = file_problem(f);
        if problem {
            return problem;
        }
    }
    if len({f.path for f in spec.files}) != len(spec.files) {
        return "two files have the same path";
    }
    for r in spec.egress {
        problem = reach_problem(r);
        if problem {
            return problem;
        }
    }
    if len({r.address.lower() for r in spec.egress}) != len(spec.egress) {
        return "two egress rules have the same address";
    }
    return "";
}

impl spec_digest(spec: &Spec) -> str {
    told: list[str] = [
        spec.image,
        spec.isolation,
        str(spec.limits.memory_mb),
        str(spec.limits.cpus),
        str(spec.limits.processes),
        str(spec.limits.disk_mb),
        str(spec.expires_in_seconds),
        json.dumps(spec.command),
        json.dumps(sorted(spec.env.keys())),
        json.dumps(sorted(spec.capabilities)),
        json.dumps(sorted([f"{f.path} {f.mode} {f.uid} {f.gid}" for f in spec.files])),
        json.dumps(
            sorted([
                f"{r.address.lower()} {r.private} {bool(r.key_sha256)}"
                for r in spec.egress
            ]),
        ),
    ];
    return hashlib.sha256(json.dumps(told).encode()).hexdigest();
}

impl copied(spec: &Spec) -> own Spec {
    return Spec(
        image=spec.image,
        isolation=spec.isolation,
        limits=Limits(
            memory_mb=spec.limits.memory_mb,
            cpus=spec.limits.cpus,
            processes=spec.limits.processes,
            disk_mb=spec.limits.disk_mb,
        ),
        expires_in_seconds=spec.expires_in_seconds,
        command=[c for c in spec.command],
        env={k: v for (k, v) in spec.env.items()},
        files=[
            SandboxFile(
                path=f.path,
                content_base64=f.content_base64,
                mode=f.mode,
                uid=f.uid,
                gid=f.gid,
            )
            for f in spec.files
        ],
        capabilities=[c for c in spec.capabilities],
        egress=[
            Reach(address=r.address, private=r.private, key_sha256=r.key_sha256)
            for r in spec.egress
        ],
    );
}
