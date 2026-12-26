#!/usr/bin/env python3
"""Move Pentad to a new computer: save its settings, wallpapers and the list of apps into one file, and
read that file back on another computer.

One JSON request line on stdin, one JSON reply line on stdout:

  {"operation": "export", "folder": "<optional>", "wallpapers": true, "apps": true}
  {"operation": "export", "safety": true}       the settings alone, into $XDG_STATE_HOME/pentad/backups
  {"operation": "inspect", "path": "<file>"}
  {"operation": "restore-wallpapers", "path": "<file>"}
  {"operation": "install-apps", "path": "<file>", "terminal": "<optional>"}

`export` writes pentad-backup-<date>.tar.gz (into the home folder unless `folder` names another one)
with manifest.json, the setting documents of EXPORTED under config/, the wallpaper files the
wallpaper settings name (the picture of each screen and the folder Pentad rotates through) under
wallpapers/, and the explicitly installed packages and Flatpak apps in the manifest. Secrets never
go in: the desktop keyring is not read, every `secret://` reference and every value under a key that
names a password, token, secret or API key is emptied, and user names and passwords are cut out of
links. Monitor profiles (displays) and state documents (notifications, the shelf, history) stay
behind: they belong to one computer.

`safety` is what the shell writes right before a restore, so the setup it replaces can be brought back
the same way. `inspect` reads such a file without unpacking it: only regular files with the expected names and
sizes are read, and the setting documents come back as text, cleaned once more, for the shell to
parse. The shell runs its own document parser on them, which migrates documents from older Pentad
versions, and saves them through its usual writes. `restore-wallpapers` copies the wallpapers to
the same place under the home folder (or to ~/Pictures/Wallpapers when they came from outside it),
never over a different file, and returns where each one went so the shell can update the paths.
`install-apps` opens a terminal that installs, after the person confirms there, the packages from
the list that this computer's repositories have and are missing, AUR packages through paru or yay
when one is installed, and the Flatpak apps from Flathub.
"""
from __future__ import annotations

import hashlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from pentad_updates import UpdatesError, aur_helper, terminal_command  # noqa: E402

FORMAT = "pentad-backup"
VERSION = 1
EXPORTED = ("theme", "layout", "interface", "session", "spotlight", "screenshots", "wallpaper", "models",
            "input", "calendars", "hotkeys", "ring", "snippets", "modes", "sound")
DOCUMENT_LIMIT = 1024 * 1024
MANIFEST_LIMIT = 2 * 1024 * 1024
WALLPAPER_LIMIT = 200 * 1024 * 1024
WALLPAPERS_LIMIT = 1024 * 1024 * 1024
WALLPAPER_COUNT = 300
WALLPAPER_SUFFIXES = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".avif", ".jxl", ".mp4", ".webm", ".mkv", ".mov"}
PACKAGE_PATTERN = re.compile(r"^[a-z0-9@_+][a-z0-9@._+-]{0,127}$")
FLATPAK_PATTERN = re.compile(r"^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+){2,}$")
MEMBER_WALLPAPER = re.compile(r"^wallpapers/(\d{1,4})-([^/\x00-\x1f]{1,200})$")
APP_LIMIT = 5000
QUERY_TIMEOUT = 60
LINK_USER = re.compile(r"^([a-z][a-z0-9+.-]*://)[^/@\s]*@", re.IGNORECASE)


class BackupError(Exception):
    def __init__(self, reason: str, message: str = ""):
        super().__init__(reason)
        self.reason = reason
        self.message = message


def home(env=os.environ) -> Path:
    return Path(env.get("HOME") or os.path.expanduser("~"))


def config_root(env=os.environ) -> Path:
    return Path(env.get("XDG_CONFIG_HOME") or home(env) / ".config") / "pentad"


# ---- secrets ----

def secret_like(key: str) -> bool:
    """The same whole-word test as quickshell/logic/models.mjs: apiKey and authToken yes, maxTokens no."""
    words = [word for word in re.split(r"[^a-z0-9]+", re.sub(r"([a-z0-9])([A-Z])", r"\1 \2", str(key)).lower()) if word]
    for index, word in enumerate(words):
        if word in ("password", "passwd", "secret", "token", "apikey", "bearer", "authorization"):
            return True
        if word == "api" and index + 1 < len(words) and words[index + 1] == "key":
            return True
    return False


