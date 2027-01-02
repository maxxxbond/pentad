#!/usr/bin/env python3
"""Report which programs and modules Pentad finds, without changing anything."""

from __future__ import annotations

import argparse
import glob
import importlib.util
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parent))  # the lexer ships next to this file; appended so stdlib wins
import pentad_anticheat as anticheat  # noqa: E402
import pentad_emoji as emoji  # noqa: E402
import pentad_epic as epic  # noqa: E402
import pentad_firewall as firewall  # noqa: E402
import pentad_lua as lua  # noqa: E402
import pentad_sound as sound  # noqa: E402
from pentad_i18n import Text  # noqa: E402

MINIMUM_QUICKSHELL = (0, 3, 2)
GEIST_URL = "https://github.com/vercel/geist-font"

@dataclass(frozen=True)
class Need:
    kind: str  # program, python, font or ladspa
    name: str
    arch: str = ""

def program(name: str, arch: str = "") -> Need:
    return Need("program", name, arch if arch else name)

def python_module(name: str, arch: str) -> Need:
    return Need("python", name, arch)

def font(name: str, arch: str = "") -> Need:
    return Need("font", name, arch)

def ladspa(name: str, arch: str) -> Need:
    return Need("ladspa", name, arch)

@dataclass(frozen=True)
class Feature:
    label: str
    needs: tuple[Need, ...]
    any_of: bool = False

# Arch package names come from the official repositories; programs without one show only their name.
FEATURES = (
    Feature("Screenshots",
            (program("grim"), program("wl-copy", "wl-clipboard"), python_module("cairo", "python-cairo"))),
    Feature("Screen recording", (program("wf-recorder"),)),
    Feature("Recording audio sources", (program("pactl", "libpulse"),)),
    Feature("Mixed recording audio", (program("ffmpeg"),)),
    Feature("Instant replay", (program("gpu-screen-recorder"),)),
    Feature("Clip editor and previews", (program("ffmpeg"), program("ffprobe", "ffmpeg"))),
    Feature("Clipboard history", (program("cliphist"), program("wl-copy", "wl-clipboard"), program("wl-paste", "wl-clipboard"))),
    Feature("Opening apps and links",
            (program("gtk-launch", "gtk3"), program("xdg-open", "xdg-utils"))),
    Feature("Emoji", (font("Noto Color Emoji", "noto-fonts-emoji"),)),
    Feature("Terminal look",
            (program("kitty"), program("fish"), program("starship"), program("eza"))),
    Feature("Volume", (program("wpctl", "wireplumber"),)),
    Feature("Switching audio output", (program("pactl", "libpulse"),)),
    Feature("Audio visualizer", (program("cava"),)),
    Feature("Equalizer and sound filters", (program("pipewire"), program("pw-cli", "pipewire"))),
    Feature("Noise suppression", (ladspa("librnnoise_ladspa", "noise-suppression-for-voice"),)),
    Feature("Noise gate, compressor and limiter", (ladspa("sc4_1882", "swh-plugins"),
                                                   ladspa("sc4m_1916", "swh-plugins"),
                                                   ladspa("gate_1410", "swh-plugins"))),
    Feature("Automatic loudness and de-esser", (ladspa("lsp-plugins-ladspa", "lsp-plugins-ladspa"),)),
    Feature("DeepFilterNet noise suppression", (ladspa("libdeep_filter_ladspa", "deepfilternet-ladspa"),)),
    Feature("Network and VPN", (program("nmcli", "networkmanager"),)),
    Feature("Mobile modem", (program("mmcli", "modemmanager"),)),
    Feature("Bluetooth", (program("bluetoothctl", "bluez-utils"),)),
    Feature("Tailscale", (program("tailscale"),)),
    Feature("Isolated Tailscale app routes",
            (program("tailscale"), program("ip", "iproute2"), program("nft", "nftables"), program("sudo"))),
    # The shell talks to the daemon over D-Bus; powerprofilesctl only shows that the daemon is installed.
    Feature("Power profiles",
            (program("powerprofilesctl", "power-profiles-daemon"), program("busctl", "systemd"))),
    Feature("Brightness", (program("brightnessctl"), program("ddcutil")), any_of=True),
    Feature("Night light", (program("hyprsunset"),)),
    Feature("Color picker", (program("hyprpicker"),)),
    Feature("Keep awake", (program("systemd-inhibit", "systemd"),)),
    Feature("Date and time", (program("timedatectl", "systemd"),)),
    Feature("Default apps", (program("xdg-mime", "xdg-utils"),)),
    Feature("Session: shut down, restart, log out",
            (program("busctl", "systemd"), program("loginctl", "systemd"))),
    # hypridle turns Super+L, idle and sleep into `pentad lock`; hyprlock takes over if that fails.
    Feature("Lock screen", (program("hypridle"),)),
    Feature("Fallback lock screen", (program("hyprlock"),)),
    Feature("Lyrics, weather and album art", (program("curl"),)),
    Feature("Notices from tools", (program("notify-send", "libnotify"),)),
    Feature("File picker",
            (python_module("gi", "python-gobject"), program("zenity")), any_of=True),
    Feature("Stash previews", (python_module("gi", "python-gobject"),)),
    Feature("Stash clipboard", (program("wl-copy", "wl-clipboard"), program("wl-paste", "wl-clipboard"))),
    Feature("Shared file tools (Python host)", (Need("python", "pentad_tools.host"),)),
    Feature("Image tools and wallpaper colors", (program("magick", "imagemagick"),)),
    Feature("Audio and video tools", (program("ffmpeg"),)),
    # Not in the Arch repositories: both install with pipx (pipx install whisper-ctranslate2 auto-editor).
    Feature("Subtitles", (Need("program", "whisper-ctranslate2"), program("ffmpeg"))),
    Feature("Trim silence", (Need("program", "whisper-ctranslate2"), Need("program", "auto-editor"), program("ffmpeg"))),
    Feature("PDF tools",
            (program("qpdf"), program("gs", "ghostscript"), program("pdftoppm", "poppler"),
             program("pdftotext", "poppler"))),
    Feature("Archives", (program("7z", "7zip"), program("zstd"))),
    # tesseract alone makes pacman ask which of 128 language packs to install, with Afrikaans first.
    Feature("Text recognition", (program("tesseract", "tesseract tesseract-data-eng"),)),
    Feature("Read QR codes", (Need("program", "pentad-tools"), program("zbarimg", "zbar"))),
    Feature("Phone link QR code", (program("qrencode"),)),
    # The standalone owner is not yet a published Arch package. Do not offer
    # a pacman install until a reviewed, compatible artifact is available.
    Feature("Styled QR code", (Need("program", "pentad-tools"), program("qrencode"))),
    Feature("Translation", (program("trans", "translate-shell"), program("jq")), any_of=True),
    Feature("YAML widget", (program("yq", "go-yq"),)),
    Feature("Model provider keys in the keyring",
            (program("secret-tool", "libsecret"),)),
    Feature("LocalSend", (Need("program", "localsend"),)),
    Feature("Phone link", (program("kdeconnect-cli", "kdeconnect"), program("busctl", "systemd"))),
    Feature("Firewall settings", (program("firewall-cmd", "firewalld"),)),
    Feature("Update checks", (program("checkupdates", "pacman-contrib"),)),
    Feature("Battery and charge limit", (program("upower"), program("busctl", "systemd"))),
)

NOTIFICATIONS_NAME = "org.freedesktop.Notifications"
# Hyprland layer levels: 0 is background, 1 to 3 are bottom, top and overlay.
LAYER_ROLES = {"0": "wallpaper", "1": "panels", "2": "panels", "3": "panels"}
ROLE_NAMES = {"notifications": "notifications", "wallpaper": "wallpaper", "panels": "panels and overlays"}
SHELL_FAMILY = {"qs", "quickshell"}
QUICKSHELL_SHORTCUT = re.compile(r"\bglobal\b.*\bquickshell:")  # hl.dsp.global("quickshell:x") or `global, quickshell:x`
PENTAD_SHORTCUT = re.compile(r"\bglobal\b.*\bpentad:")
PENTAD_START = re.compile(r"(?:^|[\s\"'(=/])pentad\s+start\b")
CONFIG_FILE_LIMIT = 256 * 1024
START_LINE_LIMIT = 5
# A program hosted by one of these is known by its script, never by the interpreter.
INTERPRETER = re.compile(r"python(?:3(?:\.\d+)?)?|node|nodejs|bun|deno|gjs|sh|bash|dash|zsh|fish|lua(?:jit|5\.\d)?|perl|ruby|php")
SHELL_INTERPRETER = re.compile(r"sh|bash|dash|zsh|fish")
# Names that say nothing about which shell this is: a config called `shell`, a script called `main`.
GENERIC_NAMES = frozenset({"shell", "quickshell", "config", "qs", "main", "init", "index", "app", "run", "start", "default",
                           "__main__", "cli", "entry", "bundle"})
