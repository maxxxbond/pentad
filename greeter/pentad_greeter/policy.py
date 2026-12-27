"""Admin-owned inputs, local users/sessions, and a strictly bounded mutable preference store."""
from __future__ import annotations

import configparser
import json
import locale
import os
import re
import shlex
import stat
import subprocess
import tempfile
import tomllib
from dataclasses import dataclass, field
from pathlib import Path

from .ipc import Session

CONFIG = Path("/etc/pentad-greeter/greeter.toml")
STATE = Path("/var/lib/pentad-greeter/state")
ASSETS = Path("/usr/share/pentad-greeter")
USERNAME = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_.-]{0,62}\$?")
TOKEN = re.compile(r"[A-Za-z0-9_./:+@=-]{1,256}")
XKB = re.compile(r"[a-zA-Z0-9_-]{1,48}")
HEX = re.compile(r"#[0-9a-fA-F]{6}")
DENIED_EXEC = {"sh", "bash", "zsh", "dash", "fish", "ksh", "env", "sudo", "pkexec", "su",
               "python", "python3", "perl", "ruby", "node", "x-terminal-emulator"}
# Default LockSurface token mapping (same theme resolver's base surface/text and
# the desktop snapshot mapping's accessible accent ink, without QS at runtime).
DARK = {"surface":"#0D0F0D","card":"#191D18","ink":"#F2F4F1","muted":"#989F93","accent":"#869677","accentInk":"#242524","error":"#FF786B"}
LIGHT = {"surface":"#F9FAF7","card":"#EEF0EA","ink":"#161A15","muted":"#555E51","accent":"#5E714B","accentInk":"#F9FAF7","error":"#A5231B"}


class PolicyError(ValueError):
    pass


def inside(path: Path, parent: Path) -> bool:
    return path == parent or parent in path.parents


def trusted(path: Path, root=Path("/"), owner=0, directory=False, resolve=False) -> Path:
    """Reject symlinks, non-owned or writable ancestors. Allow system executable links
    only after resolving to another path inside the trusted root."""
    root, path = Path(root), Path(path)
    if not path.is_absolute() or ".." in path.parts or not inside(path, root):
        raise PolicyError("Path outside trusted system directory")
    if resolve:
        path = path.resolve(strict=True)
        if not inside(path, root):
            raise PolicyError("Executable link escapes system directories")
    relative = path.relative_to(root)
    current = root
    for part in (None, *relative.parts):
        if part is not None:
            current /= part
        try:
            info = current.lstat()
        except OSError as exc:
            raise PolicyError("Required system path is unavailable") from exc
        want_dir = current != path or directory
        if info.st_uid != owner or info.st_mode & 0o022 or not (
            stat.S_ISDIR(info.st_mode) if want_dir else stat.S_ISREG(info.st_mode)
        ):
            raise PolicyError("Untrusted system path")
    return path


def read_text(path: Path, root=Path("/"), owner=0, limit=65536):
    path = trusted(path, root, owner)
    with path.open("rb") as file:
        data = file.read(limit + 1)
    if len(data) > limit:
        raise PolicyError("System input exceeds size limit")
    try:
        return data.decode("utf-8")
    except UnicodeError as exc:
        raise PolicyError("Invalid text encoding") from exc


@dataclass(frozen=True)
class User:
    name: str
    label: str
    uid: int


def clean_label(value: str, fallback: str) -> str:
    out = "".join(c for c in value if c.isprintable())[:100].strip()
    return out or fallback


def users(root=Path("/"), owner=0, exclude_uid=None, uid_min=1000, uid_max=60000):
    exclude_uid = os.getuid() if exclude_uid is None else exclude_uid
    path = root / "etc/passwd"
    out = []
    for line in read_text(path, root, owner, 1024 * 1024).splitlines():
        terms = line.split(":")
        if len(terms) != 7 or not terms[2].isdigit():
            continue
        name, _, uid, _, comment, _, shell = terms
        number = int(uid)
        if (USERNAME.fullmatch(name) and uid_min <= number <= uid_max and number not in (0, exclude_uid, 65534)
                and shell and Path(shell).name not in ("nologin", "false", "true")):
            out.append(User(name, clean_label(comment.split(",")[0], name), number))
    return sorted(out, key=lambda x: (x.label.casefold(), x.uid))


