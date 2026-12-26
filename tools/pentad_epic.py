#!/usr/bin/env python3
"""The Epic Games Launcher for Linux, installed for the user from Epic's own download.

  pentad_epic.py status     {"installed": bool, "ours": bool, "path": str, "needs": [package]}; needs lists
                            what the launcher expects from the system and does not find
  pentad_epic.py install    downloads Epic's official AppImage, checks it, adds it to the app menu;
                            prints one JSON line per step: {"step": "download", "done": n, "total": n},
                            then {"step": "done", "path": ...} or {"step": "failed", "reason": ...}
  pentad_epic.py remove     takes out what `install` added (the launcher's own data stays)

Nothing needs root: the AppImage lives in $XDG_DATA_HOME/pentad/apps/epic-games/, the menu entry in
$XDG_DATA_HOME/applications/. The download goes to Epic's server only, over HTTPS, and is kept only
when it is an x86-64 ELF file marked as an AppImage (type 2).
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

DOWNLOAD_URL = ("https://launcher-public-service-prod06.ol.epicgames.com/launcher/api/installer/download/"
                "EpicGamesLauncher-x86_64.AppImage")
# Epic's download answers with a redirect to its content server; nothing else is followed.
ALLOWED_HOSTS = re.compile(r"(?:^|\.)epicgames\.com$")
DESKTOP_ID = "pentad-epic-games-launcher.desktop"
SCHEME = "com.epicgames.launcher"
MIN_BYTES = 20 * 1024 * 1024       # the launcher is about 160 MB; a small answer is an error page
MAX_BYTES = 2 * 1024 * 1024 * 1024
CHUNK = 1024 * 1024


def data_home(env) -> Path:
    return Path(env.get("XDG_DATA_HOME") or Path(env.get("HOME") or Path.home()) / ".local/share")


def install_dir(env) -> Path:
    return data_home(env) / "pentad/apps/epic-games"


def appimage_path(env) -> Path:
    return install_dir(env) / "EpicGamesLauncher.AppImage"


def desktop_path(env) -> Path:
    return data_home(env) / "applications" / DESKTOP_ID


def application_dirs(env) -> list[Path]:
    dirs = [data_home(env)]
    dirs += [Path(part) for part in (env.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if part]
    return [directory / "applications" for directory in dirs]


def other_install(env) -> str:
    """A launcher installed some other way (Epic's .deb, a package, the user's own AppImage entry)."""
    for directory in application_dirs(env):
        try:
            entries = sorted(directory.glob("*.desktop"))
        except OSError:
            continue
        for entry in entries[:4000]:
            if entry.name == DESKTOP_ID:
                continue
            try:
                content = entry.read_text(encoding="utf-8", errors="replace")[:16384]
            except OSError:
                continue
            exec_line = next((line for line in content.splitlines() if line.startswith("Exec=")), "")
            if re.search(r"epic.?games.?launcher", exec_line, re.IGNORECASE) and "heroic" not in exec_line.lower():
                return str(entry)
    return ""


def status(env) -> dict:
    ours = appimage_path(env).is_file() and desktop_path(env).is_file()
    other = "" if ours else other_install(env)
    return {"installed": ours or bool(other), "ours": ours,
            "path": str(appimage_path(env)) if ours else other,
            "needs": ["libatomic"] if ours and not has_library("libatomic.so.1") else []}


def is_appimage(head: bytes) -> bool:
    """An x86-64 ELF executable with the AppImage type-2 mark ("AI" 2 at offset 8)."""
    return len(head) >= 20 and head[:4] == b"\x7fELF" and head[4] == 2 and head[8:11] == b"AI\x02" \
        and int.from_bytes(head[18:20], "little") == 0x3E


class OnlyEpic(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        host = urllib.parse.urlsplit(newurl).hostname or ""
        if not newurl.startswith("https://") or not ALLOWED_HOSTS.search(host):
            raise urllib.error.HTTPError(newurl, code, "redirect away from Epic", headers, fp)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def say(out, **fields) -> None:
    out.write(json.dumps(fields) + "\n")
    out.flush()


def download(target: Path, out, opener=None, url: str = DOWNLOAD_URL) -> None:
    opener = opener or urllib.request.build_opener(OnlyEpic())
    request = urllib.request.Request(url, headers={"User-Agent": "Pentad"})
    with opener.open(request, timeout=60) as answer:
        total = int(answer.headers.get("Content-Length") or 0)
        if total and not MIN_BYTES <= total <= MAX_BYTES:
            raise ValueError("size")
        done = 0
        shown = -1
        with open(target, "wb") as file:
            while True:
                chunk = answer.read(CHUNK)
                if not chunk:
                    break
                done += len(chunk)
                if done > MAX_BYTES:
                    raise ValueError("size")
                file.write(chunk)
                percent = done * 100 // total if total else -1
                if percent != shown:
                    shown = percent
                    say(out, step="download", done=done, total=total)
    if done < MIN_BYTES or (total and done != total):
        raise ValueError("size")


def extract_icon(appimage: Path, folder: Path) -> Path | None:
    """The AppImage's own icon (.DirIcon), copied next to it; None when it has none."""
    with tempfile.TemporaryDirectory(prefix="pentad-epic-") as scratch:
        try:
            subprocess.run([str(appimage), "--appimage-extract", ".DirIcon"], cwd=scratch, timeout=60,
                           stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        except (OSError, subprocess.SubprocessError):
            return None
        found = Path(scratch) / "squashfs-root/.DirIcon"
        try:
            resolved = found.resolve()
            if not resolved.is_file() or Path(scratch).resolve() not in resolved.parents:
                return None
            head = resolved.read_bytes()[:8]
        except OSError:
            return None
        suffix = ".png" if head.startswith(b"\x89PNG") else ".svg" if head.lstrip().startswith(b"<") else ""
        if not suffix:
            return None
        icon = folder / ("icon" + suffix)
        shutil.copyfile(resolved, icon)
        return icon


def has_library(name: str) -> bool:
    return any(Path(directory, name).exists()
               for directory in ("/usr/lib", "/usr/lib64", "/usr/lib/x86_64-linux-gnu", "/lib/x86_64-linux-gnu"))


def has_fuse2() -> bool:
    return has_library("libfuse.so.2")


def desktop_entry(appimage: Path, icon: Path | None, fuse2: bool) -> str:
    # Without FUSE 2 an AppImage can still run by unpacking itself each time.
    run = ("env APPIMAGE_EXTRACT_AND_RUN=1 " if not fuse2 else "") + f'"{appimage}" %u'
    lines = ["[Desktop Entry]", "Type=Application", "Name=Epic Games Launcher",
             "Comment=Epic Games Store and your Epic library", f"Exec={run}",
             f"Icon={icon}" if icon else "Icon=applications-games",
             "Terminal=false", "Categories=Game;", f"MimeType=x-scheme-handler/{SCHEME};",
             "StartupWMClass=EpicGamesLauncher", "X-Pentad-Installed=true"]
    return "\n".join(lines) + "\n"


def register_scheme(env) -> None:
    """Makes the launcher open Epic's links (game launches from Spotlight), unless another app already does."""
    if not shutil.which("xdg-mime"):
        return
    try:
        current = subprocess.run(["xdg-mime", "query", "default", f"x-scheme-handler/{SCHEME}"], env=dict(env),
                                 capture_output=True, text=True, timeout=10).stdout.strip()
        if not current:
            subprocess.run(["xdg-mime", "default", DESKTOP_ID, f"x-scheme-handler/{SCHEME}"], env=dict(env),
                           capture_output=True, timeout=10, check=False)
    except (OSError, subprocess.SubprocessError):
        pass


def refresh_menu(env) -> None:
    if shutil.which("update-desktop-database"):
        try:
            subprocess.run(["update-desktop-database", str(desktop_path(env).parent)], env=dict(env),
                           capture_output=True, timeout=20, check=False)
        except (OSError, subprocess.SubprocessError):
            pass


def install(env, out, opener=None) -> int:
    folder = install_dir(env)
    folder.mkdir(parents=True, exist_ok=True)
    partial = folder / "EpicGamesLauncher.AppImage.part"
    try:
        say(out, step="download", done=0, total=0)
        download(partial, out, opener)
        with open(partial, "rb") as file:
            if not is_appimage(file.read(64)):
                raise ValueError("not-appimage")
        partial.chmod(0o755)
        os.replace(partial, appimage_path(env))
    except (urllib.error.URLError, OSError, TimeoutError) as error:
        partial.unlink(missing_ok=True)
        say(out, step="failed", reason="network" if isinstance(error, (urllib.error.URLError, TimeoutError)) else "disk")
        return 1
    except ValueError as error:
        partial.unlink(missing_ok=True)
        say(out, step="failed", reason=str(error))
        return 1
    say(out, step="menu")
    icon = extract_icon(appimage_path(env), folder)
    entry = desktop_path(env)
    entry.parent.mkdir(parents=True, exist_ok=True)
    temporary = entry.with_suffix(".tmp")
    temporary.write_text(desktop_entry(appimage_path(env), icon, has_fuse2()), encoding="utf-8")
    os.replace(temporary, entry)
    refresh_menu(env)
    register_scheme(env)
    say(out, step="done", path=str(appimage_path(env)))
    return 0


def remove(env, out) -> int:
    desktop_path(env).unlink(missing_ok=True)
    shutil.rmtree(install_dir(env), ignore_errors=True)
    refresh_menu(env)
    say(out, step="removed")
    return 0


def main(argv=None, env=None, out=None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    env = os.environ if env is None else env
    out = sys.stdout if out is None else out
    if argv == ["status"]:
        say(out, **status(env))
        return 0
    if argv == ["install"]:
        return install(env, out)
    if argv == ["remove"]:
        return remove(env, out)
    sys.stderr.write("Usage: pentad_epic.py status|install|remove\n")
    return 2


if __name__ == "__main__":
    sys.exit(main())
