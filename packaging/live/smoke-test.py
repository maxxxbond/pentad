#!/usr/bin/env python3
"""Boot the live ISO in QEMU and check that the live session comes up.

    packaging/live/smoke-test.py ISO OUT_DIR [--timeout SECONDS] [--expected-version VERSION]

It talks to the guest through the QEMU guest agent (qemu-guest-agent is on the image), so nothing has to be
typed into the VM. OUT_DIR gets screenshots, the session log, the journal and a summary. The VM has a plain
virtio GPU without 3D, so Hyprland renders in software there; on real hardware it is faster.
Exit status: 0 when the live user is logged in, Hyprland runs, Pentad answers its IPC ping
in normal mode through a short warm-up, and the installer (Calamares) opens in the session and is still
running after a while. Release runs also check the installed Pentad version against the tag.
This does not test individual widgets or an installation.
"""

from __future__ import annotations

import argparse
import base64
import json
import math
import os
import re
import secrets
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
        self.deadline = time.monotonic() + timeout
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            self.sock.settimeout(self.remaining())
            self.sock.connect(str(path))
        except BaseException:
            self.sock.close()
            raise
        self.buffer = b""

    def remaining(self) -> float:
        remaining = self.deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError("QEMU socket deadline expired")
        return remaining

    def read(self) -> dict:
        self.remaining()
        while b"\n" not in self.buffer:
            self.sock.settimeout(self.remaining())
            chunk = self.sock.recv(65536)
            if not chunk:
                raise ConnectionError("socket closed")
            self.buffer += chunk
        line, self.buffer = self.buffer.split(b"\n", 1)
        reply = json.loads(line)
        if not isinstance(reply, dict):
            raise RuntimeError("Invalid QEMU reply")
        return reply

    def send(self, message: dict) -> None:
        self.sock.settimeout(self.remaining())
        self.sock.sendall(json.dumps(message).encode() + b"\n")

    def call(self, command: str, **arguments) -> dict:
        message = {"execute": command}
        if arguments:
            message["arguments"] = arguments
        self.send(message)
        while True:
            reply = self.read()
            if "return" in reply or "error" in reply:
                if "error" in reply:
                    raise RuntimeError(f"{command}: {reply['error']}")
                return reply["return"]

    def close(self) -> None:
        self.sock.close()


def guest_run(qga_path: Path, script: str, timeout: float = 30.0) -> tuple[int, str, str]:
    """Run a fixed script in the guest; return exit code, stdout and stderr separately."""
    channel = Channel(qga_path, timeout=timeout)
    try:
        # A sync with a fresh id drops replies left over from an earlier, interrupted conversation.
        token = secrets.randbelow(2_000_000_000)
        channel.send({"execute": "guest-sync", "arguments": {"id": token}})
        while channel.read().get("return") != token:
            pass
        pid = channel.call("guest-exec", path="/bin/sh", arg=["-c", script], **{"capture-output": True})["pid"]
        while True:
            status = channel.call("guest-exec-status", pid=pid)
            if status.get("exited"):
                stdout = base64.b64decode(status.get("out-data", "")).decode("utf-8", "replace")
                stderr = base64.b64decode(status.get("err-data", "")).decode("utf-8", "replace")
                code = -1 if status.get("out-truncated") else status.get("exitcode", -1)
                return code, stdout, stderr
            time.sleep(min(0.5, channel.remaining()))
    finally:
        channel.close()


def guest_alive(qga_path: Path, timeout: float = 3.0) -> bool:
    try:
        channel = Channel(qga_path, timeout=timeout)
        try:
            channel.call("guest-ping")
            return True
        finally:
            channel.close()
    except (OSError, RuntimeError, ValueError):
        return False


def screenshot(qmp_path: Path, target: Path, timeout: float = 10.0) -> None:
    try:
        channel = Channel(qmp_path, timeout=timeout)
        try:
            channel.read()  # greeting
            channel.call("qmp_capabilities")
            channel.call("screendump", filename=str(target), format="png")
        finally:
            channel.close()
    except (OSError, RuntimeError, ValueError) as error:
        print(f"screenshot failed: {error}")


STATE = r"""
who | grep -q '^liveuser ' && echo login=yes || echo login=no
pgrep -u liveuser -x Hyprland >/dev/null && echo hyprland=yes || echo hyprland=no
"""

