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
