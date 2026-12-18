#!/usr/bin/env python3
"""Pentad's channels: the installed package (stable) or a test build that follows a git branch (dev).

  pentad channel                 which channel runs and, for dev, which commit
  pentad channel dev [--manual]  build main for this user, switch to it, update it every 10 minutes
  pentad channel stable          switch back to the installed package; the dev build stays for a quick return
  pentad update                  on dev: fetch the branch, rebuild when it moved, restart the shell

The dev build lives in $XDG_DATA_HOME/pentad/channels/dev: `src` is this helper's own clone of the branch,
`prefix` is a user install (bin/pentad, share/pentad/quickshell) made with packaging/install.sh. Nothing
needs root. The choice is the file $XDG_STATE_HOME/pentad/channel; the installed launcher reads it and hands
every command (start, key bindings, IPC) to the dev launcher, so the session's config stays the same.
Settings are shared: both channels read ~/.config/pentad.

The shell is restarted through Hyprland (`hyprctl dispatch`), so it keeps the compositor's environment and
outlives the terminal or timer that asked for it. An automatic update never restarts the shell while a game
runs or while ~/.cache/pentad-focus exists; it tries again on the next run.

Environment: PENTAD_DEV_REPO (default the project's GitHub repository), PENTAD_DEV_BRANCH (default main),
PENTAD_LAUNCHER (the launcher that ran this helper, set by `pentad`).
"""

from __future__ import annotations

import argparse
import fcntl
import json
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

DEFAULT_REPO = "https://github.com/maxxxbond/pentad.git"
DEFAULT_BRANCH = "main"
CHANNELS = ("stable", "dev")
MARKER = ".pentad-channel.json"
TIMER_NAME = "pentad-dev-update"
TIMER_INTERVAL = "10min"
GIT_TIMEOUT = 300
BUILD_TIMEOUT = 1800
STOP_TIMEOUT = 5.0
NOTIFY_TIMEOUT = 10.0  # one notify-send attempt
NOTIFY_AFTER_RESTART = 30.0  # how long a restarted shell gets to take notifications again
NOTIFY_RETRY = 1.0
GAME_MARKERS = ("SteamLaunch", "gamescope")


class ChannelError(Exception):
    pass


def home() -> Path:
    return Path(os.environ.get("HOME") or Path.home())


def xdg(name: str, fallback: str) -> Path:
    value = os.environ.get(name)
    return Path(value) if value and os.path.isabs(value) else home() / fallback


def channel_file() -> Path:
    return xdg("XDG_STATE_HOME", ".local/state") / "pentad/channel"


def dev_dir() -> Path:
    return xdg("XDG_DATA_HOME", ".local/share") / "pentad/channels/dev"


def dev_prefix() -> Path:
    return dev_dir() / "prefix"


def dev_root() -> Path:
    return dev_prefix() / "share/pentad/quickshell"


def dev_launcher() -> Path:
    return dev_prefix() / "bin/pentad"


def log_file() -> Path:
    return xdg("XDG_STATE_HOME", ".local/state") / "pentad/channel-update.log"


def read_channel() -> str:
    try:
        value = channel_file().read_text(encoding="utf-8").strip()
    except OSError:
        return "stable"
    return value if value in CHANNELS else "stable"


def write_channel(value: str) -> None:
    path = channel_file()
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(path.name + ".new")
    temporary.write_text(value + "\n", encoding="utf-8")
    temporary.replace(path)


def stable_launcher() -> Path | None:
    """The installed launcher: the one that ran this helper unless that was the dev launcher itself."""
    candidates = [os.environ.get("PENTAD_LAUNCHER"), shutil.which("pentad"), "/usr/bin/pentad"]
    for candidate in candidates:
        if not candidate:
            continue
        path = Path(candidate).resolve()
        if path.is_file() and path != dev_launcher().resolve():
            return path
    return None


def stable_root() -> Path | None:
    launcher = stable_launcher()
    if launcher is None:
        return None
    root = launcher.parent.parent / "share/pentad/quickshell"
    return root if root.is_dir() else None


