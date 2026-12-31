def on_docker -> Container {
    os.environ["SANDJAC_INSTANCE"] = os.environ["EXOJAC_TEST_DIR"];
    return Container(runtime=os.environ.get("SANDJAC_TEST_RUNTIME", "runc"));
}

def can_run(d: Container) -> bool {
    if not os.environ.get("SANDJAC_TEST_DOCKER", "") {
        return False;
    }
    assert docker_problem(d.runtime) == "", docker_problem(d.runtime);
    return True;
}

def asked(script: str, processes: int = 64) -> Spec {
    return Spec(
        image="debian:13-slim",
        isolation="container",
        limits=Limits(memory_mb=128, cpus=1.0, processes=processes),
        expires_in_seconds=60,
        command=["/bin/sh", "-c", script],
    );
}

def ended(d: Container, name: str) -> Seen {
    for turn in range(400) {
        seen = d.inspect(name);
        if seen.state != "running" {
            return seen;
        }
        time.sleep(0.05);
    }
    return Seen(state="running");
}

def output(name: str) -> str {
    return engine(
        "GET", f"/containers/{in_docker(name)}/logs?stdout=1&stderr=1"
    ).body.decode("utf-8", "replace");
}

test "what a container is made with" {
    spec = asked("true");
    spec.env = {"A": "b"};
    spec.capabilities = ["KILL"];
    made = container_of("a", spec, "runsc");
    host: dict[str, any] = made["HostConfig"];
    assert host["CapDrop"] == ["ALL"] and host["CapAdd"] == ["KILL"];
    assert host["SecurityOpt"] == ["no-new-privileges"];
    assert host["NetworkMode"] == "none";
    assert host["Memory"] == 134217728 and host["MemorySwap"] == host["Memory"];
    assert host["PidsLimit"] == 384 and host["Ulimits"][0]["Hard"] == 64;
    assert container_of("a", spec, "runc")["HostConfig"]["PidsLimit"] == 64;
    assert "Ulimits" not in container_of("a", spec, "runc")["HostConfig"];
    spec.command = [];
    assert "Entrypoint" not in container_of("a", spec, "runc");
}

test "only gVisor is called gVisor" {
    assert Container(runtime="runsc").features().isolation == "gvisor";
    assert Container(runtime="runc").features().isolation == "container";
}

test "two servers do not share a name" {
    os.environ["SANDJAC_INSTANCE"] = "one";
    one = in_docker("a");
    os.environ["SANDJAC_INSTANCE"] = "two";
    assert in_docker("a") != one and one.endswith("-a");
}

test "a container's files, environment, user and exit code" {
    d = on_docker();
    if can_run(d) {
        spec = asked("cat /run/job; stat -c ' %u %g %a ' /run/job; echo $WORD; exit 7");
        spec.env = {"WORD": "there"};
        spec.files = [
            SandboxFile(
                path="/run/job", content_base64="aGkg", mode="0400", uid=5, gid=6
            ),
        ];
        d.stop("a");
        got = d.start("a", spec);
        assert got.ok, got.why;
        seen = ended(d, "a");
        said = output("a");
        assert (seen.state, seen.exit_code) == ("exited", 7), str(seen) + said;
        assert "5 6 400" in said and "there" in said, said;
        assert d.list_names() == ["a"];
        d.stop("a");
        assert d.inspect("a").state == "gone" and d.list_names() == [];
        d.stop("a");
    }
}

test "a container is held to its limits" {
    d = on_docker();
    if can_run(d) {
        hog = "x=$(head -c 400000000 /dev/zero | tr '\\0' a); echo took it";
        assert d.start("m", asked(hog)).ok;
        seen = ended(d, "m");
        assert "took it" not in output("m") and seen.exit_code != 0, str(seen);
        d.stop("m");
        many = "for i in $(seq 200); do sleep 30 & done; echo done";
        assert d.start("p", asked(many, 40)).ok;
        ended(d, "p");
        assert "ork" in output("p"), output("p");
        d.stop("p");
    }
}

test "a container has no capabilities, no network and no new privileges" {
    d = on_docker();
    if can_run(d) {
        look = "grep -E 'CapEff|NoNewPrivs' /proc/self/status; ls /sys/class/net";
        assert d.start("c", asked(look)).ok;
        ended(d, "c");
        said = output("c");
        assert "0000000000000000" in said and "eth0" not in said, said;
        assert "NoNewPrivs:\t1" in said, said;
        d.stop("c");
    }
}

