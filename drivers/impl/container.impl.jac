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

impl container_of(name: str, spec: Spec, runtime: str) -> dict[str, any] {
    most = spec.limits.processes;
    memory = spec.limits.memory_mb * 1048576;
    host: dict[str, any] = {
        "Runtime": runtime,
        "NetworkMode": "none",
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
    made: dict[str, any] = {
        "Image": spec.image,
        "Env": [f"{k}={v}" for (k, v) in spec.env.items()],
        "Labels": labels(name),
        "HostConfig": host,
    };
    if spec.command {
        made["Entrypoint"] = [c for c in spec.command];
        made["Cmd"] = [];
    }
    return made;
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
    );
}

impl Container.start(name: str, spec: Spec) -> Started {
    problem = docker_problem(self.runtime);
    if problem {
        return Started(ok=False, why=problem);
    }
    if spec.egress {
        return Started(ok=False, why="this host has no way out for a sandbox yet");
    }
    box = in_docker(name);
    made = engine_json(
        "POST", "/containers/create?name=" + box, container_of(name, spec, self.runtime)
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
    engine("DELETE", f"/containers/{in_docker(name)}?force=1&v=1");
}

impl Container.list_names -> list[str] {
    r = engine("GET", "/containers/json?all=1&filters=" + filters());
    if not r.ok() {
        raise OSError("Docker did not list its containers");
    }
    return sorted({str(row["Labels"][NAME_LABEL]) for row in r.data()});
}
