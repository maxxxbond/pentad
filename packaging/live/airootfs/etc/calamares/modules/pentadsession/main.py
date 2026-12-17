# SPDX-License-Identifier: GPL-3.0-only
"""Calamares job: the installed user's Pentad session (autologin and keyboard layout)."""

import os

import libcalamares


def pretty_name():
    return "Setting up the Pentad session"


def lua_string(value):
    return '"' + str(value).replace("\\", "\\\\").replace('"', '\\"') + '"'


def keyboard_config():
    """The Hyprland input block for the layout chosen on the keyboard page, or None."""
    gs = libcalamares.globalstorage
    layout = gs.value("keyboardLayout") or ""
    variant = gs.value("keyboardVariant") or ""
    if not layout:
        return None
    layouts, variants = [layout], [variant]
    # For a non-Latin layout the keyboard page adds a Latin one and a key to switch between them.
    extra = gs.value("keyboardAdditionalLayout") or ""
    if extra:
        layouts.append(extra)
        variants.append(gs.value("keyboardAdditionalVariant") or "")
    switcher = gs.value("keyboardGroupSwitcher") or ""
    fields = ["kb_layout = " + lua_string(",".join(layouts))]
    if any(variants):
        fields.append("kb_variant = " + lua_string(",".join(variants)))
    if extra and switcher:
        fields.append("kb_options = " + lua_string(switcher))
    return ("-- Keyboard layout chosen in the installer (Settings > Keyboard changes it).\n"
            "hl.config({ input = { " + ", ".join(fields) + " } })\n")


def run():
    gs = libcalamares.globalstorage
    # grubcfg (gsName in grubcfg.conf) asks global storage which bootloader is installed.
    gs.insert("pentadBootloader", "grub")
    root = gs.value("rootMountPoint")
    username = gs.value("username")
    if not root or not username:
        return ("Pentad session", "The installer has no target system or user name.")

    autologin = gs.value("autoLoginUser")
    if autologin:
        getty = os.path.join(root, "etc/systemd/system/getty@tty1.service.d")
        os.makedirs(getty, exist_ok=True)
        with open(os.path.join(getty, "autologin.conf"), "w") as conf:
            conf.write("[Service]\nExecStart=\n"
                       "ExecStart=-/usr/bin/agetty -o '-p -f -- \\\\u' --noclear --autologin "
                       + autologin + " %I $TERM\n")

    config = keyboard_config()
    if config:
        lua = os.path.join(root, "home", username, ".config/hypr/hyprland.lua")
        if os.path.isfile(lua):
            with open(lua, "a") as handle:
                handle.write("\n" + config)
            libcalamares.utils.target_env_call(["chown", username + ":", "/home/" + username + "/.config/hypr/hyprland.lua"])
        else:
            libcalamares.utils.warning("No Hyprland config for " + username + "; keyboard layout not set there.")
    return None
