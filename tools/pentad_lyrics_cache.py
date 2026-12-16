"""Private, bounded persistent cache for decoded LRCLIB responses."""
from collections import deque
import json
import os
import secrets
import stat

MAX_BYTES = 4 * 1024 * 1024
MAX_ENTRIES = 64
FILENAME = "cache.json"

def _directory(root: str, *, create: bool = False) -> str:
    if create:
        os.makedirs(root, mode=0o700, exist_ok=True)
    root_info = os.lstat(root)
    if not stat.S_ISDIR(root_info.st_mode):
        raise ValueError("unsafe-cache-root")
    parent = os.path.join(root, "pentad")
    directory = os.path.join(parent, "lyrics")
    for path in (parent, directory):
        if create:
            try:
                os.mkdir(path, 0o700)
            except FileExistsError:
                pass
        if not stat.S_ISDIR(os.lstat(path).st_mode):
            raise ValueError("unsafe-cache-directory")
        if create:
            os.chmod(path, 0o700)
    return directory

def _read_entries(directory: str) -> dict:
    path = os.path.join(directory, FILENAME)
    try:
        descriptor = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
    except FileNotFoundError:
        return {}
    except OSError:
        return {}
    try:
        info = os.fstat(descriptor)
        if not stat.S_ISREG(info.st_mode) or info.st_size > MAX_BYTES:
            return {}
        with os.fdopen(descriptor, "rb") as stream:
            descriptor = -1
            data = stream.read(MAX_BYTES + 1)
        if len(data) > MAX_BYTES:
            return {}
        value = json.loads(data.decode("utf-8"))
    except (OSError, ValueError, TypeError, RecursionError):
        return {}
    finally:
        if descriptor >= 0:
            os.close(descriptor)
    if not isinstance(value, dict) or value.get("version") != 1 or not isinstance(value.get("entries"), dict):
        return {}
    return value["entries"]

def _encode(value: dict) -> bytes:
    return json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(",", ":")).encode("utf-8")

def _bounded(entries: dict) -> dict:
    # Measure each member once, including the escaped key, colon and UTF-8 bytes.
    # Keep the newest suffix; a record too big even on its own is never a candidate.
    envelope = len(_encode({"version": 1, "entries": {}}))
    valid = []
    for key, item in entries.items():
        if not isinstance(key, str) or not isinstance(item, dict):
            continue
        try:
            size = len(_encode({key: item})) - 2  # outer braces
        except (ValueError, TypeError, RecursionError):
            continue
        if envelope + size <= MAX_BYTES:
            saved = item.get("savedAt", 0)
            valid.append((saved if isinstance(saved, (int, float)) else 0, key, size))
    ordered = deque(sorted(valid, key=lambda member: member[0])[-MAX_ENTRIES:])
    total = envelope + sum(size for _, _, size in ordered) + max(0, len(ordered) - 1)
    while ordered and total > MAX_BYTES:
        _, _, size = ordered.popleft()
        total -= size + 1  # member and separating comma
    return {key: entries[key] for _, key, _ in ordered}

def read_lyrics_cache(root: str) -> dict:
    try:
        entries = _read_entries(_directory(root))
    except (OSError, ValueError):
        entries = {}
    return {"ok": True, "entries": _bounded(entries)}

def write_lyrics_cache(root: str, entries: object) -> dict:
    if not isinstance(entries, dict):
        return {"ok": False, "reason": "invalid"}
    try:
        directory = _directory(root, create=True)
        bounded = _bounded(entries)
        encoded = _encode({"version": 1, "entries": bounded})
        temporary = os.path.join(directory, ".cache-" + secrets.token_hex(8))
        descriptor = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        try:
            with os.fdopen(descriptor, "wb") as stream:
                stream.write(encoded)
                stream.flush()
                os.fsync(stream.fileno())
            os.replace(temporary, os.path.join(directory, FILENAME))
        finally:
            try:
                os.unlink(temporary)
            except FileNotFoundError:
                pass
    except (OSError, ValueError, TypeError, RecursionError):
        return {"ok": False, "reason": "io"}
    return {"ok": True, "count": len(bounded)}
