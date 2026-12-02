#!/usr/bin/env python3
"""Read and switch the battery charge limit for Pentad's battery care.

  status      {"operation": "status"}
  set-limit   {"operation": "set-limit", "enabled": true}

One JSON request line on stdin, one JSON reply line on stdout (the operation may also be argv[1]).

The limit is UPower's own (version 1.90 and later): a battery whose firmware supports charge thresholds
reports ChargeThresholdSupported, and EnableChargeThreshold switches between full charging and the
thresholds UPower configures (usually 75 to 80 percent). polkit lets the active session switch it without a
password. `status` replies {"ok": true, "supported": bool, "enabled": bool, "start": int, "end": int,
"device": "<object path>"}; a laptop without support, or an older UPower, answers "supported": false and
the setting stays hidden. Nothing here writes to sysfs or needs root.
"""

from __future__ import annotations

import json
import subprocess
import sys

SERVICE = "org.freedesktop.UPower"
ROOT = "/org/freedesktop/UPower"
DEVICE = "org.freedesktop.UPower.Device"
TIMEOUT = 5
BATTERY_TYPE = 2


class BatteryError(Exception):
    def __init__(self, reason: str):
        super().__init__(reason)
        self.reason = reason


def busctl(*args: str) -> object:
    try:
        done = subprocess.run(["busctl", "--system", "--json=short", *args], capture_output=True, text=True,
                              timeout=TIMEOUT, check=False)
    except FileNotFoundError as error:
        raise BatteryError("unavailable") from error
    except subprocess.TimeoutExpired as error:
        raise BatteryError("timeout") from error
    if done.returncode != 0:
        message = done.stderr or ""
        if "was not provided" in message or "ServiceUnknown" in message:
            raise BatteryError("unavailable")
        if "UnknownProperty" in message or "Unknown property" in message or "UnknownMethod" in message:
            raise BatteryError("unsupported")
        if "AccessDenied" in message or "NotAuthorized" in message or "Interactive authentication" in message:
            raise BatteryError("denied")
        raise BatteryError("failed")
    text = done.stdout.strip()
    if not text:
        return None
    try:
        return json.loads(text.splitlines()[0])
    except json.JSONDecodeError as error:
        raise BatteryError("io") from error


def prop(path: str, name: str) -> object:
    reply = busctl("get-property", SERVICE, path, DEVICE, name)
    return reply.get("data") if isinstance(reply, dict) else None


def battery_path() -> str:
    """The first laptop battery (type 2, power supply) UPower knows."""
    reply = busctl("call", SERVICE, ROOT, SERVICE, "EnumerateDevices")
    paths = reply.get("data", [[]])[0] if isinstance(reply, dict) else []
    for path in paths if isinstance(paths, list) else []:
        if not isinstance(path, str) or not path.startswith(ROOT + "/devices/"):
            continue
        try:
            if prop(path, "Type") == BATTERY_TYPE and prop(path, "PowerSupply") is True:
                return path
        except BatteryError:
            continue
    raise BatteryError("no-battery")


def status() -> dict:
    path = battery_path()
    try:
        supported = prop(path, "ChargeThresholdSupported") is True
    except BatteryError as error:
        if error.reason == "unsupported":
            return {"ok": True, "supported": False, "enabled": False, "start": 0, "end": 0, "device": path}
        raise
    if not supported:
        return {"ok": True, "supported": False, "enabled": False, "start": 0, "end": 0, "device": path}
    start, end = prop(path, "ChargeStartThreshold"), prop(path, "ChargeEndThreshold")
    return {"ok": True, "supported": True, "enabled": prop(path, "ChargeThresholdEnabled") is True,
            "start": start if isinstance(start, int) else 0, "end": end if isinstance(end, int) else 0, "device": path}


def set_limit(request: dict) -> dict:
    enabled = request.get("enabled")
    if not isinstance(enabled, bool):
        raise BatteryError("invalid-request")
    current = status()
    if not current["supported"]:
        raise BatteryError("unsupported")
    busctl("--allow-interactive-authorization=yes", "call", SERVICE, current["device"], DEVICE,
           "EnableChargeThreshold", "b", "true" if enabled else "false")
    return status()


def handle(request: dict) -> dict:
    operation = request.get("operation")
    if operation == "status":
        return status()
    if operation == "set-limit":
        return set_limit(request)
    raise BatteryError("unknown-operation")


def main(argv: list[str]) -> int:
    try:
        line = sys.stdin.readline()
        request = json.loads(line) if line.strip() else {}
        if not isinstance(request, dict):
            raise BatteryError("invalid-request")
        if len(argv) > 1 and "operation" not in request:
            request["operation"] = argv[1]
        reply = handle(request)
    except BatteryError as error:
        reply = {"ok": False, "reason": error.reason}
    except json.JSONDecodeError:
        reply = {"ok": False, "reason": "invalid-request"}
    sys.stdout.write(json.dumps(reply) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
