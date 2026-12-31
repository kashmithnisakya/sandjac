"""What every driver of sandboxes provides, and what it answers."""

obj Features {
    has driver: str,
        isolation: str,
        disk_limit: bool = False,
        pause: bool = False;
}

obj Started {
    has ok: bool,
        why: str = "";
}

obj Seen {
    has state: str,
        exit_code: int | None = None,
        why: str = "";
}

obj Driver {
    def features -> Features abst;
    def start(name: str, spec: Spec) -> Started abst;
    def inspect(name: str) -> Seen abst;
    def stop(name: str) abst;
    def list_names -> list[str] abst;
}
