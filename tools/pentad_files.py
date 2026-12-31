"""Bounded, revision-checked storage for Pentad JSON documents."""
from __future__ import annotations

import fcntl
import hashlib
import os
import re
import stat
import time
from contextlib import contextmanager
from pathlib import Path

MAX_BYTES = 1024 * 1024
LOCK_TIMEOUT_SECONDS = 5
CONFIG_NAMES = frozenset({"theme", "layout", "interface", "session", "spotlight", "plugin-state", "screenshots", "wallpaper", "models", "displays", "input", "calendars", "hotkeys", "ring", "snippets", "modes", "sound", "app-routes"})
STATE_NAMES = frozenset({"mode-state", "notifications", "shelf", "activity", "organizer", "changes", "cases", "threads"})
DOCUMENT_NAMES = CONFIG_NAMES | STATE_NAMES
ARTWORK_MAX_BYTES = 4 * 1024 * 1024
ARTWORK_CACHE_MAX_BYTES = 16 * 1024 * 1024
ARTWORK_CACHE_MAX_COUNT = 12
ARTWORK_PENDING_MAX_BYTES = 16 * 1024 * 1024
ARTWORK_PENDING_MAX_COUNT = 4
ARTWORK_PENDING_STALE_SECONDS = 120
# Players such as mpv (mpv-mpris) hand embedded covers over as a data: URL instead of a file.
ARTWORK_DATA_PATTERN = re.compile(r"data:image/(?:png|jpeg|webp|gif|bmp);base64,([A-Za-z0-9+/]+={0,2})", re.ASCII)
ARTWORK_DATA_MAX_LENGTH = 64 + (ARTWORK_MAX_BYTES + 2) // 3 * 4

class StoreError(Exception):
    reason = "io"

class Conflict(StoreError):
    reason = "conflict"

class ReadOnly(StoreError):
    reason = "read-only"

class LockTimeout(StoreError):
    reason = "timeout"

class InvalidDocument(StoreError):
    reason = "invalid"

def _name(name: str) -> str:
    if name not in DOCUMENT_NAMES:
        raise InvalidDocument("unknown document")
    return name

def _root(root: os.PathLike[str] | str, *, create: bool = False) -> Path:
    path = Path(root).absolute()
    if create:
        path.mkdir(mode=0o700, parents=True, exist_ok=True)
    else:
        try:
            path.lstat()
        except FileNotFoundError:
            return path
    info = path.lstat()
    if not stat.S_ISDIR(info.st_mode):
        raise InvalidDocument("root is not a directory")
    if create:
        os.chmod(path, 0o700)
    return path

def _target(root: Path, name: str) -> Path:
    return root / f"{_name(name)}.json"

def _read(path: Path) -> tuple[str | None, str | None]:
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except FileNotFoundError:
        return None, None
    except OSError as exc:
        if exc.errno in (getattr(os, "ELOOP", 40),):
            raise InvalidDocument("symlink target refused") from exc
        raise
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode):
            raise InvalidDocument("non-regular target refused")
        if info.st_size > MAX_BYTES:
            raise InvalidDocument("document exceeds 1 MiB")
        chunks = []
        total = 0
        while True:
            chunk = os.read(fd, min(65536, MAX_BYTES + 1 - total))
            if not chunk:
                break
            chunks.append(chunk)
            total += len(chunk)
            if total > MAX_BYTES:
                raise InvalidDocument("document exceeds 1 MiB")
        data = b"".join(chunks)
        text = data.decode("utf-8")
        return text, hashlib.sha256(data).hexdigest()
    finally:
        os.close(fd)

@contextmanager
def _locked(root: Path):
    lock_path = root / ".lock"
    flags = os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW
    fd = os.open(lock_path, flags, 0o600)
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise InvalidDocument("lock is not a regular file")
        os.fchmod(fd, 0o600)
        deadline = time.monotonic() + LOCK_TIMEOUT_SECONDS
        while True:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    raise LockTimeout("timed out waiting for document lock")
                time.sleep(min(0.05, max(0, deadline - time.monotonic())))
        yield
    finally:
        os.close(fd)