test "starts that cannot work say why" {
    d = on_docker();
    if can_run(d) {
        spec = asked("true");
        spec.image = "sandjac-no-such-image";
        assert d.start("n", spec).why == "the image is not on this host";
        spec = asked("true");
        spec.command = ["/no/such/program"];
        assert d.start("n", spec).ok;
        assert ended(d, "n").exit_code == 127;
        d.stop("n");
        assert "no runtime" in Container(runtime="nope").start("n", asked("true")).why;
        assert d.list_names() == [];
    }
}

test "what a proxy is made with" {
    made = proxy_of("a", [Reach(address="a.test:443", private=True)]);
    host: dict[str, any] = made["HostConfig"];
    assert host["Runtime"] == "runc" and host["ReadonlyRootfs"];
    assert host["CapDrop"] == ["ALL"] and made["User"] == "65534:65534";
    assert json.loads(made["Cmd"][0])[0]["private"] == True;
    spec = asked("true");
    spec.env = {"HTTP_PROXY": "mine"};
    env = container_of("a", spec, "runsc", "10.0.0.2")["Env"];
    assert "HTTP_PROXY=mine" in env and "https_proxy=http://egress:3128" in env;
}

test "a sandbox reaches what is listed, through its proxy, and leaves nothing" {
    d = on_docker();
    if can_run(d) {
        ask = "exec 3<>/dev/tcp/egress/3128; printf 'CONNECT %s HTTP/1.1\\r\\n\\r\\n' "
            "$1 >&3; head -1 <&3";
        script = f"ask() {{ timeout 20 bash -c \"$ASK\" x $1; }}; "
            "ask example.com:443; ask example.org:443; (exec 4<>/dev/tcp/1.1.1.1/443) "
            "2>/dev/null && echo DIRECT; getent hosts example.com && echo DNS; echo "
            "end";
        spec = asked(script);
        spec.command = ["/bin/bash", "-c", script];
        spec.env = {"ASK": ask};
        spec.egress = [Reach(address="example.com:443")];
        got = d.start("e", spec);
        assert got.ok, got.why;
        ended(d, "e");
        said = output("e");
        assert "200 Connection" in said and "403 Forbidden" in said, said;
        assert "DIRECT" not in said and "DNS" not in said and "end" in said, said;
        assert d.list_names() == ["e"];
        d.stop("e");
        assert d.list_names() == [];
    }
}

def told(d: Container, name: str, c: Command) -> tuple[Ran, str, str] {
    out = Queue[tuple[str, bytes]]();
    got = d.run(name, c, out);
    held = {"stdout": b"", "stderr": b""};
    while not out.empty() {
        (kind, data) = out.get();
        held[kind] += data;
    }
    return (got, held["stdout"].decode(), held["stderr"].decode());
}

test "a command's output, input, environment, folder, user and exit code" {
    d = on_docker();
    if can_run(d) {
        assert d.start("r", asked("sleep 60", 40)).ok;
        c = Command(
            command=["sh", "-c", "cat; echo $WORD; pwd; id -u; echo bad >&2; exit 9"],
            env={"WORD": "there"},
            cwd="/tmp",
            user="1000:1000",
            stdin_base64=base64.b64encode(b"sent ").decode(),
        );
        (got, said, wrong) = told(d, "r", c);
        assert got.exit_code == 9 and not got.timed_out, str(got);
        assert said == "sent there\n/tmp\n1000\n" and wrong == "bad\n", said + wrong;

        big = b"0123456789abcdef" * 262144;
        c = Command(command=["sha256sum"], stdin_base64=base64.b64encode(big).decode());
        assert told(d, "r", c)[1].startswith(hashlib.sha256(big).hexdigest());
        c = Command(command=["head", "-c", "5000000", "/dev/zero"]);
        assert len(told(d, "r", c)[1]) == 5000000;

        c = Command(command=["sh", "-c", "sleep 30"], timeout_seconds=1);
        got = told(d, "r", c)[0];
        assert got.timed_out and got.exit_code is None, str(got);
        assert told(d, "r", Command(command=["/no/such"]))[0].exit_code == 127;
        assert "refused" in d.run("gone", c, Queue[tuple[str, bytes]]()).why;

        held = "grep -E 'CapEff|NoNewPrivs' /proc/self/status; ulimit -u";
        said = told(d, "r", Command(command=["sh", "-c", held]))[1];
        assert "0000000000000000" in said and "NoNewPrivs:\t1" in said, said;
        d.stop("r");
    }
}
