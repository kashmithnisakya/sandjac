"""Sandboxes as Docker containers, in gVisor or, for development, on the host's
kernel."""

import base64;
import hashlib;
import io;
import json;
import os;
import tarfile;
import time;
import from urllib.parse { quote }

glob OLDEST_DOCKER: int = 28,
     SPARE_PROCESSES: int = 256,
     LABEL: str = "sandjac.instance",
     NAME_LABEL: str = "sandjac.sandbox";

def instance_tag -> str;
def in_docker(name: str) -> str;
def labels(name: str) -> dict[str, str];
def filters -> str;
def packed(files: list[SandboxFile]) -> bytes;
def container_of(name: str, spec: Spec, runtime: str) -> dict[str, any];
def docker_problem(runtime: str) -> str;
def is_gone(r: Reply) -> bool;

obj Container(Driver) {
    has runtime: str;

    def features -> Features;
    def start(name: str, spec: Spec) -> Started;
    def inspect(name: str) -> Seen;
    def stop(name: str);
    def list_names -> list[str];
}