def scrub(value, depth: int = 0):
    """A copy of a document with every secret emptied. Structure and every other value stay."""
    if depth > 32:
        return None
    if isinstance(value, dict):
        return {key: ("" if secret_like(key) and isinstance(item, str) else scrub(item, depth + 1))
                for key, item in value.items()}
    if isinstance(value, list):
        return [scrub(item, depth + 1) for item in value]
    if isinstance(value, str):
        if value.startswith("secret://"):
            return ""
        return LINK_USER.sub(r"\1", value)
    return value


# ---- export ----

def expand(path: str, env=os.environ) -> Path | None:
    if not isinstance(path, str) or path == "":
        return None
    if path == "~" or path.startswith("~/"):
        return home(env) / path[2:]
    return Path(path) if path.startswith("/") else None


def wallpaper_files(document: dict, env=os.environ, modes=None) -> list[tuple[str, Path]]:
    """(stored path, file) for each wallpaper the settings name: the pictures first, then the folder."""
    found: list[tuple[str, Path]] = []
    seen = set()

    def add(stored: str, path: Path | None):
        if path is None or str(path) in seen:
            return
        try:
            if not path.is_file() or path.is_symlink() or path.suffix.lower() not in WALLPAPER_SUFFIXES:
                return
        except OSError:
            return
        seen.add(str(path))
        found.append((stored, path))

    if isinstance(modes, dict) and isinstance(modes.get('items'), list):
        for mode in modes['items'][:12]:
            if isinstance(mode, dict):
                stored = mode.get('wallpaper', '')
                add(stored, expand(stored, env))
    if isinstance(document, dict):
        add(document.get("path", ""), expand(document.get("path", ""), env))
        outputs = document.get("outputs") if isinstance(document.get("outputs"), dict) else {}
        for stored in outputs.values():
            add(stored, expand(stored, env))
        folder = expand(document.get("directory", ""), env)
        try:
            entries = sorted(folder.iterdir()) if folder is not None and folder.is_dir() else []
        except OSError:
            entries = []
        for entry in entries:
            stored = str(entry)
            try:
                stored = "~/" + str(entry.relative_to(home(env)))
            except ValueError:
                pass
            add(stored, entry)
    return found


def package_list(argv: list[str], pattern) -> list[str]:
    if not shutil.which(argv[0]):
        return []
    try:
        done = subprocess.run(argv, capture_output=True, text=True, timeout=QUERY_TIMEOUT, env=dict(os.environ, LC_ALL="C"))
    except (OSError, subprocess.SubprocessError):
        return []
    if done.returncode != 0:
        return []
    return sorted({line.strip() for line in done.stdout.splitlines() if pattern.match(line.strip())})[:APP_LIMIT]


def installed_apps() -> dict:
    return {
        "repo": package_list(["pacman", "-Qqen"], PACKAGE_PATTERN),
        "aur": package_list(["pacman", "-Qqem"], PACKAGE_PATTERN),
        "flatpak": package_list(["flatpak", "list", "--app", "--columns=application"], FLATPAK_PATTERN),
    }


def read_document(name: str, env=os.environ):
    path = config_root(env) / f"{name}.json"
    try:
        if path.is_symlink() or not path.is_file() or path.stat().st_size > DOCUMENT_LIMIT:
            return None
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError, UnicodeDecodeError):
        return None
    return value if isinstance(value, dict) else None


def pentad_version() -> str:
    try:
        return str(json.loads((Path(__file__).resolve().parents[1] / "package.json").read_text())["version"])[:40]
    except (OSError, ValueError, KeyError, TypeError):
        return ""


def add_bytes(archive: tarfile.TarFile, name: str, data: bytes) -> None:
    info = tarfile.TarInfo(name)
    info.size = len(data)
    info.mtime = int(time.time())
    info.mode = 0o600
    archive.addfile(info, io.BytesIO(data))


def state_root(env=os.environ) -> Path:
    return Path(env.get("XDG_STATE_HOME") or home(env) / ".local/state") / "pentad"


