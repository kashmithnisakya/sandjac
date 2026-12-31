def good -> Spec {
    return Spec(
        image="flowline-bridge:review",
        isolation="container",
        limits=Limits(memory_mb=64, cpus=1.0, processes=16),
        expires_in_seconds=60,
    );
}

test "a plain request is accepted" {
    assert spec_problem(good()) == "";
}

test "names that a driver could misread are refused" {
    for name in ["a", "flowline-run-0123456789abcdef-1", "9x"] {
        assert is_name(name), name;
    }
    for name in ["", "-rf", "A", "a b", "a/b", "..", "a\n", "x" * 64] {
        assert not is_name(name), repr(name);
    }
}

test "an image that reads as an option is refused" {
    for image in ["", "--privileged", "a b", "a\n"] {
        s = good();
        s.image = image;
        assert spec_problem(s) != "", repr(image);
    }
}

test "isolation has to be one of the levels" {
    s = good();
    s.isolation = "docker";
    assert "isolation" in spec_problem(s);
}

test "limits and expiry are bounded" {
    for (memory, cpus, processes, disk, seconds) in [
        (0, 1.0, 16, 0, 60),
        (64, 0.0, 16, 0, 60),
        (64, float("nan"), 16, 0, 60),
        (64, 1.0, 0, 0, 60),
        (64, 1.0, 16, -1, 60),
        (64, 1.0, 16, 0, 0),
        (64, 1.0, 16, 0, LONGEST_SECONDS + 1),
    ] {
        s = good();
        s.limits = Limits(
            memory_mb=memory, cpus=cpus, processes=processes, disk_mb=disk
        );
        s.expires_in_seconds = seconds;
        assert spec_problem(s) != "", f"{memory} {cpus} {processes} {disk} {seconds}";
    }
}

test "a file stays at the path it names" {
    ok = SandboxFile(path="/run/job.json", content_base64="aGk=", mode="0400");
    assert file_problem(ok) == "";
    for path in ["job.json", "/", "/../x", "/a/../b", "/a//b", "/a/", "/a\0b"] {
        assert file_problem(SandboxFile(path=path, content_base64="")) != "", repr(
            path
        );
    }
    assert file_problem(SandboxFile(path="/a", content_base64="", mode="4755")) != "";
    assert file_problem(SandboxFile(path="/a", content_base64="!!")) != "";
    assert file_problem(SandboxFile(path="/a", content_base64="", uid=-1)) != "";
}

test "two files of one path are refused" {
    s = good();
    s.files = [
        SandboxFile(path="/a", content_base64=""),
        SandboxFile(path="/a", content_base64=""),
    ];
    assert "same path" in spec_problem(s);
}

test "an egress rule is one host and one port" {
    for address in ["example.com:443", "127.0.0.1:8000", "[::1]:80"] {
        assert reach_problem(Reach(address=address)) == "", address;
    }
    for address in [
        "example.com",
        "https://example.com:443",
        "a@b:1",
        "a:1/x",
        "a:1#k",
        "a:0",
        "a:99999",
        "",
        "a b:1",
        "a:1\n",
    ] {
        assert reach_problem(Reach(address=address)) != "", repr(address);
    }
    assert reach_problem(Reach(address="a:1", key_sha256="abc")) != "";
}

test "only listed capabilities may be asked for" {
    s = good();
    s.capabilities = ["SETUID"];
    assert spec_problem(s) == "";
    s.capabilities = ["SYS_ADMIN"];
    assert spec_problem(s) != "";
}

test "env names are names" {
    s = good();
    s.env = {"A=B": "x"};
    assert spec_problem(s) != "";
}

test "the digest tells requests apart, and leaves secrets out" {
    a = good();
    b = good();
    assert spec_digest(a) == spec_digest(b);
    b.command = ["sleep", "1"];
    assert spec_digest(a) != spec_digest(b);
    a = good();
    b = good();
    a.files = [SandboxFile(path="/k", content_base64="YQ==")];
    b.files = [SandboxFile(path="/k", content_base64="Yg==")];
    assert spec_digest(a) == spec_digest(b);
    b.files[0].mode = "0400";
    assert spec_digest(a) != spec_digest(b);
}
