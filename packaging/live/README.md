# Live ISO

A bootable image to try Pentad from a USB stick without installing anything. It is [EndeavourOS-ISO](https://github.com/endeavouros-team/EndeavourOS-ISO) with the Plasma desktop swapped for Hyprland and Pentad from the signed `[pentad]` repository. It boots into the live user, which starts Hyprland with Pentad on tty1; Pentad's welcome tour opens on the first start.

It needs a 64-bit PC with 4 GB of RAM and graphics with OpenGL ES 3.0 (Intel HD Graphics 2000, NVIDIA GeForce 8, AMD Radeon HD 2000 or newer), which Hyprland draws with. On older graphics, such as Intel GMA, the live session says so instead of starting.

Every release attaches `pentad-live-<version>.iso` and its `.sha256`. Write it to a USB stick with any image writer (`sudo dd if=pentad-live-<version>.iso of=/dev/sdX bs=4M status=progress oflag=sync`, Ventoy, Impression, balenaEtcher) and boot from it. Nothing on the computer's disks is changed; settings live in memory and are gone after a reboot.

## What is on it

- EndeavourOS's live base: kernel, firmware, Mesa, network and Bluetooth, the boot menus (UEFI and BIOS) with the "nomodeset" entry. NVIDIA cards run on Nouveau and NVK: the proprietary driver alone would take the ISO past GitHub's 2 GiB limit for release files.
- Hyprland with Hyprland's example config, Pentad's key bindings (`/usr/share/pentad/quickshell/defaults/hyprland-quickshell.lua`) and Pentad started with the session.
- Pentad, `pentad-quickshell`, the programs most of its widgets use, kitty, Nautilus, Firefox.
- The full list is [packages.x86_64](packages.x86_64).

There is no installer on the image yet: it is for trying Pentad. To keep it, install Arch or EndeavourOS and run the one-command installer from the main README.

When Hyprland cannot start (a virtual machine without 3D acceleration, a graphics card that needs `nomodeset`), the console stays on tty1 with the log path `/tmp/pentad-live-session.log`; `pentad-live-session` starts the session again.

## Build

The [Live ISO workflow](../../.github/workflows/live-iso.yml) builds it in an `archlinux` container and boots the result in QEMU with [smoke-test.py](smoke-test.py). The smoke test checks the live user's login and Hyprland separately, then requires the running shell's `pentad ping` reply in normal mode, including after a 30-second warm-up. It keeps screenshots and logs as an artifact; it does not test individual widgets or hardware. It runs only for releases: from the release workflow with the new tag, or by hand (Actions → Live ISO) with an existing tag. Either way the ISO and its checksum are attached to that release.

To build it yourself, as root on Arch Linux:

```sh
sudo packaging/live/prepare-host.sh   # archiso, and the EndeavourOS and [pentad] keys for pacman
sudo packaging/live/build.sh out/     # about 15 GB of space in /var/tmp, 20-40 minutes
```

On EndeavourOS `prepare-host.sh` only adds the `[pentad]` key. `PENTAD_LIVE_WORK` moves the work folder, `PENTAD_LIVE_VERSION` sets the version in the file name, `PENTAD_LIVE_REPOSITORY` points at another `[pentad]` repository (signed with the same key).

## Files

- `eos-ref`: the EndeavourOS-ISO commit the image is built on. Moving to a newer one is a one-line change; read EndeavourOS's CHANGELOG first.
- `build.sh`: fetches that commit, replaces the package list, the live user and the KDE-only steps, adds `[pentad]`, renames the image and boot entries, and runs EndeavourOS's `mkarchiso`.
- `customize.sh`: runs inside the image before it is packed (EndeavourOS's `run_before_squashfs.sh`): keys, locale, the live user, its Hyprland config.
- `airootfs/`: files copied into the image: the live user's `.bash_profile`, `pentad-live-session`, the Pentad block of the Hyprland config.
- `prepare-host.sh`, `smoke-test.py`: build host setup and the QEMU check.

EndeavourOS-ISO is GPL-3.0; `customize.sh` is adapted from its `run_before_squashfs.sh`. EndeavourOS is a trademark of its project; this image is not an official EndeavourOS release.