def executable(value: str, root: Path, owner: int):
    # No PATH lookup through a greeter's mutable HOME or environment. System session
    # entries may name programs from the conventional distribution directories.
    if not TOKEN.fullmatch(value) or Path(value).name in DENIED_EXEC:
        raise PolicyError("Unsupported session executable")
    locations = ("/usr/bin", "/usr/local/bin", "/usr/lib", "/usr/libexec", "/bin")
    candidates = [value] if value.startswith("/") else [f"{folder}/{value}" for folder in locations[:2]]
    for candidate in candidates:
        if not any(candidate.startswith(folder + "/") for folder in locations):
            continue
        try:
            resolved = trusted(root / candidate.lstrip("/"), root, owner, resolve=True)
            relative = "/" + str(resolved.relative_to(root))
            if any(relative.startswith(folder + "/") for folder in locations) and resolved.stat().st_mode & 0o111:
                return relative
        except (OSError, PolicyError):
            continue
    raise PolicyError("Session executable unavailable")


def sessions(root=Path("/"), owner=0):
    out = {}
    for kind, directory in (("wayland", "/usr/share/wayland-sessions"), ("wayland", "/usr/local/share/wayland-sessions")):
        folder = root / directory.lstrip("/")
        try:
            trusted(folder, root, owner, directory=True)
        except PolicyError:
            continue
        for path in sorted(folder.glob("*.desktop")):
            try:
                if not re.fullmatch(r"[a-zA-Z0-9_.+-]+\.desktop", path.name):
                    continue
                parser = configparser.ConfigParser(interpolation=None, strict=True)
                parser.read_string(read_text(path, root, owner))
                entry = parser["Desktop Entry"]
                if entry.get("Type") != "Application" or entry.getboolean("Hidden", False) or entry.getboolean("NoDisplay", False):
                    continue
                argv = shlex.split(entry["Exec"], posix=True)
                if not argv or len(argv) > 32 or not all(TOKEN.fullmatch(arg) for arg in argv):
                    continue
                # greetd's current worker joins cmd tokens for a shell after dropping privileges.
                # Only simple, static system argv are accepted; quote every token as defense in depth.
                argv[0] = executable(argv[0], root, owner)
                if entry.get("TryExec"):
                    executable(entry["TryExec"], root, owner)
                desktop = entry.get("DesktopNames", "").replace(";", ":").rstrip(":")
                ident = kind + ":" + path.name
                if ident in out or (desktop and not TOKEN.fullmatch(desktop)):
                    continue
                env = [f"XDG_SESSION_TYPE={kind}", "DESKTOP_SESSION=" + path.stem]
                if desktop:
                    env.append("XDG_CURRENT_DESKTOP=" + desktop)
                out[ident] = Session(ident, clean_label(entry["Name"], path.stem), tuple(shlex.quote(a) for a in argv), tuple(env))
            except (PolicyError, OSError, KeyError, ValueError, configparser.Error):
                continue
    return sorted(out.values(), key=lambda s: (s.id.startswith("x11:"), s.label.casefold(), s.id))


def choose(items, default, remembered, key):
    keys = [key(item) for item in items]
    return next((value for value in (default, remembered) if value in keys), keys[0] if keys else "")


def colour(value, fallback):
    return value.lower() if isinstance(value, str) and HEX.fullmatch(value) else fallback


def validate_palette(palette, *, required=False):
    if not isinstance(palette,dict):
        raise PolicyError("Invalid palette")
    if not palette and not required: return
    if set(palette)!=set(DARK) or any(not isinstance(c,str) or not HEX.fullmatch(c) for c in palette.values()):
        raise PolicyError("Invalid synchronized palette")
    def luminance(c):
        x=[int(c[i:i+2],16)/255 for i in (1,3,5)]
        return sum(w*(v/12.92 if v<=.04045 else ((v+.055)/1.055)**2.4) for w,v in zip((.2126,.7152,.0722),x))
    def contrast(a,b):
        high,low=sorted((luminance(a),luminance(b)),reverse=True)
        return (high+.05)/(low+.05)
    if any(contrast(palette[text],palette[bg])<4.5 for text,bg in (("ink","surface"),("ink","card"),("muted","card"),("accentInk","accent"),("error","card"))):
        raise PolicyError("Synchronized palette lacks readable text contrast")


def appearance_path(value, root, owner, *, avatar=False):
    if not isinstance(value,str):
        raise PolicyError("Invalid appearance snapshot path")
    requested=Path(value)
    allowed=(root/"etc/pentad-greeter",root/"usr/share/pentad-greeter",root/"var/lib/pentad-greeter/appearance")
    if not any(inside(requested,folder) for folder in allowed):
        raise PolicyError("Appearance image must be an administrator-owned local snapshot")
    trusted(requested,root,owner)
    if requested.suffix.lower() not in (".png",".jpg",".jpeg",".webp") or requested.stat().st_size>(4*1024*1024 if avatar else 20*1024*1024):
        raise PolicyError("Unsupported or oversized appearance image")
    return str(requested)