def export(request: dict, env=os.environ, apps=installed_apps, now: datetime | None = None) -> dict:
    stamp = now or datetime.now(timezone.utc)
    safety = request.get("safety") is True
    if safety:
        (state_root(env) / "backups").mkdir(mode=0o700, parents=True, exist_ok=True)
        request = {"folder": str(state_root(env) / "backups"), "wallpapers": False, "apps": False}
    folder = request.get("folder") or str(home(env))
    if not isinstance(folder, str) or not folder.startswith("/"):
        raise BackupError("invalid-request")
    target_folder = Path(folder)
    if not target_folder.is_dir():
        raise BackupError("no-folder")
    documents = {}
    for name in EXPORTED:
        value = read_document(name, env)
        if value is not None:
            documents[name] = scrub(value)
    wallpapers, skipped, total = [], [], 0
    if request.get("wallpapers", True) is True:
        for stored, path in wallpaper_files(documents.get("wallpaper", {}), env, documents.get("modes")):
            try:
                size = path.stat().st_size
            except OSError:
                continue
            if size > WALLPAPER_LIMIT or total + size > WALLPAPERS_LIMIT or len(wallpapers) >= WALLPAPER_COUNT:
                skipped.append(stored)
                continue
            total += size
            try:
                relative = "~/" + str(path.relative_to(home(env)))
            except ValueError:
                relative = ""
            wallpapers.append({"stored": stored, "relative": relative,
                               "member": f"wallpapers/{len(wallpapers)}-{path.name}", "file": path})
    manifest = {
        "format": FORMAT, "version": VERSION, "created": stamp.isoformat(), "pentadVersion": pentad_version(),
        "documents": sorted(documents),
        "wallpapers": [{"stored": item["stored"], "relative": item["relative"], "member": item["member"]} for item in wallpapers],
        "apps": apps() if request.get("apps", True) is True else {"repo": [], "aur": [], "flatpak": []},
    }
    prefix = ("before-restore-" if safety else "pentad-backup-") + stamp.strftime("%Y-%m-%d")
    target = target_folder / f"{prefix}.tar.gz"
    counter = 2
    while target.exists():
        target = target_folder / f"{prefix}-{counter}.tar.gz"
        counter += 1
    handle, temporary = tempfile.mkstemp(prefix=".pentad-backup-", suffix=".tmp", dir=str(target_folder))
    try:
        with os.fdopen(handle, "wb") as raw, tarfile.open(fileobj=raw, mode="w:gz") as archive:
            add_bytes(archive, "manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2).encode("utf-8"))
            for document, value in documents.items():
                add_bytes(archive, f"config/{document}.json", json.dumps(value, ensure_ascii=False, indent=2).encode("utf-8"))
            for item in wallpapers:
                with open(item["file"], "rb") as source:
                    info = archive.gettarinfo(fileobj=source, arcname=item["member"])
                    info.uid = info.gid = 0
                    info.uname = info.gname = ""
                    archive.addfile(info, source)
        os.chmod(temporary, 0o600)
        os.replace(temporary, target)
    except BaseException:
        with_suppressed_unlink(temporary)
        raise
    apps_count = sum(len(manifest["apps"][key]) for key in ("repo", "aur", "flatpak"))
    return {"ok": True, "path": str(target), "documents": len(documents), "wallpapers": len(wallpapers),
            "skipped": skipped, "apps": apps_count}


def with_suppressed_unlink(path: str) -> None:
    try:
        os.unlink(path)
    except OSError:
        pass


# ---- reading a backup ----

def open_backup(path: object) -> tarfile.TarFile:
    if not isinstance(path, str) or not path.startswith("/"):
        raise BackupError("invalid-request")
    try:
        if not Path(path).is_file():
            raise BackupError("not-found")
        return tarfile.open(path, mode="r:gz")
    except (tarfile.TarError, OSError, EOFError) as error:
        raise BackupError("not-a-backup") from error


def member_bytes(archive: tarfile.TarFile, name: str, limit: int) -> bytes | None:
    try:
        info = archive.getmember(name)
    except KeyError:
        return None
    if not info.isfile() or info.size > limit:
        raise BackupError("not-a-backup")
    handle = archive.extractfile(info)
    return handle.read(limit + 1) if handle else None


def strings(value, pattern, limit=APP_LIMIT) -> list[str]:
    return [item for item in value if isinstance(item, str) and pattern.match(item)][:limit] if isinstance(value, list) else []


def read_manifest(archive: tarfile.TarFile) -> dict:
    raw = member_bytes(archive, "manifest.json", MANIFEST_LIMIT)
    try:
        manifest = json.loads(raw.decode("utf-8")) if raw else None
    except (ValueError, UnicodeDecodeError):
        manifest = None
    if not isinstance(manifest, dict) or manifest.get("format") != FORMAT:
        raise BackupError("not-a-backup")
    if not isinstance(manifest.get("version"), int) or manifest["version"] > VERSION:
        raise BackupError("too-new")
    apps = manifest.get("apps") if isinstance(manifest.get("apps"), dict) else {}
    wallpapers = []
    for item in manifest.get("wallpapers") if isinstance(manifest.get("wallpapers"), list) else []:
        if isinstance(item, dict) and isinstance(item.get("stored"), str) and isinstance(item.get("member"), str) \
                and MEMBER_WALLPAPER.match(item["member"]) and expand(item["stored"]) is not None \
                and Path(item["member"]).suffix.lower() in WALLPAPER_SUFFIXES:
            relative = item.get("relative") if isinstance(item.get("relative"), str) else ""
            wallpapers.append({"stored": item["stored"], "relative": relative, "member": item["member"]})
    return {
        "created": str(manifest.get("created", ""))[:40],
        "pentadVersion": str(manifest.get("pentadVersion", ""))[:40],
        "wallpapers": wallpapers[:WALLPAPER_COUNT],
        "apps": {"repo": strings(apps.get("repo"), PACKAGE_PATTERN), "aur": strings(apps.get("aur"), PACKAGE_PATTERN),
                 "flatpak": strings(apps.get("flatpak"), FLATPAK_PATTERN)},
    }


def inspect(request: dict, env=os.environ) -> dict:
    with open_backup(request.get("path")) as archive:
        manifest = read_manifest(archive)
        documents = {}
        for name in EXPORTED:
            raw = member_bytes(archive, f"config/{name}.json", DOCUMENT_LIMIT)
            if raw is None:
                continue
            try:
                value = json.loads(raw.decode("utf-8"))
            except (ValueError, UnicodeDecodeError):
                continue
            if isinstance(value, dict):
                documents[name] = json.dumps(scrub(value), ensure_ascii=False)
    apps = manifest["apps"]
    return {"ok": True, "created": manifest["created"], "pentadVersion": manifest["pentadVersion"],
            "documents": documents, "wallpapers": len(manifest["wallpapers"]),
            "apps": {key: len(apps[key]) for key in ("repo", "aur", "flatpak")}}


def same_file(path: Path, data_hash: str, size: int) -> bool:
    try:
        if path.stat().st_size != size:
            return False
        digest = hashlib.sha256()
        with open(path, "rb") as handle:
            for block in iter(lambda: handle.read(1024 * 1024), b""):
                digest.update(block)
        return digest.hexdigest() == data_hash
    except OSError:
        return False


def restore_target(relative: str, member: str, env=os.environ) -> tuple[Path, str]:
    """Where a wallpaper goes and how the settings name it: its old place under the home folder, else
    ~/Pictures/Wallpapers. A backup names only pictures and videos, never a hidden folder, so it
    cannot place a file where a program would read it as settings."""
    name = MEMBER_WALLPAPER.match(member).group(2)
    base = home(env)
    parts = Path(relative[2:]).parts if relative.startswith("~/") else ()
    if parts and not any(part in ("", ".", "..") or part.startswith(".") for part in parts) \
            and Path(relative).suffix.lower() in WALLPAPER_SUFFIXES:
        return base.joinpath(*parts), relative
    return base / "Pictures" / "Wallpapers" / name, "~/Pictures/Wallpapers/" + name


def restore_wallpapers(request: dict, env=os.environ) -> dict:
    moved, failed = {}, []
    with open_backup(request.get("path")) as archive:
        manifest = read_manifest(archive)
        for item in manifest["wallpapers"]:
            try:
                info = archive.getmember(item["member"])
            except KeyError:
                failed.append(item["stored"])
                continue
            if not info.isfile() or info.size > WALLPAPER_LIMIT:
                failed.append(item["stored"])
                continue
            target, stored = restore_target(item["relative"], item["member"], env)
            handle = archive.extractfile(info)
            data = handle.read(WALLPAPER_LIMIT + 1) if handle else b""
            data_hash = hashlib.sha256(data).hexdigest()
            candidate, counter = target, 2
            # Never over a different file: the same picture is reused, another one gets a new name.
            while candidate.exists() and not same_file(candidate, data_hash, len(data)):
                candidate = target.with_name(f"{target.stem} ({counter}){target.suffix}")
                counter += 1
            try:
                if not candidate.exists():
                    candidate.parent.mkdir(parents=True, exist_ok=True)
                    temporary = candidate.with_name(f".{candidate.name}.pentad-tmp")
                    temporary.write_bytes(data)
                    os.replace(temporary, candidate)
            except OSError:
                failed.append(item["stored"])
                continue
            if candidate != target:
                stored = str(Path(stored).with_name(candidate.name))
            moved[item["stored"]] = stored
    return {"ok": True, "moved": moved, "failed": failed}


def available(names: list[str]) -> set[str]:
    """Packages this computer's repositories offer."""
    if not names or not shutil.which("pacman"):
        return set()
    try:
        done = subprocess.run(["pacman", "-Slq"], capture_output=True, text=True, timeout=QUERY_TIMEOUT, env=dict(os.environ, LC_ALL="C"))
    except (OSError, subprocess.SubprocessError):
        return set()
    offered = {line.strip() for line in done.stdout.splitlines()} if done.returncode == 0 else set()
    return {name for name in names if name in offered}


def installed_here() -> set[str]:
    return set(package_list(["pacman", "-Qq"], PACKAGE_PATTERN)) | set(
        package_list(["flatpak", "list", "--app", "--columns=application"], FLATPAK_PATTERN))


INSTALL_SCRIPT = r"""repo="$1"; aur="$2"; helper="$3"; flat="$4"
echo "Installing the apps from your other computer. Each step asks before it changes anything."
if [ -n "$repo" ]; then sudo pacman -S --needed $repo; fi
if [ -n "$aur" ] && [ -n "$helper" ]; then "$helper" -S --needed $aur; fi
if [ -n "$flat" ]; then flatpak install flathub $flat; fi
echo; read -r -p "Press Enter to close" _"""


def install_apps(request: dict, env=os.environ) -> dict:
    with open_backup(request.get("path")) as archive:
        apps = read_manifest(archive)["apps"]
    present = installed_here()
    repo = sorted(available([name for name in apps["repo"] if name not in present]))
    helper = aur_helper()
    aur = [name for name in apps["aur"] if name not in present] if helper else []
    flat = [name for name in apps["flatpak"] if name not in present] if shutil.which("flatpak") else []
    if not repo and not aur and not flat:
        return {"ok": True, "repo": 0, "aur": 0, "flatpak": 0, "opened": False}
    try:
        command = terminal_command(str(request.get("terminal") or env.get("TERMINAL", "")),
                                   ["sh", "-c", INSTALL_SCRIPT, "pentad-apps", " ".join(repo), " ".join(aur), helper, " ".join(flat)])
        subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
    except UpdatesError as error:
        raise BackupError(error.reason) from error
    except OSError as error:
        raise BackupError("no-terminal") from error
    return {"ok": True, "repo": len(repo), "aur": len(aur), "flatpak": len(flat), "opened": True}


OPERATIONS = {"export": export, "inspect": inspect, "restore-wallpapers": restore_wallpapers, "install-apps": install_apps}


def main(stdin=sys.stdin, stdout=sys.stdout) -> int:
    try:
        line = stdin.readline(64 * 1024 + 1)
        request = json.loads(line) if line.strip() else None
        if not isinstance(request, dict) or request.get("operation") not in OPERATIONS:
            raise BackupError("invalid-request")
        reply = OPERATIONS[request["operation"]](request)
    except BackupError as error:
        reply = {"ok": False, "reason": error.reason}
    except json.JSONDecodeError:
        reply = {"ok": False, "reason": "invalid-request"}
    except OSError:
        reply = {"ok": False, "reason": "io"}
    stdout.write(json.dumps(reply, ensure_ascii=False) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
