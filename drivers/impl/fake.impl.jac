impl fake_home -> str {
    named = os.environ.get("SANDJAC_FAKE_DIR", "").strip();
    return named or os.path.join(tempfile.gettempdir(), "sandjac-fake");
}

impl folder_of(name: str) -> str {
    return os.path.join(fake_home(), name);
}

impl born(pid: int) -> str {
    try {
        done = subprocess.run(
            ["ps", "-o", "lstart=", "-p", str(pid)], capture_output=True, timeout=10
        );
        return done.stdout.decode().strip();
    } except (OSError, subprocess.TimeoutExpired) {
        return "";
    }
}

impl pid_of(name: str) -> int {
    mine = children.snapshot().get(name, 0);
    if mine {
        return mine;
    }
    try {
        with open(os.path.join(folder_of(name), "pid")) as f {
            (pid, _, when) = f.read().partition(" ");
        }
        return int(pid) if when and born(int(pid)) == when else 0;
    } except (OSError, ValueError) {
        return 0;
    }
}

impl put_files(top: str, spec: Spec) {
    for f in spec.files {
        path = os.path.join(top, f.path.lstrip("/"));
        os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True);
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, int(f.mode, 8));
        with os.fdopen(fd, "wb") as out {
            out.write(base64.b64decode(f.content_base64));
        }
    }
}

impl Fake.features -> Features {
    return Features(driver="fake", isolation="none");
}

impl Fake.start(name: str, spec: Spec) -> Started {
    if not spec.command {
        return Started(ok=False, why="the fake driver needs a command");
    }
    folder = folder_of(name);
    top = os.path.join(folder, "root");
    os.makedirs(fake_home(), mode=0o700, exist_ok=True);
    os.mkdir(folder, 0o700);
    os.mkdir(top, 0o700);
    put_files(top, spec);
    env = {"PATH": os.environ.get("PATH", ""), "HOME": top, **spec.env};
    up = SimpleQueue[bool]();
    threading.Thread(
        target=see_out,
        args=(
            name,
            threading.Transfer[list[str]]([c for c in spec.command]),
            threading.Transfer[dict[str, str]]({k: v for (k, v) in env.items()}),
            up,
        ),
        name="sandbox",
        daemon=True,
    ).start();
    if not up.get() {
        return Started(ok=False, why="the command cannot be run");
    }
    return Started(ok=True);
}

impl end_group(pid: int) {
    try {
        os.killpg(pid, signal.SIGKILL);
    } except OSError {}
}

impl see_out(
    name: str,
    command: threading.Transfer[list[str]],
    env: threading.Transfer[dict[str, str]],
    up: SimpleQueue[bool],
) {
    folder = folder_of(name);
    try {
        with open(os.path.join(folder, "output"), "wb") as said {
            child = subprocess.Popen(
                command.take(),
                cwd=os.path.join(folder, "root"),
                env=env.take(),
                stdin=subprocess.DEVNULL,
                stdout=said,
                stderr=subprocess.STDOUT,
                start_new_session=True,
            );
        }
    } except Exception {
        up.put(False);
        return;
    }
    children[name] = child.pid;
    with open(os.path.join(folder, "pid"), "w") as out {
        out.write(f"{child.pid} {born(child.pid)}");
    }
    up.put(True);
    os.waitid(os.P_PID, child.pid, os.WEXITED | os.WNOWAIT);
    with ending {
        end_group(child.pid);
        code = child.wait();
        codes[name] = code if code >= 0 else 128 - code;
        children.pop(name);
    }
}

impl Fake.inspect(name: str) -> Seen {
    ended = codes.snapshot();
    if name in ended {
        return Seen(state="exited", exit_code=ended[name]);
    }
    if pid_of(name) {
        return Seen(state="running");
    }
    return Seen(state="exited" if os.path.isdir(folder_of(name)) else "gone");
}

impl Fake.stop(name: str) {
    mine = False;
    with ending {
        pid = pid_of(name) if name not in codes.snapshot() else 0;
        mine = name in children.snapshot();
        if pid {
            end_group(pid);
        }
    }
    while mine and name not in codes.snapshot() {
        time.sleep(0.01);
    }
    if name in codes.snapshot() {
        codes.pop(name);
    }
    shutil.rmtree(folder_of(name), ignore_errors=True);
}

impl Fake.list_names -> list[str] {
    try {
        return sorted(os.listdir(fake_home()));
    } except FileNotFoundError {
        return [];
    }
}

impl Fake.run(name: str, c: Command, out: Queue[tuple[str, bytes]]) -> Ran {
    return Ran(why="the fake driver runs no commands");
}
