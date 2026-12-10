# Fortnite and other Easy Anti-Cheat games on Linux

Fortnite runs on Linux through Epic's own launcher, with Easy Anti-Cheat for Linux (version 2) in beta.
That anti-cheat installs no kernel driver. Instead it checks how the PC started, and closes the game at start
when something is missing. This page says what it checks, how Pentad shows it, and what to change.

## 1. Install the Epic Games Launcher

Open **Settings → Games → Game stores** (in the game hub: **Games**, then ≡) and press **Install** next to
Epic Games Launcher. Pentad downloads Epic's official Linux launcher (an AppImage) from
Epic's server, checks that it really is one, and adds it to your apps. Nothing needs a password.

The launcher is also on [launcher.epicgames.com](https://launcher.epicgames.com/). Epic tests it on Ubuntu, Debian
and Fedora; other distributions, Arch among them, may work but are not supported by Epic.

## 2. See what your PC is missing

Once the launcher is installed, **Game stores** shows an **Easy Anti-Cheat (Fortnite)** row, and `pentad doctor`
lists **Games with Easy Anti-Cheat (Fortnite)**. In the game hub, Fortnite's cover carries a red lock and its page a red
**Can't play yet** block, and Pentad shows a notice if you start it anyway.

| Check | What it needs | Where to change it |
| --- | --- | --- |
| Started with UEFI | The PC boots in UEFI mode, not legacy BIOS (CSM) | Firmware settings: CSM off |
| Secure Boot | Secure Boot on, not in Setup Mode | Firmware settings: Boot or Security |
| TPM 2.0 chip | A TPM 2.0 | Firmware settings: fTPM (AMD), PTT (Intel) or Security Device |
| IOMMU | IOMMU on | Firmware settings: IOMMU, VT-d or AMD-Vi |
| Kernel lockdown, signed modules only, kexec off | Set by a kernel made for Easy Anti-Cheat | The kernel (see below) |
| Kernel signed for Easy Anti-Cheat | A kernel signed with a key Epic trusts | The kernel (see below) |

The check reads only what an ordinary user can read. Whether the kernel's signature is one Epic trusts cannot be read
without root, so on distributions other than Arch's family Pentad does not judge the kernel.

## 3. The kernel

- **Ubuntu, Fedora and distributions built for gaming** (Bazzite, CachyOS) sign their kernels. There, turning on
  Secure Boot in the firmware settings is usually all that is left.
- **Arch, EndeavourOS, Manjaro and other Arch-based systems** ship a kernel that is not signed. Signing it yourself
  (for example with `sbctl`) is not enough: Easy Anti-Cheat accepts only keys it knows. The known way is CachyOS's
  kernel made for Easy Anti-Cheat (`linux-cachyos-eac`), signed with the *CachyOS EAC CA* key, which then has to be
  added to the firmware's list of allowed keys (db) and started straight from the firmware, not through GRUB.
  See CachyOS's [Secure Boot guide](https://wiki.cachyos.org/configuration/secure_boot_setup/).

### Adding a key to the firmware

Many boards with an AMI firmware (ASUS, Gigabyte, MSI) can add a key without clearing the ones already there:
**Boot → Secure Boot → Secure Boot Mode: Custom → Key Management → Authorized Signatures (db) → Append**, then a
certificate file from a FAT32 USB stick. The names differ between boards. Clearing the keys (Setup Mode) also works,
but then your own keys and Microsoft's have to be enrolled again, or Windows and some graphics cards stop starting.

## Careful

Changing Secure Boot keys and the boot chain can leave a PC that does not start. Before you change anything:
keep a USB stick with a live system at hand, note your firmware's current Secure Boot settings, and never turn
Secure Boot on before the kernel you start is signed with a key that is in the firmware's db.

Pentad never changes the firmware, the boot loader or the kernel by itself.
