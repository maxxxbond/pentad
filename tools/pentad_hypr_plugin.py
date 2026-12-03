#!/usr/bin/env python3
"""Build, load and unload Pentad's optional Hyprland plugins (Settings → System → Experimental).

  status    {"operation": "status", "plugin": "drag-motion"}
  enable    {"operation": "enable", "plugin": "drag-motion", "force": false}
  disable   {"operation": "disable", "plugin": "drag-motion"}
  healthy   {"operation": "healthy", "plugin": "drag-motion"}

One JSON request line on stdin, one JSON reply line on stdout.

A plugin is compiled on this computer against the headers of the installed Hyprland, into
$XDG_CACHE_HOME/pentad/hypr-plugins/<plugin>/<key>/, where the key covers the running Hyprland's commit
and the plugin source. So a Hyprland update gives a new key and the next `enable` builds again; nothing
needs root, unlike `hyprpm update`. It is then loaded with `hyprctl plugin load`. Plugins loaded that way
do not outlive Hyprland, so the shell calls `enable` again at every start while the setting is on.

Crash guard: before loading, the Hyprland instance is written to $XDG_STATE_HOME/pentad/hypr-plugins.json
as pending; the shell calls `healthy` once the plugin has run for a minute. If a later `enable` finds a
pending mark from another Hyprland instance, that Hyprland ended soon after the plugin loaded, so the
plugin is not loaded again (reason "crashed") until the person asks for it with `force`.

Replies: {"ok": true, "state": "on" | "off"} or {"ok": false, "reason": ..., "detail": "<last lines>"},
with reasons "unknown-plugin", "no-hyprland", "no-source", "no-cmake", "no-compiler", "no-headers",
"build-failed", "load-failed", "crashed", "timeout".
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# The plugins Pentad knows; the name is the one the plugin gives in PLUGIN_INIT.
PLUGINS = {
    "drag-motion": {"source": ROOT / "native" / "drag-motion", "name": "pentad-drag-motion"},
}
BUILD_TIMEOUT = 600
HYPRCTL_TIMEOUT = 15


class PluginError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(reason)
        self.reason = reason
        self.detail = detail


def tail(text: str, lines: int = 12) -> str:
    return "\n".join((text or "").strip().splitlines()[-lines:])


def run(argv: list[str], timeout: int, cwd: Path | None = None) -> subprocess.CompletedProcess:
    try:
        return subprocess.run(argv, capture_output=True, text=True, timeout=timeout, check=False, cwd=cwd,
                              env=dict(os.environ, LC_ALL="C"))
    except subprocess.TimeoutExpired as error:
        raise PluginError("timeout", " ".join(argv[:2])) from error
    except OSError as error:
        raise PluginError("no-hyprland" if argv[0] == "hyprctl" else "build-failed", str(error)) from error


def xdg(variable: str, fallback: str) -> Path:
    value = os.environ.get(variable, "")
    return Path(value) if value.startswith("/") else Path.home() / fallback


def state_file() -> Path:
    return xdg("XDG_STATE_HOME", ".local/state") / "pentad" / "hypr-plugins.json"


def read_state() -> dict:
    try:
        value = json.loads(state_file().read_text(encoding="utf-8"))
        return value if isinstance(value, dict) else {}
    except (OSError, ValueError):
        return {}


def write_state(state: dict) -> None:
    target = state_file()
    target.parent.mkdir(parents=True, exist_ok=True)
    temporary = target.with_suffix(".tmp")
    temporary.write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")
    temporary.replace(target)


def plugin_state(state: dict, plugin: str) -> dict:
    entry = state.get(plugin)
    return entry if isinstance(entry, dict) else {}


def instance() -> str:
    signature = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    if not signature or not shutil.which("hyprctl"):
        raise PluginError("no-hyprland")
    return signature


def hyprctl(*args: str) -> str:
    done = run(["hyprctl", *args], HYPRCTL_TIMEOUT)
    if done.returncode != 0:
        raise PluginError("no-hyprland", tail(done.stderr or done.stdout))
    return done.stdout


def hyprland_commit() -> str:
    try:
        version = json.loads(hyprctl("version", "-j"))
    except ValueError as error:
        raise PluginError("no-hyprland", "hyprctl version") from error
    commit = str(version.get("commit") or version.get("tag") or "")
    if not commit:
        raise PluginError("no-hyprland", "hyprctl version")
    return commit


def loaded_plugins() -> list[dict]:
    try:
        value = json.loads(hyprctl("plugin", "list", "-j") or "[]")
    except ValueError:
        return []
    return [entry for entry in value if isinstance(entry, dict)] if isinstance(value, list) else []


def is_loaded(name: str) -> bool:
    return any(str(entry.get("name", "")) == name for entry in loaded_plugins())


def source_hash(source: Path) -> str:
    digest = hashlib.sha256()
    for file in sorted(path for path in source.rglob("*") if path.is_file() and "build" not in path.relative_to(source).parts):
        digest.update(str(file.relative_to(source)).encode())
        digest.update(file.read_bytes())
    return digest.hexdigest()


def find_compiler() -> str:
    for name in (os.environ.get("CXX", ""), "c++", "g++", "clang++"):
        if name and shutil.which(name):
            return name
    return ""


def build(plugin: str, spec: dict, commit: str) -> Path:
    source = spec["source"]
    if not (source / "CMakeLists.txt").is_file():
        raise PluginError("no-source", str(source))
    if not shutil.which("cmake"):
        raise PluginError("no-cmake")
    if not find_compiler():
        raise PluginError("no-compiler")
    if not shutil.which("pkg-config") or run(["pkg-config", "--exists", "hyprland"], HYPRCTL_TIMEOUT).returncode != 0:
        raise PluginError("no-headers")
    key = hashlib.sha256((commit + source_hash(source)).encode()).hexdigest()[:16]
    directory = xdg("XDG_CACHE_HOME", ".cache") / "pentad" / "hypr-plugins" / plugin / key
    built = sorted(directory.glob("*.so"))
    if built:
        return built[0]
    work = directory.with_name(key + ".work")
    shutil.rmtree(work, ignore_errors=True)
    configure = run(["cmake", "-S", str(source), "-B", str(work), "-DCMAKE_BUILD_TYPE=Release"], BUILD_TIMEOUT)
    if configure.returncode != 0:
        raise PluginError("build-failed", tail(configure.stderr or configure.stdout))
    compiled = run(["cmake", "--build", str(work), "--parallel"], BUILD_TIMEOUT)
    if compiled.returncode != 0:
        raise PluginError("build-failed", tail(compiled.stderr or compiled.stdout))
    libraries = sorted(work.rglob("*.so"))
    if not libraries:
        raise PluginError("build-failed", "no shared library was produced")
    directory.mkdir(parents=True, exist_ok=True)
    target = directory / libraries[0].name
    shutil.copy2(libraries[0], target)
    shutil.rmtree(work, ignore_errors=True)
    # Older builds are for Hyprland versions that are gone; keep only this one.
    for sibling in directory.parent.iterdir():
        if sibling != directory:
            shutil.rmtree(sibling, ignore_errors=True)
    return target


def enable(plugin: str, spec: dict, force: bool) -> dict:
    current = instance()
    state = read_state()
    entry = plugin_state(state, plugin)
    if is_loaded(spec["name"]):
        return {"ok": True, "state": "on"}
    pending = str(entry.get("pending", ""))
    if pending and pending != current and not force:
        raise PluginError("crashed")
    library = build(plugin, spec, hyprland_commit())
    state[plugin] = {"pending": current, "path": str(library)}
    write_state(state)
    done = run(["hyprctl", "plugin", "load", str(library)], HYPRCTL_TIMEOUT)
    answer = (done.stdout + done.stderr).strip()
    if done.returncode != 0 or not is_loaded(spec["name"]):
        state[plugin] = {"path": str(library)}
        write_state(state)
        raise PluginError("load-failed", tail(answer))
    return {"ok": True, "state": "on"}


def disable(plugin: str, spec: dict) -> dict:
    state = read_state()
    entry = plugin_state(state, plugin)
    state.pop(plugin, None)
    write_state(state)
    path = str(entry.get("path", ""))
    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") and shutil.which("hyprctl") and path and is_loaded(spec["name"]):
        done = run(["hyprctl", "plugin", "unload", path], HYPRCTL_TIMEOUT)
        if done.returncode != 0:
            raise PluginError("load-failed", tail(done.stdout + done.stderr))
    return {"ok": True, "state": "off"}


def healthy(plugin: str) -> dict:
    state = read_state()
    entry = plugin_state(state, plugin)
    if entry.get("pending"):
        state[plugin] = {key: value for key, value in entry.items() if key != "pending"}
        write_state(state)
    return {"ok": True, "state": "on"}


def status(plugin: str, spec: dict) -> dict:
    instance()
    return {"ok": True, "state": "on" if is_loaded(spec["name"]) else "off"}


def handle(request: dict) -> dict:
    plugin = str(request.get("plugin", ""))
    spec = PLUGINS.get(plugin)
    if not spec:
        raise PluginError("unknown-plugin", plugin)
    operation = request.get("operation")
    if operation == "enable":
        return enable(plugin, spec, request.get("force") is True)
    if operation == "disable":
        return disable(plugin, spec)
    if operation == "healthy":
        return healthy(plugin)
    if operation == "status":
        return status(plugin, spec)
    return {"ok": False, "reason": "unknown-operation"}


def main() -> int:
    try:
        request = json.loads(sys.stdin.readline() or "{}")
    except ValueError:
        request = {}
    if not isinstance(request, dict):
        request = {}
    try:
        reply = handle(request)
    except PluginError as error:
        reply = {"ok": False, "reason": error.reason, "detail": error.detail}
    except OSError as error:
        reply = {"ok": False, "reason": "io", "detail": str(error)}
    print(json.dumps(reply), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
