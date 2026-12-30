#!/usr/bin/env python3
"""Game adapters: install them from a link, write the game's config, listen, and run their rules.

An adapter is a repository with a manifest.json and sample data, and no code
(packages/game-adapters/v1/README.md). Pentad does every read, write and listen itself; the adapter
only says where the data comes from and which moments count (tools/pentad_adapter_rules.py).

For the shell, one JSON request line on stdin and one JSON reply line on stdout:

  {"operation": "list"}                              installed adapters, with their permissions
  {"operation": "inspect", "url": "https://…"}       download one and say what it would be allowed to do
  {"operation": "install", "token": …, "hash": …}    install exactly what was shown (hash of its permissions)
  {"operation": "update", "id": …}                   a newer commit; asks again when its permissions changed
  {"operation": "rollback", "id": …}                 back to the version before the last update
  {"operation": "enable", "id": …, "enabled": bool}  turn it on or off; off takes its file out of the game
  {"operation": "prepare", "id": …}                  write the game's config (Game State Integration)
  {"operation": "remove", "id": …}

From the command line (`pentad adapter …`):

  run ID [--record FILE]   listen while the game is open and print one {"event": …} line per moment
  check DIR                check a manifest and print what it may do
  test DIR                 replay the samples in DIR/fixtures and compare the moments with the expected ones

Installed adapters live in $XDG_DATA_HOME/pentad/adapters/<id>/, each with .pentad-source.json: the
link, the commit, the hash of every file and of the permissions the person agreed to. An adapter
whose files changed after installing does not run. An adapter folder without that file was put
there by hand (an author's own work) and is marked as such. Every change is written to
$XDG_STATE_HOME/pentad/adapters.log.
"""

from __future__ import annotations

import codecs
import hashlib
import json
import os
import queue
import re
import secrets
import shutil
import socket
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pentad_adapter_rules as rules  # noqa: E402
import pentad_widgets as git  # noqa: E402
from pentad_sources import vdf  # noqa: E402

MARKER = ".pentad-source.json"
MAX_TREE = 5 * 1024 * 1024
MAX_FILES = 400
MAX_BODY = 256 * 1024
MAX_JSON_FILE = 1024 * 1024
CATCH_UP_BYTES = 2 * 1024 * 1024
FIRST_PORT = 31377
PORTS = 100
LEGACY_GSI = "gamestate_integration_pentad.cfg"


class AdapterError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(reason)
        self.reason = reason
        self.detail = detail


# --- Where things are ----------------------------------------------------------------------------

def home(env=os.environ) -> Path:
    return Path(env.get("HOME") or Path("~").expanduser())


def data_home(env=os.environ) -> Path:
    return Path(env.get("XDG_DATA_HOME") or home(env) / ".local" / "share")


def state_home(env=os.environ) -> Path:
    return Path(env.get("XDG_STATE_HOME") or home(env) / ".local" / "state")


def adapters_root(env=os.environ) -> Path:
    return data_home(env) / "pentad" / "adapters"


def state_file(adapter_id: str, env=os.environ) -> Path:
    return state_home(env) / "pentad" / "adapters" / (adapter_id + ".json")


def clones_root(env=os.environ) -> Path:
    return git.cache_home(env) / "pentad" / "adapter-clones"


def steam_libraries(env=os.environ) -> list[Path]:
    if env.get("PENTAD_STEAM_LIBRARIES") is not None:  # tests
        return [Path(item) for item in env["PENTAD_STEAM_LIBRARIES"].split(":") if item]
    from pentad_game_downloads import libraries
    return libraries()


def steam_installs(app_id: str, env=os.environ) -> list[tuple[Path, Path]]:
    """(library, install folder) for every Steam library that has the game."""
    found = []
    for library in steam_libraries(env):
        try:
            state = vdf((library / "steamapps" / f"appmanifest_{app_id}.acf").read_text(errors="replace")).get("AppState") or {}
        except OSError:
            continue
        folder = str(state.get("installdir") or "")
        if not folder or "/" in folder or folder in (".", ".."):
            continue
        install = library / "steamapps" / "common" / folder
        if install.is_dir():
            found.append((library, install))
    return found


def roots_for(pattern: str, manifest: dict, env=os.environ) -> list[Path]:
    """The folders a path pattern's first part stands for."""
    steam = next((game.split("/", 1)[1] for game in manifest["games"] if game.startswith("steam/")), "")
    if pattern.startswith("${install}/"):
        return [install for _, install in steam_installs(steam, env)] if steam else []
    if pattern.startswith("${prefix}/"):
        return [library / "steamapps" / "compatdata" / steam / "pfx" / "drive_c" / "users" / "steamuser"
                for library, _ in steam_installs(steam, env)] if steam else []
    if pattern.startswith("${home}/"):
        return [home(env)]
    if pattern.startswith("${data}/"):
        return [data_home(env)]
    if pattern.startswith("${state}/"):
        return [state_home(env)]
    return []


