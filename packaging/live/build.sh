#!/usr/bin/env bash
# Builds the Pentad live image: an ISO that boots from a USB stick straight into Hyprland with Pentad,
# without installing anything. It is EndeavourOS-ISO (the commit in eos-ref) with the Plasma desktop swapped
# for Hyprland and Pentad from the signed [pentad] repository.
#
#   sudo packaging/live/build.sh [OUT_DIR]
#
# The image carries Pentad's graphical installer (Calamares). Its package is built first with
# packaging/live/build-calamares.sh; PENTAD_LIVE_PACKAGES names the folder with it (default: $work/packages).
#
# Runs as root on Arch Linux or EndeavourOS with archiso, git and squashfs-tools installed. The host's pacman
# keyring has to trust the EndeavourOS and [pentad] keys, because the packages are installed with it;
# packaging/live/prepare-host.sh sets that up in a fresh Arch container. README.md in this folder has the rest.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
repo_root=$(cd -- "$here/../.." && pwd)
out=$(realpath -m -- "${1:-$here/out}")
work=${PENTAD_LIVE_WORK:-/var/tmp/pentad-live}
eos_url=${PENTAD_LIVE_EOS_URL:-https://github.com/endeavouros-team/EndeavourOS-ISO}
eos_ref=$(tr -d '[:space:]' < "$here/eos-ref")
repository=${PENTAD_LIVE_REPOSITORY:-https://maxxxbond.github.io/pentad}
packages=${PENTAD_LIVE_PACKAGES:-$work/packages}
version=${PENTAD_LIVE_VERSION:-$(sed -n 's/^ *"version": "\([^"]*\)",$/\1/p' "$repo_root/package.json")}

[ "$(id -u)" -eq 0 ] || { echo 'Run this as root: mkarchiso needs it.' >&2; exit 1; }
for tool in git mksquashfs xorriso; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Missing $tool: install archiso, git and squashfs-tools." >&2; exit 1; }
done

profile=$work/profile
compgen -G "$packages/calamares-[0-9]*.pkg.tar.zst" >/dev/null \
  || { echo "No Calamares package in $packages: run packaging/live/build-calamares.sh first." >&2; exit 1; }
packages=$(realpath -- "$packages")
rm -rf -- "$profile"
mkdir -p -- "$profile" "$out"

echo "==> EndeavourOS-ISO at $eos_ref"
git -C "$profile" init -q
git -C "$profile" fetch -q --depth 1 "$eos_url" "$eos_ref"
git -C "$profile" checkout -q FETCH_HEAD

echo '==> Swapping Plasma for Hyprland and Pentad'
# The Plasma live user's skel, the root theme and the KDE-only build steps are not used here.
rm -rf -- "$profile/airootfs/root/endeavouros-skel-liveuser" "$profile/airootfs/root/root-theme" \
  "$profile/airootfs/root/liveuser.png" "$profile/prepare.sh" "$profile/prepare_auto.sh" "$profile/profiledef.sh_auto"
install -m 644 "$here/packages.x86_64" "$profile/packages.x86_64"
install -m 755 "$here/customize.sh" "$profile/run_before_squashfs.sh"
cp -a "$here/airootfs/." "$profile/airootfs/"
install -Dm 644 "$repo_root/packaging/pacman/pentad.asc" "$profile/airootfs/usr/share/pentad-live/pentad.asc"
# Locally built packages, installed by customize.sh: the installer.
install -d "$profile/airootfs/root/packages"
install -m 644 "$packages"/calamares-[0-9]*.pkg.tar.zst "$profile/airootfs/root/packages/"
sed -i "s|\${PENTAD_VERSION}|$version|g" "$profile/airootfs/etc/calamares/branding/pentad/branding.desc"
chmod +x "$profile/mkarchiso"

# [pentad] for the build and for pacman in the live system.
for conf in "$profile/pacman.conf" "$profile/airootfs/etc/pacman.conf"; do
  printf '\n[pentad]\nServer = %s/$arch\n' "$repository" >> "$conf"
done

# Names on the ISO and in the boot menus.
sed -i \
  -e 's|^iso_name=.*|iso_name="pentad-live"|' \
  -e 's|^iso_label=.*|iso_label="PENTAD_$(date +%Y%m)"|' \
  -e 's|^iso_publisher=.*|iso_publisher="Pentad <https://github.com/maxxxbond/pentad>"|' \
  -e 's|^iso_application=.*|iso_application="Pentad live system (EndeavourOS base)"|' \
  -e "s|^iso_version=.*|iso_version=\"$version\"|" \
  "$profile/profiledef.sh"
for file in /usr/bin/pentad-live-session /usr/bin/pentad-install /usr/bin/pentad-live-hint \
  /usr/share/pentad-live/installed-cleanup.sh /usr/lib/pentad-live/complete-install /usr/lib/pentad-live/session-start; do
  sed -i "s|^)\$|  [\"$file\"]=\"0:0:755\"\\n)|" "$profile/profiledef.sh"
done
sed -i -e 's/^MENU TITLE .*/MENU TITLE Pentad live/' -e '/^MENU LABEL/s/EndeavourOS/Pentad live/' "$profile/syslinux/"*.cfg
sed -i '/^title/s/EndeavourOS/Pentad live/' "$profile/efiboot/loader/entries/"*.conf
# The proprietary NVIDIA driver alone would push the ISO past GitHub's 2 GiB asset limit, so the image has
# Nouveau and NVK only, and the boot entries for the proprietary driver go.
rm -f "$profile/efiboot/loader/entries/archiso-x86_64-linux-nv.conf"
sed -i '/^# Nvidia propritary/,/^# Fallback/{/^# Fallback/!d}' "$profile/syslinux/archiso_sys-linux.cfg"
! grep -q 'nvidia=1' "$profile/syslinux/archiso_sys-linux.cfg" || { echo 'NVIDIA boot entry still in the BIOS menu.' >&2; exit 1; }

echo "==> Building the ISO (Pentad $version)"
cd "$profile"
./mkarchiso -v -o "$out" .
echo "==> Done:"
ls -l "$out"
