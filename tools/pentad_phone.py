#!/usr/bin/env python3
"""Talk to KDE Connect for Pentad's phone card.

  list        {"operation": "list"}
  ring        {"operation": "ring", "device": "<id>"}
  clipboard   {"operation": "clipboard", "device": "<id>"}
  share       {"operation": "share", "device": "<id>", "urls": ["file:///...", "https://..."]}
  discover    {"operation": "discover"}  (look for devices again, e.g. after the firewall let them in)

One JSON request line on stdin, one JSON reply line on stdout (the operation may also be argv[1]).

Everything goes through `busctl --user` to the KDE Connect daemon (org.kde.kdeconnect), so the only
requirements are KDE Connect itself and systemd's busctl. `list` replies
{"ok": true, "devices": [{"id", "name", "type", "reachable", "battery": {"percent", "charging"} | null,
"actions": ["ring", "clipboard", "share"]}]} for paired devices; a daemon that is not running answers
{"ok": false, "reason": "unavailable"}. Phone notifications need nothing from here: the daemon posts them
to the desktop's notification server, which is Pentad's.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys

SERVICE = "org.kde.kdeconnect"
ROOT = "/modules/kdeconnect"
TIMEOUT = 4
MAX_URLS = 64
ID_PATTERN = re.compile(r"^[A-Za-z0-9_]{1,128}$")
# Plugin name in loadedPlugins() -> action the card offers.
PLUGIN_ACTIONS = (("kdeconnect_findmyphone", "ring"), ("kdeconnect_clipboard", "clipboard"),
                  ("kdeconnect_share", "share"))


class PhoneError(Exception):
    def __init__(self, reason: str):
        super().__init__(reason)
        self.reason = reason


def busctl(*args: str) -> object:
    """One busctl call with JSON output; returns the decoded first line, or raises PhoneError."""
    try:
        done = subprocess.run(["busctl", "--user", "--json=short", *args], capture_output=True, text=True,
                              timeout=TIMEOUT, check=False)
    except FileNotFoundError as error:
        raise PhoneError("unavailable") from error
    except subprocess.TimeoutExpired as error:
        raise PhoneError("timeout") from error
    if done.returncode != 0:
        message = done.stderr or ""
        if "was not provided" in message or "ServiceUnknown" in message or "not activatable" in message:
            raise PhoneError("unavailable")
        raise PhoneError("failed")
    lines = [line for line in done.stdout.splitlines() if line.strip()]
    if not lines:
        return None
    try:
        return [json.loads(line) for line in lines] if len(lines) > 1 else json.loads(lines[0])
    except json.JSONDecodeError as error:
        raise PhoneError("io") from error


def call(path: str, interface: str, method: str, signature: str = "", *args: str) -> object:
    reply = busctl("call", SERVICE, path, interface, method, *([signature, *args] if signature else []))
    if isinstance(reply, dict) and isinstance(reply.get("data"), list):
        values = reply["data"]
        return values[0] if len(values) == 1 else values
    return reply


def prop(path: str, interface: str, name: str) -> object:
    reply = busctl("get-property", SERVICE, path, interface, name)
    return reply.get("data") if isinstance(reply, dict) else None


def device_path(device: str) -> str:
    if not isinstance(device, str) or not ID_PATTERN.match(device):
        raise PhoneError("invalid-device")
    return f"{ROOT}/devices/{device}"


def battery(path: str) -> dict | None:
    try:
        charge = prop(path + "/battery", "org.kde.kdeconnect.device.battery", "charge")
        charging = prop(path + "/battery", "org.kde.kdeconnect.device.battery", "isCharging")
    except PhoneError:
        return None
    if not isinstance(charge, int) or isinstance(charge, bool) or charge < 0:
        return None
    return {"percent": max(0, min(100, charge)), "charging": charging is True}


def describe(device: str) -> dict | None:
    path = device_path(device)
    interface = "org.kde.kdeconnect.device"
    try:
        name = prop(path, interface, "name")
        kind = prop(path, interface, "type")
        reachable = prop(path, interface, "isReachable")
    except PhoneError:
        return None
    try:
        plugins = call(path, interface, "loadedPlugins")
    except PhoneError:
        plugins = []
    plugins = plugins if isinstance(plugins, list) else []
    return {
        "id": device,
        "name": name if isinstance(name, str) and name else device,
        "type": kind if isinstance(kind, str) and kind else "phone",
        "reachable": reachable is True,
        "battery": battery(path) if "kdeconnect_battery" in plugins else None,
        "actions": [action for plugin, action in PLUGIN_ACTIONS if plugin in plugins],
    }


def list_devices() -> dict:
    ids = call(ROOT, "org.kde.kdeconnect.daemon", "devices", "bb", "false", "true")
    ids = [item for item in ids if isinstance(item, str) and ID_PATTERN.match(item)] if isinstance(ids, list) else []
    devices = [found for found in (describe(item) for item in ids[:16]) if found]
    devices.sort(key=lambda item: (not item["reachable"], item["name"].casefold()))
    return {"ok": True, "devices": devices}


def safe_url(value: object) -> bool:
    return isinstance(value, str) and len(value) <= 4096 and re.match(r"^(file|https?)://", value) is not None \
        and "\n" not in value and "\0" not in value


def handle(request: dict) -> dict:
    operation = request.get("operation")
    if operation == "list":
        return list_devices()
    if operation == "discover":
        call(ROOT, "org.kde.kdeconnect.daemon", "forceOnNetworkChange")
        return {"ok": True}
    path = device_path(request.get("device"))
    if operation == "ring":
        call(path + "/findmyphone", "org.kde.kdeconnect.device.findmyphone", "ring")
        return {"ok": True}
    if operation == "clipboard":
        call(path + "/clipboard", "org.kde.kdeconnect.device.clipboard", "sendClipboard")
        return {"ok": True}
    if operation == "share":
        urls = request.get("urls")
        if not isinstance(urls, list) or not urls or len(urls) > MAX_URLS or not all(safe_url(url) for url in urls):
            raise PhoneError("invalid-urls")
        for url in urls:
            call(path + "/share", "org.kde.kdeconnect.device.share", "shareUrl", "s", url)
        return {"ok": True, "count": len(urls)}
    raise PhoneError("unknown-operation")


def main(argv: list[str]) -> int:
    try:
        line = sys.stdin.readline()
        request = json.loads(line) if line.strip() else {}
        if not isinstance(request, dict):
            raise PhoneError("invalid-request")
        if len(argv) > 1 and "operation" not in request:
            request["operation"] = argv[1]
        reply = handle(request)
    except PhoneError as error:
        reply = {"ok": False, "reason": error.reason}
    except json.JSONDecodeError:
        reply = {"ok": False, "reason": "invalid-request"}
    sys.stdout.write(json.dumps(reply) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
