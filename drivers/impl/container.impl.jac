impl instance_tag -> str {
    named = os.environ.get("SANDJAC_INSTANCE", "").strip();
    data = os.environ.get("JAC_SANDJAC_DATA", "").strip() or ".jac/data/sandjac";
    return hashlib.sha256((named or os.path.abspath(data)).encode()).hexdigest()[:12];
}

impl in_docker(name: str) -> str {
    return "sandjac-" + instance_tag() + "-" + name;
}

impl labels(name: str) -> dict[str, str] {
    return {LABEL: instance_tag(), NAME_LABEL: name};
}

impl filters -> str {
    return quote(json.dumps({"label": [LABEL + "=" + instance_tag()]}), safe="");
}

impl packed(files: list[SandboxFile]) -> bytes {
    held = io.BytesIO();
    with tarfile.open(fileobj=held, mode="w") as tar {
        for f in files {
            body = base64.b64decode(f.content_base64);
            row = tarfile.TarInfo(f.path.lstrip("/"));
            row.size = len(body);
            row.mode = int(f.mode, 8);
            row.uid = f.uid;
            row.gid = f.gid;
            tar.addfile(row, io.BytesIO(body));
        }
    }
    return held.getvalue();
}

impl container_of(
    name: str, spec: Spec, runtime: str, proxy: str = ""
) -> dict[str, any] {
    most = spec.limits.processes;
    memory = spec.limits.memory_mb * 1048576;
    host: dict[str, any] = {
        "Runtime": runtime,
        "NetworkMode": in_docker(name) if proxy else "none",
        "Init": True,
        "Memory": memory,
        "MemorySwap": memory,
        "NanoCpus": int(spec.limits.cpus * 1000000000),
        "PidsLimit": most,
        "CapDrop": ["ALL"],
        "CapAdd": [c for c in spec.capabilities],
        "SecurityOpt": ["no-new-privileges"],
        "LogConfig": {
            "Type": "local",
            "Config": {"max-size": "1m", "max-file": "1", "compress": "false"},
        },
    };
    if runtime == "runsc" {
        host["PidsLimit"] = 2 * most + SPARE_PROCESSES;
        host["Ulimits"] = [{"Name": "nproc", "Soft": most, "Hard": most}];
    }
    env = {k: v for (k, v) in spec.env.items()};
    if proxy {
        host["ExtraHosts"] = ["egress:" + proxy];
        for k in ["HTTP_PROXY", "HTTPS_PROXY", "http_proxy", "https_proxy"] {
            if k not in env {
                env[k] = f"http://egress:{PROXY_PORT}";
            }
        }
    }
    made: dict[str, any] = {
        "Image": spec.image,
        "Env": [f"{k}={v}" for (k, v) in env.items()],
        "Labels": labels(name),
        "HostConfig": host,
    };
    if spec.command {
        made["Entrypoint"] = [c for c in spec.command];
        made["Cmd"] = [];
    }
    return made;
}

impl egress_image -> str {
    return os.environ.get("SANDJAC_EGRESS_IMAGE", "").strip() or "sandjac-egress";
}

impl proxy_of(name: str, rules: list[Reach]) -> dict[str, any] {
    told = [
        {"address": r.address, "private": r.private, "key_sha256": r.key_sha256}
        for r in rules
    ];
    return {
        "Image": egress_image(),
        "Cmd": [json.dumps(told)],
        "User": "65534:65534",
        "Labels": labels(name),
        "HostConfig": {
            "Runtime": "runc",
            "NetworkMode": in_docker(name) + ".out",
            "ExtraHosts": ["host.docker.internal:host-gateway"],
            "ReadonlyRootfs": True,
            "Memory": 134217728,
            "MemorySwap": 134217728,
            "PidsLimit": 64,
            "CapDrop": ["ALL"],
            "SecurityOpt": ["no-new-privileges"],
            "LogConfig": {
                "Type": "local",
                "Config": {"max-size": "1m", "max-file": "1", "compress": "false"},
            },
        },
    };
}

impl must(r: Reply, what: str) -> Reply {
    if not r.ok() {
        raise OSError(f"{what} ({r.status})");
    }
    return r;
}

impl open_way_out(name: str, rules: list[Reach]) -> str {
    net = in_docker(name);
    door = net + ".egress";
    closed = {
        "Name": net,
        "Internal": True,
        "Labels": labels(name),
        "Options": {"com.docker.network.bridge.gateway_mode_ipv4": "isolated"},
    };
    must(engine_json("POST", "/networks/create", closed), "no network");
    must(
        engine_json(
            "POST", "/networks/create", {"Name": net + ".out", "Labels": labels(name)}
        ),
        "no network",
    );
    must(
        engine_json("POST", "/containers/create?name=" + door, proxy_of(name, rules)),
        "no proxy, is its image on this host?",
    );
    must(
        engine_json("POST", f"/networks/{net}/connect", {"Container": door}),
        "the proxy cannot join the network",
    );
    must(engine("POST", f"/containers/{door}/start"), "the proxy did not start");
    until = time.monotonic() + PROXY_SECONDS;
    while b"ready" not in engine("GET", f"/containers/{door}/logs?stdout=1").body {
        if time.monotonic() > until {
            raise OSError("the proxy did not become ready");
        }
        time.sleep(0.02);
    }
    seen = must(engine("GET", f"/containers/{door}/json"), "no proxy").data();
    address = str(seen["NetworkSettings"]["Networks"][net]["IPAddress"]);
    if not address {
        raise OSError("the proxy has no address");
    }
    return address;
}