def resolve_file(patterns, manifest: dict, env=os.environ) -> Path | None:
    """The newest file the patterns name, never outside their root folders."""
    best, newest = None, -1.0
    for pattern, root in ((pattern, root) for pattern in patterns for root in roots_for(pattern, manifest, env)):
        relative = pattern.split("/", 1)[1]
        try:
            real_root = root.resolve(strict=True)
        except OSError:
            continue
        for candidate in sorted(real_root.glob(relative))[:200]:
            try:
                real = candidate.resolve(strict=True)
                info = real.stat()
            except OSError:
                continue
            if real_root not in real.parents or not real.is_file():
                continue
            if any(part in rules.PRIVATE_PARTS for part in real.relative_to(real_root).parts):
                continue
            if info.st_mtime > newest:
                best, newest = real, info.st_mtime
    return best


# --- Reading an adapter --------------------------------------------------------------------------

def read_manifest(directory: Path) -> tuple[dict, dict]:
    path = directory / "manifest.json"
    try:
        if path.is_symlink() or path.stat().st_size > 256 * 1024:
            raise AdapterError("invalid-manifest", "manifest.json is too large or a link")
        raw = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        raise AdapterError("no-adapter") from None
    except (OSError, UnicodeDecodeError, ValueError, RecursionError) as error:
        raise AdapterError("invalid-manifest", str(error)[:200]) from None
    if not isinstance(raw, dict) or "adapterApi" not in raw:
        raise AdapterError("no-adapter")
    try:
        return raw, rules.validate(raw)
    except rules.ManifestError as error:
        raise AdapterError("invalid-manifest", str(error)) from None


