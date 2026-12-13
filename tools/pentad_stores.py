#!/usr/bin/env python3
"""Game stores Pentad can install for the person: Steam, Heroic (Epic, GOG and Amazon) and Lutris.

  pentad_stores.py status        {"stores": [{"id", "installed": bool, "way": "pacman"|"aur"|"flatpak"|""}]}
  pentad_stores.py install <id>  opens a terminal that installs the store and waits until it closes;
                                 prints {"ok": bool, "reason"?: "unknown-store"|"no-way"|"no-terminal",
                                 "installed": bool}

Installing needs the person's password for pacman, so it always runs in a terminal they can see and
confirm; Flatpak installs go to the person's own Flatpak (--user) and need no password. Epic's own
launcher has its own helper (pentad_epic.py).
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pentad_updates import TERMINALS, aur_helper  # noqa: E402

FLATHUB = "https://dl.flathub.org/repo/flathub.flatpakrepo"

# id: (commands that mean it is installed, pacman package and its repository, AUR package, Flatpak id)
STORES = {
    "steam": {"commands": ["steam"], "pacman": "steam", "repo": "multilib", "aur": "",
              "flatpak": "com.valvesoftware.Steam"},
    "heroic": {"commands": ["heroic"], "pacman": "", "repo": "", "aur": "heroic-games-launcher-bin",
               "flatpak": "com.heroicgameslauncher.hgl"},
    "lutris": {"commands": ["lutris"], "pacman": "lutris", "repo": "extra", "aur": "",
               "flatpak": "net.lutris.Lutris"},
}


def which(name: str, env) -> str | None:
    return shutil.which(name, path=env.get("PATH", os.defpath))


def flatpak_dirs(env) -> list[Path]:
    data = Path(env.get("XDG_DATA_HOME") or Path(env.get("HOME", "~")).expanduser() / ".local/share")
    return [data / "flatpak/app", Path(env.get("PENTAD_SYSTEM_FLATPAK", "/var/lib/flatpak")) / "app"]


def has_flatpak_app(app: str, env) -> bool:
    return any((folder / app).is_dir() for folder in flatpak_dirs(env))


def repo_enabled(repo: str, env) -> bool:
    """`extra` is always there on Arch; `multilib` only when pacman.conf has it switched on."""
    if repo == "extra":
        return True
    try:
        text = Path(env.get("PENTAD_PACMAN_CONF", "/etc/pacman.conf")).read_text(errors="replace")
    except OSError:
        return False
    return re.search(r"^\s*\[" + re.escape(repo) + r"\]\s*$", text, re.M) is not None


def installed(store: dict, env) -> bool:
    return any(which(name, env) for name in store["commands"]) or has_flatpak_app(store["flatpak"], env)


def way(store: dict, env) -> str:
    """How this PC would install the store, best first."""
    if which("pacman", env):
        if store["pacman"] and repo_enabled(store["repo"], env):
            return "pacman"
        if store["aur"] and aur_helper():
            return "aur"
    if which("flatpak", env):
        return "flatpak"
    return ""


def status(env) -> dict:
    return {"stores": [{"id": key, "installed": installed(store, env), "way": way(store, env)}
                       for key, store in STORES.items()]}


def install_command(store: dict, how: str, root: bool = False) -> list[str]:
    sudo = [] if root else ["sudo"]
    if how == "pacman":
        return [*sudo, "pacman", "-S", "--needed", store["pacman"]]
    if how == "aur":
        return [aur_helper(), "-S", "--needed", store["aur"]]
    # Flathub may not be set up for the person's own Flatpak yet; add it first, then install.
    script = ('flatpak remote-add --user --if-not-exists flathub "$1" && '
              'flatpak install --user -y flathub "$2"')
    return ["sh", "-c", script, "pentad-flatpak", FLATHUB, store["flatpak"]]


def terminal_command(env, inner: list[str]) -> list[str]:
    preferred = env.get("TERMINAL", "")
    if preferred:
        name = preferred.split()[0]
        if which(name, env):
            known = dict(TERMINALS).get(os.path.basename(name))
            return [name, *(known if known is not None else ["-e"]), *inner]
    for name, prefix in TERMINALS:
        if which(name, env):
            return [name, *prefix, *inner]
    return []


def install(key: str, env, runner=None) -> dict:
    store = STORES.get(key)
    if store is None:
        return {"ok": False, "reason": "unknown-store", "installed": False}
    how = way(store, env)
    if not how:
        return {"ok": False, "reason": "no-way", "installed": installed(store, env)}
    inner = install_command(store, how, root=os.geteuid() == 0)
    # Keep the window open afterwards so the result stays readable.
    script = '"$@"; status=$?; echo; read -r -p "Press Enter to close" _; exit $status'
    command = terminal_command(env, ["sh", "-c", script, "pentad-store", *inner])
    if not command:
        return {"ok": False, "reason": "no-terminal", "installed": installed(store, env)}
    run = runner or (lambda argv: subprocess.run(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                                  stderr=subprocess.DEVNULL, check=False).returncode)
    try:
        run(command)
    except OSError:
        return {"ok": False, "reason": "no-terminal", "installed": installed(store, env)}
    return {"ok": True, "installed": installed(store, env)}


def main(argv=None, env=None, out=None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    env = os.environ if env is None else env
    out = out or sys.stdout
    if argv == ["status"]:
        reply = status(env)
    elif len(argv) == 2 and argv[0] == "install":
        reply = install(argv[1], env)
    else:
        sys.stderr.write("Usage: pentad_stores.py status|install <steam|heroic|lutris>\n")
        return 2
    out.write(json.dumps(reply) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
