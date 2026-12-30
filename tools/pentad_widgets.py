#!/usr/bin/env python3
"""Install external Pentad widgets from a git repository.

One JSON request line on stdin, one JSON reply line on stdout:

  {"operation": "inspect", "url": "https://…", "ref": ""}   clone and list the widgets found
  {"operation": "install", "token": "…", "path": "<dir in repo>", "replace": false}
  {"operation": "update", "id": "<widget id>"}                 install the newest commit again
  {"operation": "remove", "id": "<widget id>"}                 only widgets installed from a link
  {"operation": "list"}                                         widgets installed from a link
  {"operation": "commands", "commands": ["yt-dlp", …]}         which programs are on PATH
  {"operation": "install-packages", "packages": ["gallery-dl"]}  pacman -S through pkexec

`inspect` makes a shallow clone into the cache (no submodules, no hooks, no password prompt) and
returns each manifest.json at the repository root or one or two directories down, with its raw
JSON for the shell to validate. `install` copies that directory into
$XDG_CONFIG_HOME/pentad/plugins/<manifest id>/ through a temporary directory and a rename, with a
.pentad-source.json that records the link, the subdirectory and the commit. Symbolic links, files
over 5 MB and trees over 20 MB are refused. Only https:// links are accepted.

`commands` and `install-packages` serve a manifest's `requires`: the first looks program names up on
PATH and never asks for anything; the second runs only after the user pressed Install, checks that
every package is in the configured repositories (`pacman -Si`), then runs one fixed root script
through pkexec, so Pentad's polkit dialog asks for the password once. The script itself refuses
anything that is not a plain package name, whoever calls it, and AUR packages are not offered.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ID_PATTERN = re.compile(r"^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)*$")
TOKEN_PATTERN = re.compile(r"^clone-[a-z0-9_]{6,40}$")
REF_PATTERN = re.compile(r"^[A-Za-z0-9._/-]{0,100}$")
MARKER = ".pentad-source.json"
MAX_FILE = 5 * 1024 * 1024
MAX_TREE = 20 * 1024 * 1024
MAX_FILES = 2000
MAX_MANIFEST = 256 * 1024
CLONE_TIMEOUT = 60
KEEP_CLONES = 3600  # seconds
COMMAND_PATTERN = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$")
PACKAGE_PATTERN = re.compile(r"^[a-z0-9@_+][a-z0-9@._+-]{0,127}$")
MAX_COMMANDS = 64
MAX_PACKAGES = 16
QUERY_TIMEOUT = 30
# The password dialog, a download and the install itself.
INSTALL_TIMEOUT = 600
# Runs as root; the package names are its arguments.
PACKAGES_SCRIPT = r"""set -u
[ "$#" -ge 1 ] || exit 64
for name in "$@"; do
  case "$name" in ''|-*|*[!a-z0-9@._+-]*) exit 64 ;; esac