def file_hashes(directory: Path) -> dict:
    hashes = {}
    for path in sorted(directory.rglob("*")):
        relative = path.relative_to(directory)
        if relative.parts[0] in (".git", MARKER) or path.is_dir():
            continue
        hashes[relative.as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
    return hashes


def check_tree(directory: Path) -> None:
    total, count = 0, 0
    for root, dirs, files in os.walk(directory):
        dirs[:] = [name for name in dirs if name != ".git"]
        for name in dirs + files:
            if (Path(root) / name).is_symlink():
                raise AdapterError("symlink", name)
        for name in files:
            total += (Path(root) / name).stat().st_size
            count += 1
    if total > MAX_TREE or count > MAX_FILES:
        raise AdapterError("too-large")


def read_marker(directory: Path) -> dict | None:
    try:
        data = json.loads((directory / MARKER).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) else None


def write_marker(directory: Path, marker: dict) -> None:
    temporary = directory / (MARKER + ".tmp")
    temporary.write_text(json.dumps(marker, indent=2) + "\n", encoding="utf-8")
    temporary.replace(directory / MARKER)


def summary(checked: dict) -> dict:
    return {key: checked[key] for key in ("id", "name", "description", "author", "version", "minPentad", "games", "docs")}


def describe(directory: Path, env=os.environ) -> dict:
    """One installed adapter for the shell's list."""
    marker = read_marker(directory)
    entry = {"id": directory.name, "local": marker is None, "enabled": True, "url": "", "commit": "",
             "problem": "", "previous": ""}
    try:
        _, checked = read_manifest(directory)
    except AdapterError as error:
        entry.update(problem=error.reason, detail=error.detail, enabled=False, name=directory.name, permissions=[])
        return entry
    entry.update(summary(checked), permissions=rules.permissions(checked), hash=rules.permissions_hash(checked))
    if checked["id"] != directory.name:
        entry.update(problem="wrong-folder", enabled=False)
    if marker is not None:
        entry.update(url=str(marker.get("url", "")), commit=str(marker.get("commit", "")),
                     enabled=marker.get("enabled") is not False, installedAt=marker.get("installedAt", 0))
        if marker.get("hash") != entry["hash"] or marker.get("files") != file_hashes(directory):
            entry.update(problem="changed", enabled=False)
    previous = directory.parent / ("." + directory.name + ".previous")
    if previous.is_dir():
        try:
            entry["previous"] = read_manifest(previous)[1]["version"]
        except AdapterError:
            pass
    state = read_state(directory.name, env)
    if state.get("problem"):
        entry["setup"] = state["problem"]
    elif state.get("files"):
        entry["setup"] = "ready"
    return entry


def installed(env=os.environ) -> list[dict]:
    root = adapters_root(env)
    if not root.is_dir():
        return []
    return [describe(directory, env) for directory in sorted(root.iterdir())
            if not directory.name.startswith(".") and directory.is_dir() and rules.ID_PATTERN.match(directory.name)]


def adapter_dir(adapter_id: str, env=os.environ) -> Path:
    if not isinstance(adapter_id, str) or not rules.ID_PATTERN.match(adapter_id):
        raise AdapterError("invalid")
    directory = adapters_root(env) / adapter_id
    if not directory.is_dir() or directory.is_symlink() and read_marker(directory) is not None:
        raise AdapterError("not-installed")
    return directory


def log(operation: str, details: dict, env=os.environ) -> None:
    path = state_home(env) / "pentad" / "adapters.log"
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("a", encoding="utf-8") as handle:
            handle.write(json.dumps(dict(details, at=int(time.time()), operation=operation)) + "\n")
    except OSError:
        pass


# --- Installing ----------------------------------------------------------------------------------

def inspect(request: dict, env=os.environ) -> dict:
    url = str(request.get("url", "")).strip().rstrip("/")
    ref = str(request.get("ref", "") or "").strip()
    if not git.valid_url(url):
        raise AdapterError("invalid-url")
    if not git.REF_PATTERN.match(ref) or ref.startswith("-"):
        raise AdapterError("invalid-ref")
    root = clones_root(env)
    root.mkdir(parents=True, exist_ok=True)
    git.prune_clones(root)
    target = Path(tempfile.mkdtemp(prefix="clone-", dir=root))
    try:
        try:
            commit = git.clone_repository(url, target / "tree", ref, request.get("commit", ""))
        except git.WidgetError as error:
            raise AdapterError(error.reason, error.detail) from None
        relative = request.get("path", "")
        if not isinstance(relative, str) or len(relative) > 240 or relative and any(
                not re.fullmatch(r"[A-Za-z0-9._-]+", part) or part in (".", "..", ".git") for part in relative.split("/")):
            raise AdapterError("invalid")
        tree = target / "tree" / relative
        check_tree(tree)
        _, checked = read_manifest(tree)
        if request.get("expectedId") is not None and checked["id"] != request["expectedId"]:
            raise AdapterError("wrong-id")
        (target / "source.json").write_text(json.dumps({"url": url, "ref": ref, "commit": commit,
                                                        "path": relative, "catalog": bool(request.get("commit"))}), encoding="utf-8")
    except Exception:
        shutil.rmtree(target, ignore_errors=True)
        raise
    reply = {"ok": True, "token": target.name, "commit": commit, "url": url, "manifest": summary(checked),
             "permissions": rules.permissions(checked), "hash": rules.permissions_hash(checked)}
    existing = adapters_root(env) / checked["id"]
    if existing.is_dir():
        current = describe(existing, env)
        reply["installed"] = {"version": current.get("version", ""), "local": current["local"],
                              "permissions": current.get("permissions", []), "hash": current.get("hash", "")}
    return reply


def install(request: dict, env=os.environ, *, verify_catalog=None) -> dict:
    token = str(request.get("token", ""))
    if not git.TOKEN_PATTERN.match(token):
        raise AdapterError("invalid")
    clone = clones_root(env) / token
    try:
        origin = json.loads((clone / "source.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        raise AdapterError("expired") from None
    if origin.get("catalog") and verify_catalog is None:
        raise AdapterError("catalog-update")
    tree = clone / "tree" / (request["path"] if verify_catalog is not None else origin.get("path", ""))
    check_tree(tree)
    _, checked = read_manifest(tree)
    if verify_catalog is not None and checked["id"] != request["expectedId"]:
        raise AdapterError("wrong-id")
    # The person agreed to the permissions shown; anything else is not installed.
    if request.get("hash") != rules.permissions_hash(checked):
        raise AdapterError("consent-changed")
    root = adapters_root(env)
    root.mkdir(parents=True, exist_ok=True)
    final = root / checked["id"]
    if final.exists() or final.is_symlink():
        marker = read_marker(final)
        if marker is None:
            raise AdapterError("exists-local")  # never replace an author's own folder
        if not request.get("replace"):
            raise AdapterError("exists")
        if marker.get("catalog") and verify_catalog is None:
            raise AdapterError("catalog-update")
    staging = Path(tempfile.mkdtemp(prefix="." + checked["id"] + ".new.", dir=root))
    previous = root / ("." + checked["id"] + ".previous")
    saved_previous = staging.with_name(staging.name + ".previous")
    moving_old, publishing = False, False
    try:
        shutil.rmtree(staging)
        shutil.copytree(tree, staging, ignore=shutil.ignore_patterns(".git"), symlinks=verify_catalog is not None)
        if verify_catalog is not None:
            verify_catalog(staging, origin)
        old = read_marker(final) if final.exists() else None
        write_marker(staging, {"url": origin.get("url", ""), "ref": origin.get("ref", ""), "commit": origin.get("commit", ""),
                               "installedAt": int(time.time()), "hash": rules.permissions_hash(checked),
                               "files": file_hashes(staging), "enabled": old.get("enabled") is not False if old else True,
                               "catalog": origin.get("catalog", False), "path": origin.get("path", "")})
        if final.exists():
            if verify_catalog is not None and previous.exists():
                previous.rename(saved_previous)
            else:
                shutil.rmtree(previous, ignore_errors=True)
            moving_old = True
            final.rename(previous)
        publishing = True
        staging.rename(final)
    except Exception as error:
        if verify_catalog is not None and publishing and not staging.exists():
            shutil.rmtree(final, ignore_errors=True)
        shutil.rmtree(staging, ignore_errors=True)
        if (moving_old or verify_catalog is None) and previous.exists() and not final.exists():
            previous.rename(final)
        if saved_previous.exists():
            saved_previous.rename(previous)
        if isinstance(error, OSError):
            raise AdapterError("io", str(error)[:200]) from None
        raise
    if saved_previous.exists():
        shutil.rmtree(saved_previous, ignore_errors=True)
    shutil.rmtree(clone, ignore_errors=True)
    log("install", {"id": checked["id"], "version": checked["version"], "url": origin.get("url", ""),
                    "commit": origin.get("commit", ""), "permissions": rules.permissions(checked)}, env)
    reply = {"ok": True, "id": checked["id"], "version": checked["version"], "commit": origin.get("commit", "")}
    if read_marker(final).get("enabled") is not False:
        reply["setup"] = prepare({"id": checked["id"]}, env).get("state", "")
    return reply


def update(request: dict, env=os.environ) -> dict:
    directory = adapter_dir(request.get("id"), env)
    marker = read_marker(directory)
    if marker is None or not marker.get("url"):
        raise AdapterError("local")
    if marker.get("catalog"):
        raise AdapterError("catalog-update")
    found = inspect({"url": marker["url"], "ref": marker.get("ref", "")}, env)
    if found["manifest"]["id"] != directory.name:
        shutil.rmtree(clones_root(env) / found["token"], ignore_errors=True)
        raise AdapterError("wrong-folder")
    if found["commit"] == marker.get("commit"):
        shutil.rmtree(clones_root(env) / found["token"], ignore_errors=True)
        return {"ok": True, "id": directory.name, "changed": False}
    if found["hash"] != marker.get("hash"):
        old = describe(directory, env).get("permissions", [])
        return {"ok": True, "id": directory.name, "changed": False, "needsConsent": True, "token": found["token"],
                "hash": found["hash"], "manifest": found["manifest"], "permissions": found["permissions"],
                "added": [item for item in found["permissions"] if item not in old],
                "removed": [item for item in old if item not in found["permissions"]]}
    result = install({"token": found["token"], "hash": found["hash"], "replace": True}, env)
    return dict(result, changed=True)


def rollback(request: dict, env=os.environ) -> dict:
    directory = adapter_dir(request.get("id"), env)
    previous = directory.parent / ("." + directory.name + ".previous")
    if read_marker(directory) is None or read_marker(previous) is None:
        raise AdapterError("no-previous")
    swap = directory.parent / ("." + directory.name + ".swap")
    shutil.rmtree(swap, ignore_errors=True)
    directory.rename(swap)
    previous.rename(directory)
    swap.rename(previous)
    entry = describe(directory, env)
    log("rollback", {"id": directory.name, "version": entry.get("version", ""), "commit": entry.get("commit", "")}, env)
    if entry["enabled"]:
        prepare({"id": directory.name}, env)
    return {"ok": True, "id": directory.name, "version": entry.get("version", "")}


def enable(request: dict, env=os.environ) -> dict:
    directory = adapter_dir(request.get("id"), env)
    wanted = request.get("enabled") is True
    marker = read_marker(directory)
    if marker is not None:
        marker["enabled"] = wanted
        write_marker(directory, marker)
    log("enable" if wanted else "disable", {"id": directory.name}, env)
    if wanted:
        return dict(prepare({"id": directory.name}, env), enabled=True)
    unprepare(directory.name, env)
    return {"ok": True, "id": directory.name, "enabled": False}


def remove(request: dict, env=os.environ) -> dict:
    directory = adapter_dir(request.get("id"), env)
    if read_marker(directory) is None:
        raise AdapterError("local")
    unprepare(directory.name, env)
    shutil.rmtree(directory)
    shutil.rmtree(directory.parent / ("." + directory.name + ".previous"), ignore_errors=True)
    try:
        state_file(directory.name, env).unlink()
    except OSError:
        pass
    log("remove", {"id": directory.name}, env)
    return {"ok": True, "id": directory.name}


# --- The game's own config -----------------------------------------------------------------------

def read_state(adapter_id: str, env=os.environ) -> dict:
    try:
        data = json.loads(state_file(adapter_id, env).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def write_state(adapter_id: str, state: dict, env=os.environ) -> None:
    path = state_file(adapter_id, env)
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(state), encoding="utf-8")
    os.chmod(temporary, 0o600)
    temporary.replace(path)


def port_free(port: int) -> bool:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            probe.bind(("127.0.0.1", port))
        except OSError:
            return False
    return True


def taken_ports(env=os.environ, besides: str = "") -> set:
    ports = set()
    for entry in installed(env):
        if entry["id"] != besides:
            port = read_state(entry["id"], env).get("port")
            if isinstance(port, int):
                ports.add(port)
    return ports


def gsi_config(adapter_id: str, port: int, token: str, data: list) -> str:
    lines = [f'"Pentad {adapter_id}"', "{", f'  "uri"        "http://127.0.0.1:{int(port)}/"',
             '  "timeout"    "1.0"', '  "buffer"     "0.1"', '  "throttle"   "0.1"', '  "heartbeat"  "30.0"',
             f'  "auth" {{ "token" "{token}" }}', '  "data"', "  {"]
    lines += [f'    "{block}"  "1"' for block in data]
    return "\n".join(lines + ["  }", "}", ""])


def prepare(request: dict, env=os.environ) -> dict:
    """Write what the game needs to send its data: today that is a Game State Integration file with
    a port and a token Pentad picked. The port stays the same while it is free, so the game does
    not need a restart after every login."""
    directory = adapter_dir(request.get("id"), env)
    entry = describe(directory, env)
    if entry["problem"]:
        return {"ok": False, "reason": entry["problem"], "id": directory.name}
    _, checked = read_manifest(directory)
    gsi = next((source for source in checked["sources"] if source["type"] == "valve-gsi"), None)
    state = read_state(directory.name, env)
    if gsi is None:
        write_state(directory.name, {}, env)
        return {"ok": True, "id": directory.name, "state": "ready"}
    app_id = next(game.split("/", 1)[1] for game in checked["games"] if game.startswith("steam/"))
    installs = steam_installs(app_id, env)
    if not installs:
        write_state(directory.name, dict(state, problem="game-missing", files=[]), env)
        return {"ok": True, "id": directory.name, "state": "game-missing"}
    token = state.get("token") if re.fullmatch(r"[a-f0-9]{32}", str(state.get("token", ""))) else secrets.token_hex(16)
    others = taken_ports(env, directory.name)
    port = state.get("port") if isinstance(state.get("port"), int) and state["port"] not in others else 0
    if not port or not port_free(port):
        port = next((candidate for candidate in range(FIRST_PORT, FIRST_PORT + PORTS)
                     if candidate not in others and port_free(candidate)), 0)
    if not port:
        write_state(directory.name, dict(state, problem="no-port"), env)
        return {"ok": False, "id": directory.name, "reason": "no-port"}
    text = gsi_config(directory.name, port, token, gsi["data"])
    files, restart = [], port != state.get("port")
    for _, install_dir in installs:
        folder = install_dir / gsi["folder"]
        if not folder.is_dir() or folder.is_symlink():
            continue
        target = folder / rules.gsi_file_name(directory.name)
        try:
            if not target.is_file() or target.read_text(errors="replace") != text:
                target.write_text(text)
                restart = True
            files.append(str(target))
            legacy = folder / LEGACY_GSI  # written by Pentad's built-in highlights before adapters
            if legacy.is_file() and '"Pentad highlights"' in legacy.read_text(errors="replace"):
                legacy.unlink()
        except OSError as error:
            write_state(directory.name, dict(state, problem="io", files=files), env)
            return {"ok": False, "id": directory.name, "reason": "io", "detail": str(error)[:200]}
    write_state(directory.name, {"port": port, "token": token, "files": files, "problem": "" if files else "game-missing"}, env)
    return {"ok": True, "id": directory.name, "state": "ready" if files else "game-missing", "restartGame": restart and bool(files)}


def unprepare(adapter_id: str, env=os.environ) -> None:
    state = read_state(adapter_id, env)
    for name in state.get("files", []) if isinstance(state.get("files"), list) else []:
        path = Path(str(name))
        # Only the file Pentad wrote, by its own name.
        if path.name == rules.gsi_file_name(adapter_id) and path.is_file() and not path.is_symlink():
            try:
                path.unlink()
            except OSError:
                pass
    if state:
        write_state(adapter_id, {k: v for k, v in state.items() if k in ("port", "token")}, env)


OPERATIONS = {"inspect": inspect, "install": install, "update": update, "rollback": rollback, "enable": enable,
              "prepare": prepare, "remove": remove,
              "list": lambda request, env=os.environ: {"ok": True, "adapters": installed(env)}}


def serve_request(stdin=sys.stdin, stdout=sys.stdout, env=os.environ) -> int:
    try:
        request = json.loads(stdin.readline() or "{}")
    except ValueError:
        request = None
    if not isinstance(request, dict) or request.get("operation") not in OPERATIONS:
        print(json.dumps({"ok": False, "reason": "invalid"}), file=stdout)
        return 0
    try:
        reply = OPERATIONS[request["operation"]](request, env)
    except AdapterError as error:
        reply = {"ok": False, "reason": error.reason, "detail": error.detail}
    except rules.ManifestError as error:
        reply = {"ok": False, "reason": "invalid-manifest", "detail": str(error)}
    print(json.dumps(reply), file=stdout)
    return 0


# --- Listening -----------------------------------------------------------------------------------

class Inbox:
    """Payloads from every source, in order, for one thread to run the rules on."""

    def __init__(self):
        self.items = queue.Queue(maxsize=2000)
        # Catch-up puts and all gets happen on the same thread.
        self.history_pending = 0

    def put(self, source_id, payload, catch_up=False):
        try:
            self.items.put_nowait((source_id, payload, catch_up, time.monotonic()))
        except queue.Full:
            pass  # a flood only loses data, never memory
        else:
            if catch_up:
                self.history_pending += 1

    def get(self, timeout):
        try:
            item = self.items.get(timeout=timeout)
        except queue.Empty:
            return None
        if item[2]:
            self.history_pending -= 1
        return item


def gsi_server(port: int, token: str, source_id: str, inbox: Inbox) -> ThreadingHTTPServer:
    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):  # noqa: N802 - http.server's name
            try:
                length = int(self.headers.get("Content-Length") or 0)
            except ValueError:
                length = 0
            data = None
            if 0 < length <= MAX_BODY:
                try:
                    data = json.loads(self.rfile.read(length))
                except (ValueError, RecursionError):
                    data = None
            accepted = isinstance(data, dict) and isinstance(data.get("auth"), dict) and secrets.compare_digest(
                str(data["auth"].get("token", "")), token)
            self.send_response(200 if accepted else 403)
            self.end_headers()
            if accepted:
                data.pop("auth", None)
                inbox.put(source_id, data)

        def log_message(self, *args):
            pass

    return ThreadingHTTPServer(("127.0.0.1", port), Handler)


class Tail:
    """New lines of the newest file a log source names. Lines already there when it starts only fill
    in what the adapter remembers (like the player's name); a file that is replaced or cut is read
    again from the start."""

    def __init__(self, source: dict, manifest: dict, inbox: Inbox, env=os.environ):
        self.source, self.manifest, self.inbox, self.env = source, manifest, inbox, env
        self.path, self.handle, self.identity, self.position = None, None, None, 0
        self.decoder, self.pending, self.first_poll = None, "", True
        self.startup_log = None
        self.looked = 0.0

    def poll(self):
        # Only the log present at the initial probe holds history. A later first file is live.
        initial, self.first_poll = self.first_poll, False
        now = time.monotonic()
        if self.handle is None or now - self.looked >= 2:
            self.looked = now
            found = resolve_file(self.source["paths"], self.manifest, self.env)
            if found is not None and (self.handle is None or found != self.path or self.changed(found)):
                self.open(found, initial=initial)
        if initial or self.handle is None:
            return
        try:
            info = os.stat(self.path)
            if (info.st_dev, info.st_ino) != self.identity or info.st_size < self.position:
                self.open(self.path)
                return
            self.read(catch_up=False)
        except OSError:
            self.close()

    def changed(self, path):
        try:
            info = os.stat(path)
            return self.identity != (info.st_dev, info.st_ino)
        except OSError:
            return True

    def open(self, path, initial=False):
        self.close()
        try:
            self.handle = open(path, "rb")
            info = os.fstat(self.handle.fileno())
        except OSError:
            self.close()
            if initial:
                # A known file may be unreadable for one poll. Remember its old bytes,
                # not the whole log as it will look later when the open finally works.
                try:
                    startup = path.stat()
                except OSError:
                    pass
                else:
                    self.startup_log = (startup.st_dev, startup.st_ino, startup.st_size)
            return
        self.path, self.identity, self.pending = path, (info.st_dev, info.st_ino), ""
        self.decoder = codecs.getincrementaldecoder(self.source.get("encoding", "utf-8"))(errors="replace")
        startup, self.startup_log = self.startup_log, None
        history_end = info.st_size if initial else None
        if startup and startup[:2] == self.identity and startup[2] <= info.st_size:
            history_end = startup[2]
        self.position = 0
        if history_end is not None:
            if history_end > CATCH_UP_BYTES:
                self.handle.seek(history_end - CATCH_UP_BYTES)
                self.handle.readline(CATCH_UP_BYTES)
                self.position = self.handle.tell()
            self.read(catch_up=True, end=history_end)
        if not initial:
            self.read(catch_up=False)

    def read(self, catch_up, end=None):
        # Keep new bytes in the file while queued history is seeding the rules.
        # Reading them now could advance the position even if a full inbox drops them.
        if not catch_up and self.inbox.history_pending:
            return
        while end is None or self.position < end:
            limit = 256 * 1024 if end is None else min(256 * 1024, end - self.position)
            chunk = self.handle.read(limit)
            if not chunk:
                break
            self.position += len(chunk)
            text = self.pending + self.decoder.decode(chunk)
            lines = text.split("\n")
            self.pending = lines.pop()[-rules.MAX_LINE:]
            for line in lines:
                self.inbox.put(self.source["id"], line.rstrip("\r")[:rules.MAX_LINE], catch_up)

    def close(self):
        if self.handle is not None:
            try:
                self.handle.close()
            except OSError:
                pass
        self.handle = None


class Watch:
    """A small JSON file the game rewrites: read again whenever it changes."""

    def __init__(self, source: dict, manifest: dict, inbox: Inbox, env=os.environ):
        self.source, self.manifest, self.inbox, self.env = source, manifest, inbox, env
        self.seen, self.first = None, True

    def poll(self):
        found = resolve_file(self.source["paths"], self.manifest, self.env)
        if found is None:
            return
        try:
            info = found.stat()
            mark = (str(found), info.st_mtime_ns, info.st_size)
            if mark == self.seen or info.st_size > MAX_JSON_FILE:
                return
            data = json.loads(found.read_text(encoding="utf-8", errors="replace"))
        except (OSError, ValueError, RecursionError):
            return
        self.seen = mark
        if isinstance(data, dict):
            self.inbox.put(self.source["id"], data, self.first)
        self.first = False


def emit(line: dict, stdout=sys.stdout) -> None:
    stdout.write(json.dumps(line, separators=(",", ":")) + "\n")
    stdout.flush()


def run(adapter_id: str, record: str = "", env=os.environ, stdout=sys.stdout, stop=None) -> int:
    try:
        directory = adapter_dir(adapter_id, env)
        entry = describe(directory, env)
        if entry["problem"] or not entry["enabled"]:
            raise AdapterError(entry["problem"] or "disabled")
        raw, checked = read_manifest(directory)
        engine = rules.Engine(raw)
    except (AdapterError, rules.ManifestError) as error:
        emit({"problem": getattr(error, "reason", "invalid-manifest"), "id": adapter_id}, stdout)
        return 3
    inbox, pollers, servers = Inbox(), [], []
    state = read_state(adapter_id, env)
    recording = None
    try:
        for source in checked["sources"]:
            if source["type"] == "valve-gsi":
                if not isinstance(state.get("port"), int) or not state.get("token"):
                    emit({"problem": "not-prepared", "id": adapter_id}, stdout)
                    return 3
                try:
                    server = gsi_server(state["port"], state["token"], source["id"], inbox)
                except OSError:
                    emit({"problem": "port-busy", "port": state["port"], "id": adapter_id}, stdout)
                    return 3
                threading.Thread(target=server.serve_forever, daemon=True).start()
                servers.append(server)
            elif source["type"] == "log":
                pollers.append(Tail(source, checked, inbox, env))
            else:
                pollers.append(Watch(source, checked, inbox, env))
        recording = open(record, "a", encoding="utf-8") if record else None
        started = time.monotonic()
        # Establish the history boundary before consumers can react to the readiness signal.
        for poller in pollers:
            if isinstance(poller, Tail):
                poller.poll()
        emit({"status": "listening", "id": adapter_id}, stdout)
        last_poll = 0.0
        while stop is None or not stop.is_set():
            if time.monotonic() - last_poll >= 0.5:
                last_poll = time.monotonic()
                for poller in pollers:
                    poller.poll()
            item = inbox.get(0.25)
            now = time.monotonic()
            events = engine.tick(now)
            if item is not None:
                source_id, payload, catch_up, at = item
                if catch_up and not inbox.history_pending:
                    last_poll = 0.0  # Read deferred log bytes as soon as the history is applied.
                if recording is not None:
                    line = {"t": round(at - started, 3), "source": source_id}
                    line["line" if isinstance(payload, str) else "data"] = payload
                    if catch_up:
                        line["catchUp"] = True
                    recording.write(json.dumps(line) + "\n")
                    recording.flush()
                events += engine.feed(source_id, payload, at, catch_up=catch_up)
            for found in events:
                emit({"event": dict(found, adapter=adapter_id)}, stdout)
            numbers = engine.take_stats()
            if numbers is not None:
                emit({"stats": dict(numbers, adapter=adapter_id)}, stdout)
    except KeyboardInterrupt:
        pass
    finally:
        for poller in pollers:
            if isinstance(poller, Tail):
                poller.close()
        for server in servers:
            server.shutdown()
            server.server_close()
        if recording is not None:
            recording.close()
    return 0


# --- For authors ---------------------------------------------------------------------------------

def permission_text(item: dict) -> str:
    return {
        "listen-local": f"Receives what {item.get('game', 'the game')} sends to this computer",
        "game-file-add": f"Adds a settings file to the game's folder: {item.get('path', '')}",
        "read-file": f"Reads {item.get('path', '')}",
        "save-clips": "Can save clips from instant replay",
    }.get(item.get("kind"), str(item))


def check(directory: Path, stdout=sys.stdout) -> int:
    try:
        _, checked = read_manifest(directory)
    except AdapterError as error:
        print(f"{directory}: {error.reason} {error.detail}".rstrip(), file=stdout)
        return 1
    print(f"{checked['name']} {checked['version']} ({checked['id']}) for {', '.join(checked['games'])}", file=stdout)
    for item in rules.permissions(checked):
        print(f"  - {permission_text(item)}", file=stdout)
    print("  - No network, no other files and no programs", file=stdout)
    if checked["stats"]:
        labels = {stat["id"]: stat["label"] for stat in checked["stats"]}
        print(f"Stats: {', '.join(stat['label'] for stat in checked['stats'])}", file=stdout)
        print(f"On the card: {', '.join(labels[item] for item in checked['card'])}", file=stdout)
    return 0


def replay_fixture(raw: dict, lines: list, with_stats: bool = False):
    """The moments a sample gives; with `with_stats`, also the stats at its end ({id: value})."""
    engine = rules.Engine(raw)
    events, now = [], 0.0
    for line in lines:
        now = float(line.get("t", now))
        events += engine.tick(now)
        payload = line.get("line") if "line" in line else line.get("data")
        events += engine.feed(str(line.get("source", "")), payload, now, catch_up=line.get("catchUp") is True)
    events += engine.tick(now + 3600)
    if not with_stats:
        return events
    numbers = engine.take_stats() or {"items": []}
    return events, {item["id"]: item["value"] for item in numbers["items"]}


def test(directory: Path, stdout=sys.stdout) -> int:
    try:
        raw, checked = read_manifest(directory)
    except AdapterError as error:
        print(f"{directory}: {error.reason} {error.detail}".rstrip(), file=stdout)
        return 1
    folder = directory / checked["fixtures"]
    samples = sorted(folder.glob("*.jsonl")) if folder.is_dir() else []
    if not samples:
        print(f"No samples in {folder}: record one with `pentad adapter run {checked['id']} --record FILE`.", file=stdout)
        return 1
    failed = 0
    for sample in samples:
        expected_path = sample.with_suffix(".expected.json")
        try:
            lines = [json.loads(line) for line in sample.read_text(encoding="utf-8").splitlines() if line.strip()]
            expected = json.loads(expected_path.read_text(encoding="utf-8"))
        except (OSError, ValueError) as error:
            print(f"FAIL {sample.name}: {error}", file=stdout)
            failed += 1
            continue
        found, numbers = replay_fixture(raw, lines, with_stats=True)
        # A sample may also say what the stats are at its end: fixtures/<name>.stats.json, {"kills": 12}.
        stats_path = sample.with_name(sample.name[:-len(".jsonl")] + ".stats.json")
        if stats_path.is_file():
            try:
                wanted_stats = json.loads(stats_path.read_text(encoding="utf-8"))
            except (OSError, ValueError) as error:
                print(f"FAIL {stats_path.name}: {error}", file=stdout)
                failed += 1
                continue
            if wanted_stats != numbers:
                failed += 1
                print(f"FAIL {stats_path.name}\n  expected {json.dumps(wanted_stats)}\n  got      {json.dumps(numbers)}",
                      file=stdout)
                continue
        # A sample's expected moment names its rule, kind and label, and its clip length when that matters.
        wanted = [item if isinstance(item, dict) else {} for item in expected] if isinstance(expected, list) else []
        got = [{key: item[key] for key in ("rule", "kind", "label", "seconds") if key in want or key != "seconds"}
               for item, want in zip(found, wanted + [{}] * len(found))]
        if got == wanted:
            print(f"ok   {sample.name}: {len(got)} moment(s)", file=stdout)
        else:
            failed += 1
            print(f"FAIL {sample.name}\n  expected {json.dumps(wanted)}\n  got      {json.dumps(got)}", file=stdout)
    return 1 if failed else 0


def main(argv: list[str]) -> int:
    if not argv:
        return serve_request()
    if argv[0] == "run" and len(argv) in (2, 4) and (len(argv) == 2 or argv[2] == "--record"):
        return run(argv[1], argv[3] if len(argv) == 4 else "")
    if argv[0] in ("check", "test") and len(argv) == 2:
        return (check if argv[0] == "check" else test)(Path(argv[1]))
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
