#!/usr/bin/env python3
"""Build, load and unload Pentad's optional Hyprland plugins (Settings → System → Experimental).

  status    {"operation": "status", "plugin": "drag-motion"}
  enable    {"operation": "enable", "plugin": "drag-motion", "force": false}
  disable   {"operation": "disable", "plugin": "drag-motion"}
  healthy   {"operation": "healthy", "plugin": "drag-motion"}
  dependency-plan {"operation": "dependency-plan", "plugin": "drag-motion"}
  resolve-dependencies {"operation": "resolve-dependencies", "plugin": "drag-motion"}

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
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# The plugins Pentad knows; the name is the one the plugin gives in PLUGIN_INIT.
PLUGINS = {
    "drag-motion": {"source": ROOT / "native" / "drag-motion", "name": "pentad-drag-motion", "unit": "plugin.cpp"},
    "drag-ring": {"source": ROOT / "native" / "drag-motion", "name": "pentad-drag-ring", "unit": "ring.cpp"},
}
BUILD_TIMEOUT = 600
HYPRCTL_TIMEOUT = 15
PACKAGE_TIMEOUT = 30
BUILD_PACKAGES = ("gcc", "pkgconf")


class PluginError(Exception):
    def __init__(self, reason: str, detail: str = "", plan: dict | None = None):
        super().__init__(reason)
        self.reason = reason
        self.detail = detail
        self.plan = plan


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


def state_file(plugin: str) -> Path:
    # Each helper runs independently at login. Preserve the existing motion crash guard.
    filename = "hypr-drag-ring.json" if plugin == "drag-ring" else "hypr-plugins.json"
    return xdg("XDG_STATE_HOME", ".local/state") / "pentad" / filename


def read_state(plugin: str) -> dict:
    try:
        value = json.loads(state_file(plugin).read_text(encoding="utf-8"))
        return value if isinstance(value, dict) else {}
    except (OSError, ValueError):
        return {}


def write_state(plugin: str, state: dict) -> None:
    target = state_file(plugin)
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


def hyprland_version() -> dict:
    try:
        version = json.loads(hyprctl("version", "-j"))
    except ValueError as error:
        raise PluginError("no-hyprland", "hyprctl version") from error
    if not isinstance(version, dict):
        raise PluginError("no-hyprland", "hyprctl version")
    return version


def hyprland_commit(version: dict) -> str:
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


def native_arch() -> bool:
    # Do not assume that a pacman binary installed on a different distro is its native manager.
    try:
        values = {}
        for line in Path("/etc/os-release").read_text(encoding="utf-8").splitlines():
            key, sep, value = line.partition("=")
            if sep and key in ("ID", "ID_LIKE"):
                values[key] = value.strip().strip('"').strip("'").lower().split()
        return any(name in ("arch", "cachyos", "endeavouros", "manjaro", "garuda") for names in values.values() for name in names)
    except OSError:
        return False


def dependency_plan(version: dict) -> dict:
    missing = []
    for package, available in (("gcc", find_compiler()), ("pkgconf", shutil.which("pkg-config"))):
        if not available:
            missing.append(package)
    def plan(reason: str, can_install: bool = False) -> dict:
        return {"packages": missing, "canInstall": can_install, "reason": reason}
    # A missing pkg-config is repairable, but missing/mismatched compositor headers are NOT
    # a reason to install or upgrade Hyprland. The compositor must remain in the user's control.
    if "pkgconf" not in missing:
        try:
            headers = run(["pkg-config", "--modversion", "hyprland"], HYPRCTL_TIMEOUT)
            minimum = run(["pkg-config", "--atleast-version=0.57.2", "hyprland"], HYPRCTL_TIMEOUT)
        except PluginError:
            return plan("dependency-check-failed")
        if headers.returncode != 0:
            return plan("no-headers")
        if minimum.returncode != 0:
            return plan("headers-mismatch")
        # For a release, a different version is a definite mismatch. For development builds,
        # exact hash validation remains in the plugin's PLUGIN_INIT.
        tag = str(version.get("tag") or "").removeprefix("v")
        installed = headers.stdout.strip()
        if re.fullmatch(r"\d+\.\d+\.\d+", tag) and installed != tag:
            return plan("headers-mismatch")
    if not missing:
        return plan("ready")
    if not shutil.which("pacman"):
        return plan("no-pacman")
    if not native_arch():
        return plan("unsupported-distro")
    if not shutil.which("pkexec"):
        return plan("no-pkexec")
    try:
        available = run(["pacman", "-Si", "--", *missing], PACKAGE_TIMEOUT)
    except PluginError:
        return plan("dependency-check-failed")
    if available.returncode != 0:
        return plan("package-unavailable")
    return plan("missing-tools", True)


def dependency_failure(plan: dict) -> PluginError:
    missing = plan["packages"]
    reason = plan["reason"]
    if reason not in ("no-headers", "headers-mismatch", "dependency-check-failed"):
        reason = {"cmake": "no-cmake", "gcc": "no-compiler", "make": "no-make",
                  "pkgconf": "no-pkg-config"}.get(missing[0] if missing else "", "dependency-check-failed")
    return PluginError(reason, plan=plan)


def resolve_dependencies(spec: dict) -> dict:
    # The input never contains packages; re-derive the exact allowlisted plan immediately
    # before the one explicitly requested installation. Re-check actual tools afterward.
    instance()
    if not (spec["source"] / spec["unit"]).is_file():
        raise PluginError("no-source")
    version = hyprland_version()
    plan = dependency_plan(version)
    if plan["reason"] == "ready":
        return {"ok": True, "dependencyPlan": plan}
    if not plan["canInstall"]:
        raise dependency_failure(plan)
    packages = plan["packages"]
    if not packages or any(package not in BUILD_PACKAGES for package in packages):
        raise PluginError("dependency-check-failed", plan=plan)
    from pentad_widgets import install_packages, WidgetError
    try:
        install_packages({"packages": packages})
    except WidgetError as error:
        reason = {"denied": "install-denied", "timeout": "install-timeout"}.get(error.reason, "install-failed")
        raise PluginError(reason, error.detail, dependency_plan(version)) from error
    verified = dependency_plan(hyprland_version())
    if verified["reason"] != "ready":
        raise dependency_failure(verified)
    return {"ok": True, "dependencyPlan": verified}


def build(plugin: str, spec: dict, commit: str, version: dict) -> Path:
    source = spec["source"]
    if not (source / spec["unit"]).is_file():
        raise PluginError("no-source", str(source))
    plan = dependency_plan(version)
    if plan["reason"] != "ready":
        raise dependency_failure(plan)
    compiler = find_compiler()
    if not compiler:
        raise PluginError("no-compiler")
    key = hashlib.sha256((commit + source_hash(source)).encode()).hexdigest()[:16]
    directory = xdg("XDG_CACHE_HOME", ".cache") / "pentad" / "hypr-plugins" / plugin / key
    built = sorted(directory.glob("*.so"))
    if built:
        return built[0]
    work = directory.with_name(key + ".work")
    shutil.rmtree(work, ignore_errors=True)
    if plugin == "drag-motion" and (source / "CMakeLists.txt").is_file() and shutil.which("cmake") and shutil.which("make"):
        configure = run(["cmake", "-S", str(source), "-B", str(work), "-DCMAKE_BUILD_TYPE=Release"], BUILD_TIMEOUT)
        if configure.returncode != 0:
            raise PluginError("build-failed", tail(configure.stderr or configure.stdout))
        compiled = run(["cmake", "--build", str(work), "--parallel"], BUILD_TIMEOUT)
    else:
        # Single translation units. Match CMake's access to Hyprland's private drag state.
        flags = run(["pkg-config", "--cflags", "--libs", "hyprland"], HYPRCTL_TIMEOUT)
        if flags.returncode:
            raise PluginError("no-headers", tail(flags.stderr))
        work.mkdir(parents=True, exist_ok=True)
        output = work / ("lib" + spec["name"] + ".so")
        compiled = run([compiler, "-std=c++23", "-shared", "-fPIC", "-fno-access-control", "-O2",
                        str(source / spec["unit"]), "-o", str(output), *shlex.split(flags.stdout)], BUILD_TIMEOUT)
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
    state = read_state(plugin)
    entry = plugin_state(state, plugin)
    if is_loaded(spec["name"]):
        return {"ok": True, "state": "on"}
    pending = str(entry.get("pending", ""))
    if pending and pending != current and not force:
        raise PluginError("crashed")
    version = hyprland_version()
    library = build(plugin, spec, hyprland_commit(version), version)
    state[plugin] = {"pending": current, "path": str(library)}
    write_state(plugin, state)
    done = run(["hyprctl", "plugin", "load", str(library)], HYPRCTL_TIMEOUT)
    answer = (done.stdout + done.stderr).strip()
    if done.returncode != 0 or not is_loaded(spec["name"]):
        state[plugin] = {"path": str(library)}
        write_state(plugin, state)
        raise PluginError("load-failed", tail(answer))
    return {"ok": True, "state": "on"}


def disable(plugin: str, spec: dict) -> dict:
    state = read_state(plugin)
    entry = plugin_state(state, plugin)
    state.pop(plugin, None)
    write_state(plugin, state)
    path = str(entry.get("path", ""))
    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") and shutil.which("hyprctl") and path and is_loaded(spec["name"]):
        done = run(["hyprctl", "plugin", "unload", path], HYPRCTL_TIMEOUT)
        if done.returncode != 0:
            raise PluginError("load-failed", tail(done.stdout + done.stderr))
    return {"ok": True, "state": "off"}


def healthy(plugin: str) -> dict:
    state = read_state(plugin)
    entry = plugin_state(state, plugin)
    if entry.get("pending"):
        state[plugin] = {key: value for key, value in entry.items() if key != "pending"}
        write_state(plugin, state)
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
    if operation == "dependency-plan":
        instance()
        return {"ok": True, "dependencyPlan": dependency_plan(hyprland_version())}
    if operation == "resolve-dependencies":
        return resolve_dependencies(spec)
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
        if error.plan is not None:
            reply["dependencyPlan"] = error.plan
    except OSError as error:
        reply = {"ok": False, "reason": "io", "detail": str(error)}
    print(json.dumps(reply), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