def read_document(root: os.PathLike[str] | str, name: str) -> dict:
    name = _name(name)
    root_path = _root(root)
    try:
        root_path.lstat()
    except FileNotFoundError:
        return {"ok": True, "revision": None}
    path = _target(root_path, name)
    text, revision = _read(path)
    return {"ok": True, "revision": revision, **({"text": text} if text is not None else {})}

def _sync_directory(path: Path) -> None:
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)

def _write_locked(root: Path, name: str, text: str, expected_revision: str | None) -> dict:
    import tempfile

    if not isinstance(text, str):
        raise InvalidDocument("text must be a string")
    data = text.encode("utf-8")
    if len(data) > MAX_BYTES:
        raise InvalidDocument("document exceeds 1 MiB")
    path = _target(root, name)
    _current, revision = _read(path)
    if revision != expected_revision:
        raise Conflict("document revision changed")
    fd = -1
    temp_name = None
    try:
        fd, temp_name = tempfile.mkstemp(prefix=f".{name}.", suffix=".tmp", dir=root)
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "wb") as stream:
            fd = -1
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temp_name, path)
        temp_name = None
        _sync_directory(root)
        return {"ok": True, "revision": hashlib.sha256(data).hexdigest()}
    except PermissionError as exc:
        raise ReadOnly(str(exc)) from exc
    finally:
        if fd >= 0:
            os.close(fd)
        if temp_name:
            try:
                os.unlink(temp_name)
            except FileNotFoundError:
                pass

def write_document(root: os.PathLike[str] | str, name: str, text: str, expected_revision: str | None) -> dict:
    root_path = _root(root, create=True)
    with _locked(root_path):
        return _write_locked(root_path, name, text, expected_revision)

