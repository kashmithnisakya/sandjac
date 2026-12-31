"""What a caller asks for when it creates a sandbox, and the checks on it."""

import base64;
import hashlib;
import json;
import re;
import from urllib.parse { urlsplit }

glob ISOLATIONS: tuple[str, ...] = ("none", "container", "gvisor", "vm"),
     CAPABILITIES: tuple[str, ...] = ("SETUID", "SETGID", "SETPCAP", "KILL"),
     LONGEST_SECONDS: int = 86400,
     LONGEST_COMMAND: int = 3600,
     NAME_RULE: str = "a name is 1 to 63 of a-z, 0-9 and '-', and starts with a letter "
         "or digit";

obj Limits {
    has memory_mb: int,
        cpus: float,
        processes: int,
        disk_mb: int = 0;
}

obj SandboxFile {
    has path: str,
        content_base64: str,
        mode: str = "0600",
        uid: int = 0,
        gid: int = 0;
}

obj Command {
    has command: list[str],
        env: dict[str, str] = {},
        cwd: str = "",
        user: str = "",
        stdin_base64: str = "",
        timeout_seconds: int = 60,
        stream: bool = False;
}

obj Reach {
    has address: str,
        private: bool = False,
        key_sha256: str = "";
}

obj Spec {
    has image: str,
        isolation: str,
        limits: Limits,
        expires_in_seconds: int,
        command: list[str] = [],
        env: dict[str, str] = {},
        files: list[SandboxFile] = [],
        capabilities: list[str] = [],
        egress: list[Reach] = [];
}

def is_name(name: str) -> bool;
def is_address(text: str) -> bool;
def limits_problem(limits: Limits) -> str;
def file_problem(f: SandboxFile) -> str;
def reach_problem(r: Reach) -> str;
def env_problem(env: dict[str, str]) -> str;
def command_problem(c: &Command) -> str;
def command_copied(c: &Command) -> own Command;
def spec_problem(spec: &Spec) -> str;
def spec_digest(spec: &Spec) -> str;
def copied(spec: &Spec) -> own Spec;
