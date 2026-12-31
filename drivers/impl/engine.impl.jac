impl Reply.ok -> bool {
    return 200 <= self.status and self.status < 300;
}

impl Reply.data -> any {
    return json.loads(self.body) if self.body else None;
}

impl socket_path -> str {
    named = os.environ.get("DOCKER_HOST", "").strip();
    if named.startswith("unix://") {
        return named[7:];
    }
    mine = os.path.expanduser("~/.docker/run/docker.sock");
    return mine if os.path.exists(mine) else "/var/run/docker.sock";
}

impl engine(
    method: str,
    path: str,
    body: bytes = b"",
    kind: str = "application/json",
    seconds: float = 60.0,
) -> Reply {
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM);
    s.settimeout(seconds);
    c = http.client.HTTPConnection("docker", timeout=seconds);
    try {
        s.connect(socket_path());
        c.sock = s;
        c.request(method, API + path, body=body, headers={"Content-Type": kind});
        r = c.getresponse();
        return Reply(status=r.status, body=r.read());
    } finally {
        c.close();
        s.close();
    }
}

impl engine_json(method: str, path: str, body: any) -> Reply {
    return engine(method, path, json.dumps(body).encode());
}

impl attached(path: str) -> socket.socket {
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM);
    s.settimeout(30.0);
    s.connect(socket_path());
    body = b'{"Detach": false, "Tty": false}';
    s.sendall(
        f"POST {API}{path} HTTP/1.1\r\nHost: docker\r\n"
        "Content-Type: application/json\r\nConnection: Upgrade\r\nUpgrade: tcp\r\n"
        f"Content-Length: {len(body)}\r\n\r\n".encode()
            + body,
    );
    head = b"";
    while not head.endswith(b"\r\n\r\n") {
        one = s.recv(1);
        if not one or len(head) > 65536 {
            break;
        }
        head += one;
    }
    if not head.startswith(b"HTTP/1.1 101 ") {
        s.close();
        raise OSError("Docker did not start the command");
    }
    return s;
}

impl carry(
    s: socket.socket, sent: bytes, out: Queue[tuple[str, bytes]], until: float
) -> bool {
    s.setblocking(False);
    at = 0;
    open_in = True;
    (header, left, kind) = (b"", 0, "stdout");
    while time.monotonic() < until {
        if open_in and at >= len(sent) {
            s.shutdown(socket.SHUT_WR);
            open_in = False;
        }
        (can_read, can_write, _) = select.select([s], [s] if open_in else [], [], 1.0);
        if can_write {
            try {
                at += s.send(sent[at:at + 65536]);
            } except BlockingIOError {} except BrokenPipeError {
                (open_in, at) = (False, len(sent));
            }
        }
        if not can_read {
            continue;
        }
        try {
            data = s.recv(65536);
        } except BlockingIOError {
            continue;
        }
        if not data {
            return True;
        }
        while data {
            if left {
                out.put((kind, data[:left]), timeout=30.0);
                (data, left) = (data[left:], max(0, left - len(data)));
                continue;
            }
            need = 8 - len(header);
            header += data[:need];
            data = data[need:];
            if len(header) == 8 {
                kind = "stderr" if header[0] == 2 else "stdout";
                left = int.from_bytes(header[4:8], "big");
                header = b"";
            }
        }
    }
    return False;
}
