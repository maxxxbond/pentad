#!/usr/bin/env python3
"""Boot the live ISO in QEMU and check that the live session comes up: Hyprland and Pentad running.

    packaging/live/smoke-test.py ISO OUT_DIR [--timeout SECONDS]

It talks to the guest through the QEMU guest agent (qemu-guest-agent is on the image), so nothing has to be
typed into the VM. OUT_DIR gets screenshots, the session log, the journal and a summary. The VM has a plain
virtio GPU without 3D, so Hyprland renders in software there; on real hardware it is faster.
Exit status: 0 when the live user is logged in and Hyprland and Pentad run, 1 otherwise.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path


class Channel:
    """One JSON-lines conversation over a QEMU unix socket (QMP or the guest agent)."""

    def __init__(self, path: Path, timeout: float = 10.0):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(timeout)
        self.sock.connect(str(path))
        self.buffer = b""

    def read(self) -> dict:
        while b"\n" not in self.buffer:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise ConnectionError("socket closed")
            self.buffer += chunk
        line, self.buffer = self.buffer.split(b"\n", 1)
        return json.loads(line)

    def call(self, command: str, **arguments) -> dict:
        message = {"execute": command}
        if arguments:
            message["arguments"] = arguments
        self.sock.sendall(json.dumps(message).encode() + b"\n")
        while True:
            reply = self.read()
            if "return" in reply or "error" in reply:
                if "error" in reply:
                    raise RuntimeError(f"{command}: {reply['error']}")
                return reply["return"]

    def close(self) -> None:
        self.sock.close()


def guest_run(qga_path: Path, script: str, timeout: float = 30.0) -> tuple[int, str]:
    """Run a shell script in the guest as root; return its exit code and output."""
    channel = Channel(qga_path, timeout=timeout)
    try:
        # A sync with a fresh id drops replies left over from an earlier, interrupted conversation.
        token = int(time.time() * 1000) % 2_000_000_000
        channel.sock.sendall(json.dumps({"execute": "guest-sync", "arguments": {"id": token}}).encode() + b"\n")
        while channel.read().get("return") != token:
            pass
        pid = channel.call("guest-exec", path="/bin/sh", arg=["-c", script], **{"capture-output": True})["pid"]
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            status = channel.call("guest-exec-status", pid=pid)
            if status.get("exited"):
                output = base64.b64decode(status.get("out-data", "")) + base64.b64decode(status.get("err-data", ""))
                return status.get("exitcode", -1), output.decode("utf-8", "replace")
            time.sleep(0.5)
        return -1, "timed out"
    finally:
        channel.close()


def guest_alive(qga_path: Path) -> bool:
    try:
        channel = Channel(qga_path, timeout=3)
        try:
            channel.call("guest-ping")
            return True
        finally:
            channel.close()
    except (OSError, ConnectionError, RuntimeError, json.JSONDecodeError):
        return False


def screenshot(qmp_path: Path, target: Path) -> None:
    try:
        channel = Channel(qmp_path)
        try:
            channel.read()  # greeting
            channel.call("qmp_capabilities")
            channel.call("screendump", filename=str(target), format="png")
        finally:
            channel.close()
    except (OSError, ConnectionError, RuntimeError) as error:
        print(f"screenshot failed: {error}")


STATE = r"""
who | grep -q '^liveuser ' && echo login=yes || echo login=no
pgrep -x Hyprland >/dev/null && echo hyprland=yes || echo hyprland=no
pgrep -f -- '--path /usr/share/pentad/quickshell' >/dev/null && echo pentad=yes || echo pentad=no
"""

COLLECT = r"""
echo '== versions'; cat /home/liveuser/iso_package_versions
echo '== processes'; ps -eo pid,user,etimes,args --sort=etimes | grep -E 'Hyprland|quickshell|qs |pentad' | grep -v grep
echo '== pentad status'; runuser -u liveuser -- env XDG_RUNTIME_DIR=/run/user/1000 pentad status 2>&1
echo '== session log'; cat /tmp/pentad-live-session.log 2>&1 | tail -n 200
echo '== GPU'; ls -l /dev/dri 2>&1
echo '== failed units'; systemctl --failed --no-legend 2>&1
"""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("iso", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--timeout", type=float, default=600.0, help="seconds to wait for the session")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    qemu = shutil.which("qemu-system-x86_64")
    if not qemu:
        print("qemu-system-x86_64 is missing", file=sys.stderr)
        return 1

    with tempfile.TemporaryDirectory() as temp:
        qmp_path, qga_path = Path(temp, "qmp.sock"), Path(temp, "qga.sock")
        command = [
            qemu, "-m", "4096", "-smp", "2", "-cdrom", str(args.iso.resolve()), "-boot", "d",
            "-device", "virtio-vga", "-display", "none", "-nic", "user,model=virtio-net-pci",
            "-qmp", f"unix:{qmp_path},server=on,wait=off",
            "-chardev", f"socket,path={qga_path},server=on,wait=off,id=qga0",
            "-device", "virtio-serial", "-device", "virtserialport,chardev=qga0,name=org.qemu.guest_agent.0",
            "-serial", f"file:{args.out / 'serial.log'}",
        ]
        if os.access("/dev/kvm", os.R_OK | os.W_OK):
            command[1:1] = ["-enable-kvm", "-cpu", "host"]
        else:
            print("No /dev/kvm: booting without acceleration, which is slow.")
        vm = subprocess.Popen(command)
        started = time.monotonic()
        state: dict[str, str] = {}
        try:
            # Screenshots of the boot menu and the boot, whatever happens later.
            time.sleep(8)
            screenshot(qmp_path, args.out / "1-boot-menu.png")
            booted = False
            while time.monotonic() - started < args.timeout and vm.poll() is None:
                time.sleep(10)
                if not booted:
                    booted = guest_alive(qga_path)
                    if booted:
                        print(f"guest agent answered after {time.monotonic() - started:.0f} s")
                    continue
                code, output = guest_run(qga_path, STATE)
                state = dict(line.split("=", 1) for line in output.split() if "=" in line)
                print(f"{time.monotonic() - started:4.0f} s  {state}")
                if state.get("hyprland") == "yes" and state.get("pentad") == "yes":
                    time.sleep(30)  # let Pentad draw its first frames and the welcome tour
                    break
            screenshot(qmp_path, args.out / "2-session.png")
            if booted:
                _, output = guest_run(qga_path, STATE)
                state = dict(line.split("=", 1) for line in output.split() if "=" in line)
                _, report = guest_run(qga_path, COLLECT, timeout=60)
                (args.out / "guest-report.txt").write_text(report)
                _, journal = guest_run(qga_path, "journalctl -b --no-pager | tail -n 400", timeout=60)
                (args.out / "journal.txt").write_text(journal)
        finally:
            vm.terminate()
            try:
                vm.wait(timeout=20)
            except subprocess.TimeoutExpired:
                vm.kill()
                vm.wait()

    summary = {"login": state.get("login", "no"), "hyprland": state.get("hyprland", "no"),
               "pentad": state.get("pentad", "no"), "seconds": round(time.monotonic() - started)}
    (args.out / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary))
    return 0 if all(summary[key] == "yes" for key in ("login", "hyprland", "pentad")) else 1


if __name__ == "__main__":
    sys.exit(main())
