"""The first process of a test microVM: it sets the machine up, runs commands the host sends, and carries proxy connections out."""

import asyncio;
import from asyncio.subprocess { DEVNULL, PIPE, STDOUT }
import base64;
import fcntl;
import json;
import os;
import socket;
import struct;

import from c {
    def mount(source: str, target: str, kind: str, flags: u64, data: str) -> i32;
    def reboot(how: i32) -> i32;
    def sync;
}

glob mine: list[int] = [],
     told: list[int] = [0];

def prepare {
    for (source, target, kind, data) in [
        ("proc", "/proc", "proc", ""),
        ("sysfs", "/sys", "sysfs", ""),
        ("devtmpfs", "/dev", "devtmpfs", ""),
        ("devpts", "/dev/pts", "devpts", "ptmxmode=0666,mode=0620,gid=5"),
        ("tmpfs", "/dev/shm", "tmpfs", "mode=1777"),
        ("tmpfs", "/tmp", "tmpfs", "mode=1777"),
        ("tmpfs", "/run/flowline", "tmpfs", "mode=0700,uid=10001,gid=10001"),
    ] {
        os.makedirs(target, exist_ok=True);
        said = mount(source, target, kind, u64(0), data);
        print("mount", target, "ok" if said == 0 else "failed");
    }
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM);
    fcntl.ioctl(s.fileno(), 0x8914, struct.pack("16sH14s", b"lo", 0x41, b""));
    s.close();
}

async def carry(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) {
    loop = asyncio.get_running_loop();
    host = socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM);
    host.setblocking(False);
    try {
        await loop.sock_connect(host, (2, 3128));
        await asyncio.gather(outward(reader, host), inward(host, writer));
    } except OSError as e {
        print("carry:", type(e).__name__);
    } finally {
        host.close();
        writer.close();
    }
}

async def outward(reader: asyncio.StreamReader, host: socket.socket) {
    loop = asyncio.get_running_loop();
    while True {
        part = await reader.read(65536);
        if not part {
            host.shutdown(socket.SHUT_WR);
            return;
        }
        await loop.sock_sendall(host, part);
    }
}

async def inward(host: socket.socket, writer: asyncio.StreamWriter) {
    loop = asyncio.get_running_loop();
    while True {
        part = await loop.sock_recv(host, 65536);
        if not part {
            writer.close();
            return;
        }
        writer.write(part);
        await writer.drain();
    }
}

async def answer(link: socket.socket) {
    loop = asyncio.get_running_loop();
    text = b"";
    while not text.endswith(b"\n") {
        part = await loop.sock_recv(link, 65536);
        if not part {
            link.close();
            return;
        }
        text += part;
    }
    asked: dict[str, any] = json.loads(text.decode());
    reply: dict[str, any] = {"code": 0, "out": ""};
    try {
        if asked["op"] == "file" {
            with open(str(asked["path"]), "wb") as f {
                f.write(base64.b64decode(str(asked["content"])));
            }
        } elif asked["op"] == "run" {
            child = await asyncio.create_subprocess_exec(
                *[str(w) for w in asked["command"]],
                stdin=DEVNULL,
                stdout=PIPE,
                stderr=STDOUT,
                env={str(k): str(v) for (k, v) in asked["env"].items()},
                cwd="/work"
            );
            mine.append(child.pid);
            (out, _) = await child.communicate();
            mine.remove(child.pid);
            reply = {"code": child.returncode, "out": out.decode(errors="replace")};
        }
    } except OSError as e {
        reply = {"code": -1, "out": str(e)};
    }
    await loop.sock_sendall(link, (json.dumps(reply) + "\n").encode());
    link.close();
    if asked["op"] == "off" {
        sync();
        reboot(i32(0x1234567));
    }
}

async def collect {
    while True {
        await asyncio.sleep(0.2);
        try {
            seen = os.waitid(os.P_ALL, 0, os.WEXITED | os.WNOWAIT | os.WNOHANG);
            if seen is not None and seen.si_pid and seen.si_pid not in mine {
                os.waitpid(seen.si_pid, 0);
                told[0] += 1;
            }
        } except ChildProcessError {}
    }
}

async def work {
    loop = asyncio.get_running_loop();
    door = await asyncio.start_server(carry, "127.0.0.1", 3128);
    s = socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM);
    s.bind((socket.VMADDR_CID_ANY, 5000));
    s.listen(16);
    s.setblocking(False);
    tasks: list[asyncio.Task[None]] = [asyncio.create_task(collect())];
    print("guest ready", door.is_serving());
    while True {
        (link, _) = await loop.sock_accept(s);
        link.setblocking(False);
        tasks.append(asyncio.create_task(answer(link)));
    }
}

with entry:__main__ {
    prepare();
    asyncio.run(work());
}
