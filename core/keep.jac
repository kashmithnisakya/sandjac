"""The sandboxes this host keeps: their records, their room, and the work that settles
them."""

import logging;
import os;
import threading;
import time;
import from stdjac { commit }

glob LIVE: tuple[str, ...] = ("starting", "running", "stopping"),
     KEPT_SECONDS: int = 3600,
     LOOK_SECONDS: float = 2.0,
     SWEEP_SECONDS: float = 60.0,
     ORDER: dict[str, int] = {"none": 0, "container": 1, "gvisor": 2, "vm": 3};

node Sandbox {
    has name: str,
        driver: str,
        isolation: str,
        digest: str,
        memory_mb: int,
        made_at: int,
        expires_at: int,
        state: str = "starting",
        reason: str = "",
        exit_code: int | None = None,
        ended_at: int = 0;
}

obj SandboxView {
    has name: str,
        state: str,
        driver: str,
        isolation: str,
        made_at: int,
        expires_at: int,
        reason: str = "",
        exit_code: int | None = None,
        ended_at: int | None = None;
}

obj Problem {
    has code: str,
        message: str;
}

obj Answer {
    has sandbox: SandboxView | None = None,
        problem: Problem | None = None,
        made: bool = False;
}

obj Room {
    has sandboxes: int,
        memory_mb: int;
}

obj HostView {
    has features: Features | None,
        total: Room,
        free: Room;
}

obj Work {
    has busy: dict[str, str] = {},
        said: dict[str, Seen] = {},
        looked: dict[str, float] = {},
        strays: list[str] = [],
        swept: float = 0.0;
}

glob WORK: threading.Shared[Work] = threading.Shared[Work](Work()),
     DOOR: threading.Lock = threading.Lock();

def log -> logging.Logger;
def refused(code: str, message: str) -> Answer;
def shown(s: Sandbox) -> SandboxView;
def named(wanted: str) -> Sandbox | None;
def live -> list[Sandbox];
def number(variable: str, fallback: int) -> int;
def room_total -> Room;
def room_free -> Room;
def host_view -> HostView;

def create(name: str, spec: &Spec, at: int) -> Answer;
def read(name: str) -> Answer;
def listed -> list[SandboxView];
def extend(name: str, seconds: int, at: int) -> Answer;
def stop(name: str) -> Answer;

def take(name: str, what: str) -> bool;
def finish(name: str, seen: Seen);
def is_busy(name: str) -> bool;
def do_start(name: str, moved: threading.Transfer[Spec]);
def do_look(name: str);
def do_stop(name: str);
def do_sweep;
def begin(name: str, what: str);

def apply(s: Sandbox, seen: Seen, at: int);
def settle(s: Sandbox, at: int);
def sweep;
def settle_all(at: int);

@schedule(interval=1.0)
def tick;
