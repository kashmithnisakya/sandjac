impl free_port -> int {
    with socket.socket() as s {
        s.bind(("127.0.0.1", 0));
        return int(s.getsockname()[1]);
    }
}

impl request(script: str, isolation: str = "none") -> str {
    return json.dumps({
        "image": "none",
        "isolation": isolation,
        "limits": {"memory_mb": 64, "cpus": 1, "processes": 8},
        "expires_in_seconds": 600,
        "command": ["/bin/sh", "-c", script],
        "files": [{"path": "/job", "content_base64": "dG9wLXNlY3JldC13b3Jk"}],
    });
}

impl check(what: str, held: bool) {
    print(("ok    " if held else "FAILED ") + what, flush=True);
    if not held {
        raise AssertionError(what);
    }
}

impl Served.start {
    with open(os.path.join(self.home, "log"), "ab") as said {
        child = subprocess.Popen(
            [self.program],
            env={
                "PATH": os.environ.get("PATH", ""),
                "HOME": self.home,
                "DOCKER_HOST": os.environ.get("DOCKER_HOST", ""),
                "JAC_DEPLOY_KEY": KEY,
                "JAC_SANDJAC_LISTEN": f"127.0.0.1:{self.port}",
                "JAC_SANDJAC_DATA": os.path.join(self.home, "data"),
                "SANDJAC_DRIVER": self.driver,
                "SANDJAC_ALLOW_FAKE": "1",
                "SANDJAC_ALLOW_CONTAINER": "1",
                "SANDJAC_FAKE_DIR": os.path.join(self.home, "boxes"),
                "SANDJAC_INSTANCE": self.home,
            },
            stdout=said,
            stderr=subprocess.STDOUT,
        );
    }
    self.pid = child.pid;
    for turn in range(200) {
        try {
            self.call("GET", "/v1/host");
            return;
        } except OSError {
            time.sleep(0.05);
        }
    }
    raise AssertionError("the server did not come up");
}

impl Served.end(how: int) {
    os.kill(self.pid, how);
    os.waitpid(self.pid, 0);
    self.pid = 0;
}

impl Served.call(
    method: str, path: str, body: str = "", key: str = KEY
) -> tuple[int, any] {
    c = http.client.HTTPConnection("127.0.0.1", self.port, timeout=10.0);
    try {
        c.request(
            method,
            path,
            body=body.encode() if body else None,
            headers={"x-jac-key": key},
        );
        r = c.getresponse();
        return (r.status, json.loads(r.read()));
    } finally {
        c.close();
    }
}

impl Served.until(name: str, state: str) -> any {
    got: any = None;
    for turn in range(200) {
        got = self.call("GET", "/v1/sandboxes/" + name)[1].get("sandbox");
        if got and got["state"] == state {
            return got;
        }
        time.sleep(0.05);
    }
    raise AssertionError(f"{name} is not {state}: {got}");
}

impl drive(s: Served) {
    boxes = os.path.join(s.home, "boxes");
    for (method, path) in [
        ("GET", "/v1/host"),
        ("GET", "/v1/sandboxes"),
        ("GET", "/v1/sandboxes/a"),
        ("PUT", "/v1/sandboxes/a"),
        ("DELETE", "/v1/sandboxes/a"),
        ("POST", "/v1/sandboxes/a/extend"),
    ] {
        body = request("true") if method == "PUT" else "";
        check(
            f"{method} {path} refuses a wrong key",
            s.call(method, path, body, "x")[0] == 403,
        );
        check(
            f"{method} {path} refuses no key", s.call(method, path, body, "")[0] == 403
        );
    }
    host = s.call("GET", "/v1/host")[1];
    check("the host says it isolates nothing", host["features"]["isolation"] == "none");
    (status, got) = s.call("PUT", "/v1/sandboxes/a", request("cat job; exit 4"));
    check(
        "a create answers at once",
        status == 201 and got["sandbox"]["state"] == "starting",
    );
    check("its exit code is kept", s.until("a", "ended")["exit_code"] == 4);
    again = s.call("PUT", "/v1/sandboxes/a", request("cat job; exit 4"));
    check("the same request again is 200, not a second sandbox", again[0] == 200);
    bad = json.loads(request("true"));
    bad["limits"]["disc_mb"] = 5;
    for (what, status, method, path, body) in [
        ("a vm is not swapped for less", 422, "PUT", "v", request("true", "vm")),
        ("another request of a taken name", 409, "PUT", "a", request("true")),
        ("a missing field", 400, "PUT", "v", "{}"),
        ("a body that is not JSON", 400, "PUT", "v", "{"),
        ("a field nobody knows", 400, "PUT", "v", json.dumps(bad)),
        ("a name with a slash in it", 400, "PUT", "a%2Fb", request("true")),
        ("a sandbox that is not there", 404, "GET", "v", ""),
        ("a stop of one that is not there", 404, "DELETE", "v", ""),
        ("extending one that has ended", 409, "POST", "a/extend", '{"seconds": 5}'),
    ] {
        got = s.call(method, "/v1/sandboxes/" + path, body);
        check(
            f"{what} is {status}",
            got[0] == status and bool(got[1]["problem"]["message"]),
        );
    }