def installed_build() -> dict | None:
    try:
        marker = json.loads((dev_root() / MARKER).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    if isinstance(marker, dict) and isinstance(marker.get("commit"), str) and marker["commit"]:
        return marker
    return None


def run(argv: list[str], log, cwd: Path | None = None, timeout: int = GIT_TIMEOUT, env: dict | None = None) -> str:
    """Run a command, copy its output into the log, and raise with its last lines when it fails."""
    log.write(f"$ {shlex.join(argv)}\n")
    log.flush()
    try:
        done = subprocess.run(argv, cwd=cwd, capture_output=True, text=True, timeout=timeout, check=False,
                              env=env, stdin=subprocess.DEVNULL)
    except FileNotFoundError:
        raise ChannelError(f"{argv[0]} is not installed.") from None
    except subprocess.TimeoutExpired:
        raise ChannelError(f"{argv[0]} did not finish within {timeout} seconds.") from None
    log.write(done.stdout)
    log.write(done.stderr)
    log.flush()
    if done.returncode != 0:
        tail = "\n".join((done.stderr or done.stdout).strip().splitlines()[-8:])
        raise ChannelError(f"{shlex.join(argv[:3])} failed (exit {done.returncode}).\n{tail}")
    return done.stdout


def repo_settings() -> tuple[str, str]:
    return os.environ.get("PENTAD_DEV_REPO") or DEFAULT_REPO, os.environ.get("PENTAD_DEV_BRANCH") or DEFAULT_BRANCH


def fetch(log) -> tuple[str, str]:
    """Bring the helper's clone to the branch head; returns (commit, subject)."""
    repo, branch = repo_settings()
    source = dev_dir() / "src"
    if not (source / ".git").is_dir():
        if source.exists():
            shutil.rmtree(source)
        source.parent.mkdir(parents=True, exist_ok=True)
        run(["git", "clone", "--depth", "50", "--branch", branch, repo, str(source)], log)
    else:
        run(["git", "-C", str(source), "remote", "set-url", "origin", repo], log)
        run(["git", "-C", str(source), "fetch", "--depth", "50", "--force", "origin", branch], log)
        run(["git", "-C", str(source), "checkout", "--force", "--detach", "FETCH_HEAD"], log)
        run(["git", "-C", str(source), "clean", "-fdx"], log)
    commit = run(["git", "-C", str(source), "rev-parse", "HEAD"], log).strip()
    subject = run(["git", "-C", str(source), "log", "-1", "--format=%s"], log).strip()
    return commit, subject


def build(commit: str, subject: str, log) -> Path:
    """Build the runtime from the clone into a temporary directory under the channel folder."""
    source = dev_dir() / "src"
    if not shutil.which("node"):
        raise ChannelError("The dev channel builds Pentad from source and needs Node.js; install nodejs.")
    work = Path(tempfile.mkdtemp(prefix="build-", dir=dev_dir()))
    try:
        runtime = work / "runtime"
        run(["node", "scripts/build-quickshell.mjs", "--output", str(runtime)], log, cwd=source, timeout=BUILD_TIMEOUT)
        # pentad-find is optional: without cargo, Spotlight falls back to plocate or fd, as in any install.
        env = dict(os.environ, CARGO_TARGET_DIR=str(dev_dir() / "cargo-target"))
        run(["sh", "scripts/build-native.sh", str(runtime / "helpers")], log, cwd=source, timeout=BUILD_TIMEOUT, env=env)
        repo, branch = repo_settings()
        marker = {"channel": "dev", "repository": repo, "branch": branch, "commit": commit, "subject": subject,
                  "built": datetime.now(timezone.utc).isoformat(timespec="seconds")}
        (runtime / MARKER).write_text(json.dumps(marker, indent=2) + "\n", encoding="utf-8")
        return work
    except BaseException:
        shutil.rmtree(work, ignore_errors=True)
        raise


def qs_running(root: Path) -> bool:
    try:
        done = subprocess.run(["qs", "list", "--path", str(root), "--json"], capture_output=True, text=True,
                              timeout=10, check=False, stdin=subprocess.DEVNULL)
    except (FileNotFoundError, subprocess.TimeoutExpired):
        return False
    return '"id"' in done.stdout


def stop_shells(log) -> None:
    """Stop Pentad running from either channel, so the next start is the only shell."""
    for root in (stable_root(), dev_root()):
        if root is None or not root.is_dir() or not qs_running(root):
            continue
        log.write(f"stopping the shell in {root}\n")
        subprocess.run(["qs", "kill", "--path", str(root)], capture_output=True, timeout=10, check=False,
                       stdin=subprocess.DEVNULL)
        deadline = time.monotonic() + STOP_TIMEOUT
        while qs_running(root):
            if time.monotonic() > deadline:
                raise ChannelError(f"Pentad in {root} did not stop within {STOP_TIMEOUT:.0f} seconds.")
            time.sleep(0.1)


def hyprland_env() -> dict | None:
    """The environment hyprctl needs; outside the session (a timer) the newest running instance is used."""
    env = dict(os.environ)
    if env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return env
    runtime = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    sockets = sorted((path for path in Path(runtime, "hypr").glob("*/.socket.sock")),
                     key=lambda path: path.stat().st_mtime, reverse=True)
    if not sockets:
        return None
    env["HYPRLAND_INSTANCE_SIGNATURE"] = sockets[0].parent.name
    return env


def start_shell(log) -> bool:
    """Start `pentad start` through the compositor; Lua configs take a Lua dispatch, older ones `exec`."""
    launcher = stable_launcher() or dev_launcher()
    command = f"{launcher} start"
    env = hyprland_env()
    if env is None or not shutil.which("hyprctl") or "'" in command:
        return False
    for arguments in (["dispatch", f"hl.dsp.exec_cmd('{command}')"], ["dispatch", "exec", command]):
        done = subprocess.run(["hyprctl", *arguments], capture_output=True, text=True, timeout=10, check=False,
                              env=env, stdin=subprocess.DEVNULL)
        log.write(f"$ hyprctl {shlex.join(arguments)}\n{done.stdout}{done.stderr}")
        if done.returncode == 0 and done.stdout.strip().lower() == "ok":
            return True
    return False


def restart_shell(log, out) -> None:
    stop_shells(log)
    if start_shell(log):
        out("Pentad restarted.")
    else:
        out("Pentad is stopped; start it with: pentad start")


def install(work: Path, log) -> None:
    source = dev_dir() / "src"
    try:
        run(["sh", str(source / "packaging/install.sh"), "--prefix", str(dev_prefix()), "--runtime",
             str(work / "runtime")], log, cwd=source)
    finally:
        shutil.rmtree(work, ignore_errors=True)


def busy() -> str | None:
    """Why an automatic update must not restart the shell now, or None."""
    if (home() / ".cache/pentad-focus").exists():
        return "quiet mode is on"
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit():
            continue
        try:
            cmdline = (entry / "cmdline").read_bytes().replace(b"\0", b" ").decode(errors="replace")
        except OSError:
            continue
        if any(marker in cmdline for marker in GAME_MARKERS):
            return "a game is running"
    return None


def notify(summary: str, body: str, wait: float = 0.0) -> bool:
    """Show a desktop notification; never fails or blocks the caller for long.

    Pentad itself is the notification server, so right after a restart nobody may own the name yet and
    notify-send fails or hangs on D-Bus until the new shell answers. `wait` is how long to keep trying
    for the shell to come back; a notification that cannot be shown is dropped, the update stands.
    """
    if not shutil.which("notify-send"):
        return False
    deadline = time.monotonic() + max(wait, NOTIFY_TIMEOUT)
    while True:
        remaining = deadline - time.monotonic()
        try:
            done = subprocess.run(["notify-send", "--app-name=Pentad", summary, body], capture_output=True,
                                  timeout=max(remaining, 1.0), check=False, stdin=subprocess.DEVNULL)
        except (subprocess.TimeoutExpired, OSError):
            return False
        if done.returncode == 0:
            return True
        if time.monotonic() + NOTIFY_RETRY > deadline or wait <= 0:
            return False
        time.sleep(NOTIFY_RETRY)


def timer_paths() -> tuple[Path, Path]:
    units = xdg("XDG_CONFIG_HOME", ".config") / "systemd/user"
    return units / f"{TIMER_NAME}.service", units / f"{TIMER_NAME}.timer"


def systemctl(*arguments: str) -> bool:
    if not shutil.which("systemctl"):
        return False
    done = subprocess.run(["systemctl", "--user", *arguments], capture_output=True, timeout=30, check=False,
                          stdin=subprocess.DEVNULL)
    return done.returncode == 0


def enable_timer() -> bool:
    launcher = stable_launcher()
    if launcher is None:
        return False
    service, timer = timer_paths()
    service.parent.mkdir(parents=True, exist_ok=True)
    # The build needs the same node, git and cargo the person has in their shell.
    path = os.environ.get("PATH", "/usr/local/bin:/usr/bin")
    service.write_text("[Unit]\nDescription=Update Pentad's dev channel\n\n[Service]\nType=oneshot\n"
                       f"Environment={shlex.quote('PATH=' + path)}\n"
                       f"ExecStart={shlex.quote(str(launcher))} update --auto\n", encoding="utf-8")
    timer.write_text("[Unit]\nDescription=Update Pentad's dev channel\n\n[Timer]\nOnBootSec=2min\n"
                     f"OnUnitActiveSec={TIMER_INTERVAL}\n\n[Install]\nWantedBy=timers.target\n", encoding="utf-8")
    return systemctl("daemon-reload") and systemctl("enable", "--now", f"{TIMER_NAME}.timer")


def disable_timer() -> None:
    service, timer = timer_paths()
    if timer.exists():
        systemctl("disable", "--now", f"{TIMER_NAME}.timer")
    for path in (service, timer):
        path.unlink(missing_ok=True)
    systemctl("daemon-reload")


def locked(function):
    """One channel operation at a time: a timer run and a manual update must not build over each other."""
    def wrapper(*arguments, **keywords):
        path = xdg("XDG_STATE_HOME", ".local/state") / "pentad/channel.lock"
        path.parent.mkdir(parents=True, exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            try:
                fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise ChannelError("Another channel update is running; try again in a minute.") from None
            return function(*arguments, **keywords)
    return wrapper


def open_log():
    path = log_file()
    path.parent.mkdir(parents=True, exist_ok=True)
    handle = open(path, "w", encoding="utf-8")
    handle.write(f"# {datetime.now(timezone.utc).isoformat(timespec='seconds')}\n")
    return handle


def describe(build_info: dict | None) -> str:
    if not build_info:
        return "not built"
    return f"{build_info.get('commit', '?')[:9]} {build_info.get('subject', '')}".strip()


def status(out) -> int:
    channel = read_channel()
    out(f"Channel: {channel}")
    build_info = installed_build()
    if channel == "dev" or build_info:
        out(f"Dev build: {describe(build_info)}")
        if build_info:
            out(f"Built: {build_info.get('built', '?')} from {build_info.get('branch', '?')}")
        out(f"Automatic updates: {'on' if timer_paths()[1].exists() else 'off'}")
    return 0


@locked
def update(out, automatic: bool, force: bool = False) -> int:
    if read_channel() != "dev":
        if not automatic:
            out("The stable channel updates with the system package (pacman). Switch with: pentad channel dev")
        return 0
    if automatic and busy():
        return 0  # the next timer run tries again; nothing was fetched or stopped
    with open_log() as log:
        current = installed_build()
        commit, subject = fetch(log)
        if not force and current and current.get("commit") == commit and dev_launcher().exists():
            if not automatic:
                out(f"Dev is up to date: {describe(current)}")
            return 0
        out(f"Building {commit[:9]} {subject} ...")
        try:
            work = build(commit, subject, log)
        except ChannelError as error:
            # A broken commit is reported once, not on every timer run until the branch moves.
            failed = xdg("XDG_STATE_HOME", ".local/state") / "pentad/channel-failed"
            if automatic and (not failed.exists() or failed.read_text(encoding="utf-8").strip() != commit):
                failed.write_text(commit + "\n", encoding="utf-8")
                notify("Pentad dev update failed", f"{subject}: {str(error).splitlines()[0]}")
            raise
        if automatic and (reason := busy()):
            shutil.rmtree(work, ignore_errors=True)
            log.write(f"not restarting: {reason}\n")
            return 0
        stop_shells(log)
        install(work, log)
        started = start_shell(log)
    out(f"Dev updated to {commit[:9]} {subject}")
    if not started:
        out("Pentad is stopped; start it with: pentad start")
    # The shell was just restarted and is the notification server: give it time to come back.
    notify("Pentad dev updated", subject, wait=NOTIFY_AFTER_RESTART if started else 0.0)
    return 0


@locked
def switch(target: str, out, automatic_updates: bool) -> int:
    with open_log() as log:
        if target == "dev":
            commit, subject = fetch(log)
            current = installed_build()
            if not current or current.get("commit") != commit or not dev_launcher().exists():
                out(f"Building {commit[:9]} {subject} (the first build takes a minute) ...")
                work = build(commit, subject, log)
                stop_shells(log)
                install(work, log)
            write_channel("dev")
            if automatic_updates:
                if enable_timer():
                    out(f"Automatic updates: on (every {TIMER_INTERVAL.removesuffix('min')} minutes)")
                else:
                    out("Automatic updates could not be turned on (systemd user timer); update with: pentad update")
            else:
                disable_timer()
            out(f"Switched to dev: {commit[:9]} {subject}")
        else:
            if stable_root() is None:
                raise ChannelError("No installed Pentad package was found to switch back to.")
            write_channel("stable")
            disable_timer()
            out("Switched to stable (the installed package).")
        restart_shell(log, out)
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="pentad channel", description=__doc__.splitlines()[0])
    parser.add_argument("command", nargs="?", choices=("status", "stable", "dev", "update"), default="status")
    parser.add_argument("--manual", action="store_true", help="dev without the automatic update timer")
    parser.add_argument("--auto", action="store_true", help="a timer run: quiet, skips while a game runs")
    parser.add_argument("--force", action="store_true", help="rebuild even when the branch did not move")
    options = parser.parse_args(argv)

    def out(line: str) -> None:
        if not options.auto:
            print(line, flush=True)

    try:
        if options.command == "status":
            return status(out)
        if options.command == "update":
            return update(out, options.auto, options.force)
        return switch(options.command, out, not options.manual)
    except ChannelError as error:
        print(f"{error}\nDetails: {log_file()}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
