"""One lighting request over an explicitly opened loopback OpenRGB SDK. No detection or profiles."""
from __future__ import annotations

import copy
import fcntl
import hashlib
import json
import os
import re
import stat
import sys
import tempfile
import time
from collections import Counter
from contextlib import contextmanager
from inspect import signature
from pathlib import Path
from pentad_lighting_wire import WireClient, WireError


class LightingError(Exception):
    pass


def fail(reason):
    raise LightingError(reason)


def digest(value):
    return hashlib.sha256(json.dumps(value, separators=(",", ":"), ensure_ascii=True).encode()).hexdigest()


def color(rgb):
    parts = (rgb.red, rgb.green, rgb.blue)
    if not all(type(v) is int and 0 <= v <= 255 for v in parts):
        fail("unreadable")
    return "#%02x%02x%02x" % parts


def mode_info(device):
    mode = device.modes[device.active_mode] if 0 <= device.active_mode < len(device.modes) else None
    if mode is None:
        fail("unreadable")
    name = mode.name.casefold()
    # Do not stop effects, switch to Direct, alter profile mappings, or resize zones.
    if name not in ("direct", "static", "fixed", "custom", "solid", "solid color"):
        fail("effect")
    flags = int(mode.flags)
    kind = int(mode.color_mode)
    if kind == 1 and flags & 32:  # ModeColors.PER_LED / HAS_PER_LED_COLOR
        if not (0 < len(device.colors) == len(device.leds) <= 4096):
            fail("unreadable")
        colors = [color(x) for x in device.colors]
    elif kind == 2 and flags & 64 and mode.colors and 0 < len(mode.colors) <= 4096:
        colors = [color(x) for x in mode.colors]
    else:
        fail("unreadable")
    lo, hi, val = mode.brightness_min, mode.brightness_max, mode.brightness
    can_update_mode = "force" in signature(device.set_mode).parameters
    if kind == 2 and not can_update_mode:
        fail("unreadable")
    # Observed brightness and mode write support are independent. If the device says a
    # brightness setting exists but doesn't report a usable value, don't mute it at all.
    dim = None
    if flags & 16:
        if not all(type(n) is int for n in (lo, hi, val)) or not 0 <= lo <= val <= hi:
            fail("unreadable")
        dim = [lo, hi, val]
    # The raw SDK LEDData includes the hardware value; names alone are not identities.
    raw = device.data
    leds = [(led.name, led.value) for led in raw.leds]
    if len(leds) != len(device.leds) or (kind == 1 and len(set(leds)) != len(leds)):
        fail("unreadable")
    zones = [[z.name, int(z.zone_type), z.leds_min, z.leds_max, z.num_leds,
              z.mat_width, z.mat_height, z.matrix_map,
              [[seg.name, int(seg.segment_type), seg.start_idx, seg.leds_count] for seg in (z.segments or [])]]
             for z in raw.zones]
    if zones and sum(zone[4] for zone in zones) != len(leds):
        fail("unreadable")
    shape = digest([mode.name, mode.id, mode.value, kind, flags, lo, hi,
                    val if not flags & 16 else None, mode.speed,
                    mode.direction, leds, zones, len(colors)])
    return {"shape": shape, "colors": colors, "brightness": dim}, mode, kind


class Adapter:
    def __init__(self, client, rgb_type):
        self.client, self.rgb_type = client, rgb_type

    def inventory(self):
        self.client.update()  # refresh controller list, including hotplug and outside edits
        if len(self.client.devices) > 128:
            fail("unreadable")
        found = []
        for dev in self.client.devices:
            meta = dev.metadata
            name = str(dev.name)[:128]
            identity = [name, meta.vendor, meta.serial, meta.location, dev.type.name]
            key = digest(identity)
            info = None
            try:
                if not (meta.serial or meta.location) or dev.type.name in {"UNKNOWN", "VIRTUAL"}:
                    fail("identity")
                info, _, _ = mode_info(dev)
                reason = ""
            except (LightingError, AttributeError, IndexError, TypeError, ValueError) as exc:
                reason = str(exc) if isinstance(exc, LightingError) else "unreadable"
            found.append([key, name, dev.type.name, dev, info, reason])
        counts = Counter(row[0] for row in found)
        for row in found:
            if counts[row[0]] > 1:
                row[4], row[5] = None, "identity"
        return found

    def apply(self, dev, before, after):
        # No off(), set_custom_mode(), save_mode(), profiles, resizing, or device-specific IO.
        current, mode, kind = mode_info(dev)
        if current != before:
            fail("changed")
        if after["colors"] != before["colors"]:
            colors = [self.rgb_type.fromHEX(c) for c in after["colors"]]
            if kind == 1:
                dev.colors[:] = colors
                dev.show()
            else:
                new = copy.deepcopy(mode)
                new.colors = colors
                dev.set_mode(new, save=False, force=True)
        elif after["brightness"] != before["brightness"]:
            new = copy.deepcopy(mode)
            new.brightness = after["brightness"][2]
            dev.set_mode(new, save=False, force=True)


