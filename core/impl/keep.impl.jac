impl log -> logging.Logger {
    return logging.getLogger("sandjac");
}

impl refused(code: str, message: str) -> Answer {
    return Answer(problem=Problem(code=code, message=message));
}

impl shown(s: Sandbox) -> SandboxView {
    return SandboxView(
        name=s.name,
        state=s.state,
        driver=s.driver,
        isolation=s.isolation,
        made_at=s.made_at,
        expires_at=s.expires_at,
        reason=s.reason,
        exit_code=s.exit_code,
        ended_at=s.ended_at or None,
    );
}

impl named(wanted: str) -> Sandbox | None {
    found = [root.shared --> [?:Sandbox, name == wanted]];
    return found[0] if found else None;
}

impl live -> list[Sandbox] {
    return [s for s in [root.shared --> [?:Sandbox]] if s.state in LIVE];
}

impl number(variable: str, fallback: int) -> int {
    said = os.environ.get(variable, "").strip();
    return int(said) if said.isdigit() and int(said) > 0 else fallback;
}

impl room_total -> Room {
    machine = os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES") // 1048576;
    return Room(
        sandboxes=number("SANDJAC_MAX_SANDBOXES", 64),
        memory_mb=number("SANDJAC_MEMORY_MB", machine * 3 // 4),
    );
}

impl room_free -> Room {
    total = room_total();
    held = live();
    return Room(
        sandboxes=max(0, total.sandboxes - len(held)),
        memory_mb=max(0, total.memory_mb - sum([s.memory_mb for s in held])),
    );
}

impl host_view -> HostView {
    d = driver();
    with DOOR {
        return HostView(
            features=d.features() if d is not None else None,
            total=room_total(),
            free=room_free(),
        );
    }
}

impl create(name: str, spec: &Spec, at: int) -> Answer {
    if not is_name(name) {
        return refused("invalid", NAME_RULE);
    }
    problem = spec_problem(spec);
    if problem {
        return refused("invalid", problem);
    }
    digest = spec_digest(spec);
    with DOOR {
        there = named(name);
        if there is not None {
            if there.digest != digest {
                return refused(
                    "name_taken", "another request made a sandbox of this name"
                );
            }
            return Answer(sandbox=shown(there));
        }
        d = driver();
        if d is None {
            return refused("isolation_unavailable", "this host has no driver");
        }
        has_it = d.features();
        if ORDER[has_it.isolation] < ORDER[spec.isolation] {
            return refused(
                "isolation_unavailable",
                f"this host gives {has_it.isolation}, which is less than "
                f"{spec.isolation}",
            );
        }
        if spec.limits.disk_mb and not has_it.disk_limit {
            return refused(
                "limit_unavailable", "this host cannot limit a sandbox's disk"
            );
        }
        free = room_free();
        if free.sandboxes < 1 or free.memory_mb < spec.limits.memory_mb {
            return refused("full", "this host has no room for the sandbox now");
        }
        if not take(name, "start") {
            return refused("busy", "a sandbox of this name is still being removed");
        }
        made = Sandbox(
            name=name,
            driver=has_it.driver,
            isolation=has_it.isolation,
            digest=digest,
            memory_mb=spec.limits.memory_mb,
            made_at=at,
            expires_at=at + spec.expires_in_seconds,
        );
        root.shared ++> made;
        commit();
        threading.Thread(
            target=do_start,
            args=(name, threading.Transfer[Spec](copied(spec))),
            name="start",
            daemon=True,
        ).start();
        return Answer(sandbox=shown(made), made=True);
    }
}

impl read(name: str) -> Answer {
    with DOOR {
        s = named(name);
        return Answer(sandbox=shown(s))
            if s is not None
            else refused("not_found", "there is no sandbox of this name");
    }
}

impl listed -> list[SandboxView] {
    with DOOR {
        return sorted(
            [shown(s) for s in [root.shared --> [?:Sandbox]]],
            key=lambda (v: SandboxView) -> str { v.name },
        );
    }
}

impl extend(name: str, seconds: int, at: int) -> Answer {
    if seconds < 1 or seconds > LONGEST_SECONDS {
        return refused("invalid", "seconds is from 1 to " + str(LONGEST_SECONDS));
    }
    with DOOR {
        s = named(name);
        if s is None {
            return refused("not_found", "there is no sandbox of this name");
        }
        if s.state not in ("starting", "running") {
            return refused("ended", "the sandbox has ended");
        }
        s.expires_at = at + seconds;
        return Answer(sandbox=shown(s));
    }
}

impl stop(name: str) -> Answer {
    with DOOR {
        s = named(name);
        if s is None {
            return refused("not_found", "there is no sandbox of this name");
        }
        if s.state in ("starting", "running") {
            (s.state, s.reason) = ("stopping", "stopped");
        }
        return Answer(sandbox=shown(s));
    }
}

impl take(name: str, what: str) -> bool {
    with WORK as w {
        if name in w.busy {
            return False;
        }
        w.busy[name] = what;
        return True;
    }
}

impl finish(name: str, seen: Seen) {
    (state, code, why) = (seen.state, seen.exit_code, seen.why);
    with WORK as w {
        w.said[name] = Seen(state=state, exit_code=code, why=why);
        w.busy.pop(name, "");
    }
}

impl is_busy(name: str) -> bool {
    with WORK as w {
        return name in w.busy;
    }
}

impl do_start(name: str, moved: threading.Transfer[Spec]) {
    seen = Seen(state="failed", why="the driver failed");
    d = driver();
    try {
        if d is not None {
            up = d.start(name, moved.take());
            seen = Seen(state="running" if up.ok else "failed", why=up.why);
        }
    } except Exception as e {
        log().warning(f"sandbox {name}: start raised {type(e).__name__}");
    }
    if seen.state == "failed" and d is not None {
        try {
            d.stop(name);
        } except Exception as e {
            log().warning(f"sandbox {name}: stop raised {type(e).__name__}");
        }
    }
    finish(name, seen);
}

impl do_look(name: str) {
    seen = Seen(state="unanswered");
    try {
        d = driver();
        if d is not None {
            seen = d.inspect(name);
        }
    } except Exception as e {
        log().warning(f"sandbox {name}: inspect raised {type(e).__name__}");
    }
    finish(name, seen);
}

impl do_stop(name: str) {
    seen = Seen(state="unanswered");
    try {
        d = driver();
        if d is not None {
            d.stop(name);
            seen = d.inspect(name);
        }
    } except Exception as e {
        log().warning(f"sandbox {name}: stop raised {type(e).__name__}");
    }
    finish(name, seen);
}

impl do_sweep {
    found: list[str] = [];
    try {
        d = driver();
        if d is not None {
            found = d.list_names();
        }
    } except Exception as e {
        log().warning(f"list raised {type(e).__name__}");
    }
    with WORK as w {
        w.strays = [n for n in found];
    }
}

impl begin(name: str, what: str) {
    if not take(name, what) {
        return;
    }
    if what == "stop" {
        threading.Thread(target=do_stop, args=(name,), name=what, daemon=True).start();
    } else {
        threading.Thread(target=do_look, args=(name,), name=what, daemon=True).start();
    }
}

impl apply(s: Sandbox, seen: Seen, at: int) {
    if seen.state == "failed" {
        (s.state, s.ended_at) = ("failed" if s.state == "starting" else "ended", at);
        s.reason = s.reason or seen.why;
    } elif seen.state == "running" and s.state == "starting" {
        s.state = "running";
    } elif seen.state == "exited" and s.state == "running" {
        (s.state, s.reason, s.exit_code) = ("stopping", "exited", seen.exit_code);
    } elif seen.state == "gone" and s.state in ("running", "stopping") {
        s.reason = s.reason or "lost";
        (s.state, s.ended_at) = ("ended", at);
    } else {
        return;
    }
    log().info(f"sandbox {s.name}: {s.state} {s.reason}");
}

impl settle(s: Sandbox, at: int) {
    (state, code, why) = ("", 0, "");
    (coded, busy, due) = (False, False, False);
    with WORK as w {
        busy = s.name in w.busy;
        if not busy and s.name in w.said {
            got = w.said.pop(s.name);
            (state, why, coded) = (got.state, got.why, got.exit_code is not None);
            code = got.exit_code or 0;
        }
        due = time.monotonic() - w.looked.get(s.name, 0.0) >= LOOK_SECONDS;
    }
    if state {
        apply(s, Seen(state=state, exit_code=code if coded else None, why=why), at);
    } elif s.state == "starting" and not busy {
        (s.state, s.reason) = ("stopping", "sandjac restarted while it was starting");
    }
    if s.state in ("starting", "running") and at >= s.expires_at {
        (s.state, s.reason) = ("stopping", "expired");
    }
    if busy or not due or s.state not in ("running", "stopping") {
        return;
    }
    with WORK as w {
        w.looked[s.name] = time.monotonic();
    }
    if s.state == "stopping" {
        begin(s.name, "stop");
    } else {
        begin(s.name, "look");
    }
}

impl sweep {
    strays: list[str] = [];
    due = False;
    with WORK as w {
        strays = [n for n in w.strays];
        w.strays = [];
        due = w.swept == 0.0 or time.monotonic() - w.swept >= SWEEP_SECONDS;
        if due {
            w.swept = time.monotonic();
        }
    }
    held = {s.name for s in live()};
    for name in strays {
        if name not in held {
            log().warning(f"sandbox {name}: no record of it, so it is removed");
            begin(name, "stop");
        }
    }
    if due {
        threading.Thread(target=do_sweep, name="sweep", daemon=True).start();
    }
}

impl settle_all(at: int) {
    with DOOR {
        for s in [root.shared --> [?:Sandbox]] {
            if s.state in LIVE {
                settle(s, at);
            } elif at - s.ended_at >= KEPT_SECONDS {
                del s;
            }
        }
        sweep();
        held = {s.name for s in live()};
        with WORK as w {
            for name in [n for n in w.looked if n not in held] {
                w.looked.pop(name);
            }
            for name in [n for n in w.said if n not in held] {
                w.said.pop(name);
            }
        }
    }
}

impl tick {
    settle_all(int(time.time()));
}