PING = r"""
uid=$(id -u liveuser) || exit 1
# Quickshell finds its instances per display, so the ping runs on the session's Wayland display.
display=$(cd "/run/user/$uid" && ls wayland-* 2>/dev/null | grep -v '\.lock$' | head -n 1)
exec runuser -u liveuser -- env XDG_RUNTIME_DIR="/run/user/$uid" WAYLAND_DISPLAY="$display" \
  timeout --kill-after=1s 5s /usr/bin/pentad ping --path /usr/share/pentad/quickshell
"""

CHECK_PACKAGE = "LC_ALL=C pacman -Q pentad"

INSTALLER_START = r"""
uid=$(id -u liveuser) || exit 1
display=$(cd "/run/user/$uid" && ls wayland-* 2>/dev/null | grep -v '\.lock$' | head -n 1)
[ -n "$display" ] || { echo 'no Wayland display'; exit 1; }
setsid runuser -u liveuser -- env XDG_RUNTIME_DIR="/run/user/$uid" WAYLAND_DISPLAY="$display" \
  pentad-install > /tmp/pentad-install-test.log 2>&1 < /dev/null &
echo "started on $display"
"""

INSTALLER_CHECK = r"""
pgrep -x calamares >/dev/null && echo installer=yes || { echo installer=no; tail -n 60 /tmp/pentad-install-test.log; exit 1; }
"""

COLLECT = r"""
echo '== versions'; cat /home/liveuser/iso_package_versions
echo '== processes'; ps -eo pid,user,etimes,args --sort=etimes | grep -E 'Hyprland|quickshell|qs |pentad' | grep -v grep
echo '== pentad ping'
uid=$(id -u liveuser)
display=$(cd "/run/user/$uid" && ls wayland-* 2>/dev/null | grep -v '\.lock$' | head -n 1)
runuser -u liveuser -- env XDG_RUNTIME_DIR="/run/user/$uid" WAYLAND_DISPLAY="$display" \
  timeout --kill-after=1s 20s /usr/bin/pentad ping --path /usr/share/pentad/quickshell 2>&1
echo "exit status $?"
echo '== quickshell instances'
runuser -u liveuser -- env XDG_RUNTIME_DIR="/run/user/$uid" timeout 10s qs list --all 2>&1
echo '== quickshell log'
runuser -u liveuser -- env XDG_RUNTIME_DIR="/run/user/$uid" WAYLAND_DISPLAY="$display" \
  timeout 15s qs log --path /usr/share/pentad/quickshell 2>&1 | grep -v '^ *$' | tail -n 120
echo '== session log'; cat /tmp/pentad-live-session.log 2>&1 | tail -n 200
echo '== GPU'; ls -l /dev/dri 2>&1
echo '== failed units'; systemctl --failed --no-legend 2>&1
echo '== installer'; pgrep -a calamares; tail -n 120 /tmp/pentad-install-test.log 2>&1
tail -n 80 /root/.cache/calamares/session.log 2>&1
"""


CHECK_INTERVAL = 10.0
WARMUP = 30.0  # keep sampling while the shell draws the welcome tour
PROBE_TIMEOUT = 8.0
INSTALLER_WAIT = 40.0
EMPTY_STATE = {"login": "no", "hyprland": "no", "pentad": "no"}


def try_guest_run(qga_path: Path, script: str, timeout: float) -> tuple[int, str, str]:
    try:
        return guest_run(qga_path, script, timeout)
    except (OSError, RuntimeError, ValueError, KeyError, TypeError) as error:
        return -1, "", str(error) + "\n"


def live_reply(code: int, output: str) -> bool:
    if code != 0:
        return False
    try:
        reply = json.loads(output)
    except (ValueError, RecursionError):
        return False
    # IpcBridge.request("ping") returns this string API version and the actual runtime flags.
    return (isinstance(reply, dict) and reply.get("ok") is True and reply.get("apiVersion") == "1"
            and reply.get("preview") is False and reply.get("safeMode") is False)


def probe_session(qga_path: Path, deadline: float) -> dict[str, str]:
    state = dict(EMPTY_STATE)
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        return state
    code, output, _ = try_guest_run(qga_path, STATE, min(PROBE_TIMEOUT, remaining))
    if code == 0:
        flags = output.splitlines()
        state["login"] = "yes" if "login=yes" in flags else "no"
        state["hyprland"] = "yes" if "hyprland=yes" in flags else "no"
    remaining = deadline - time.monotonic()
    if state["login"] == state["hyprland"] == "yes" and remaining > 0:
        code, output, _ = try_guest_run(qga_path, PING, min(PROBE_TIMEOUT, remaining))
        if live_reply(code, output):
            state["pentad"] = "yes"
    return state


