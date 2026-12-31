"""Starts a test microVM through Firecracker's socket, talks to it, and is its only way out."""

import asyncio;
import from asyncio.subprocess { DEVNULL, STDOUT, Process }
import base64;
import json;
import os;
import sys;
import time;

glob ALLOWED: list[str] = ["example.com:443", "github.com:443"],
     PATH: str = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
     bad: list[str] = [];

async def pipe(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) {
    try {
        while True {
            part = await reader.read(65536);
            if not part {
                break;
            }
            writer.write(part);
            await writer.drain();
        }
        writer.write_eof();
    } except OSError {}
}

async def door(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) {
    try {
        head = await reader.readuntil(b"\r\n\r\n");
        words = head.split(b"\r\n")[0].decode().split(" ");
        if words[0] != "CONNECT" or words[1] not in ALLOWED {
            writer.write(b"HTTP/1.1 403 Forbidden\r\n\r\n");
            await writer.drain();
            return;
        }
        (name, _, port) = words[1].rpartition(":");
        (far_in, far_out) = await asyncio.open_connection(name, int(port));
        writer.write(b"HTTP/1.1 200 OK\r\n\r\n");
        await writer.drain();
        await asyncio.gather(pipe(reader, far_out), pipe(far_in, writer));
        far_out.close();
    } except (OSError, asyncio.IncompleteReadError) {} finally {
        writer.close();
    }
}

async def api(sock: str, method: str, path: str, body: dict[str, any]) -> str {
    (reader, writer) = await asyncio.open_unix_connection(sock);
    text = json.dumps(body).encode();
    writer.write(
        f"{method} {path} HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\nContent-Length: {len(text)}\r\n\r\n".encode()
            + text
    );
    await writer.drain();
    head = (await reader.readuntil(b"\r\n\r\n")).decode();
    status = head.split(" ")[1];
    if not status.startswith("2") {
        rest = await asyncio.wait_for(reader.read(2000), 2.0);
        raise RuntimeError(f"{method} {path}: {status} {rest.decode()}");
    }
    writer.close();
    return status;
}

async def ask(v: str, request: dict[str, any]) -> dict[str, any] {
    (reader, writer) = await asyncio.open_unix_connection(v, limit=8388608);
    writer.write(b"CONNECT 5000\n");
    await writer.drain();
    hello = await reader.readline();
    if not hello.startswith(b"OK") {
        raise ConnectionError("the guest does not answer yet");
    }
    writer.write((json.dumps(request) + "\n").encode());
    await writer.drain();
    line = await reader.readline();
    writer.close();
    return json.loads(line.decode());
}

async def run(v: str, *command: str) -> dict[str, any] {
    proxy = "http://127.0.0.1:3128";
    return await ask(
        v,
        {
            "op": "run",
            "command": [c for c in command],
            "env": {"PATH": PATH, "HOME": "/root", "https_proxy": proxy, "LANG": "C.UTF-8"},
        }
    );
}

async def launch(program: str, folder: str, name: str) -> Process {
    with open(os.path.join(folder, name + ".log"), "wb") as log {
        child = await asyncio.create_subprocess_exec(
            program, "--api-sock", os.path.join(folder, name + ".sock"),
            stdin=DEVNULL, stdout=log, stderr=STDOUT
        );
    }
    for turn in range(200) {
        if os.path.exists(os.path.join(folder, name + ".sock")) {
            break;
        }
        await asyncio.sleep(0.01);
    }
    return child;
}

async def until_up(v: str) {
    for turn in range(1500) {
        try {
            await ask(v, {"op": "none"});
            return;
        } except (OSError, ValueError) {
            await asyncio.sleep(0.01);
        }
    }
    raise RuntimeError("the guest never answered");
}

def check(name: str, right: bool, got: str) {
    print("ok   " if right else "FAIL ", name + ":", got.strip()[-600:], flush=True);
    if not right {
        bad.append(name);
    }
}

def since(t: float) -> str {
    return f"{int((time.monotonic() - t) * 1000)} ms";
}

