# Live ISO

A bootable image to try Pentad from a USB stick, and to install it from there with a graphical installer. It is [EndeavourOS-ISO](https://github.com/endeavouros-team/EndeavourOS-ISO) with the Plasma desktop swapped for Hyprland and Pentad from the signed `[pentad]` repository. It boots into the live user, which starts Hyprland with Pentad on tty1; Pentad's welcome tour opens on the first start.

It needs a 64-bit PC with 4 GB of RAM and graphics with OpenGL ES 3.0 (Intel HD Graphics 2000, NVIDIA GeForce 8, AMD Radeon HD 2000 or newer), which Hyprland draws with. On older graphics, such as Intel GMA, the live session says so instead of starting.

Every release attaches `pentad-live-<version>.iso` and its `.sha256`. Write it to a USB stick with any image writer (`sudo dd if=pentad-live-<version>.iso of=/dev/sdX bs=4M status=progress oflag=sync`, Ventoy, Impression, balenaEtcher) and boot from it. Nothing on the computer's disks is changed; settings live in memory and are gone after a reboot.

## What is on it

- EndeavourOS's live base: kernel, firmware, Mesa, network and Bluetooth, the boot menus (UEFI and BIOS) with the "nomodeset" entry. NVIDIA cards run on Nouveau and NVK: the proprietary driver alone would take the ISO past GitHub's 2 GiB limit for release files.
- Hyprland with Hyprland's example config, Pentad's key bindings (`/usr/share/pentad/quickshell/defaults/hyprland-quickshell.lua`) and Pentad started with the session.
- Pentad, `pentad-quickshell`, the programs most of its widgets use, kitty, Nautilus, Firefox.
- The full list is [packages.x86_64](packages.x86_64).

## Installing

**Install Pentad** (in search, and offered in a notification once the live session is up) opens the installer, [Calamares](https://calamares.io) in Pentad's colours. It asks for the language and time zone, the keyboard layout, the disk (erase it, install alongside another system, or partition by hand; ext4, btrfs or XFS, optional encryption) and the user, then copies the live system to the disk. No network is needed for that. The result is Arch Linux on the EndeavourOS base with Hyprland and Pentad, updated with `sudo pacman -Syu` from the Arch, EndeavourOS and `[pentad]` repositories.

What the installer changes on the way:

- The live-only parts go: the live user, the installer, the live boot hooks, the virtual machine tools (kept inside a virtual machine), and the pacman keyring the image shares with every copy, which is made anew.
- GRUB boots it (UEFI and BIOS) and lists other systems it finds. The initramfs is built with mkinitcpio.
- Logging in on the first console starts Hyprland with Pentad; with "Log in automatically" chosen, that happens without the password. There is no graphical login screen yet.
- Hyprland gets the keyboard layout chosen in the installer (Pentad's Settings > Keyboard changes it later).
- To stay under 2 GiB the image leaves out manuals, documentation, C headers and some font weights. On the first start with a network, `pentad-complete-install.service` reinstalls the packages they belong to, with a full system update, and then turns itself off.

The installer's configuration is in [airootfs/etc/calamares](airootfs/etc/calamares); the step that takes out the live parts is [installed-cleanup.sh](airootfs/usr/share/pentad-live/installed-cleanup.sh).

When Hyprland cannot start (a virtual machine without 3D acceleration, a graphics card that needs `nomodeset`), the console stays on tty1 with the log path `/tmp/pentad-live-session.log`; `pentad-live-session` starts the session again.

## Build

The [Live ISO workflow](../../.github/workflows/live-iso.yml) builds it in an `archlinux` container and boots the result in QEMU with [smoke-test.py](smoke-test.py). The smoke test checks the live user's login and Hyprland separately, then requires the running shell's `pentad ping` reply in normal mode, including after a 30-second warm-up, and then that the installer starts and stays running. On a tagged run, it also compares the installed package version in the guest with the tag so the workflow cannot attach an image carrying a different version. It keeps screenshots and logs as an artifact; it does not test individual widgets or hardware. It runs for releases: from the release workflow with the new tag, or by hand (Actions → Live ISO) with an existing tag; either way the ISO and its checksum are attached to that release. Run by hand with an empty tag, it builds a test ISO from the chosen branch and keeps it as a workflow artifact for a week.

To build it yourself, as root on Arch Linux:

```sh
sudo packaging/live/prepare-host.sh                       # archiso, and the EndeavourOS and [pentad] keys for pacman
sudo packaging/live/build-calamares.sh /var/tmp/pentad-live/packages   # the installer package, 10-20 minutes
sudo packaging/live/build.sh out/                         # about 15 GB of space in /var/tmp, 20-40 minutes
```

On EndeavourOS `prepare-host.sh` only adds the `[pentad]` key. `PENTAD_LIVE_WORK` moves the work folder, `PENTAD_LIVE_VERSION` sets the version in the file name, `PENTAD_LIVE_REPOSITORY` points at another `[pentad]` repository (signed with the same key).

## Files

- `eos-ref`: the EndeavourOS-ISO commit the image is built on. Moving to a newer one is a one-line change; read EndeavourOS's CHANGELOG first.
- `build.sh`: fetches that commit, replaces the package list, the live user and the KDE-only steps, adds `[pentad]`, renames the image and boot entries, and runs EndeavourOS's `mkarchiso`.
- `customize.sh`: runs inside the image before it is packed (EndeavourOS's `run_before_squashfs.sh`): keys, locale, the Hyprland config for new users, the live user, the installer.
- `calamares/PKGBUILD`, `build-calamares.sh`: the installer package. Arch has no Calamares package, so the image builds one from EndeavourOS's Calamares fork, which follows current Arch; the configuration is Pentad's own.
- `airootfs/`: files copied into the image: the live user's `.bash_profile`, `pentad-live-session`, the Pentad block of the Hyprland config, the installer's configuration and branding, and what the installer runs in the new system.
- `prepare-host.sh`, `smoke-test.py`: build host setup and the QEMU check.

EndeavourOS-ISO is GPL-3.0; `customize.sh` is adapted from its `run_before_squashfs.sh`. Calamares is GPL-3.0-or-later. EndeavourOS is a trademark of its project; this image is not an official EndeavourOS release.