def guest_package_version(qga_path: Path) -> str | None:
    code, stdout, _ = try_guest_run(qga_path, CHECK_PACKAGE, timeout=PROBE_TIMEOUT)
    # pacman reports full versions such as "pentad 0.3.3-1"; the tag has no package release suffix.
    match = re.fullmatch(r"pentad ([0-9]+\.[0-9]+\.[0-9]+)-[0-9]+(?:\.[0-9]+)?", stdout.strip())
    return match.group(1) if code == 0 and match else None


def wait_session(vm: subprocess.Popen, qga_path: Path, deadline: float) -> tuple[dict[str, str], bool, bool]:
    booted = False
    state = dict(EMPTY_STATE)
    ready_since = None
    while vm.poll() is None and (remaining := deadline - time.monotonic()) > 0:
        if not booted:
            booted = guest_alive(qga_path, min(3.0, remaining))
            if booted:
                print("guest agent answered")
        if booted:
            state = probe_session(qga_path, deadline)
            print(state)
            now = time.monotonic()
            if all(value == "yes" for value in state.values()):
                if ready_since is None:
                    ready_since = now
                elif now - ready_since >= WARMUP and now <= deadline and vm.poll() is None:
                    return state, booted, True
            else:
                ready_since = None
        remaining = deadline - time.monotonic()
        if remaining > 0:
            time.sleep(min(CHECK_INTERVAL, remaining))
    return state, booted, False


def stop_vm(vm: subprocess.Popen) -> None:
    if vm.poll() is not None:
        return
    vm.terminate()
    try:
        vm.wait(timeout=20)
    except subprocess.TimeoutExpired:
        vm.kill()
        vm.wait(timeout=5)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("iso", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--timeout", type=float, default=600.0, help="seconds to wait for the session")
    parser.add_argument("--expected-version", help="Pentad package version required for a release ISO (X.Y.Z)")
    args = parser.parse_args()
    if args.expected_version and not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.expected_version):
        parser.error("--expected-version must be X.Y.Z")
    if not math.isfinite(args.timeout) or args.timeout <= 0:
        parser.error("--timeout must be a positive finite number")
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
        deadline = started + args.timeout
        installed_version = None
        try:
            # Screenshots of the boot menu and the boot, whatever happens later.
            time.sleep(min(8.0, args.timeout))
            remaining = deadline - time.monotonic()
            if remaining > 0 and vm.poll() is None:
                screenshot(qmp_path, args.out / "1-boot-menu.png", min(10.0, remaining))
            state, booted, ready = wait_session(vm, qga_path, deadline)
            screenshot(qmp_path, args.out / "2-session.png")
            if args.expected_version and booted:
                installed_version = guest_package_version(qga_path)
                if installed_version != args.expected_version:
                    print(f"Expected Pentad {args.expected_version}, guest reported {installed_version or 'no version'}.")
                    ready = False
            state["installer"] = "no"
            # The installer is tried whenever the session is up, so its screenshot exists even when
            # Pentad's ping failed; the result still needs both.
            if booted and state["login"] == state["hyprland"] == "yes":
                code, output, error = try_guest_run(qga_path, INSTALLER_START, timeout=30)
                print(output + error)
                if code == 0:
                    # Calamares checks the disks and the network before it shows its first page.
                    time.sleep(INSTALLER_WAIT)
                    code, output, error = try_guest_run(qga_path, INSTALLER_CHECK, timeout=30)
                    print(output + error)
                    state["installer"] = "yes" if code == 0 else "no"
                screenshot(qmp_path, args.out / "3-installer.png")
                ready = ready and state["installer"] == "yes"
            if booted:
                _, report, error = try_guest_run(qga_path, COLLECT, timeout=30)
                (args.out / "guest-report.txt").write_text(report + error, encoding="utf-8")
                _, journal, error = try_guest_run(qga_path, "journalctl -b --no-pager | tail -n 400", timeout=30)
                (args.out / "journal.txt").write_text(journal + error, encoding="utf-8")
            ready = ready and vm.poll() is None
        finally:
            stop_vm(vm)

    summary = {**state, "ready": ready, "seconds": round(time.monotonic() - started)}
    if args.expected_version:
        summary.update(expectedVersion=args.expected_version, installedVersion=installed_version)
    (args.out / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary))
    return 0 if ready else 1


if __name__ == "__main__":
    sys.exit(main())