done
exec pacman -S --needed --noconfirm -- "$@"
"""
ALLOWED_PROTOCOL = "https"  # tests clone local repositories over file


class WidgetError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(reason)
        self.reason = reason
        self.detail = detail


def config_home(env=os.environ) -> Path:
    return Path(env.get("XDG_CONFIG_HOME") or Path(env.get("HOME", "~")).expanduser() / ".config")


def cache_home(env=os.environ) -> Path:
    return Path(env.get("XDG_CACHE_HOME") or Path(env.get("HOME", "~")).expanduser() / ".cache")


def plugins_root(env=os.environ) -> Path:
    return config_home(env) / "pentad" / "plugins"


def clones_root(env=os.environ) -> Path:
    return cache_home(env) / "pentad" / "widget-clones"


def valid_url(url: str) -> bool:
    return isinstance(url, str) and len(url) <= 500 and re.fullmatch(r"https://[A-Za-z0-9.-]+(?::\d+)?/[^\s]*", url.strip()) is not None


def run_git(args: list[str], cwd: Path | None = None) -> str:
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0", GIT_ASKPASS="/bin/true", SSH_ASKPASS="/bin/true",
               GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull, GIT_LFS_SKIP_SMUDGE="1")
    # No system or personal git configuration: a stranger's repository must not reach the filter
    # drivers, URL rewrites or credential helpers set up for the user's own work.
    command = ["git", "-c", "protocol.allow=never", "-c", f"protocol.{ALLOWED_PROTOCOL}.allow=always",
               "-c", "core.symlinks=false", "-c", "core.hooksPath=/dev/null", *args]
    try:
        process = subprocess.Popen(command, cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                   text=True, start_new_session=True)
        try:
            stdout, stderr = process.communicate(timeout=CLONE_TIMEOUT)
        except BaseException:
            # Git may own remote helpers. End only this request's process group and reap it.
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.communicate()
            raise
        done = subprocess.CompletedProcess(command, process.returncode, stdout, stderr)
    except FileNotFoundError:
        raise WidgetError("no-git") from None
    except subprocess.TimeoutExpired:
        raise WidgetError("timeout") from None
    if done.returncode != 0:
        message = (done.stderr or "").strip().splitlines()[-1:] or [""]
        lowered = message[0].lower()
        if "not found" in lowered or "authentication" in lowered or "could not read username" in lowered:
            raise WidgetError("not-found", message[0])
        if "could not resolve" in lowered or "unable to access" in lowered:
            raise WidgetError("offline", message[0])
        if "remote branch" in lowered:
            raise WidgetError("no-ref", message[0])
        raise WidgetError("git-failed", message[0])
    return done.stdout


def prune_clones(root: Path, now: float | None = None) -> None:
    now = now or time.time()
    if not root.is_dir():
        return
    for entry in root.iterdir():
        try:
            if entry.is_dir() and now - entry.stat().st_mtime > KEEP_CLONES:
                shutil.rmtree(entry, ignore_errors=True)
        except OSError:
            pass


def manifests_in(tree: Path) -> list[dict]:
    """manifest.json at the root or up to two directories down, skipping .git."""
    found = []
    for depth in range(3):
        pattern = "/".join(["*"] * depth + ["manifest.json"])
        for path in sorted(tree.glob(pattern)):
            if ".git" in path.relative_to(tree).parts or path.is_symlink() or not path.is_file():
                continue
            relative = path.parent.relative_to(tree).as_posix()
            try:
                if path.stat().st_size > MAX_MANIFEST:
                    continue
                text = path.read_text(encoding="utf-8")
                manifest = json.loads(text)
            except (OSError, UnicodeDecodeError, ValueError, RecursionError):
                continue
            if not isinstance(manifest, dict) or "id" not in manifest or ("entry" not in manifest and manifest.get("kind") != "extension"):
                continue
            found.append({"path": "" if relative == "." else relative, "manifest": manifest})
        if found:
            break  # a widget at the root hides fixtures and examples further down
    return found[:20]


LAYOUT_FILE = "pentad-layout.json"


def layouts_in(tree: Path) -> list[dict]:
    """pentad-layout.json at the root or up to two directories down, as parsed JSON. The shell checks
    the content (logic/layout-share.mjs); here only its size and that it is a JSON object."""
    found = []
    for depth in range(3):
        pattern = "/".join(["*"] * depth + [LAYOUT_FILE])
        for path in sorted(tree.glob(pattern)):
            if ".git" in path.relative_to(tree).parts or path.is_symlink() or not path.is_file():
                continue
            try:
                if path.stat().st_size > MAX_MANIFEST:
                    continue
                layout = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, UnicodeDecodeError, ValueError, RecursionError):
                continue
            if isinstance(layout, dict):
                relative = path.parent.relative_to(tree).as_posix()
                found.append({"path": "" if relative == "." else relative, "layout": layout})
    return found[:5]


def check_tree(source: Path) -> None:
    total, count = 0, 0
    for root, dirs, files in os.walk(source):
        dirs[:] = [name for name in dirs if name != ".git"]
        for name in dirs + files:
            path = Path(root) / name
            if path.is_symlink():
                raise WidgetError("symlink", path.relative_to(source).as_posix())
        for name in files:
            size = (Path(root) / name).stat().st_size
            if size > MAX_FILE:
                raise WidgetError("too-large", name)
            total += size
            count += 1
    if total > MAX_TREE or count > MAX_FILES:
        raise WidgetError("too-large")


def inspect(request: dict, env=os.environ) -> dict:
    url = str(request.get("url", "")).strip()
    ref = str(request.get("ref", "") or "").strip()
    if not valid_url(url):
        raise WidgetError("invalid-url")
    if not REF_PATTERN.match(ref) or ref.startswith("-"):
        raise WidgetError("invalid-ref")
    root = clones_root(env)
    root.mkdir(parents=True, exist_ok=True)
    prune_clones(root)
    target = Path(tempfile.mkdtemp(prefix="clone-", dir=root))
    try:
        commit = clone_repository(url, target / "tree", ref, request.get("commit", ""))
        widgets = manifests_in(target / "tree")
        layouts = layouts_in(target / "tree")
        (target / "source.json").write_text(json.dumps({"url": url, "ref": ref, "commit": commit}), encoding="utf-8")
    except Exception:
        shutil.rmtree(target, ignore_errors=True)
        raise
    if not widgets and not layouts:
        shutil.rmtree(target, ignore_errors=True)
        raise WidgetError("no-widget")
    return {"ok": True, "token": target.name, "commit": commit, "widgets": widgets, "layouts": layouts}


def clone_repository(url: str, tree: Path, ref: str = "", commit: str = "") -> str:
    """The catalog fetches only a reviewed commit; link installs keep their branch behavior."""
    if commit:
        if not isinstance(commit, str) or not re.fullmatch(r"[a-f0-9]{40}", commit) or commit == "0" * 40:
            raise WidgetError("invalid-commit")
        run_git(["init", "--", str(tree)])
        try:
            run_git(["fetch", "--depth", "1", "--no-tags", "--", url, commit], cwd=tree)
        except WidgetError as error:
            if error.reason in ("offline", "no-git", "timeout"):
                raise
            raise WidgetError("commit-unavailable") from None
        actual = run_git(["rev-parse", "FETCH_HEAD^{commit}"], cwd=tree).strip()
        if actual != commit:
            raise WidgetError("wrong-commit")
        run_git(["checkout", "--detach", actual], cwd=tree)
        # core.symlinks=false makes links plain files; reject their Git modes as well.
        if any(line.startswith("120000 ") for line in run_git(["ls-files", "--stage"], cwd=tree).splitlines()):
            raise WidgetError("symlink")
        return actual
    args = ["clone", "--depth", "1", "--no-tags", "--single-branch"]
    if ref:
        args += ["--branch", ref]
    run_git(args + ["--", url, str(tree)])
    return run_git(["rev-parse", "HEAD"], cwd=tree).strip()


def read_marker(directory: Path) -> dict | None:
    try:
        data = json.loads((directory / MARKER).read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    return data if isinstance(data, dict) and valid_url(data.get("url", "")) else None


def install(request: dict, env=os.environ, *, verify_catalog=None) -> dict:
    token = str(request.get("token", ""))
    relative = str(request.get("path", "") or "")
    if not TOKEN_PATTERN.match(token) or relative.startswith("/") or ".." in relative.split("/"):
        raise WidgetError("invalid")
    clone = clones_root(env) / token
    source = (clone / "tree" / relative).resolve()
    if not source.is_dir() or (clone / "tree").resolve() not in [source, *source.parents]:
        raise WidgetError("expired")
    try:
        origin = json.loads((clone / "source.json").read_text(encoding="utf-8"))
        manifest = json.loads((source / "manifest.json").read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        raise WidgetError("expired") from None
    if origin.get("catalog") and verify_catalog is None:
        raise WidgetError("catalog-update")
    widget_id = manifest.get("id") if isinstance(manifest, dict) else None
    if request.get("expectedId") is not None and widget_id != request["expectedId"]:
        raise WidgetError("wrong-id")
    if not isinstance(widget_id, str) or not ID_PATTERN.match(widget_id) or ".." in widget_id:
        raise WidgetError("invalid-manifest")
    check_tree(source)
    root = plugins_root(env)
    root.mkdir(parents=True, exist_ok=True)
    final = root / widget_id
    if final.exists() or final.is_symlink():
        marker = read_marker(final)
        if not request.get("replace"):
            raise WidgetError("exists" if marker else "exists-local")
        if marker is None:
            raise WidgetError("exists-local")  # never replace a widget the user put there by hand
        if marker.get("catalog") and verify_catalog is None:
            raise WidgetError("catalog-update")
    staging = Path(tempfile.mkdtemp(prefix="." + widget_id + ".", dir=root))
    old = None
    publishing = False
    try:
        shutil.rmtree(staging)
        shutil.copytree(source, staging, ignore=shutil.ignore_patterns(".git"), symlinks=True)
        marker = {"url": origin.get("url"), "ref": origin.get("ref", ""), "path": relative,
                  "commit": origin.get("commit", ""), "installedAt": int(time.time())}
        if verify_catalog is not None:
            marker["catalog"] = True
            marker["catalogHash"] = verify_catalog(staging, origin)
        (staging / MARKER).write_text(json.dumps(marker, indent=2) + "\n", encoding="utf-8")
        if final.exists():
            old = root / ("." + widget_id + ".old")
            shutil.rmtree(old, ignore_errors=True)
            final.rename(old)
        publishing = True
        staging.rename(final)
    except Exception as error:
        if verify_catalog is not None and publishing and not staging.exists():
            shutil.rmtree(final, ignore_errors=True)
        shutil.rmtree(staging, ignore_errors=True)
        if old is not None and old.exists() and not final.exists():
            old.rename(final)
        if isinstance(error, OSError):
            raise WidgetError("io", str(error)) from None
        raise
    if old is not None:
        shutil.rmtree(old, ignore_errors=True)
    shutil.rmtree(clone, ignore_errors=True)
    return {"ok": True, "id": widget_id, "commit": marker["commit"]}


def installed(env=os.environ) -> list[dict]:
    root = plugins_root(env)
    result = []
    if not root.is_dir():
        return result
    for directory in sorted(root.iterdir()):
        if directory.name.startswith(".") or not directory.is_dir():
            continue
        marker = read_marker(directory)
        if marker:
            result.append({"id": directory.name, "url": marker["url"], "ref": marker.get("ref", ""),
                           "path": marker.get("path", ""), "commit": marker.get("commit", ""),
                           "installedAt": marker.get("installedAt", 0)})
    return result


def update(request: dict, env=os.environ) -> dict:
    widget_id = str(request.get("id", ""))
    if not ID_PATTERN.match(widget_id):
        raise WidgetError("invalid")
    marker = read_marker(plugins_root(env) / widget_id)
    if marker is None:
        raise WidgetError("not-installed")
    if marker.get("catalog"):
        raise WidgetError("catalog-update")
    found = inspect({"url": marker["url"], "ref": marker.get("ref", "")}, env)
    if found["commit"] == marker.get("commit"):
        shutil.rmtree(clones_root(env) / found["token"], ignore_errors=True)
        return {"ok": True, "id": widget_id, "commit": found["commit"], "changed": False}
    match = next((item for item in found["widgets"] if item["manifest"].get("id") == widget_id), None)
    if match is None:
        shutil.rmtree(clones_root(env) / found["token"], ignore_errors=True)
        raise WidgetError("no-widget")
    result = install({"token": found["token"], "path": match["path"], "replace": True}, env)
    return dict(result, changed=True, manifest=match["manifest"])


def remove(request: dict, env=os.environ) -> dict:
    widget_id = str(request.get("id", ""))
    if not ID_PATTERN.match(widget_id):
        raise WidgetError("invalid")
    directory = plugins_root(env) / widget_id
    if read_marker(directory) is None or directory.is_symlink():
        raise WidgetError("not-installed")
    shutil.rmtree(directory)
    return {"ok": True, "id": widget_id}


def commands(request: dict, env=os.environ) -> dict:
    names = request.get("commands")
    if not isinstance(names, list) or len(names) > MAX_COMMANDS \
            or any(not isinstance(name, str) or not COMMAND_PATTERN.match(name) for name in names):
        raise WidgetError("invalid")
    path = env.get("PATH", os.defpath)
    return {"ok": True, "present": {name: shutil.which(name, path=path) is not None for name in names}}


def install_packages(request: dict, env=os.environ) -> dict:
    packages = request.get("packages")
    if not isinstance(packages, list) or not 0 < len(packages) <= MAX_PACKAGES or len(set(packages)) != len(packages) \
            or any(not isinstance(name, str) or not PACKAGE_PATTERN.match(name) for name in packages):
        raise WidgetError("invalid-package")
    path = env.get("PATH", os.defpath)
    pacman = shutil.which("pacman", path=path)
    if pacman is None:
        raise WidgetError("no-pacman")
    pkexec = shutil.which("pkexec", path=path)
    if pkexec is None:
        raise WidgetError("no-pkexec")
    try:
        known = subprocess.run([pacman, "-Si", "--", *packages], capture_output=True, text=True,
                               timeout=QUERY_TIMEOUT, env=dict(env, LC_ALL="C"))
        if known.returncode != 0:
            raise WidgetError("not-found", (known.stderr or "").strip().splitlines()[-1][:200] if known.stderr.strip() else "")
        done = subprocess.run([pkexec, "sh", "-c", PACKAGES_SCRIPT, "pentad-packages", *packages],
                              capture_output=True, text=True, timeout=INSTALL_TIMEOUT)
    except subprocess.TimeoutExpired:
        raise WidgetError("timeout") from None
    except OSError as error:
        raise WidgetError("failed", str(error)) from None
    if done.returncode in (126, 127):
        raise WidgetError("denied")
    if done.returncode == 64:
        raise WidgetError("invalid-package")
    if done.returncode != 0:
        text = (done.stderr or done.stdout or "").strip()
        raise WidgetError("failed", text.splitlines()[-1][:200] if text else "")
    return {"ok": True, "packages": packages}


OPERATIONS = {"inspect": inspect, "install": install, "update": update, "remove": remove,
              "list": lambda request, env=os.environ: {"ok": True, "widgets": installed(env)},
              "commands": commands, "install-packages": install_packages}


def main(stdin=sys.stdin, stdout=sys.stdout, env=os.environ) -> int:
    try:
        request = json.loads(stdin.readline() or "{}")
    except json.JSONDecodeError:
        request = None
    if not isinstance(request, dict) or request.get("operation") not in OPERATIONS:
        print(json.dumps({"ok": False, "reason": "invalid"}), file=stdout)
        return 0
    try:
        reply = OPERATIONS[request["operation"]](request, env)
    except WidgetError as error:
        reply = {"ok": False, "reason": error.reason, "detail": error.detail}
    print(json.dumps(reply), file=stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main())