@dataclass
class Config:
    physical_layout: str = "us"
    variant: str = ""
    options: str = ""
    locale_name: str = "C.UTF-8"
    clock_24h: bool = True
    scheme: str = ""
    palette: dict = field(default_factory=dict)
    wallpaper: str = ""
    fill: str = "crop"
    tint: float = 0.45
    blur: float = 0.6
    default_user: str = ""
    default_session: str = ""
    remember: bool = True
    allow_empty: bool = False
    auto_start: bool = False
    timeout: int = 45
    uid_min: int = 1000
    uid_max: int = 60000
    power: tuple = ()
    cursor_theme: str = ""
    cursor_size: int = 24
    avatars: dict = field(default_factory=dict)
    clock_size: int = 96
    show_date: bool = True
    card_radius: int = 16


def bounded(value, default, low, high):
    return value if type(value) is int and low <= value <= high else default


def fraction(value, default):
    return float(value) if type(value) in (float, int) and 0 <= value <= 1 else default


def read_config(path=CONFIG, root=Path("/"), owner=0):
    data = {}
    if path.exists() or path.is_symlink():
        data = tomllib.loads(read_text(path, root, owner))
    def section(name):
        item = data.get(name, {})
        if not isinstance(item, dict):
            raise PolicyError("Invalid administrator configuration section")
        return item
    k, a, auth, defaults, display = (section(n) for n in ("keyboard", "appearance", "auth", "defaults", "display"))
    layout, variant, options = k.get("layout", "us"), k.get("variant", ""), k.get("options", "")
    if (not isinstance(layout, str) or not XKB.fullmatch(layout) or not isinstance(variant, str)
            or (variant and not XKB.fullmatch(variant)) or not isinstance(options, str)
            or (options and not re.fullmatch(r"[a-zA-Z0-9_:,+-]{1,120}", options))):
        raise PolicyError("Invalid configured keyboard layout")
    # One physical group only; do not imply a compositor group switch that Cage cannot expose.
    language = display.get("locale", "C.UTF-8")
    if not isinstance(language, str) or not re.fullmatch(r"[a-zA-Z0-9_.@-]{1,48}", language):
        raise PolicyError("Invalid locale")
    try:
        original = locale.setlocale(locale.LC_TIME)
        locale.setlocale(locale.LC_TIME, language)
        locale.setlocale(locale.LC_TIME, original)
    except locale.Error as exc:
        raise PolicyError("Configured locale is not installed") from exc
    # The mutable published snapshot has lower precedence field by field. It
    # cannot contain authentication, power, account, session or executable policy.
    from .appearance import SnapshotStore
    snapshot, snap_wallpaper=SnapshotStore(root/"var/lib/pentad-greeter/appearance",root=root,owner=owner).read()
    wallpaper=a.get("wallpaper",snap_wallpaper)
    if wallpaper:
        wallpaper=appearance_path(wallpaper,root,owner)
    elif "wallpaper" not in a:
        builtin=root/"usr/share/pentad-greeter/emerald.jpg"
        if builtin.exists() or builtin.is_symlink():
            wallpaper=appearance_path(str(builtin),root,owner)
    if not isinstance(wallpaper,str):
        raise PolicyError("Invalid wallpaper snapshot")
    palette=a.get("palette",snapshot.get("palette",{}))
    validate_palette(palette)
    avatars=a.get("avatars",{})
    if not isinstance(avatars,dict) or len(avatars)>32 or any(not USERNAME.fullmatch(name) for name in avatars):
        raise PolicyError("Invalid administrator avatar map")
    avatars={name:appearance_path(value,root,owner,avatar=True) for name,value in avatars.items()}
    power = section("power").get("allow", [])
    if not isinstance(power, list) or not all(x in ("suspend", "reboot", "poweroff") for x in power):
        raise PolicyError("Invalid power policy")
    scheme=a.get("scheme","synced" if palette and snapshot else "")
    if scheme not in ("","dark","light","synced"):
        raise PolicyError("Invalid color scheme")
    if scheme=="synced": validate_palette(palette,required=True)
    def ident(name):
        value = defaults.get(name, "")
        if not isinstance(value, str) or len(value)>150 or any(not c.isprintable() for c in value):
            raise PolicyError("Invalid default selection")
        return value
    cursor = k.get("cursor_theme", "")
    if not isinstance(cursor,str) or (cursor and not XKB.fullmatch(cursor)):
        raise PolicyError("Invalid cursor theme")
    fill=a.get("fill",snapshot.get("fill","crop"))
    return Config(physical_layout=layout,variant=variant,options=options,locale_name=language,
                  clock_24h=display.get("clock_24h",snapshot.get("clock_24h",True)) is not False,
                  scheme=scheme,palette=palette,wallpaper=wallpaper,
                  fill=fill if fill in ("crop","fit","stretch","tile","center") else "crop",
                  tint=fraction(a.get("tint",snapshot.get("tint",.45)),.45),
                  blur=fraction(a.get("blur",snapshot.get("blur",.6)),.6),
                  default_user=ident("user"),default_session=ident("session"),
                  remember=defaults.get("remember",True) is not False,
                  allow_empty=auth.get("allow_empty_response") is True,
                  auto_start=auth.get("auto_start_pam") is True,timeout=bounded(auth.get("timeout_seconds"),45,10,180),
                  uid_min=bounded(defaults.get("uid_min"),1000,1,60000),uid_max=bounded(defaults.get("uid_max"),60000,1000,65533),
                  power=tuple(dict.fromkeys(power)),cursor_theme=cursor,cursor_size=bounded(k.get("cursor_size"),24,16,96),
                  avatars=avatars,clock_size=bounded(display.get("clock_size",snapshot.get("clock_size")),96,64,144),
                  show_date=display.get("show_date",snapshot.get("show_date",True)) is not False,
                  card_radius=bounded(a.get("card_radius",snapshot.get("card_radius")),16,12,36))


