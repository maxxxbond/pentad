#!/usr/bin/env python3
"""Game stores Pentad can install for the person: Steam, Heroic (Epic, GOG and Amazon) and Lutris, or all
a PC needs for games at once.

  pentad_stores.py status        {"stores": [{"id", "installed": bool, "way": "pacman"|"aur"|"flatpak"|""}],
                                  "set": {"installed": bool, "missing": [package], "cachyos": bool} | null}
  pentad_stores.py install <id>  opens a terminal that installs the store and waits until it closes;
                                 prints {"ok": bool, "reason"?: "unknown-store"|"no-way"|"no-terminal",
                                 "installed": bool}

Installing needs the person's password for pacman, so it always runs in a terminal they can see and
confirm. `install set` is everything for games in one go: CachyOS's own two gaming packages where its
repository is set up (the same ones CachyOS Hello installs), otherwise the stores, Gamescope, MangoHud,
GameMode, umu and the 32-bit graphics driver from Arch's repositories. `set` is null where neither can be
installed (no pacman, or multilib off). Flatpak installs go to the person's own Flatpak (--user) and need no password. Epic's own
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
from pentad_play import gpu_vendor  # noqa: E402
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


CACHYOS_SET = ("cachyos-gaming-meta", "cachyos-gaming-applications")
ARCH_SET = ("steam", "lutris", "gamescope", "mangohud", "lib32-mangohud", "umu-launcher")
# Epic's own launcher is an AppImage that expects this library from the system and closes without it.
# Arch once shipped it inside gcc-libs, so where no repository has the package nothing is missing.
LAUNCHER_NEEDS = ("libatomic",)
# GameMode and ananicy-cpp both set priorities and work against each other, so only one is installed.
GAMEMODE = ("gamemode", "lib32-gamemode")
# Steam asks which 32-bit Vulkan driver to use and its first answer fits one maker only. NVIDIA's has to
# match the installed driver branch, so that one is left to pacman's question.
VULKAN = {"amd": ("vulkan-radeon", "lib32-vulkan-radeon"), "intel": ("vulkan-intel", "lib32-vulkan-intel")}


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


def pacman_lines(env, *arguments) -> list[str]:
    """What pacman prints for a question that changes nothing; [] when it cannot be asked."""
    try:
        answer = subprocess.run(["pacman", *arguments], env=dict(env, LC_ALL="C"), stdin=subprocess.DEVNULL,
                                capture_output=True, text=True, timeout=20, check=False)
    except (OSError, subprocess.SubprocessError):
        return []
    return answer.stdout.splitlines()


def gaming_set(env, vendor: str | None = None) -> dict | None:
    """Everything for games: what is missing of it, or None where pacman cannot install it."""
    if not which("pacman", env) or not repo_enabled("multilib", env):
        return None
    cachyos = repo_enabled("cachyos", env)
    if cachyos:
        wanted = CACHYOS_SET
    else:
        gamemode = () if which("ananicy-cpp", env) else GAMEMODE
        wanted = ARCH_SET + gamemode + VULKAN.get(gpu_vendor() if vendor is None else vendor, ())
    wanted += LAUNCHER_NEEDS
    missing = [name for name in pacman_lines(env, "-T", *wanted) if name in wanted]
    if missing:
        # One name the repositories do not have would stop the whole install, so it is left out.
        offered = {line.split(":", 1)[1].strip() for line in pacman_lines(env, "-Si", *missing)
                   if re.match(r"Name\s*:", line)}
        needed = [name for name in missing if name not in LAUNCHER_NEEDS]
        missing = [name for name in missing if name in offered]
        if needed and not missing:
            return None
    return {"installed": not missing, "missing": missing, "cachyos": cachyos}


def status(env) -> dict:
    return {"stores": [{"id": key, "installed": installed(store, env), "way": way(store, env)}
                       for key, store in STORES.items()],
            "set": gaming_set(env)}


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


def run_in_terminal(inner: list[str], env, runner=None) -> str:
    """Runs a command in a terminal the person sees and waits for it; the reason it could not, or ''."""
    # Keep the window open afterwards so the result stays readable.
    script = '"$@"; status=$?; echo; read -r -p "Press Enter to close" _; exit $status'
    command = terminal_command(env, ["sh", "-c", script, "pentad-store", *inner])
    if not command:
        return "no-terminal"
    run = runner or (lambda argv: subprocess.run(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                                  stderr=subprocess.DEVNULL, check=False).returncode)
    try:
        run(command)
    except OSError:
        return "no-terminal"
    return ""


def install_set(env, runner=None) -> dict:
    found = gaming_set(env)
    if found is None or found["installed"]:
        return {"ok": found is not None, "installed": found is not None, **({} if found else {"reason": "no-way"})}
    sudo = [] if os.geteuid() == 0 else ["sudo"]
    # -Syu: on Arch new packages go in together with the updates, never on top of an older system.
    reason = run_in_terminal([*sudo, "pacman", "-Syu", "--needed", *found["missing"]], env, runner)
    if reason:
        return {"ok": False, "reason": reason, "installed": False}
    after = gaming_set(env)
    return {"ok": True, "installed": after is not None and after["installed"]}


def install(key: str, env, runner=None) -> dict:
    if key == "set":
        return install_set(env, runner)
    store = STORES.get(key)
    if store is None:
        return {"ok": False, "reason": "unknown-store", "installed": False}
    how = way(store, env)
    if not how:
        return {"ok": False, "reason": "no-way", "installed": installed(store, env)}
    inner = install_command(store, how, root=os.geteuid() == 0)
    reason = run_in_terminal(inner, env, runner)
    if reason:
        return {"ok": False, "reason": reason, "installed": installed(store, env)}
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
        sys.stderr.write("Usage: pentad_stores.py status|install <steam|heroic|lutris|set>\n")
        return 2
    out.write(json.dumps(reply) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
