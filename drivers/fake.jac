"""A driver for tests that runs a command as a plain process. It isolates nothing."""

import base64;
import os;
import shutil;
import signal;
import subprocess;
import tempfile;
import time;
import threading;
import from queue { Queue, SimpleQueue }

glob children: threading.ConcurrentDict[str, int] = threading.ConcurrentDict[str, int](),
     codes: threading.ConcurrentDict[str, int] = threading.ConcurrentDict[str, int](),
     ending: threading.Lock = threading.Lock();

def fake_home -> str;
def folder_of(name: str) -> str;
def born(pid: int) -> str;
def pid_of(name: str) -> int;
def put_files(top: str, spec: Spec);
def end_group(pid: int);
def see_out(
    name: str,
    command: threading.Transfer[list[str]],
    env: threading.Transfer[dict[str, str]],
    up: SimpleQueue[bool],
);

obj Fake(Driver) {
    def features -> Features;
    def start(name: str, spec: Spec) -> Started;
    def inspect(name: str) -> Seen;
    def stop(name: str);
    def run(name: str, c: Command, out: Queue[tuple[str, bytes]]) -> Ran;
    def list_names -> list[str];
}