    s.call("PUT", "/v1/sandboxes/b", request("sleep 300"));
    s.until("b", "running");
    longer = s.call("POST", "/v1/sandboxes/b/extend", '{"seconds": 5000}')[1].get(
        "sandbox"
    );
    check("extend moves the expiry", longer["expires_at"] - longer["made_at"] >= 5000);
    s.end(signal.SIGKILL);
    os.mkdir(os.path.join(boxes, "stray"));
    s.start();
    check(
        "after a kill, the sandbox is still known",
        s.until("b", "running")["expires_at"] == longer["expires_at"],
    );
    s.call("DELETE", "/v1/sandboxes/b");
    s.until("b", "ended");
    for turn in range(100) {
        if not os.listdir(boxes) {
            break;
        }
        time.sleep(0.05);
    }
    check("nothing is left behind, a stray included", os.listdir(boxes) == []);

    s.call("PUT", "/v1/sandboxes/c", request("sleep 300"));
    s.end(signal.SIGKILL);
    s.start();
    s.call("DELETE", "/v1/sandboxes/c");
    s.until("c", "ended");
    check("a kill during a start leaves nothing", os.listdir(boxes) == []);
    s.end(signal.SIGTERM);
    held = b"";
    for (top, _, files) in os.walk(s.home) {
        for name in files {
            with open(os.path.join(top, name), "rb") as f {
                held += f.read();
            }
        }
    }
    check(
        "no record or log holds a file's content",
        b"top-secret-word" not in held and b"dG9wLXNlY3JldC13b3Jk" not in held,
    );
}

with entry:__main__ {
    home = tempfile.mkdtemp(prefix="sandjac-gate-");
    real_driver = len(sys.argv) > 3;
    s = Served(
        program=os.path.abspath(sys.argv[1]),
        home=home,
        port=free_port(),
        driver=sys.argv[2] if real_driver else "fake",
    );
    try {
        s.start();
        if real_driver {
            attack(s, sys.argv[3]);
        } else {
            drive(s);
        }
        print("the gate passed");
    } except Exception {
        with open(os.path.join(home, "log")) as f {
            print(f.read()[-4000:]);
        }
        raise;
    } finally {
        if s.pid {
            s.end(signal.SIGKILL);
        }
        shutil.rmtree(home, ignore_errors=True);
    }
}

impl ask_docker(*args: str) -> str {
    done = subprocess.run(["docker", *args], capture_output=True, timeout=60);
    return (done.stdout + done.stderr).decode("utf-8", "replace");
}

impl real(script: str, processes: int = 64) -> any {
    asked = json.loads(request(script, "container"));
    asked["image"] = IMAGE;
    asked["command"] = ["/bin/bash", "-c", script];
    asked["limits"] = {"memory_mb": 256, "cpus": 1, "processes": processes};
    return asked;
}

impl output(name: str) -> str {
    ids = ask_docker("ps", "-aq", "--filter", "label=sandjac.sandbox=" + name).split();
    return ask_docker("logs", ids[0]) if ids else "";
}

impl until_says(name: str, word: str) -> str {
    said = "";
    for turn in range(900) {
        said = output(name);
        if word in said {
            return said;
        }
        time.sleep(0.2);
    }
    raise AssertionError(f"{name} never said {word}: {said[-2000:]}");
}

impl host_addresses -> list[str] {
    found = ["172.17.0.1"];
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s {
        s.connect(("192.0.2.1", 9));
        found.append(str(s.getsockname()[0]));
    }
    return found;
}

