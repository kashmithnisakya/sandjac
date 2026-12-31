def fake_host(memory: int = 1000, most: int = 10) {
    os.environ["SANDJAC_DRIVER"] = "fake";
    os.environ["SANDJAC_ALLOW_FAKE"] = "1";
    os.environ["SANDJAC_FAKE_DIR"] = os.path.join(os.environ["EXOJAC_TEST_DIR"], "f");
    os.environ["SANDJAC_MEMORY_MB"] = str(memory);
    os.environ["SANDJAC_MAX_SANDBOXES"] = str(most);
}

def asked(
    script: str = "sleep 60", isolation: str = "none", memory: int = 100, disk: int = 0
) -> own Spec {
    return Spec(
        image="none",
        isolation=isolation,
        limits=Limits(memory_mb=memory, cpus=1.0, processes=8, disk_mb=disk),
        expires_in_seconds=60,
        command=["/bin/sh", "-c", script],
    );
}

def code_of(a: Answer) -> str {
    return a.problem.code if a.problem is not None else "";
}

def state_of(name: str) -> str {
    got = read(name).sandbox;
    return got.state if got is not None else "none";
}

def until(name: str, state: str, at: int = 1000) -> bool {
    for turn in range(400) {
        settle_all(at);
        if state_of(name) == state {
            return True;
        }
        with WORK as w {
            w.looked = {};
        }
        time.sleep(0.02);
    }
    return False;
}

test "a sandbox starts, exits, and says how" {
    fake_host();
    made = create("a", asked("exit 3"), 1000).sandbox;
    assert made is not None and made.state == "starting" and made.expires_at == 1060;
    assert until("a", "ended");
    got = read("a").sandbox;
    assert got is not None;
    assert (got.exit_code, got.reason, got.ended_at) == (3, "exited", 1000), str(got);
    assert os.listdir(os.environ["SANDJAC_FAKE_DIR"]) == [];
}

test "the same request twice makes one sandbox, another is refused" {
    fake_host();
    create("a", asked(), 1000);
    assert code_of(create("a", asked(), 1001)) == "";
    assert len(listed()) == 1;
    assert code_of(create("a", asked("sleep 61"), 1001)) == "name_taken";
    stop("a");
    assert until("a", "ended");
}

test "a sandbox ends at its expiry, and extending moves it" {
    fake_host();
    create("a", asked(), 1000);
    assert until("a", "running");
    assert code_of(extend("a", 100, 1050)) == "";
    settle_all(1100);
    assert state_of("a") == "running";
    assert until("a", "ended", 1150);
    got = read("a").sandbox;
    assert got is not None and got.reason == "expired";
    assert code_of(extend("a", 100, 1151)) == "ended";
}

test "a stop while it starts still removes it" {
    fake_host();
    create("a", asked(), 1000);
    assert code_of(stop("a")) == "";
    assert state_of("a") == "stopping";
    assert until("a", "ended");
    assert code_of(stop("a")) == "";
    assert os.listdir(os.environ["SANDJAC_FAKE_DIR"]) == [];
}

test "a host with no room refuses, and has it again after" {
    fake_host(150);
    create("a", asked(), 1000);
    assert code_of(create("b", asked(), 1000)) == "full";
    stop("a");
    assert code_of(create("b", asked(), 1000)) == "full", "a is not removed yet";
    assert until("a", "ended");
    assert code_of(create("b", asked(), 1000)) == "";
    stop("b");
    assert until("b", "ended");
}

test "a host with the most sandboxes it may have refuses" {
    fake_host(1000, 1);
    create("a", asked(), 1000);
    assert code_of(create("b", asked(), 1000)) == "full";
    stop("a");
    assert until("a", "ended");
}

test "isolation and limits are never lowered" {
    fake_host();
    for level in ["container", "gvisor", "vm"] {
        assert code_of(create("a", asked(isolation=level), 1000))
            == "isolation_unavailable";
    }
    assert code_of(create("a", asked(disk=5), 1000)) == "limit_unavailable";
    os.environ["SANDJAC_ALLOW_FAKE"] = "";
    assert code_of(create("a", asked(), 1000)) == "isolation_unavailable";
    assert listed() == [];
}

test "a start that fails leaves nothing" {
    fake_host();
    spec = asked();
    spec.command = ["/no/such/program"];
    create("a", spec, 1000);
    assert until("a", "failed");
    got = read("a").sandbox;
    assert got is not None and got.reason == "the command cannot be run";
    assert os.listdir(os.environ["SANDJAC_FAKE_DIR"]) == [];
}

test "a sandbox with no record is removed" {
    fake_host();
    os.makedirs(os.path.join(os.environ["SANDJAC_FAKE_DIR"], "stray"));
    for turn in range(200) {
        settle_all(1000);
        if not os.listdir(os.environ["SANDJAC_FAKE_DIR"]) {
            break;
        }
        time.sleep(0.02);
    }
    assert os.listdir(os.environ["SANDJAC_FAKE_DIR"]) == [];
}

test "a record goes an hour after its sandbox" {
    fake_host();
    create("a", asked("exit 0"), 1000);
    assert until("a", "ended");
    settle_all(1000 + KEPT_SECONDS - 1);
    assert state_of("a") == "ended";
    settle_all(1000 + KEPT_SECONDS);
    assert code_of(read("a")) == "not_found";
}

test "a driver that does not answer ends nothing" {
    s = Sandbox(
        name="a",
        driver="fake",
        isolation="none",
        digest="",
        memory_mb=1,
        made_at=1,
        expires_at=2,
        state="running",
    );
    apply(s, Seen(state="unanswered"), 1);
    assert s.state == "running";
    apply(s, Seen(state="gone"), 1);
    assert (s.state, s.reason) == ("ended", "lost");
}

test "many quick sandboxes at once each say how they ended" {
    fake_host(100000, 100);
    for i in range(40) {
        create(f"p{i}", asked(f"exit {i}"), 1000);
    }
    for i in range(40) {
        assert until(f"p{i}", "ended"), f"p{i} is {state_of(f'p{i}')}";
        got = read(f"p{i}").sandbox;
        assert got is not None and got.exit_code == i, str(got);
    }
    assert os.listdir(os.environ["SANDJAC_FAKE_DIR"]) == [];
}
