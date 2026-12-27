"""Exec the trusted Cage kiosk with one validated keyboard group; no PAM or root helper."""
from __future__ import annotations

import os
import resource
import stat
import sys
from pathlib import Path

from . import policy

CAPABILITIES = {
    "backend": "cage",
    "physical_layout_at_launch": True,
    "physical_dynamic_layout": False,
    "single_active_output": True,
    "per_output_wallpaper": False,
    "display_power_idle": False,
    "output_mode_scale_transform": False,
    "vt_recovery": True,
}

def main():
    if len(sys.argv)!=1 or os.geteuid()==0 or not os.environ.get("GREETD_SOCK"):
        print("Pentad Greeter session requires the dedicated unprivileged greetd account.",file=sys.stderr)
        return 2
    try:
        config=policy.read_config()
        policy.validate_keymap(config)
        # Private XDG paths must be real and owned by this dedicated account.
        policy.Remember().safe_directory()
        resource.setrlimit(resource.RLIMIT_CORE,(0,0))
        policy.trusted(Path("/usr/bin/cage"),resolve=True)
        for key in ("GREETD_SOCK","XDG_RUNTIME_DIR"):
            if not os.environ.get(key,"").startswith("/"):
                raise policy.PolicyError("Missing greetd session environment")
        runtime=Path(os.environ["XDG_RUNTIME_DIR"])
        policy.trusted(runtime.parent,directory=True)
        info=runtime.lstat()
        if ".." in runtime.parts or not stat.S_ISDIR(info.st_mode) or info.st_uid!=os.getuid() or info.st_mode&0o077:
            raise policy.PolicyError("Unsafe greeter runtime directory")
        # Keep the seat/logind context from greetd; discard unrelated user environment,
        # Qt plugin and import injection, Python overrides, arbitrary PATH, and D-Bus addresses.
        keep=("GREETD_SOCK","XDG_RUNTIME_DIR","XDG_SEAT","XDG_VTNR","XDG_SESSION_ID")
        env={k:os.environ[k] for k in keep if k in os.environ}
        env.update({
            "PATH":"/usr/bin:/bin", "HOME":"/var/lib/pentad-greeter/state",
            "XDG_DATA_HOME":"/var/lib/pentad-greeter/state", "XDG_CONFIG_HOME":"/var/lib/pentad-greeter/state",
            "XDG_CACHE_HOME":"/var/lib/pentad-greeter/state", "LANG":config.locale_name,
            "XDG_SESSION_TYPE":"wayland", "XKB_DEFAULT_RULES":"evdev", "XKB_DEFAULT_MODEL":"pc105",
            "XKB_DEFAULT_LAYOUT":config.physical_layout, "XKB_DEFAULT_VARIANT":config.variant,
            "XKB_DEFAULT_OPTIONS":config.options, "QT_QPA_PLATFORM":"wayland",
            "QT_QUICK_CONTROLS_STYLE":"Basic","QML_DISABLE_DISK_CACHE":"1",
            "XCURSOR_SIZE":str(config.cursor_size),
        })
        if config.cursor_theme:
            env["XCURSOR_THEME"]=config.cursor_theme
        # Cage is the KMS/seat owner, not a display manager. Allow VT recovery (-s)
        # and use a single active output (-m last) instead of an illusory desktop-wide UI.
        os.execve("/usr/bin/cage",["/usr/bin/cage","-s","-m","last","--","/usr/bin/pentad-greeter"],env)
    except (policy.PolicyError,OSError,ValueError):
        print("Pentad Greeter kiosk preflight failed. Restore your original greetd command from a recovery TTY.",file=sys.stderr)
        return 2