def validate_keymap(config, runner=subprocess.run):
    args = ["/usr/bin/xkbcli", "compile-keymap", "--rules", "evdev", "--model", "pc105", "--layout", config.physical_layout,
            "--variant", config.variant, "--options", config.options]
    try:
        result = runner(args, capture_output=True, timeout=15, check=False)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise PolicyError("Could not compile configured login keyboard") from exc
    if result.returncode or b"xkb_keymap" not in result.stdout:
        raise PolicyError("Configured login keyboard is invalid")


class Remember:
    """No plaintext auth data, only validated selection IDs; defaults override reads."""
    def __init__(self, directory=STATE, uid=None, enabled=True, *, trusted_root=Path("/"), trusted_owner=0):
        self.directory, self.uid, self.enabled = Path(directory), os.getuid() if uid is None else uid, enabled
        self.trusted_root, self.trusted_owner = Path(trusted_root), trusted_owner

    def safe_directory(self):
        # Installed parent is root-owned; the final dedicated greeter-owned directory
        # is deliberately separate from the root-owned appearance snapshot.
        info = self.directory.lstat()
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != self.uid or info.st_mode & 0o077:
            raise PolicyError("Unsafe remember directory")
        if not self.directory.is_absolute():
            raise PolicyError("State directory must be absolute")
        # No symlink traversal even for an administrator's alternate configuration.
        trusted(self.directory.parent,self.trusted_root,self.trusted_owner,directory=True)
        return self.directory

    def read(self):
        if not self.enabled:
            return {}
        try:
            path = self.safe_directory() / "choices.json"
            info = path.lstat()
            if not stat.S_ISREG(info.st_mode) or info.st_uid != self.uid or info.st_mode & 0o077 or info.st_size>1024 or info.st_nlink!=1:
                return {}
            fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
            with os.fdopen(fd,"rb") as file:
                opened = os.fstat(file.fileno())
                if (opened.st_dev, opened.st_ino) != (info.st_dev, info.st_ino):
                    return {}
                data = json.loads(file.read(1025))
            if not isinstance(data, dict): return {}
            return {k:v for k,v in data.items() if k in ("user","session","scheme") and isinstance(v,str) and len(v)<=150}
        except (OSError, ValueError, AttributeError):
            return {}

    def save(self, username, session, scheme):
        if not self.enabled:
            return False
        try:
            directory = self.safe_directory()
            path = directory / "choices.json"
            if path.exists() or path.is_symlink():
                info = path.lstat()
                if not stat.S_ISREG(info.st_mode) or info.st_uid != self.uid or info.st_mode & 0o077 or info.st_nlink!=1:
                    return False
            payload={"user":username,"session":session,"scheme":scheme}
            if not all(isinstance(v,str) and len(v)<=150 for v in payload.values()):
                return False
            fd,temp = tempfile.mkstemp(prefix=".choices-",dir=directory)
            try:
                with os.fdopen(fd,"w") as file:
                    json.dump(payload,file);file.flush();os.fsync(file.fileno())
                os.replace(temp,path)
            finally:
                Path(temp).unlink(missing_ok=True)
            return True
        except (OSError,ValueError):
            return False
