"""Docker's own API, over its Unix socket."""

import http.client;
import json;
import os;
import socket;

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
def engine_json(method: str, path: str, body: any) -> Reply;
