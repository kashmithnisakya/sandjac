"""Drives the built server over HTTP, kills it while a sandbox runs, attacks it from
inside one, and checks what is left."""

import http.client;
import json;
import os;
import shutil;
import signal;
import socket;
import subprocess;
import sys;
import tempfile;
import threading;
import time;

glob KEY: str = "gate-key",
     IMAGE: str = "debian:13-slim";

obj Served {
    has program: str,
        home: str,
        port: int,
        driver: str = "fake",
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
def ask_docker(*args: str) -> str;
def real(script: str, processes: int = 64) -> any;
def output(name: str) -> str;
def until_says(name: str, word: str) -> str;
def host_addresses -> list[str];
def answer_forever(port: int);
def left -> str;
def attack(s: Served, script: str);