async def work(program: str, kernel: str, disk: str, folder: str, agent: str) {
    v = os.path.join(folder, "v.sock");
    a = os.path.join(folder, "one.sock");
    way_out = await asyncio.start_unix_server(door, v + "_3128");
    t = time.monotonic();
    vm = await launch(program, folder, "one");
    await api(a, "PUT", "/boot-source", {
        "kernel_image_path": kernel,
        "boot_args": "console=ttyS0 reboot=k panic=1 quiet init=/init",
    });
    await api(a, "PUT", "/drives/rootfs", {
        "drive_id": "rootfs", "path_on_host": disk, "is_root_device": True, "is_read_only": False,
    });
    await api(a, "PUT", "/machine-config", {"vcpu_count": 2, "mem_size_mib": 2048});
    await api(a, "PUT", "/vsock", {"guest_cid": 3, "uds_path": v});
    await api(a, "PUT", "/actions", {"action_type": "InstanceStart"});
    await until_up(v);
    check("the VM boots and answers over vsock", way_out.is_serving(), since(t));

    got = await run(v, "sh", "-c", "uname -r; id -u; cat /proc/1/comm; ls /sys/class/net; exit 7");
    check("a command, its output and exit code", got["code"] == 7, str(got["out"]).replace("\n", " "));
    got = await run(v, "sh", "-c", "(sleep 0.1 &) ; (sleep 0.1 &); sleep 2; grep -l '^State:.Z' /proc/[0-9]*/status 2>/dev/null | wc -l");
    check("orphans are collected", str(got["out"]).strip() == "0", str(got["out"]) + " left over");

    connect = "const n=require('net');const s=n.connect(3128,'127.0.0.1',()=>s.write('CONNECT '+process.argv[1]+' HTTP/1.1\\r\\n\\r\\n'));s.once('data',d=>{console.log(String(d).split(' ')[1]);process.exit()})";
    for (address, wanted) in [("example.com:443", "200"), ("example.org:443", "403"), ("169.254.169.254:80", "403")] {
        got = await run(v, "node", "-e", connect, address);
        check(f"{address} through the proxy", str(got["out"]).strip() == wanted, str(got["out"]));
    }
    got = await run(v, "node", "-e", "require('net').connect(443,'1.1.1.1').on('connect',()=>console.log('REACHED')).on('error',e=>console.log(e.code))");
    check("straight to the internet", str(got["out"]).startswith("E"), str(got["out"]));
    t = time.monotonic();
    got = await run(v, "sh", "-c", "cd /tmp && git clone -q --depth 1 https://github.com/git/git.git g && du -sm g | cut -f1");
    check("git clones a large repository through vsock", got["code"] == 0, str(got["out"]).strip() + " MB on disk in " + since(t));

    with open(agent, "rb") as f {
        await ask(v, {"op": "file", "path": "/opt/agent.mjs", "content": base64.b64encode(f.read()).decode()});
    }
    await run(v, "sh", "-c", "umask 077; echo hidden > /run/flowline/secret; chown bridge /run/flowline/secret; chmod 644 /opt/agent.mjs");
    for which in ["claude", "codex"] {
        await run(v, "rm", "-rf", "/work/demo", "/work/made.txt");
        t = time.monotonic();
        got = await run(
            v, "setpriv", "--reuid", "bridge", "--regid", "bridge", "--init-groups",
            "--inh-caps=-all,+setuid,+setgid,+kill", "--ambient-caps=-all,+setuid,+setgid,+kill",
            "--bounding-set=-all,+setuid,+setgid,+kill", "--no-new-privs", "--",
            "node", "/opt/agent.mjs", which
        );
        check(f"{which} works in the VM, in " + since(t), got["code"] == 0 and f"PASS {which}" in str(got["out"]), str(got["out"])[-300:] if got["code"] == 0 else str(got["out"]));
    }

    await run(v, "sh", "-c", "echo kept > /tmp/before; sleep 600 >/dev/null 2>&1 & echo $! > /tmp/pid");
    t = time.monotonic();
    await api(a, "PATCH", "/vm", {"state": "Paused"});
    await api(a, "PUT", "/snapshot/create", {
        "snapshot_type": "Full", "snapshot_path": os.path.join(folder, "state"), "mem_file_path": os.path.join(folder, "memory"),
    });
    print("      paused and saved in", since(t));
    vm.kill();
    await vm.wait();
    os.remove(v);
    t = time.monotonic();
    again = await launch(program, folder, "two");
    b = os.path.join(folder, "two.sock");
    await api(b, "PUT", "/snapshot/load", {
        "snapshot_path": os.path.join(folder, "state"),
        "mem_backend": {"backend_type": "File", "backend_path": os.path.join(folder, "memory")},
        "resume_vm": True,
    });
    await until_up(v);
    print("      resumed in", since(t));
    got = await run(v, "sh", "-c", "cat /tmp/before; kill -0 $(cat /tmp/pid) && echo alive");
    check("memory and processes survive a pause", str(got["out"]) == "kept\nalive\n", str(got["out"]).replace("\n", " "));
    got = await run(v, "node", "-e", connect, "example.com:443");
    check("the proxy works after a resume", str(got["out"]).strip() == "200", str(got["out"]));
    await ask(v, {"op": "off"});
    try {
        code = await asyncio.wait_for(again.wait(), 10.0);
        check("the VM turns itself off", code == 0, f"exit {code}");
    } except TimeoutError {
        again.kill();
        check("the VM turns itself off", False, "still running");
    }
}

with entry:__main__ {
    (program, kernel, disk, folder, agent) = (sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]);
    asyncio.run(work(program, kernel, disk, folder, agent));
    print("FAIL vm: " + ", ".join(bad) if bad else "PASS vm");
    sys.exit(1 if bad else 0);
}