impl remove(path: str) {
    r = engine("DELETE", path);
    if not is_gone(r) {
        must(r, "Docker did not remove a part of the sandbox");
    }
}

impl label_names(path: str) -> list[str] {
    r = must(engine("GET", path + "filters=" + filters()), "Docker did not list");
    return [str(row["Labels"][NAME_LABEL]) for row in r.data()];
}

impl docker_problem(runtime: str) -> str {
    seen = engine("GET", "/info");
    if not seen.ok() {
        return "Docker does not answer as Docker 28 or later does";
    }
    told: dict[str, any] = seen.data();
    first = str(told.get("ServerVersion") or "").split(".")[0];
    if not first.isdigit() or int(first) < OLDEST_DOCKER {
        return f"Docker {OLDEST_DOCKER} or later is needed";
    }
    if runtime not in (told.get("Runtimes") or {}) {
        return f"this host's Docker has no runtime {runtime}";
    }
    return "";
}

impl is_gone(r: Reply) -> bool {
    return r.status == 404;
}

impl Container.features -> Features {
    safe = self.runtime == "runsc";
    return Features(
        driver="gvisor" if safe else "docker",
        isolation="gvisor" if safe else "container",
        commands=True,
    );
}

impl Container.start(name: str, spec: Spec) -> Started {
    problem = docker_problem(self.runtime);
    if problem {
        return Started(ok=False, why=problem);
    }
    proxy = "";
    if spec.egress {
        try {
            proxy = open_way_out(name, spec.egress);
        } except OSError as e {
            return Started(ok=False, why=f"its way out cannot be opened: {e}");
        }
    }
    box = in_docker(name);
    made = engine_json(
        "POST",
        "/containers/create?name=" + box,
        container_of(name, spec, self.runtime, proxy),
    );
    if is_gone(made) {
        return Started(ok=False, why="the image is not on this host");
    }
    if not made.ok() {
        return Started(ok=False, why=f"Docker refused the sandbox ({made.status})");
    }
    if spec.files {
        put = engine(
            "PUT",
            f"/containers/{box}/archive?path=%2F",
            packed(spec.files),
            "application/x-tar",
        );
        if not put.ok() {
            return Started(ok=False, why=f"its files cannot be written ({put.status})");
        }
    }
    up = engine("POST", f"/containers/{box}/start");
    if not up.ok() {
        return Started(
            ok=False, why=f"Docker could not start its command ({up.status})"
        );
    }
    return Started(ok=True);
}

impl Container.inspect(name: str) -> Seen {
    r = engine("GET", f"/containers/{in_docker(name)}/json", seconds=20.0);
    if is_gone(r) {
        return Seen(state="gone");
    }
    if not r.ok() {
        return Seen(state="unanswered");
    }
    now: dict[str, any] = r.data()["State"];
    if now["Status"] in ("running", "paused", "restarting") {
        return Seen(state="running");
    }
    return Seen(state="exited", exit_code=int(now["ExitCode"]));
}

impl Container.stop(name: str) {
    box = in_docker(name);
    for path in [
        f"/containers/{box}?force=1&v=1",
        f"/containers/{box}.egress?force=1&v=1",
        f"/networks/{box}",
        f"/networks/{box}.out",
    ] {
        remove(path);
    }
}

impl Container.list_names -> list[str] {
    return sorted({
        *label_names("/containers/json?all=1&"),
        *label_names("/networks?"),
    });
}

impl Container.run(name: str, c: Command, out: Queue[tuple[str, bytes]]) -> Ran {
    asked: dict[str, any] = {
        "AttachStdin": True,
        "AttachStdout": True,
        "AttachStderr": True,
        "Env": [f"{k}={v}" for (k, v) in c.env.items()],
        "Cmd": ["timeout", "-s", "KILL", str(c.timeout_seconds), *c.command],
    };
    if c.cwd {
        asked["WorkingDir"] = c.cwd;
    }
    if c.user {
        asked["User"] = c.user;
    }
    made = engine_json("POST", f"/containers/{in_docker(name)}/exec", asked);
    if not made.ok() {
        return Ran(why=f"Docker refused the command ({made.status})");
    }
    ident = str(made.data()["Id"]);
    began = time.monotonic();
    s = attached(f"/exec/{ident}/start");
    try {
        ended = carry(
            s,
            base64.b64decode(c.stdin_base64),
            out,
            began + c.timeout_seconds + LATE_SECONDS,
        );
        if not ended {
            return Ran(timed_out=True, why="it did not end in time");
        }
    } finally {
        s.close();
    }
    late = time.monotonic() - began >= c.timeout_seconds;
    for turn in range(100) {
        now: dict[str, any] = must(
            engine("GET", f"/exec/{ident}/json"), "no exec"
        ).data();
        if not now["Running"] and now["ExitCode"] is not None {
            code = int(now["ExitCode"]);
            if late and code == 137 {
                return Ran(timed_out=True, why="it did not end in time");
            }
            return Ran(exit_code=code);
        }
        time.sleep(0.05);
    }
    return Ran(why="Docker did not say how it ended");
}