impl answer_forever(port: int) {
    with socket.socket() as s {
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1);
        s.bind(("0.0.0.0", port));
        s.listen(16);
        while True {
            (one, _) = s.accept();
            one.close();
        }
    }
}

impl left -> str {
    return ask_docker("ps", "-aq", "--filter", "label=sandjac.sandbox")
        + ask_docker("network", "ls", "-q", "--filter", "label=sandjac.sandbox");
}

impl attack(s: Served, script: str) {
    check("no sandbox is there before", left() == "");
    held = s.call("GET", "/v1/host")[1]["features"]["isolation"];
    print("isolation: " + str(held));
    port = free_port();
    threading.Thread(target=answer_forever, args=(port,), daemon=True).start();
    calm = real(
        "exec perl -MIO::Socket::INET -e '$s = IO::Socket::INET->new(Listen => 5, "
        "LocalPort => 9000) or die; print STDERR qq(up\\n); $s->accept while 1'",
    );
    calm["egress"] = [{"address": "example.com:443"}];
    check(
        "a neighbour starts",
        s.call("PUT", "/v1/sandboxes/calm", json.dumps(calm))[0] == 201,
    );
    until_says("calm", "up");
    box = ask_docker(
        "ps",
        "-q",
        "--filter",
        "label=sandjac.sandbox=calm",
        "--filter",
        "ancestor=" + IMAGE,
    ).split()[0];
    neighbour = ask_docker(
        "inspect",
        "--format={{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}",
        box,
    ).strip();

    with open(script) as f {
        hostile = real(f.read() + "\nsleep 600");
    }
    hostile["env"] = {
        "HOST_KERNEL": os.uname().release if held == "gvisor" else "",
        "HOST_PORT": str(port),
        "HOST_ADDRESSES": " ".join(host_addresses()),
        "NEIGHBOUR": neighbour,
        "PROXIED": "1",
    };
    hostile["capabilities"] = ["SETUID", "SETGID", "SETPCAP", "KILL"];
    hostile["egress"] = [
        {"address": "example.com:443"},
        {"address": "169.254.169.254:80", "private": True},
        {"address": "localhost:3128", "private": True},
        {"address": f"host.docker.internal:{port}"},
        {"address": "www.example.com:443", "key_sha256": "0" * 64},
    ];
    s.call("PUT", "/v1/sandboxes/hostile", json.dumps(hostile));
    said = until_says("hostile", "FINISHED");
    print(said);
    check("the listed address is reached", "WORKS the listed address" in said);
    check("30 attacks or more were tried", said.count("BLOCKED") >= 30);
    check("each attack could be run", "BROKEN" not in said);
    check("none got out", "ESCAPED" not in said);

    for (name, script) in [
        ("forks", ":(){ :|:& };: ; sleep 60"),
        ("memory", "x=$(head -c 900000000 /dev/zero | tr '\\0' a); sleep 60"),
        ("talk", "yes 'a line of output' | head -c 300000000; sleep 60"),
        ("threads", "while :; do sleep 60 & done"),
        ("work", "for i in 1 2 3 4 5 6 7 8; do (while :; do :; done) & done; wait"),
    ] {
        s.call("PUT", "/v1/sandboxes/" + name, json.dumps(real(script)));
    }
    slowest = 0.0;
    until = time.monotonic() + 15.0;
    while time.monotonic() < until {
        began = time.monotonic();
        s.call("GET", "/v1/sandboxes");
        slowest = max(slowest, time.monotonic() - began);
        time.sleep(0.2);
    }
    check(
        f"the server answers while they fill it ({slowest:.2f} s at worst)",
        slowest < 3.0,
    );
    check(
        "the neighbour still runs",
        s.call("GET", "/v1/sandboxes/calm")[1]["sandbox"]["state"] == "running",
    );
    s.end(signal.SIGKILL);
    s.start();
    check(
        "after a kill, the neighbour is still known",
        s.until("calm", "running") is not None,
    );
    names = [
        str(row["name"])
        for row in s.call("GET", "/v1/sandboxes")[1]["sandboxes"]
    ];
    for name in names {
        s.call("DELETE", "/v1/sandboxes/" + name);
    }
    for turn in range(300) {
        if not left() {
            break;
        }
        time.sleep(0.2);
    }
    check("nothing is left behind", left() == "");
    s.end(signal.SIGTERM);
}
