#!/bin/bash
# Runs inside the newly installed system (the installer's "Removing the live session" step). The installer
# copies the live image as it is; this takes out what only the live session needs, so the result is a
# plain Arch-based system (EndeavourOS base) with Hyprland and Pentad.
set -uo pipefail

echo '---> pacman keyring of its own: the live image shares one with every other copy'
rm -rf /etc/pacman.d/gnupg
pacman-key --init
pacman-key --populate archlinux endeavouros
fingerprint=$(gpg --with-colons --show-keys /usr/share/pentad-live/pentad.asc | awk -F: '$1 == "fpr" { print $10; exit }')
pacman-key --add /usr/share/pentad-live/pentad.asc
pacman-key --lsign-key "$fingerprint"
# pacman-key leaves a gpg-agent running inside the new system, which keeps its disk busy at unmount.
gpgconf --homedir /etc/pacman.d/gnupg --kill all

echo '---> Arch mirror list: keep the live one when it has servers, otherwise the worldwide Arch mirrors'
if ! grep -q '^Server' /etc/pacman.d/mirrorlist 2>/dev/null; then
  printf 'Server = %s\n' 'https://geo.mirror.pkgbuild.com/$repo/os/$arch' 'https://fastly.mirror.pkgbuild.com/$repo/os/$arch' \
    > /etc/pacman.d/mirrorlist
fi

echo '---> Kernel in /boot and its initramfs preset (the ISO keeps the kernel outside the image)'
for modules in /usr/lib/modules/*/; do
  [ -f "$modules/vmlinuz" ] && [ -f "$modules/pkgbase" ] || continue
  pkgbase=$(< "$modules/pkgbase")
  install -Dm644 "$modules/vmlinuz" "/boot/vmlinuz-$pkgbase"
  preset=/etc/mkinitcpio.d/$pkgbase.preset
  if [ ! -f "$preset" ] || grep -q archiso "$preset"; then
    install -Dm644 /dev/null "$preset"
    sed "s|%PKGBASE%|$pkgbase|g" /usr/share/mkinitcpio/hook.preset > "$preset"
  fi
  echo "    $pkgbase: $(basename "$modules")"
done

echo '---> Live session, installer and live boot packages'
# Without the archiso drop-in first, removing mkinitcpio-archiso would rebuild the initramfs with live hooks.
rm -f /etc/mkinitcpio.conf.d/archiso.conf /etc/mkinitcpio-archiso.conf
# A virtual machine keeps its guest tools.
keep=
case "$(systemd-detect-virt 2>/dev/null)" in
  kvm | qemu) keep='qemu-guest-agent spice-vdagent' ;;
  oracle) keep='virtualbox-guest-utils' ;;
  vmware) keep='open-vm-tools xf86-input-vmmouse' ;;
esac
live_packages=()
# The EndeavourOS base holds its dracut packages (HoldPkg), which --noconfirm would refuse to remove.
sed -i -E 's/^HoldPkg[[:space:]]*=.*/HoldPkg = pacman glibc/' /etc/pacman.conf
# dracut comes with the EndeavourOS base, but the initramfs is built with mkinitcpio. While dracut is
# installed, the installer's GRUB step writes dracut-style LUKS options (rd.luks.uuid) that mkinitcpio's
# encrypt hook ignores, and an encrypted system cannot open its root.
for package in calamares dracut kernel-install-for-dracut eos-dracut mkinitcpio-archiso memtest86+ memtest86+-efi edk2-shell syslinux \
  qemu-guest-agent spice-vdagent virtualbox-guest-utils open-vm-tools xf86-input-vmmouse; do
  [[ " $keep " == *" $package "* ]] && continue
  pacman -Qq "$package" >/dev/null 2>&1 && live_packages+=("$package")
done
[ "${#live_packages[@]}" -eq 0 ] || pacman -Rns --noconfirm "${live_packages[@]}" || pacman -Rdd --noconfirm "${live_packages[@]}"
if command -v dracut >/dev/null; then
  echo 'dracut is still installed: an encrypted system would not boot.' >&2
  exit 1
fi

rm -rf /etc/calamares /usr/share/applications/pentad-install.desktop /usr/bin/pentad-install \
  /usr/bin/pentad-live-session /etc/sudoers.d/g_wheel /etc/systemd/system/getty@tty1.service.d \
  /etc/systemd/journald.conf.d/volatile-storage.conf /etc/systemd/logind.conf.d/do-not-suspend.conf \
  /etc/mkinitcpio.conf.d/archiso.conf /etc/mkinitcpio-archiso.conf /etc/initcpio \
  /var/lib/NetworkManager/NetworkManager.state /etc/motd /version
find /root -mindepth 1 -delete
# Services the live image starts on its own: the installer enables the ones the installed system needs.
find /etc/systemd/system/multi-user.target.wants -mindepth 1 -delete 2>/dev/null || true
systemctl set-default multi-user.target

echo '---> On the first start with a network: put back what the live image leaves out'
install -Dm644 /dev/null /var/lib/pentad/complete-install
systemctl enable pentad-complete-install.service

rm -rf /usr/share/pentad-live
echo '---> Live session removed'
