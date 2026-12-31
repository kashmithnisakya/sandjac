"""Drives the built server over HTTP, kills it while a sandbox runs, and checks what is
left."""

import http.client;
import json;
import os;
import shutil;
import signal;
import socket;
import subprocess;
import sys;
import tempfile;
import time;

glob KEY: str = "gate-key";

obj Served {
    has program: str,
        home: str,
        port: int,
        pid: int = 0;

    def start;
    def end(how: int);
    def call(method: str, path: str, body: str = "", key: str = KEY) -> tuple[int, any];
    def until(name: str, state: str) -> any;
}

def free_port -> int;
def request(script: str, isolation: str = "none") -> str;
def check(what: str, held: bool);
def drive(s: Served);