# Folders that lay a project out rather than name it; the project's own folder sits above them.
LAYOUT_FOLDERS = frozenset({"src", "dist", "lib", "lib64", "libexec", "bin", "sbin", "share", "usr", "opt", "build", "out",
                            "local", "scripts", "js", "node_modules", "resources", "home", "tmp", ".local", ".config"})
LAUNCH_WINDOW_SECONDS = 10  # a holder started later than this after its launcher was relaunched by something else
# A Lua string variable: `local name = "value"` or `name = 'value'`.
LUA_STRING_VARIABLE = re.compile(r"""^\s*(?:local\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(["'])(.*?)\2""")
# The key of `hl.bind(mainMod .. " + L", …)` when it is made of plain strings and string variables only.
LUA_BIND_KEY = re.compile(r"""^\s*hl\.bind\(\s*((?:[A-Za-z_]\w*|"[^"\\]*"|'[^'\\]*')(?:\s*\.\.\s*(?:[A-Za-z_]\w*|"[^"\\]*"|'[^'\\]*'))*)\s*[,)]""")
LUA_KEY_PART = re.compile(r"""([A-Za-z_]\w*)|"([^"\\]*)"|'([^'\\]*)'""")
HYPRLAND_VARIABLE = re.compile(r"^\s*\$([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$")
# Launchers that pass through to the real program; their names must not become words to search for.
WRAPPERS = frozenset({"uwsm", "app2unit", "systemd-run", "dbus-launch", "dbus-run-session", "env", "nohup", "setsid", "timeout",
                      "nice", "exec", "systemd-cat"})
# The parent chain stops here: the compositor, the session or a login manager started the process, not a launcher of its own.
SESSION_PROGRAMS = frozenset({"Hyprland", "hyprland", "systemd", "init", "start-hyprland", "login", "greetd", "sddm",
                              "sddm-helper", "gdm", "lightdm", "ly", "lemurs"})
ASSIGNMENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*=")
# Two commands joined; a lone trailing & only backgrounds the one command.
COMPOUND_COMMAND = re.compile(r"&&|\|\||[;|]|&(?!\s*$)")
VARIABLE = re.compile(r"\$(?:\{([A-Za-z_][A-Za-z0-9_]*)\}|([A-Za-z_][A-Za-z0-9_]*))")
KNOWN_NOTIFIERS = frozenset({"mako", "dunst", "swaync", "fnott", "wired", "xfce4-notifyd", "notification-daemon", "deadd-notification-center"})
MAX_ANCESTORS = 32

def which(name: str, env) -> str | None:
    return shutil.which(name, path=env.get("PATH", os.defpath))

def run(command: list[str], env) -> str | None:
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=5, env=dict(env))
    except (OSError, subprocess.SubprocessError):
        return None
    return result.stdout + result.stderr if result.returncode == 0 else None

def quickshell_version(qs: str, env) -> tuple[int, int, int] | None:
    executable = which(qs, env)
    output = run([executable, "--version"], env) if executable else None
    match = re.search(r"(\d+)\.(\d+)\.(\d+)", output or "")
    return tuple(int(part) for part in match.groups()) if match else None

def quickshell_qt_mismatch(qs: str, env) -> tuple[str, str] | None:
    """(built for, installed) when Quickshell was built for another Qt release than the installed one.

    Quickshell uses private Qt APIs and crashes under a Qt release it was not built for; 0.3.2 and newer
    compare the two with --private-check-compat. Older versions reject the flag, which counts as no answer.
    """
    executable = which(qs, env)
    if not executable:
        return None
    try:
        result = subprocess.run([executable, "--private-check-compat"], capture_output=True, text=True,
                                timeout=5, env=dict(env))
    except (OSError, subprocess.SubprocessError):
        return None
    if result.returncode == 0:
        return None
    match = re.search(r"built against Qt (\S+) but the system has updated to Qt (\S+)", result.stdout + result.stderr)
    return (match.group(1), match.group(2)) if match else None

def qt_directories(env, system_root: Path) -> tuple[list[Path], list[Path]]:
    """Return candidate Qt 6 QML and plugin directories, most specific first."""
    qml, plugins = [], []
    for tool, flag in (("qtpaths6", "--query"), ("qtpaths", "--query"), ("qmake6", "-query")):
        executable = which(tool, env)
        if not executable:
            continue
        for key, target in (("QT_INSTALL_QML", qml), ("QT_INSTALL_PLUGINS", plugins)):
            value = (run([executable, flag, key], env) or "").strip()
            if value:
                target.append(Path(value))
    for key in ("QML_IMPORT_PATH", "QML2_IMPORT_PATH"):
        qml.extend(Path(part) for part in env.get(key, "").split(":") if part)
    for pattern in ("usr/lib/qt6", "usr/lib64/qt6", "usr/lib/*/qt6"):
        for base in sorted(glob.glob(str(system_root / pattern))):
            qml.append(Path(base) / "qml")
            plugins.append(Path(base) / "plugins")
    return [path for path in qml if (path / "QtQuick/qmldir").is_file()], [path for path in plugins if path.is_dir()]

def font_families(env) -> set[str] | None:
    executable = which("fc-list", env)
    output = run([executable, ":", "family"], env) if executable else None
    if output is None:
        return None
    return {family.strip().lower() for line in output.splitlines() for family in line.split(",") if family.strip()}

def has(need: Need, env, families: set[str] | None) -> bool | None:
    if need.kind == "program":
        return which(need.name, env) is not None
    if need.kind == "python":
        try:
            return importlib.util.find_spec(need.name) is not None
        except (ImportError, AttributeError, ValueError):
            return False
    if need.kind == "ladspa":
        return any((Path(folder) / f"{need.name}.so").is_file() for folder in sound.ladspa_dirs(env))
    if families is None:
        return None
    return need.name.lower() in families