def checkpoint_document(root: os.PathLike[str] | str, name: str) -> dict:
    import secrets

    root_path = _root(root, create=True)
    name = _name(name)
    with _locked(root_path):
        text, revision = _read(_target(root_path, name))
        if text is None:
            raise InvalidDocument("cannot checkpoint a missing document")
        recovery = root_path / ".checkpoints"
        try:
            recovery.mkdir(mode=0o700)
        except FileExistsError:
            pass
        info = recovery.lstat()
        if not stat.S_ISDIR(info.st_mode):
            raise InvalidDocument("checkpoint directory is not a directory")
        os.chmod(recovery, 0o700)
        checkpoint_id = secrets.token_hex(16)
        checkpoint_path = recovery / checkpoint_id
        fd = os.open(checkpoint_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        try:
            with os.fdopen(fd, "wb") as stream:
                stream.write(text.encode("utf-8"))
                stream.flush()
                os.fsync(stream.fileno())
            _sync_directory(recovery)
            # Also persist the new directory entry, including on retry after a failed sync.
            _sync_directory(root_path)
        except BaseException:
            try:
                checkpoint_path.unlink()
            except OSError:
                pass
            raise
        return {"ok": True, "revision": revision, "checkpointId": checkpoint_id}

def restore_document(root: os.PathLike[str] | str, name: str, checkpoint_id: str, expected_revision: str | None) -> dict:
    root_path = _root(root)
    name = _name(name)
    if not isinstance(checkpoint_id, str) or len(checkpoint_id) != 32 or any(c not in "0123456789abcdef" for c in checkpoint_id):
        raise InvalidDocument("invalid checkpoint id")
    recovery = root_path / ".checkpoints"
    info = recovery.lstat()
    if not stat.S_ISDIR(info.st_mode):
        raise InvalidDocument("checkpoint directory is not a directory")
    os.chmod(recovery, 0o700)
    text, _ = _read(recovery / checkpoint_id)
    if text is None:
        raise InvalidDocument("checkpoint not found")
    with _locked(root_path):
        result = _write_locked(root_path, name, text, expected_revision)
        return dict(result, text=text)

def _artwork_root(root: os.PathLike[str] | str, *, create: bool = False) -> Path:
    path = Path(root).absolute()
    if create:
        path.mkdir(mode=0o700, parents=True, exist_ok=True)
    info = path.lstat()
    if not stat.S_ISDIR(info.st_mode):
        raise InvalidDocument("artwork cache root is not a directory")
    if create:
        os.chmod(path, 0o700)
    return path

def _artwork_id(value: object) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or value < 1 or value > 2**53 - 1:
        raise InvalidDocument("invalid artwork request id")
    return value

def _artwork_stage(root: Path, request_id: int) -> Path:
    return root / f".pending-{request_id}.part"

def _artwork_entry(root: Path, request_id: int) -> Path:
    return root / f"cover-{request_id}.img"

def _artwork_file_id(path: Path, prefix: str, suffix: str) -> int | None:
    if not path.name.startswith(prefix) or not path.name.endswith(suffix):
        return None
    digits = path.name[len(prefix):-len(suffix)]
    if not re.fullmatch(r"[1-9][0-9]{0,15}", digits):
        return None
    value = int(digits)
    return value if value <= 2**53 - 1 else None

@contextmanager
def _reserve_artwork(root_path: Path, request_id: int):
    stage = _artwork_stage(root_path, request_id)
    with _locked(root_path):
        now = time.time()
        pending = []
        for path in root_path.iterdir():
            if _artwork_file_id(path, ".pending-", ".part") is None:
                continue
            try:
                info = path.lstat()
            except FileNotFoundError:
                continue
            if not stat.S_ISREG(info.st_mode):
                continue
            if now - info.st_mtime > ARTWORK_PENDING_STALE_SECONDS:
                path.unlink()
                continue
            pending.append((path, info.st_size))
        if len(pending) >= ARTWORK_PENDING_MAX_COUNT or sum(size for _, size in pending) + ARTWORK_MAX_BYTES > ARTWORK_PENDING_MAX_BYTES:
            raise InvalidDocument("artwork loader is at its pending request limit")
        fd = os.open(stage, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    # Keep the exclusive descriptor across the copy, but not the lock: removal must
    # remain possible while the source is slow. Never clean up a reused request ID.
    complete = False
    try:
        yield stage, fd
        complete = True
    finally:
        try:
            with _locked(root_path):
                try:
                    owned = os.path.samestat(os.fstat(fd), stage.lstat())
                except FileNotFoundError:
                    owned = False
                if not complete and owned:
                    stage.unlink(missing_ok=True)
                if complete and not owned:
                    raise InvalidDocument("artwork reservation was cancelled")
        finally:
            os.close(fd)

def artwork_prepare(root: os.PathLike[str] | str, request_id: object) -> dict:
    request_id = _artwork_id(request_id)
    root_path = _artwork_root(root, create=True)
    with _reserve_artwork(root_path, request_id) as (stage, _):
        return {"ok": True, "path": str(stage), "url": stage.as_uri()}

def artwork_copy_local(root: os.PathLike[str] | str, request_id: object, uri: object) -> dict:
    from urllib.parse import unquote, urlsplit

    request_id = _artwork_id(request_id)
    if not isinstance(uri, str):
        raise InvalidDocument("invalid local artwork URI")
    parsed = urlsplit(uri)
    if parsed.scheme.lower() != "file" or parsed.netloc.lower() not in ("", "localhost") or parsed.query or parsed.fragment:
        raise InvalidDocument("invalid local artwork URI")
    source_path = unquote(parsed.path)
    if not source_path.startswith("/") or "\x00" in source_path:
        raise InvalidDocument("invalid local artwork path")
    root_path = _artwork_root(root, create=True)
    source_fd = os.open(source_path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    try:
        source_info = os.fstat(source_fd)
        if not stat.S_ISREG(source_info.st_mode) or source_info.st_size <= 0 or source_info.st_size > ARTWORK_MAX_BYTES:
            raise InvalidDocument("local artwork exceeds 4 MiB or is empty")
        with _reserve_artwork(root_path, request_id) as (stage, target_fd):
            total = 0
            while True:
                chunk = os.read(source_fd, min(65536, ARTWORK_MAX_BYTES + 1 - total))
                if not chunk:
                    break
                total += len(chunk)
                if total > ARTWORK_MAX_BYTES:
                    raise InvalidDocument("local artwork exceeds 4 MiB")
                view = memoryview(chunk)
                while view:
                    written = os.write(target_fd, view)
                    view = view[written:]
            if total == 0:
                raise InvalidDocument("local artwork is empty")
            os.fsync(target_fd)
            return {"ok": True, "path": str(stage), "url": stage.as_uri(), "size": total}
    finally:
        os.close(source_fd)

def artwork_decode_data(root: os.PathLike[str] | str, request_id: object, uri: object) -> dict:
    """Stage the image of a base64 data: URL, so it is cached and bounded like a downloaded cover."""
    import base64
    import binascii

    request_id = _artwork_id(request_id)
    if not isinstance(uri, str) or len(uri) > ARTWORK_DATA_MAX_LENGTH:
        raise InvalidDocument("invalid artwork data URL")
    match = ARTWORK_DATA_PATTERN.fullmatch(uri)
    if not match:
        raise InvalidDocument("invalid artwork data URL")
    try:
        data = base64.b64decode(match.group(1), validate=True)
    except (binascii.Error, ValueError) as exc:
        raise InvalidDocument("invalid artwork data URL") from exc
    if not data or len(data) > ARTWORK_MAX_BYTES:
        raise InvalidDocument("artwork exceeds 4 MiB or is empty")
    root_path = _artwork_root(root, create=True)
    with _reserve_artwork(root_path, request_id) as (stage, target_fd):
        view = memoryview(data)
        while view:
            written = os.write(target_fd, view)
            view = view[written:]
        os.fsync(target_fd)
        return {"ok": True, "path": str(stage), "url": stage.as_uri(), "size": len(data)}

def _artwork_entries(root: Path, replacing: Path) -> list[tuple[int, str, int, int]]:
    entries = []
    for path in root.iterdir():
        request_id = _artwork_file_id(path, "cover-", ".img")
        if request_id is None or path == replacing:
            continue
        try:
            info = path.lstat()
        except FileNotFoundError:
            continue
        if stat.S_ISREG(info.st_mode):
            entries.append((info.st_mtime_ns, path.name, request_id, info.st_size))
    return sorted(entries)

def artwork_commit(root: os.PathLike[str] | str, request_id: object) -> dict:
    request_id = _artwork_id(request_id)
    root_path = _artwork_root(root)
    stage = _artwork_stage(root_path, request_id)
    target = _artwork_entry(root_path, request_id)
    with _locked(root_path):
        try:
            info = stage.lstat()
        except FileNotFoundError as exc:
            raise InvalidDocument("artwork staging file is missing") from exc
        if not stat.S_ISREG(info.st_mode):
            raise InvalidDocument("invalid artwork staging file")
        incoming = info.st_size
        if incoming <= 0 or incoming > ARTWORK_MAX_BYTES:
            stage.unlink(missing_ok=True)
            raise InvalidDocument("artwork exceeds 4 MiB or is empty")
        try:
            if not stat.S_ISREG(target.lstat().st_mode):
                raise InvalidDocument("artwork cache target is not a regular file")
        except FileNotFoundError:
            pass
        entries = _artwork_entries(root_path, target)
        # Publish before evicting: a failed rename must leave every old cover available.
        os.chmod(stage, 0o600)
        os.replace(stage, target)
        total = incoming + sum(size for _, _, _, size in entries)
        evicted = []
        for _, filename, old_id, size in entries:
            if len(entries) - len(evicted) < ARTWORK_CACHE_MAX_COUNT and total <= ARTWORK_CACHE_MAX_BYTES:
                break
            (root_path / filename).unlink(missing_ok=True)
            total -= size
            evicted.append(old_id)
        return {"ok": True, "path": str(target), "url": target.as_uri(), "size": incoming, "evicted": evicted}

def artwork_touch(root: os.PathLike[str] | str, request_id: object) -> dict:
    request_id = _artwork_id(request_id)
    root_path = _artwork_root(root)
    target = _artwork_entry(root_path, request_id)
    with _locked(root_path):
        info = target.lstat()
        if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= ARTWORK_MAX_BYTES:
            raise InvalidDocument("invalid artwork cache entry")
        os.utime(target, None, follow_symlinks=False)
    return {"ok": True}

def artwork_remove(root: os.PathLike[str] | str, request_id: object) -> dict:
    request_id = _artwork_id(request_id)
    root_path = _artwork_root(root, create=True)
    with _locked(root_path):
        for target in (_artwork_stage(root_path, request_id), _artwork_entry(root_path, request_id)):
            try:
                info = target.lstat()
            except FileNotFoundError:
                continue
            if stat.S_ISREG(info.st_mode):
                target.unlink(missing_ok=True)
    return {"ok": True}