class Journal:
    # The copy survives shell reload but never a new login. No world-readable state, paths from a
    # request, or restore-by-enumeration-index. Lock spans preflight, intent, writes and readback.
    def __init__(self, root):
        if not root or not os.path.isabs(root):
            fail("storage")
        self.root = Path(root)
        self.path = self.root / "pentad-rgb-state-v1.json"
        try:
            s = self.root.lstat()
        except OSError:
            fail("storage")
        if not stat.S_ISDIR(s.st_mode) or s.st_uid != os.getuid() or s.st_mode & 0o077:
            fail("storage")

    @contextmanager
    def locked(self):
        fd = os.open(self.root / "pentad-rgb.lock", os.O_NOFOLLOW | os.O_CLOEXEC | os.O_CREAT | os.O_RDWR, 0o600)
        try:
            s = os.fstat(fd)
            if not stat.S_ISREG(s.st_mode) or s.st_uid != os.getuid() or s.st_mode & 0o077:
                fail("storage")
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                fail("busy")
            yield
        finally:
            os.close(fd)

    def load(self):
        try:
            fd = os.open(self.path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        except FileNotFoundError:
            return {}
        with os.fdopen(fd) as f:
            s = os.fstat(fd)
            if not stat.S_ISREG(s.st_mode) or s.st_uid != os.getuid() or s.st_mode & 0o077 or s.st_size > 8_000_000:
                fail("storage")
            try:
                data = json.load(f)
                if not isinstance(data, dict) or len(data) > 128:
                    fail("storage")
                for key, value in data.items():
                    if not re.fullmatch(r"[0-9a-f]{64}", key) or not isinstance(value, dict) or set(value) != {"colors", "shape", "brightness"} or not isinstance(value["colors"], list) or not (1 <= len(value["colors"]) <= 4096) or not all(isinstance(c, str) and re.fullmatch("#[0-9a-f]{6}", c) for c in value["colors"]):
                        fail("storage")
                return data
            except (ValueError, TypeError, RecursionError):
                fail("storage")

    def save(self, data):
        fd, tmp = tempfile.mkstemp(prefix=".pentad-rgb-", dir=self.root)
        try:
            with os.fdopen(fd, "w") as f:
                json.dump(data, f, separators=(",", ":"))
                f.flush()
                os.fsync(f.fileno())
            os.replace(tmp, self.path)
        finally:
            if os.path.exists(tmp):
                os.unlink(tmp)


def black(before):
    return dict(before, colors=["#000000"] * len(before["colors"]))


def public(rows, held):
    result = []
    for key, name, kind, dev, info, reason in rows:
        snapshot = held.get(key)
        conflict = bool(snapshot and info != snapshot and info != black(snapshot))
        result.append(dict(id=key, name=name, kind=kind.lower(), writable=bool(info) and not conflict,
                           canRelease=conflict, color=info["colors"][0] if info else "", mixed=bool(info and len(set(info["colors"])) > 1),
                           on=bool(info and any(c != "#000000" for c in info["colors"])), saved=bool(snapshot),
                           reason="changed" if conflict else reason,
                           brightness=round((info["brightness"][2]-info["brightness"][0])*100/(info["brightness"][1]-info["brightness"][0])) if info and info["brightness"] and info["brightness"][0] < info["brightness"][1] and "force" in signature(dev.set_mode).parameters else -1,
                           revision=digest([info, snapshot]) if info else ""))
    return result


def perform(adapter, journal, req):
    held = journal.load()
    rows = adapter.inventory()
    entries = public(rows, held)
    op = req["operation"]
    if op != "list":
        targets = req.get("targets")
        if not isinstance(targets, dict) or not (1 <= len(targets) <= 128):
            fail("bad-request")
        if op == "color" and not isinstance(req.get("color"), str):
            fail("bad-request")
        if op == "color" and not re.fullmatch("#[0-9a-fA-F]{6}", req["color"]):
            fail("bad-request")
        if op == "brightness" and (type(req.get("percent")) is not int or not (0 <= req["percent"] <= 100)):
            fail("bad-request")
        mapping = {e["id"]: (e, row[4]) for e, row in zip(entries, rows)}
        plan = []
        for key, revision in targets.items():
            item, old = mapping.get(key, ({}, None))
            if op == "release":
                if not item.get("canRelease") or item["revision"] != revision or key not in held:
                    fail("changed")
                # Explicitly keep an outside edit. This removes one old snapshot, never a hardware write.
                plan.append((key, old, None))
                continue
            if not item.get("writable") or item["revision"] != revision:
                fail("changed")
            if op == "restore":
                if key not in held or old not in [held[key], black(held[key])]:
                    fail("changed")
                new = held[key]
            else:
                if key in held:
                    fail("held")
                if op == "off":
                    if not item["on"]:
                        fail("already-off")
                    new = black(old)
                elif op == "color":
                    new = dict(old, colors=[req["color"].lower()] * len(old["colors"]))
                elif op == "brightness" and item["brightness"] >= 0:
                    lo, hi, _ = old["brightness"]
                    new = dict(old, brightness=[lo, hi, lo + round(req["percent"] * (hi-lo) / 100)])
                else:
                    fail("unsupported")
            plan.append((key, old, new))
        for key, old, new in plan:
            # There is no cross-controller atomic hardware write. Stage original per controller
            # BEFORE muting it. A timeout/crash retains a recoverable intent, not a fake success.
            latest = [r for r in adapter.inventory() if r[0] == key]
            if len(latest) != 1 or latest[0][4] != old:
                fail("changed")
            if op == "release":
                del held[key]
                journal.save(held)
                continue
            if old != new:
                if op == "off":
                    held[key] = old
                    journal.save(held)
                adapter.apply(latest[0][3], old, new)
                # Read the SDK state independently. No claim about physical LED readback.
                for attempt in range(3):
                    seen = [r for r in adapter.inventory() if r[0] == key]
                    if len(seen) == 1 and seen[0][4] == new:
                        break
                    if attempt < 2:
                        time.sleep(0.06)
                else:
                    fail("unconfirmed")
            if op == "restore":
                del held[key]
                journal.save(held)
        entries = public(adapter.inventory(), held)
    return {"ok": True, "devices": entries, "missingSaved": len(set(held) - {e["id"] for e in entries})}


def main():
    client = None
    try:
        req = json.loads(sys.stdin.buffer.readline(65537))
        if not isinstance(req, dict) or req.get("operation") not in {"list", "off", "restore", "color", "brightness", "release"}:
            fail("bad-request")
        try:
            from openrgb.utils import ControllerData, RGBColor
        except ImportError:
            fail("binding")
        journal = Journal(os.environ.get("XDG_RUNTIME_DIR"))
        with journal.locked():
            client = WireClient(ControllerData)
            reply = perform(Adapter(client, RGBColor), journal, req)
    except (LightingError, WireError) as exc:
        reply = {"ok": False, "reason": str(exc)}
    except TimeoutError:
        reply = {"ok": False, "reason": "timeout"}
    except (ConnectionError, OSError):
        reply = {"ok": False, "reason": "unavailable"}
    except Exception:
        reply = {"ok": False, "reason": "unreadable"}
    finally:
        if client is not None:
            try:
                client.disconnect()
            except Exception:
                pass
    print(json.dumps(reply, separators=(",", ":")))


if __name__ == "__main__":
    main()
