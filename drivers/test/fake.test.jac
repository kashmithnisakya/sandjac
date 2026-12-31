def asked(command: list[str]) -> Spec {
    os.environ["SANDJAC_FAKE_DIR"] = os.path.join(os.environ["EXOJAC_TEST_DIR"], "f");
    return Spec(
        image="none",
        isolation="none",
        limits=Limits(memory_mb=16, cpus=1.0, processes=1),
        expires_in_seconds=60,
        command=command,
    );
}

def settled(d: Fake, name: str) -> Seen {
    for turn in range(200) {
        seen = d.inspect(name);
        if seen.state != "running" {
            return seen;
        }
        time.sleep(0.02);
    }
    return Seen(state="running");
}

test "a command's files, environment and exit code" {
    spec = asked(["/bin/sh", "-c", "cat run/job; printf $WORD; exit 7"]);
    spec.env = {"WORD": "there"};
    spec.files = [SandboxFile(path="/run/job", content_base64="aGkg", mode="0400")];
    d = Fake();
    assert d.start("a", spec).ok;
    seen = settled(d, "a");
    assert (seen.state, seen.exit_code) == ("exited", 7), str(seen);
    with open(os.path.join(folder_of("a"), "output")) as f {
        assert f.read() == "hi there";
    }
    assert d.inspect("a").exit_code == 7;
    d.stop("a");
    assert d.inspect("a").state == "gone";
    assert d.list_names() == [];
}

test "stop ends what the command started too" {
    d = Fake();
    assert d.start("b", asked(["/bin/sh", "-c", "sleep 60 & echo $! > kid; wait"])).ok;
    kid = 0;
    for turn in range(200) {
        try {
            with open(os.path.join(folder_of("b"), "root", "kid")) as f {
                kid = int(f.read() or "0");
            }
        } except OSError {}
        if kid {
            break;
        }
        time.sleep(0.02);
    }
    assert kid and d.inspect("b").state == "running";
    d.stop("b");
    for turn in range(100) {
        if not born(kid) {
            break;
        }
        time.sleep(0.02);
    }
    assert not born(kid), "the child outlived its sandbox";
}

test "a command that is not there" {
    d = Fake();
    got = d.start("c", asked(["/no/such/program"]));
    assert not got.ok and got.why;
    d.stop("c");
    d.stop("c");
    assert d.inspect("c").state == "gone";
}

test "a pid that is another process's now is left alone" {
    asked([]);
    os.makedirs(folder_of("d"));
    with open(os.path.join(folder_of("d"), "pid"), "w") as out {
        out.write(f"{os.getpid()} Thu Jan  1 00:00:00 1970");
    }
    assert pid_of("d") == 0;
    Fake().stop("d");
    assert Fake().inspect("d").state == "gone";
}