def notification_owners(env) -> list[int] | None:
    """Return the pids owning the notification name on the session bus, or None when it cannot be checked."""
    busctl = which("busctl", env)
    if not busctl:
        return None
    call = [busctl, "--user", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus"]
    owned = run(call + ["NameHasOwner", "s", NOTIFICATIONS_NAME], env)
    answer = re.fullmatch(r"b (true|false)", (owned or "").strip())
    if not answer:
        return None
    if answer.group(1) == "false":
        return []
    owner = run(call + ["GetConnectionUnixProcessID", "s", NOTIFICATIONS_NAME], env)
    pid = re.fullmatch(r"u (\d+)", (owner or "").strip())
    return [int(pid.group(1))] if pid else None

def layer_holders(env) -> dict[int, set[str]] | None:
    """Return the roles (wallpaper, panels) each pid draws on Hyprland layers, or None when it cannot be checked."""
    hyprctl = which("hyprctl", env)
    output = run([hyprctl, "-j", "layers"], env) if hyprctl else None
    holders: dict[int, set[str]] = {}
    try:
        for monitor in json.loads(output or "").values():
            for level, layers in monitor["levels"].items():
                for layer in layers:
                    pid = layer["pid"]
                    if level in LAYER_ROLES and isinstance(pid, int) and pid > 0:
                        holders.setdefault(pid, set()).add(LAYER_ROLES[level])
    except (ValueError, KeyError, TypeError, AttributeError):
        return None
    return holders

def read_proc(pid: int, name: str, system_root: Path) -> str:
    try:
        return (system_root / f"proc/{pid}/{name}").read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""

def command_line(pid: int, system_root: Path) -> list[str]:
    return [argument for argument in read_proc(pid, "cmdline", system_root).split("\0") if argument]

def proc_stat(pid: int, system_root: Path) -> list[str]:
    """The fields of /proc/<pid>/stat after the command name, so index 1 is the parent, 4 the tty, 19 the start time."""
    text = read_proc(pid, "stat", system_root)
    close = text.rfind(")")  # the name is in parentheses and may itself hold spaces or parentheses
    return text[close + 1:].split() if close >= 0 else []

def parent_pid(pid: int, system_root: Path) -> int | None:
    fields = proc_stat(pid, system_root)
    return int(fields[1]) if len(fields) > 1 and fields[1].isdigit() else None

def has_tty(pid: int, system_root: Path) -> bool:
    fields = proc_stat(pid, system_root)
    return len(fields) > 4 and fields[4] != "0"

def start_time(pid: int, system_root: Path) -> str:
    """The process start time in clock ticks; with the command line it tells a reused pid from the same process."""
    fields = proc_stat(pid, system_root)
    return fields[19] if len(fields) > 19 else ""

def nix_unwrapped(name: str) -> str:
    """Nix wraps programs as .name-wrapped, and comm cuts that to 15 characters (.quickshell-wra)."""
    match = re.fullmatch(r"\.(.+?)-wra(?:p|pp|ppe|pped)?", name)
    return match.group(1) if match else name

def program_words_of(command: str) -> list[str]:
    """The words of a shell command from its program on, past a leading [rules] block, `uwsm app --` and `env VAR=value`."""
    command = command.strip()
    if command.startswith("["):
        close = command.find("]")
        command = command[close + 1:] if close >= 0 else ""
    words = command.split()
    if words and words[0] == "uwsm" and "--" in words:
        words = words[words.index("--") + 1:]
    while words and (words[0] == "env" or ASSIGNMENT.match(words[0])):
        words = words[1:]
    return words

def first_program(command: str) -> str:
    """The program a shell command runs, past a leading [rules] block, `uwsm app --` and `env VAR=value`."""
    words = program_words_of(command)
    return Path(words[0]).name if words else ""

def script_words_for(path: str) -> set[str]:
    """The names a script is known by: its stem, or for a stem that says nothing (main.js) `<folder>/<file>` plus the
    nearest folder above it that names the project (/usr/share/hyprpanel/main.js is `hyprpanel`)."""
    script = Path(path)
    if script.stem not in GENERIC_NAMES or not script.parent.name:
        return {script.stem}
    words = {f"{script.parent.name}/{script.name}"}
    for folder in script.parents:
        if folder.name and folder.name not in LAYOUT_FOLDERS and folder.name not in GENERIC_NAMES:
            words.add(folder.name)
            break
    return words

def script_words(program: str, arguments: list[str]) -> set[str]:
    """What an interpreter runs: the script's name, or for `sh -c` the command's first program; empty when interactive."""
    rest = arguments[1:]
    for index, argument in enumerate(rest):
        if argument == "-c" and SHELL_INTERPRETER.fullmatch(program):
            command = rest[index + 1] if index + 1 < len(rest) else ""
            if COMPOUND_COMMAND.search(command):
                return set()  # `sleep 2; waybar`: the first program is not the one that matters
            command = first_program(command)
            return set() if not command or INTERPRETER.fullmatch(command) else {command}
        if argument in ("-c", "-e") or argument.startswith("--"):
            return set()  # inline code, or an option whose value cannot be told from a script
        if argument.startswith("-"):
            continue
        return script_words_for(argument)
    return set()

def quickshell_words(arguments: list[str]) -> set[str]:
    """The config name of a Quickshell instance (`-c NAME`), or the folder or file name behind `-p PATH`."""
    names = set()
    for index, argument in enumerate(arguments):
        value = None
        if argument in ("-c", "--config", "-p", "--path") and index + 1 < len(arguments):
            value = arguments[index + 1]
        elif argument.startswith(("--config=", "--path=")):
            value = argument.split("=", 1)[1]
        if value is None:
            continue
        name = Path(value).name if argument[:2] in ("-p", "--") and "/" in value else value
        if name.endswith(".qml"):
            name = name[:-4]
        if name in GENERIC_NAMES and "/" in value:
            name = Path(value).parent.name
        names.add(name)
        if name.endswith("-shell"):  # noctalia-shell is started as `noctalia`
            names.add(name[:-len("-shell")])
    return names - GENERIC_NAMES - {""}

def program_words(arguments: list[str], comm: str) -> set[str]:
    """The words one process is known by: its program, its script under an interpreter, its Quickshell config."""
    program = nix_unwrapped(Path(arguments[0]).name if arguments else comm.strip())
    if INTERPRETER.fullmatch(program):
        return script_words(program, arguments)
    words = {program, nix_unwrapped(comm.strip())} - {""}
    if words & SHELL_FAMILY:
        words |= SHELL_FAMILY | quickshell_words(arguments)
    return words - WRAPPERS

@dataclass(frozen=True)
class Process:
    """A process as the survey saw it; the start time and command line tell it from a reused pid later."""
    pid: int
    start_time: str
    arguments: tuple[str, ...]
    comm: str = ""

def process_environment(pid: int, system_root: Path) -> dict[str, str]:
    variables = {}
    for item in read_proc(pid, "environ", system_root).split("\0"):
        if "=" in item:
            name, value = item.split("=", 1)
            variables.setdefault(name, value)
    return variables

def children_of(pid: int, system_root: Path) -> set[int] | None:
    """The pids of the process's children from /proc/<pid>/task/*/children, or None when the kernel does not say."""
    tasks = system_root / f"proc/{pid}/task"
    try:
        files = list(tasks.iterdir())
    except OSError:
        return None
    children: set[int] = set()
    found = False
    for task in files:
        try:
            text = (task / "children").read_text(encoding="utf-8")
        except OSError:
            continue
        found = True
        children.update(int(word) for word in text.split() if word.isdigit())
    return children if found else None

def clock_ticks() -> int:
    try:
        return os.sysconf("SC_CLK_TCK") or 100
    except (ValueError, OSError, AttributeError):
        return 100

def launcher_chain(pid: int, system_root: Path) -> tuple[list[Process], bool]:
    """The processes between the holder and the compositor, nearest first, and whether they count as its launchers.

    A shell such as DankMaterialShell is started as `dms run`, which then runs Quickshell; the config
    names the launcher, so the launcher has to count. It counts only when Hyprland's own exec is at the
    top of the chain, every launcher has exactly one child (the next in the chain), and the holder started
    within a few seconds of the topmost launcher. `walker --gapplication-service` that relaunches waybar
    minutes later is a direct child of Hyprland too, but neither a wrapper nor the thing the start line
    started; a walk that ends at the session, a login manager, a terminal or an interactive shell says
    nothing about which config line started the holder either.
    """
    chain: list[Process] = []
    seen = {pid}
    current = parent_pid(pid, system_root)
    reached = False
    for _ in range(MAX_ANCESTORS):
        if current is None or current <= 1 or current in seen:
            break
        seen.add(current)
        arguments = command_line(current, system_root)
        comm = read_proc(current, "comm", system_root).strip()
        program = nix_unwrapped(Path(arguments[0]).name if arguments else comm)
        if program in ("Hyprland", "hyprland"):
            reached = True
            break
        if program in SESSION_PROGRAMS or has_tty(current, system_root):
            break
        if not program_words(arguments, comm) and INTERPRETER.fullmatch(program):
            break  # an interactive shell: started by hand
        chain.append(Process(current, start_time(current, system_root), tuple(arguments), comm))
        current = parent_pid(current, system_root)
    if not reached or not chain:
        return chain, False
    below = [pid] + [launcher.pid for launcher in chain[:-1]]
    for launcher, child in zip(chain, below):
        if children_of(launcher.pid, system_root) != {child}:
            return chain, False  # it launches other things too, or the kernel cannot say
    try:
        started, topmost = int(start_time(pid, system_root)), int(chain[-1].start_time)
    except ValueError:
        return chain, False
    if started - topmost > LAUNCH_WINDOW_SECONDS * clock_ticks():
        return chain, False  # relaunched long after: the start line is not what started it
    return chain, True

def holder_words(pid: int, arguments: list[str], comm: str, system_root: Path) -> set[str]:
    """The process's own words plus, when Hyprland's exec is at the top of the chain, its launchers' words."""
    words = program_words(arguments, comm)
    chain, from_hyprland = launcher_chain(pid, system_root)
    if from_hyprland:
        for launcher in chain:
            words |= program_words(list(launcher.arguments), launcher.comm)
    return words

def quickshell_names(words: list[str], environment: dict[str, str]) -> tuple[set[str], bool]:
    """The config names a `qs …` command line selects, with $VAR expanded; the flag says a variable was unknown."""
    unresolved = False
    expanded = []
    for word in words:
        def replace(match: re.Match) -> str:
            nonlocal unresolved
            name = match.group(1) or match.group(2)
            if name in environment:
                return environment[name]
            unresolved = True
            return match.group(0)
        expanded.append(VARIABLE.sub(replace, word))
    return quickshell_words(["qs", *expanded]), unresolved

def same_quickshell(names: set[str], unresolved: bool, holder_names: frozenset[str]) -> bool:
    """A qs line counts for a Quickshell holder only when it selects the same config (both unset means the default)."""
    return unresolved or bool(names & holder_names) or (not names and not holder_names)

def is_pentad(arguments: list[str], root: Path) -> bool:
    """True when the command line has --path (or -p) pointing at this Pentad root."""
    for index, argument in enumerate(arguments):
        if argument in ("--path", "-p") and index + 1 < len(arguments):
            value = arguments[index + 1]
        elif argument.startswith("--path="):
            value = argument[len("--path="):]
        else:
            continue
        try:
            if Path(value).resolve() == root.resolve():
                return True
        except (OSError, RuntimeError):
            continue
    return False

def systemd_service(pid: int, words: set[str], system_root: Path) -> str | None:
    """Return the systemd service named after the process, judged by its cgroup.

    A child inherits its parent's cgroup, so a shell started from a terminal service
    (foot-server.service, tmux.service) must not be taken for that service.
    """
    for line in read_proc(pid, "cgroup", system_root).splitlines():
        if line.startswith("0::"):
            unit = line[3:].rsplit("/", 1)[-1]
            if unit.endswith(".service") and "@" not in unit and unit.removesuffix(".service") in words:
                return unit
    return None

def hypr_directory(env) -> Path | None:
    if env.get("XDG_CONFIG_HOME"):
        return Path(env["XDG_CONFIG_HOME"]) / "hypr"
    return Path(env["HOME"]) / ".config/hypr" if env.get("HOME") else None

def shown_path(path: Path, env) -> str:
    home = env.get("HOME")
    if home:
        try:
            return "~/" + path.relative_to(home).as_posix()
        except ValueError:
            pass
    return str(path)

def without_comment(line: str, is_lua: bool) -> str:
    """Cut a trailing comment: `#` in hyprlang, `--` outside strings in Lua (so `uwsm app -- waybar` survives)."""
    if not is_lua:
        return line.split("#", 1)[0]
    codes = lua.code_lines(line)
    return codes[0] if codes else ""

def split_lines(content: str) -> list[str]:
    """Lines split on `\\n` only, like the lexer and Hyprland; str.splitlines would also break on \\f, \\v or U+2028."""
    lines = content.split("\n")
    if content.endswith("\n"):
        lines.pop()
    return lines

def code_lines(content: str, is_lua: bool) -> list[str]:
    """Every line of a config file without comments; Lua lines inside long comments or strings are empty."""
    if is_lua:
        return lua.code_lines(content)
    return [without_comment(line, False) for line in split_lines(content)]

def config_lines(directory: Path) -> list[tuple[Path, int, str]]:
    """Return every line of the *.lua and *.conf files under the directory, with comments removed."""
    lines = []
    for current, directories, files in os.walk(directory):
        directories[:] = sorted(name for name in directories if not name.startswith("."))
        for name in sorted(files):
            path = Path(current) / name
            if path.suffix not in (".lua", ".conf"):
                continue
            try:
                if path.stat().st_size > CONFIG_FILE_LIMIT:
                    continue
                content = path.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            lines.extend((path, number, line) for number, line in enumerate(code_lines(content, path.suffix == ".lua"), 1))
    return lines

@dataclass(frozen=True)
class Place:
    path: Path
    number: int  # 1-based line number

@dataclass(frozen=True)
class AutostartEntry:
    """An XDG autostart entry in effect (a user file shadows a system file of the same name)."""
    path: Path
    user: bool  # lives in the user's autostart folder, so it can be edited in place
    program: str  # the first program of its Exec line
    hidden_key: bool  # the [Desktop Entry] group already has a Hidden key

@dataclass(frozen=True)
class Activation:
    """A D-Bus activation file for the notification name: what the bus would start on request."""
    path: Path
    program: str
    unit: str | None  # SystemdService=, when the bus hands the start to systemd

@dataclass(frozen=True)
class Holder:
    """A foreign process that holds notifications or screen surfaces, and where the session runs it."""
    pid: int
    label: str  # the command line cut to 80 characters, else the comm name, else empty
    roles: frozenset[str]
    unit: str | None  # the systemd user service named after it
    starts: tuple[Place, ...]
    calls: tuple[Place, ...]
    bindings: int
    words: frozenset[str]  # the command words the config was searched for: its own and its launchers'
    autostart: tuple[AutostartEntry, ...] = ()  # XDG autostart entries that run it (matched by its own words)
    start_time: str = ""  # /proc start time, to tell the same process from a reused pid later
    arguments: tuple[str, ...] = ()
    own_words: frozenset[str] = frozenset()  # the process itself: program, script, Quickshell config
    config_names: frozenset[str] = frozenset()  # for a Quickshell process, the config its -c/-p selects
    environment: dict[str, str] = field(default_factory=dict)  # to expand $VAR in a qs line, the way the shell did
    launchers: tuple[Process, ...] = ()  # the processes between it and Hyprland's exec, nearest first
    binding_places: tuple[Place, ...] = ()  # the lines that `bindings` counts

@dataclass(frozen=True)
class Survey:
    """Everything the doctor and `pentad setup` know about the other shell and the Hyprland config."""
    directory: Path | None  # the hypr config directory, when its location is known
    entry: Path | None  # hyprland.lua when it exists, else hyprland.conf; None without a config directory
    holders: tuple[Holder, ...]
    pentad_starts: tuple[Place, ...]  # non-binding lines that run `pentad start`
    bindings_file: Path | None  # the shipped key bindings, when the runtime has them
    bindings_loads: tuple[Place, ...]  # lines that load or copy them
    unchecked: tuple[str, ...]  # probes that could not run: notifications, layers
    pentad_roles: frozenset[str] = frozenset()  # what Pentad itself holds right now
    explicit_config: Path | None = None  # the file Hyprland was started with (-c) when it is not the entry file
    activation: Activation | None = None  # a D-Bus activation file for notifications that names another daemon
    variables: dict[str, str | None] = field(default_factory=dict)  # hyprlang `$name = value` definitions (None: they disagree)
    freed_keys: tuple[str, ...] = ()  # Lua config: keys that only the holders' bindings use
    lock_keys: tuple[str, ...] = ()  # those of them that locked the screen

def desktop_entry(path: Path) -> dict[str, str] | None:
    """The keys of the [Desktop Entry] group (unlocalised), or None when the file cannot be read."""
    try:
        content = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None
    keys, inside = {}, False
    for line in content.splitlines():
        line = line.strip()
        if line.startswith("["):
            inside = line == "[Desktop Entry]"
        elif inside and "=" in line and not line.startswith("#"):
            key, value = line.split("=", 1)
            keys.setdefault(key.strip(), value.strip())
    return keys

def exec_program(value: str) -> str:
    """The first program of a desktop Exec line, without field codes."""
    try:
        words = shlex.split(value)
    except ValueError:
        words = value.split()
    return first_program(" ".join(word for word in words if not word.startswith("%")))

def autostart_directories(env, system_root: Path) -> list[tuple[Path, bool]]:
    user = Path(env["XDG_CONFIG_HOME"]) if env.get("XDG_CONFIG_HOME") else Path(env["HOME"]) / ".config" if env.get("HOME") else None
    directories = [(user / "autostart", True)] if user else []
    system = env.get("XDG_CONFIG_DIRS", "").split(":") if env.get("XDG_CONFIG_DIRS") else [str(system_root / "etc/xdg")]
    directories.extend((Path(base) / "autostart", False) for base in system if base)
    return directories

def autostart_entries(env, system_root: Path) -> list[AutostartEntry]:
    """Every XDG autostart entry that would run in a Hyprland session; the first folder wins for a name."""
    entries: dict[str, AutostartEntry | None] = {}
    for directory, user in autostart_directories(env, system_root):
        try:
            names = sorted(path.name for path in directory.iterdir() if path.suffix == ".desktop")
        except OSError:
            continue
        for name in names:
            if name in entries:
                continue
            keys = desktop_entry(directory / name)
            entries[name] = None
            if keys is None or keys.get("Type", "Application") != "Application" or not keys.get("Exec"):
                continue
            if keys.get("Hidden", "").lower() == "true":
                continue
            shown_in = [item for item in keys.get("OnlyShowIn", "").split(";") if item]
            if (shown_in and "Hyprland" not in shown_in) or "Hyprland" in keys.get("NotShowIn", "").split(";"):
                continue
            entries[name] = AutostartEntry(directory / name, user, exec_program(keys["Exec"]), "Hidden" in keys)
    return [entry for entry in entries.values() if entry is not None]

def data_directories(env, system_root: Path) -> list[Path]:
    user = Path(env["XDG_DATA_HOME"]) if env.get("XDG_DATA_HOME") else Path(env["HOME"]) / ".local/share" if env.get("HOME") else None
    directories = [user] if user else []
    system = env.get("XDG_DATA_DIRS", "").split(":") if env.get("XDG_DATA_DIRS") else ["usr/local/share", "usr/share"]
    directories.extend(system_root / base if not Path(base).is_absolute() else Path(base) for base in system if base)
    return directories

def notifications_activation(env, system_root: Path) -> Activation | None:
    """The D-Bus activation file that would start a daemon for the notification name, if any."""
    for directory in data_directories(env, system_root):
        try:
            paths = sorted((directory / "dbus-1/services").glob("*.service"))
        except OSError:
            continue
        for path in paths:
            try:
                content = path.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            keys = dict(line.strip().split("=", 1) for line in content.splitlines() if "=" in line and not line.startswith("#"))
            if keys.get("Name", "").strip() == NOTIFICATIONS_NAME and keys.get("Exec"):
                unit = keys.get("SystemdService", "").strip() or None
                return Activation(path, exec_program(keys["Exec"]), unit)
    return None

def hyprland_pid(env) -> int | None:
    """The pid of the running Hyprland instance, from hyprctl's instance list."""
    signature = env.get("HYPRLAND_INSTANCE_SIGNATURE")
    hyprctl = which("hyprctl", env)
    output = run([hyprctl, "-j", "instances"], env) if hyprctl and signature else None
    try:
        for instance in json.loads(output or ""):
            if instance.get("instance") == signature and isinstance(instance.get("pid"), int):
                return instance["pid"]
    except (ValueError, AttributeError, TypeError):
        return None
    return None

def hyprland_config_in_use(env, system_root: Path) -> Path | None:
    """The config file Hyprland was told to use with -c/--config or HYPRLAND_CONFIG, else None for the default."""
    pid = hyprland_pid(env)
    if pid is None:
        return None
    arguments = command_line(pid, system_root)
    for index, argument in enumerate(arguments):
        if argument in ("-c", "--config") and index + 1 < len(arguments):
            return Path(arguments[index + 1])
        if argument.startswith("--config="):
            return Path(argument[len("--config="):])
    for variable in read_proc(pid, "environ", system_root).split("\0"):
        if variable.startswith("HYPRLAND_CONFIG=") and variable[len("HYPRLAND_CONFIG="):]:
            return Path(variable[len("HYPRLAND_CONFIG="):])
    return None

def command_around(line: str, match: re.Match) -> str:
    """The whole command a matched word sits in: from the command's start (a quote, `=`, `(` or `,`) to its end."""
    before = re.split(r"""["'(=,]""", line[:match.start(1)])[-1]
    after = re.split(r"""["')|;&]""", line[match.end():], maxsplit=1)[0]
    return before + match.group(1) + after

def quickshell_line_names(command: str, environment: dict[str, str]) -> tuple[set[str], bool]:
    """The config names a `qs …` command selects, with the holder's environment for $VAR."""
    return quickshell_names(program_words_of(command)[1:], environment)

def conf_variables(lines: list[tuple[Path, int, str]]) -> dict[str, str | None]:
    """hyprlang `$name = value` definitions across the scanned .conf files; None where definitions disagree."""
    variables: dict[str, str | None] = {}
    for path, _, line in lines:
        if path.suffix != ".conf":
            continue
        match = HYPRLAND_VARIABLE.match(line)
        if match:
            name, value = match.group(1), match.group(2)
            variables[name] = value if name not in variables or variables[name] == value else None
    return variables

def line_variables(path: Path, environment: dict[str, str], variables: dict[str, str | None]) -> dict[str, str]:
    """What `$name` means on a line: in a .conf file a hyprlang variable first, then the holder's environment."""
    if path.suffix != ".conf":
        return environment
    return {**environment, **{name: value for name, value in variables.items() if value is not None}}

def find_starts(words: set[str], lines: list[tuple[Path, int, str]], config_names: frozenset[str] = frozenset(),
                environment: dict[str, str] | None = None, variables: dict[str, str | None] | None = None) -> tuple[list[Place], list[Place], list[Place]]:
    """Return the lines that start the program, the lines that only call the running one, and its key bindings.

    A `qs`/`quickshell` word counts only when its -c/-p selects the holder's config: every Quickshell shell
    is started with the same program, and `qs -c clock` is not the shell that draws the bar.
    """
    if not words:
        return [], [], []
    alternatives = "|".join(re.escape(word) for word in sorted(words))
    pattern = re.compile(rf"(?:^|[\s\"'(=/\[])({alternatives})(?=$|[\s\"')\]])")

    def runs_holder(path: Path, line: str) -> bool:
        for match in pattern.finditer(line):
            if match.group(1) not in SHELL_FAMILY:
                return True
            command = command_around(line, match)
            if first_program(command) in SHELL_FAMILY:
                known = line_variables(path, environment or {}, variables or {})
                if same_quickshell(*quickshell_line_names(command, known), config_names):
                    return True
            elif match.start(1) == 0 or line[match.start(1) - 1] != "/":
                return True  # qs somewhere later in the command (`wl-paste --watch qs -c ii`); a path component is not it
        return False

    # Lua configs often keep the command in a string variable (CachyOS: `local noctCall = "noctalia msg "`) and
    # build each binding from it (`hl.dsp.exec_cmd(noctCall .. "panel-toggle launcher")`). A binding that uses
    # such a variable calls the holder as much as one that names it.
    found_names: dict[Path, set[str]] = {}
    for path, _, line in lines:
        if path.suffix != ".lua":
            continue
        match = LUA_STRING_VARIABLE.match(line)
        if match and runs_holder(path, " " + match.group(3) + " "):
            found_names.setdefault(path, set()).add(match.group(1))
    holder_names = {path: re.compile(r"\b(?:" + "|".join(map(re.escape, sorted(names))) + r")\b")
                    for path, names in found_names.items()}

    starts, calls, bindings = [], [], []
    for path, number, line in lines:
        named = path in holder_names and "exec" in line and bool(holder_names[path].search(line))
        if "bind" in line and named:
            bindings.append(Place(path, number))
            continue
        runs = "exec" in line and runs_holder(path, line)
        # A Quickshell config without its own appid registers its global shortcuts as quickshell:<name>.
        shortcut = bool(words & SHELL_FAMILY) and QUICKSHELL_SHORTCUT.search(line)
        if "bind" in line and (runs or shortcut):
            bindings.append(Place(path, number))
        elif runs:
            # `qs -c ii ipc call …` talks to the running shell, often inside a line that does other work.
            talks = all(re.match(r"[^;&|\"')]*\bipc\b", line[match.end():]) for match in pattern.finditer(line))
            (calls if talks else starts).append(Place(path, number))
    return starts, calls, bindings

def lua_bind_keys(lines: list[tuple[Path, int, str]]) -> dict[Place, str]:
    """The keys of the Lua lines that bind one, as Hyprland sees them; a computed key is left out."""
    variables: dict[Path, dict[str, str]] = {}
    keys = {}
    for path, number, line in lines:
        if path.suffix != ".lua":
            continue
        known = variables.setdefault(path, {})
        assigned = LUA_STRING_VARIABLE.match(line)
        if assigned:
            known[assigned.group(1)] = assigned.group(3)
            continue
        bound = LUA_BIND_KEY.match(line)
        if not bound:
            continue
        parts = [known.get(name) if name else double or single
                 for name, double, single in LUA_KEY_PART.findall(bound.group(1))]
        if all(part is not None for part in parts):
            keys[Place(path, number)] = "".join(parts)
    return keys

def normal_key(key: str) -> tuple[str, ...]:
    """One spelling for `SUPER + L` and `super+l`, whatever the order of the modifiers."""
    return tuple(sorted(part.strip().lower() for part in key.split("+")))

def freed_keys(bindings: list[Place], lines: list[tuple[Path, int, str]]) -> tuple[str, ...]:
    """The keys only these bindings use. A key that the config also binds to something else is the user's."""
    lines = [line for line in lines if line[0].name != "pentad.lua"]  # setup's own file, written from the rest
    keys = lua_bind_keys(lines)
    mine = set(bindings)
    others = {normal_key(key) for place, key in keys.items() if place not in mine}
    return tuple(dict.fromkeys(keys[place] for place in bindings if place in keys and normal_key(keys[place]) not in others))

LOCK_CALL = re.compile(r"\bexec_cmd\b.*\block\b", re.IGNORECASE)

def describe_holder(pid: int, roles: set[str], lines: list[tuple[Path, int, str]], system_root: Path,
                    autostart: list[AutostartEntry] = (), variables: dict[str, str | None] | None = None) -> Holder:
    arguments = command_line(pid, system_root)
    comm = read_proc(pid, "comm", system_root).strip()
    own = program_words(arguments, comm)
    chain, from_hyprland = launcher_chain(pid, system_root)
    words = set(own)
    if from_hyprland:
        for launcher in chain:
            words |= program_words(list(launcher.arguments), launcher.comm)
    quickshell = bool(own & SHELL_FAMILY)
    config_names = frozenset(quickshell_words(arguments)) if quickshell else frozenset()
    environment = process_environment(pid, system_root) if quickshell else {}
    starts, calls, bindings = find_starts(words, lines, config_names, environment, variables)
    # A unit or an autostart entry runs the holder itself; a launcher's name would mask or hide the wrong thing.
    entries = tuple(entry for entry in autostart if entry.program and entry.program in own)
    return Holder(pid, " ".join(arguments)[:80] or comm, frozenset(roles), systemd_service(pid, own, system_root),
                  tuple(starts), tuple(calls), len(bindings), frozenset(words), entries, start_time(pid, system_root), tuple(arguments),
                  frozenset(own), config_names, environment, tuple(chain) if from_hyprland else (), tuple(bindings))

def same_process(process, system_root: Path) -> bool:
    """True while the pid still belongs to the process the survey saw (a Holder or a Process)."""
    return (start_time(process.pid, system_root) == process.start_time
            and tuple(command_line(process.pid, system_root)) == process.arguments)

def survey(root: Path, env, system_root: Path) -> Survey:
    """Probe who holds notifications and screen surfaces, then scan the Hyprland config for them and for Pentad."""
    holders: dict[int, set[str]] = {}
    unchecked = []
    owners = notification_owners(env)
    if owners is None:
        unchecked.append("notifications")
    for pid in owners or []:
        holders.setdefault(pid, set()).add("notifications")
    if env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        layers = layer_holders(env)
        if layers is None:
            unchecked.append("layers")
        for pid, roles in (layers or {}).items():
            holders.setdefault(pid, set()).update(roles)
    foreign = {pid: roles for pid, roles in holders.items() if not is_pentad(command_line(pid, system_root), root)}
    pentad_roles = frozenset(role for pid, roles in holders.items() if pid not in foreign for role in roles)
    directory = hypr_directory(env)
    lines = config_lines(directory) if directory else []
    entry = None
    if directory and directory.is_dir():
        entry = directory / "hyprland.lua"
        if not entry.is_file():
            entry = directory / "hyprland.conf"
    explicit = hyprland_config_in_use(env, system_root) if env.get("HYPRLAND_INSTANCE_SIGNATURE") else None
    if explicit is not None and entry is not None:
        try:
            if explicit.resolve() == entry.resolve():
                explicit = None
        except OSError:
            pass
    bindings_file = root / "defaults/hyprland-quickshell.lua"
    # Already loaded: a dofile of the shipped file, or a copy of it inside the config.
    loads = tuple(Place(path, number) for path, number, line in lines
                  if bindings_file.name in line or ("bind" in line and PENTAD_SHORTCUT.search(line)))
    starts = tuple(Place(path, number) for path, number, line in lines
                   if "exec" in line and "bind" not in line and PENTAD_START.search(line))
    autostart = autostart_entries(env, system_root)
    variables = conf_variables(lines)
    described = tuple(describe_holder(pid, foreign[pid], lines, system_root, autostart, variables) for pid in sorted(foreign))
    activation = notifications_activation(env, system_root)
    if activation is not None and not (activation.program in KNOWN_NOTIFIERS
                                       or any(activation.program in holder.words or (activation.unit and activation.unit == holder.unit)
                                              for holder in described)):
        activation = None  # a bystander such as a desktop's name waiter; not worth a warning
    called = [place for holder in described for place in holder.binding_places]
    locking = {Place(path, number) for path, number, line in lines if LOCK_CALL.search(line)}
    freed = freed_keys(called, lines)
    lock_keys = set(freed_keys([place for place in called if place in locking], lines)) if freed else set()
    return Survey(directory, entry, described, starts, bindings_file if bindings_file.is_file() else None, loads,
                  tuple(unchecked), pentad_roles, explicit, activation, variables,
                  freed, tuple(key for key in freed if key in lock_keys))

def holder_title(holder: Holder, text: Text) -> str:
    label = holder.label or text("process")
    names = ", ".join(text(ROLE_NAMES[role]) for role in ROLE_NAMES if role in holder.roles)
    return text("{label} (pid {pid}) holds: {names}.", label=label, pid=holder.pid, names=names)

def shown_place(place: Place, env) -> str:
    return f"{shown_path(place.path, env)}:{place.number}"

def listed(prefix: str, places: list[str], text: Text) -> list[str]:
    indent = " " * len(prefix)
    out = [prefix + places[0]] + [indent + place for place in places[1:START_LINE_LIMIT]]
    if len(places) > START_LINE_LIMIT:
        more = len(places) - START_LINE_LIMIT
        out.append(indent + text("and {more} more", more=more))
    return out

def pentad_bindings_hint(found: Survey, text: Text) -> list[str]:
    bindings = found.bindings_file
    if not bindings or found.bindings_loads:
        return []
    if found.entry and found.entry.suffix == ".lua":
        line = f'dofile("{bindings}")'
        return [text("Pentad's key bindings unbind the keys it uses first: add {line} at the end of your key bindings.", line=line)]
    return [text("Pentad's key bindings are in {bindings}; copy the ones you want.", bindings=bindings)]

def autostart_sentence(entry: AutostartEntry, env, text: Text) -> str:
    place = shown_path(entry.path, env)
    return text("Started by the XDG autostart entry {place}.", place=place)

def holder_paragraph(holder: Holder, found: Survey, env, text: Text) -> str:
    out = [holder_title(holder, text)]
    if holder.unit:
        command = f"systemctl --user disable --now {holder.unit}"
        out.append(text("Runs as the systemd user service {unit}: `pentad setup` masks it, or disable it yourself: {command}", unit=holder.unit, command=command))
        out.extend(autostart_sentence(entry, env, text) for entry in holder.autostart)
    else:
        out.extend(autostart_sentence(entry, env, text) for entry in holder.autostart)
        place = shown_path(found.directory, env) if found.directory else ""
        if holder.starts:
            out.extend(listed(text("Started from "), [shown_place(p, env) for p in holder.starts], text))
        elif holder.autostart:
            pass  # the autostart entry above is where it starts
        elif place:
            out.append(text("Pentad found no start line for it in {place}. If you already removed it, it is still running from this session: log out and back in. Otherwise check that folder and your session's autostart.", place=place))
        else:
            out.append(text("Its start line was not searched for because the Hyprland config location is unknown; check your session's autostart."))
        if holder.calls:
            out.extend(listed(text("Also called from "), [shown_place(p, env) for p in holder.calls], text))
            out.append(text("These lines may do other work too: change them so they stop calling it rather than delete them."))
        if holder.bindings:
            out.append(text("Also called by {bindings} key {value} in {place}.", bindings=holder.bindings, value='binding' if holder.bindings == 1 else 'bindings', place=place))
            out.extend(pentad_bindings_hint(found, text))
    if holder.starts or holder.unit or holder.autostart:  # only then can setup act on this holder
        out.append(text("Remove it from autostart and start Pentad with `pentad start`, then run pentad doctor again, or run `pentad setup` to do that for you."))
    else:
        out.append(text("Remove it from autostart and start Pentad with `pentad start`, then run pentad doctor again."))
    return "\n".join(out[:1] + ["  " + line for line in out[1:]])

def unchecked_notes(found: Survey, text: Text) -> list[str]:
    notes = {"notifications": text("Could not check who shows notifications: busctl is missing or did not answer."),
             "layers": text("Could not check wallpaper and panels: hyprctl -j layers did not answer.")}
    return [notes[probe] for probe in found.unchecked]

def explicit_config_note(found: Survey, env, text: Text) -> list[str]:
    """Say when Hyprland runs a config file other than the one in the hypr folder, so edits there would not count."""
    if found.explicit_config is None:
        return []
    config, directory = shown_path(found.explicit_config, env), shown_path(found.directory, env) if found.directory else "~/.config/hypr"
    return [text("Hyprland was started with the config {config}, so the files in {directory} are not the ones in use; pentad setup will not edit them and only shows its plan.", config=config, directory=directory)]

def activation_note(found: Survey, env, text: Text) -> list[str]:
    """A heads-up about a D-Bus activation file that would start another notification daemon on demand."""
    activation = found.activation
    if activation is None:
        return []
    place = shown_path(activation.path, env)
    if activation.unit:
        return [text("The D-Bus activation file {place} starts the service {unit} as soon as something asks for notifications while no notification server runs; a masked service does not start.", place=place, unit=activation.unit)]
    return [text("The D-Bus activation file {place} starts {program} as soon as something asks for notifications while no notification server runs. Pentad shows notifications itself, so start it before such programs; if {program} keeps coming back, that file (from its package) is why.", place=place, program=activation.program)]

def shell_conflicts(found: Survey, env, text: Text) -> list[str]:
    """Return one paragraph per foreign process holding notifications or screen surfaces, a note when nothing
    in the Hyprland config starts Pentad, then what could not be checked."""
    return ([holder_paragraph(holder, found, env, text) for holder in found.holders]
            + explicit_config_note(found, env, text) + activation_note(found, env, text)
            + autostart_note(found, env, text) + unchecked_notes(found, text))

def autostart_line(found: Survey) -> str:
    lua = found.entry is not None and found.entry.suffix == ".lua"
    return 'hl.on("hyprland.start", function () hl.exec_cmd("pentad start") end)' if lua else "exec-once = pentad start"

def autostart_note(found: Survey, env, text: Text) -> list[str]:
    """Say how to start Pentad with Hyprland when no line in the config does."""
    if not found.entry or found.pentad_starts:
        return []
    line, place, directory = autostart_line(found), shown_path(found.entry, env), shown_path(found.directory, env)
    return [text("Pentad found no line in {directory} that starts Pentad with Hyprland. Add {line} to {place}, unless your session starts it another way.", directory=directory, line=line, place=place)]

LOCK_CMD = re.compile(r"^\s*lock_cmd\s*=\s*\S")

def lock_notes(env, system_root: Path, text: Text) -> list[str]:
    """Problems that would leave the screen unlocked or the password unchecked."""
    notes = []
    # The lock reads PAM from /etc/pam.d only; a vendor copy in /usr/lib/pam.d would skip local policy.
    if not (system_root / "etc/pam.d/login").is_file():
        vendor = (system_root / "usr/lib/pam.d/login").is_file()
        notes.append(text("The Pentad lock screen does not start without /etc/pam.d/login, so hyprlock locks instead: "
                          "copy /usr/lib/pam.d/login to /etc/pam.d." if vendor else
                          "The Pentad lock screen does not start without /etc/pam.d/login, so hyprlock locks instead."))
    directory = hypr_directory(env)
    config = directory / "hypridle.conf" if directory else None
    if config and which("hypridle", env):
        try:
            content = "" if not config.exists() else config.read_text(encoding="utf-8", errors="replace") \
                if config.stat().st_size <= CONFIG_FILE_LIMIT else None
        except OSError:
            content = None
        if content is not None and not any(LOCK_CMD.match(without_comment(line, False)) for line in content.splitlines()):
            notes.append(text("{value} has no lock_cmd, so Super+L, idle and sleep do not lock the screen. Add lock_cmd = pentad lock.", value=shown_path(config, env)))
    return notes

def nvidia_notes(system_root: Path, text: Text) -> list[str]:
    """NVIDIA's own driver without modeset: Gamescope (FSR upscaling for games) does not start."""
    drm = system_root / "sys/class/drm"
    try:
        cards = [card for card in drm.iterdir() if re.fullmatch(r"card\d+", card.name)]
    except OSError:
        return []
    def vendor(card: Path) -> str:
        try:
            return (card / "device/vendor").read_text().strip().lower()
        except OSError:
            return ""
    if not any(vendor(card) == "0x10de" for card in cards):
        return []
    try:
        modeset = (system_root / "sys/module/nvidia_drm/parameters/modeset").read_text().strip().upper()
    except OSError:
        return []  # not NVIDIA's own driver (nouveau), or no module loaded
    if modeset in ("Y", "1"):
        return []
    return [text("The NVIDIA driver runs without modeset, so games cannot be upscaled with FSR through Gamescope. "
                 "Add nvidia-drm.modeset=1 to the kernel command line and restart.")]

# Hyprland draws with OpenGL ES 3.0 or newer (0.50 dropped its older renderer).
MINIMUM_GLES = (3, 0)

def gles_version(env) -> tuple[int, int] | None:
    """The OpenGL ES version the graphics driver offers, from eglinfo (mesa-utils); None when unknown."""
    executable = which("eglinfo", env)
    output = run([executable, "-B", "-p", "gbm"], env) if executable else None
    match = re.search(r"OpenGL ES profile version:\s*OpenGL ES (\d+)\.(\d+)", output or "")
    return (int(match.group(1)), int(match.group(2))) if match else None

def graphics_notes(version: tuple[int, int] | None, text: Text) -> list[str]:
    """Graphics too old for Hyprland: Pentad cannot run there, whatever else is installed."""
    if version is None or version >= MINIMUM_GLES:
        return []
    return [text("This graphics card offers OpenGL ES {version} only. Hyprland, and so Pentad, needs OpenGL ES 3.0 "
                 "or newer: Intel HD Graphics 2000, NVIDIA GeForce 8 or AMD Radeon HD 2000 and newer.",
                 version=f"{version[0]}.{version[1]}")]

# Apps a running firewall would keep out without anyone noticing: (program that shows it is used, label,
# firewalld service or ports). Mirrors quickshell/logic/firewall.mjs for the two the shell itself uses.
FIREWALL_APPS = (("kdeconnect-cli", "KDE Connect", "kdeconnect", ()),
                 ("localsend", "LocalSend", "", ("53317/tcp", "53317/udp")))

def firewall_state(env) -> dict | None:
    """firewalld's state as Settings reads it, or None without firewalld."""
    if not which("firewall-cmd", env):
        return None
    try:
        return firewall.status()
    except firewall.FirewallError:
        return None

def firewall_notes(state: dict | None, installed, text) -> list[str]:
    """A note for each installed app the running firewall keeps out on the current network."""
    if not state or state.get("running") is not True or state.get("rules") is False:
        return []
    services, ports, available = state.get("services", []), state.get("ports", []), state.get("available", [])
    notes = []
    for name, label, service, needed in FIREWALL_APPS:
        if not installed(name):
            continue
        if service:
            blocked = service in available and service not in services
        else:
            blocked = not all(port in ports for port in needed)
        if blocked:
            notes.append(text("The firewall keeps {app} out on this network ({zone}), so other devices cannot reach it. "
                              "Let it in under Settings → Network → Firewall.", app=label, zone=state.get("zone", "")))
    return notes

# Polkit asks for a password through an agent in the session; without one, a prompt has nowhere to appear.
# polkitd is the system daemon and polkit-agent-helper-1 runs only while an agent checks a password.
POLKIT_AGENT = re.compile(r"(?:hypr)?polkit.*agent.*|polkit-(?:gnome|kde|mate)-au.*|lxpolkit|lxqt-policykit-agent|xfce-polkit|"
                          r"mate-polkit|soteria")
POLKIT_NOT_AGENT = frozenset({"polkitd", "polkit-agent-helper-1"})

def polkit_agent(env, system_root: Path) -> bool | None:
    """Whether a polkit authentication agent runs; None outside a Hyprland session, where the processes say nothing."""
    if not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return None
    try:
        pids = [int(entry.name) for entry in (system_root / "proc").iterdir() if entry.name.isdigit()]
    except OSError:
        return None
    for pid in pids:
        arguments = command_line(pid, system_root)
        names = {Path(arguments[0]).name} if arguments else set()
        names.add(read_proc(pid, "comm", system_root).strip())
        if any(name and name not in POLKIT_NOT_AGENT and POLKIT_AGENT.fullmatch(name) for name in names):
            return True
    return False

# Pentad's own agent runs inside the shell's process, so it cannot be told by name: the shell
# writes "registered <pid>" to this file while polkit accepts it (logic/polkit-agent.mjs).
PENTAD_POLKIT_STATE = "pentad-polkit.state"

def pentad_polkit_agent(env, system_root: Path) -> bool:
    """Whether Pentad's own polkit agent serves the session: its state file names a live process."""
    runtime = env.get("XDG_RUNTIME_DIR")
    if not runtime:
        return False
    try:
        words = (Path(runtime) / PENTAD_POLKIT_STATE).read_text(encoding="utf-8").split()
    except (OSError, UnicodeDecodeError):
        return False
    if len(words) != 2 or words[0] != "registered" or not words[1].isdigit():
        return False
    return (system_root / "proc" / words[1]).is_dir()

def is_arch(system_root: Path) -> bool:
    try:
        text = (system_root / "etc/os-release").read_text(encoding="utf-8")
    except OSError:
        return False
    fields = dict(line.split("=", 1) for line in text.splitlines() if "=" in line)
    ids = f"{fields.get('ID', '')} {fields.get('ID_LIKE', '')}".replace('"', "").split()
    return "arch" in ids

class Report:
    def __init__(self, text: Text, color: bool, *, optional: bool = False):
        self.optional = optional
        self.text = text
        self.color = color
        self.lines: list[str] = []

    def heading(self, title: str) -> None:
        self.lines.extend(["", title])

    def row(self, state: str, label: str, detail: str = "") -> None:
        words = {"ok": self.text("ok"), "missing": self.text("missing"),
                 "unknown": self.text("unknown")}
        colors = {"ok": "32", "missing": "33" if self.optional else "31", "unknown": "33"}
        word = f"{words[state]:<9}"
        if self.color:
            word = f"\033[{colors[state]}m{word}\033[0m"
        self.lines.append(f"  {word}{label}{': ' + detail if detail else ''}")

    def note(self, line: str) -> None:
        self.lines.append(f"  {line}")

    def warnings(self, warnings: list[str]) -> None:
        if warnings:
            self.heading(self.text("Heads-up"))
            for warning in warnings:
                for line in warning.split("\n"):
                    self.note(line)


def describe(need: Need, arch: bool) -> str:
    package = need.arch.split()[0] if need.arch else ""  # the program's own package; the rest only come along
    return f"{need.name} ({package})" if arch and package and package != need.name else need.name

def check(root: Path, qs: str, env, system_root: Path, color: bool) -> tuple[str, int, list[str]]:
    text = Text.from_env(env)
    report = Report(text, color)
    arch = is_arch(system_root)
    required_packages: list[str] = []
    missing_required = False

    def require(ok: bool | None, label: str, detail: str, package: str = "") -> None:
        nonlocal missing_required
        report.row("ok" if ok else "unknown" if ok is None else "missing", label, "" if ok else detail)
        if ok is False:
            missing_required = True
            if package:
                required_packages.append(package)

    report.lines.append(text("Pentad doctor"))
    report.heading(text("Required"))
    runtime_ok = (root / "shell.qml").is_file() and (root / "builtin-registry.json").is_file()
    require(runtime_ok, text("Pentad files"),
            text("not found in {root}; install Pentad again", root=root))
    version = quickshell_version(qs, env)
    minimum = ".".join(map(str, MINIMUM_QUICKSHELL))
    if version is None:
        require(False, "Quickshell", text("{qs} not found; version {minimum} or newer is needed", qs=qs, minimum=minimum), "quickshell")
    else:
        shown = ".".join(map(str, version))
        require(version >= MINIMUM_QUICKSHELL, f"Quickshell {shown}",
                text("version {minimum} or newer is needed", minimum=minimum), "quickshell")
        mismatch = quickshell_qt_mismatch(qs, env)
        if mismatch:
            require(False, text("Quickshell for this Qt"),
                    text("built for Qt {built}, but Qt {installed} is installed, which can crash the shell; "
                         "install pentad-quickshell from the Pentad repository or rebuild quickshell",
                         built=mismatch[0], installed=mismatch[1]))
    require(which("Hyprland", env) is not None or which("hyprland", env) is not None, "Hyprland",
            text("not found"), "hyprland")
    report.row("ok", f"Python {sys.version_info.major}.{sys.version_info.minor}")
    qml, plugins = qt_directories(env, system_root)
    compat = any((path / "Qt5Compat/GraphicalEffects/qmldir").is_file() for path in qml) if qml else None
    require(compat, text("Qt 5 Compatibility (Qt5Compat)"),
            text("module not found"), "qt6-5compat")
    svg = any((path / "imageformats/libqsvg.so").is_file() for path in plugins) if plugins else None
    require(svg, "Qt SVG", text("module not found"), "qt6-svg")

    warnings = []
    if not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        warnings.append(text("This is not a Hyprland session right now; Pentad runs inside Hyprland."))
    warnings.extend(shell_conflicts(survey(root, env, system_root), env, text))
    warnings.extend(lock_notes(env, system_root, text))
    warnings.extend(graphics_notes(gles_version(env), text))
    report.warnings(warnings)

    packages = list(dict.fromkeys(required_packages)) if arch else []
    if packages:
        report.heading(text("Install (Arch)"))
        report.note("sudo pacman -S --needed " + " ".join(packages))
        report.note(text("Or let pentad doctor --install run it for you."))
    elif missing_required and not arch:
        report.heading(text("Next"))
        report.note(text("Install what is missing with your distribution's package manager."))
    return "\n".join(report.lines) + "\n", 1 if missing_required else 0, packages


def feature_report(root: Path, env, system_root: Path, color: bool) -> str:
    text = Text.from_env(env)
    report = Report(text, color, optional=True)
    report.lines.append(text("Pentad doctor"))
    arch = is_arch(system_root)
    optional_packages: list[str] = []
    families = font_families(env)
    report.heading(text("Recommended"))
    # The runtime ships Geist and loads it itself; the system font only matters for an older or partial install.
    geist = (root / "assets/fonts/Geist-Variable.ttf").is_file() or has(font("Geist"), env, families)
    report.row("ok" if geist else "unknown" if geist is None else "missing", text("Geist font"),
               "" if geist else text("without it the bar uses the default font; {geist_url}", geist_url=GEIST_URL))
    own_agent = pentad_polkit_agent(env, system_root)
    agent = True if own_agent else polkit_agent(env, system_root)
    report.row("ok" if agent else "unknown" if agent is None else "missing",
               text("Polkit agent"),
               text("Pentad") if own_agent
               else "" if agent is not False
               else text("without one, administrator password prompts (network, date and time) never appear; start Pentad with a Quickshell built with polkit support, or install hyprpolkitagent and run systemctl --user enable --now hyprpolkitagent"))
    if agent is False:
        optional_packages.append("hyprpolkitagent")

    report.heading(text("Features"))
    for feature in FEATURES:
        label = text(feature.label)
        states = [has(need, env, families) for need in feature.needs]
        missing = [need for need, state in zip(feature.needs, states) if state is False]
        if feature.any_of:
            ok = True if any(states) else None if None in states else False
            missing = missing if ok is False else []
        else:
            ok = False if missing else None if None in states else True
        detail = text("needs ") + ", ".join(dict.fromkeys(describe(need, arch) for need in missing))
        report.row("ok" if ok else "unknown" if ok is None else "missing", label, detail if missing else "")
        for need in (missing[:1] if feature.any_of else missing):
            if need.arch:
                optional_packages.extend(need.arch.split())

    warnings = nvidia_notes(system_root, text)
    warnings.extend(firewall_notes(firewall_state(env), lambda name: bool(which(name, env)), text))
    if emoji.needs_fonttools(env):
        warnings.append(text("Google's 3D emoji are installed, but Qt shows them blank until python-fonttools is installed; Pentad then converts them when it starts."))
        optional_packages.append("python-fonttools")
    report.warnings(warnings)

    # Only for players: a PC without Epic's launcher never sees Secure Boot named as missing.
    if epic.status(env)["installed"]:
        report.heading(text("Games with Easy Anti-Cheat (Fortnite)"))
        found = anticheat.describe(anticheat.checks(system_root), text, system_root)
        for item in found:
            report.row(item["state"], item["label"], item["detail"])
        if anticheat.ready(found) is not True:
            report.note(text("Step by step: {guide}", guide=anticheat.GUIDE))

    if arch and optional_packages:
        report.heading(text("Optional packages"))
        report.note(" ".join(dict.fromkeys(optional_packages)))
    return "\n".join(report.lines) + "\n"


def ask(stdin, prompt: str) -> bool:
    sys.stdout.write(prompt)
    sys.stdout.flush()
    answer = stdin.readline()
    if not answer:
        sys.stdout.write("\n")
    return answer.strip().lower() in ("y", "yes")

def install(packages: list[str], status: int, env, system_root: Path, stdin, runner) -> int:
    """Offer one pacman command for everything the report found missing, and run it after a yes."""
    text = Text.from_env(env)
    sys.stdout.write("\n")
    if not is_arch(system_root) or which("pacman", env) is None:
        sys.stdout.write(text("pentad doctor --install uses pacman, which is for Arch Linux; install the programs named above with your distribution's package manager.") + "\n")
        return 1
    if not packages:
        sys.stdout.write(text("No required packages to install.") + "\n")
        return status
    command = (["sudo"] if os.geteuid() != 0 else []) + ["pacman", "-S", "--needed", *packages]
    shown = " ".join(command)
    if not ask(stdin, text("Install them now with \"{command}\"? [y/N] ", command=shown)):
        sys.stdout.write(text("Nothing installed. Install them later with: {command}", command=shown) + "\n")
        return 1
    if runner(command) != 0:
        sys.stdout.write(text("pacman did not finish; install them later with: {command}", command=shown) + "\n")
        return 1
    sys.stdout.write(text("Done. Run pentad doctor again to see what Pentad finds now.") + "\n")
    return 0

def run_inherited(command: list[str]) -> int:
    """Run with the terminal attached, so sudo can ask for the password."""
    try:
        return subprocess.run(command, check=False).returncode
    except OSError:
        return 127

def main(argv=None, env=None, system_root: Path = Path("/"), stdin=None, runner=None) -> int:
    parser = argparse.ArgumentParser(description="Check what Pentad needs on this system.")
    parser.add_argument("--root", type=Path, required=True, help="installed Pentad Quickshell root")
    parser.add_argument("--qs", default="qs", help="Quickshell executable")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--features", action="store_true", help="show optional feature checks only")
    mode.add_argument("--required-packages", action="store_true",
                        help="print only the missing required Arch packages, for the installer")
    mode.add_argument("--install", action="store_true",
                        help="on Arch, offer to install missing required packages with pacman after the report")
    args = parser.parse_args(argv)
    env = os.environ if env is None else env
    color = sys.stdout.isatty() and "NO_COLOR" not in env and env.get("TERM") != "dumb"
    if args.features:
        sys.stdout.write(feature_report(args.root, env, system_root, color))
        return 0
    output, status, packages = check(args.root, args.qs, env, system_root, color)
    if args.required_packages:
        sys.stdout.write(" ".join(packages) + "\n")
        return status
    sys.stdout.write(output)
    if args.install:
        return install(packages, status, env, system_root, sys.stdin if stdin is None else stdin,
                       run_inherited if runner is None else runner)
    return status

if __name__ == "__main__":
    sys.exit(main())
