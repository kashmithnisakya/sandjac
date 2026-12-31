"""Docker's own API, over its Unix socket."""

import http.client;
import json;
import os;
import select;
import socket;
import time;
import from queue { Queue }

glob API: str = "/v1.48";

obj Reply {
    has status: int,
        body: bytes = b"";

    def ok -> bool;
    def data -> any;
}

def socket_path -> str;
def engine(
    method: str,
    path: str,
    body: bytes = b"",
    kind: str = "application/json",
    seconds: float = 60.0,
) -> Reply;
def attached(path: str) -> socket.socket;
def carry(
    s: socket.socket, sent: bytes, out: Queue[tuple[str, bytes]], until: float
) -> bool;
def engine_json(method: str, path: str, body: any) -> Reply;
