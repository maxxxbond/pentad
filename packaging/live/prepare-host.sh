#!/usr/bin/env bash
# Prepares a fresh Arch Linux system or container (as root) for build.sh: installs archiso and teaches pacman
# the EndeavourOS and [pentad] signing keys and the EndeavourOS mirror list, which the ISO's pacman.conf uses.
# The release workflow runs it in an archlinux container; on EndeavourOS only the [pentad] key part is needed.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
repo_root=$(cd -- "$here/../.." && pwd)
mirror=${PENTAD_LIVE_EOS_MIRROR:-https://mirror.alpix.eu/endeavouros/repo}

pacman -Syu --noconfirm --needed archiso git squashfs-tools libarchive gnupg curl
pacman-key --init
pacman-key --populate archlinux

if ! pacman -Q endeavouros-keyring endeavouros-mirrorlist >/dev/null 2>&1; then
  echo "==> EndeavourOS keys and mirror list from $mirror"
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  curl -fsSL -o "$tmp/endeavouros.db" "$mirror/endeavouros/x86_64/endeavouros.db"
  # The keyring package is signed with the keys it carries: trust them over HTTPS once, then let pacman
  # install both packages normally, with signature checks.
  entry=$(bsdtar -tf "$tmp/endeavouros.db" | sed -n 's|^\(endeavouros-keyring-[^/]*\)/$|\1|p' | head -n 1)
  [ -n "$entry" ] || { echo 'endeavouros-keyring is not in the EndeavourOS database.' >&2; exit 1; }
  file=$(bsdtar -xOf "$tmp/endeavouros.db" "$entry/desc" | awk 'previous == "%FILENAME%" { print; exit } { previous = $0 }')
  curl -fsSL -o "$tmp/keyring.pkg" "$mirror/endeavouros/x86_64/$file"
  bsdtar -xf "$tmp/keyring.pkg" -C "$tmp" usr/share/pacman/keyrings
  cp "$tmp/usr/share/pacman/keyrings/"* /usr/share/pacman/keyrings/
  pacman-key --populate endeavouros
  printf '\n[endeavouros]\nSigLevel = PackageRequired\nServer = %s/$repo/$arch\n' "$mirror" >> /etc/pacman.conf
  pacman -Sy --noconfirm --overwrite '/usr/share/pacman/keyrings/*' endeavouros-keyring endeavouros-mirrorlist
fi

echo '==> [pentad] signing key'
fingerprint=$(gpg --with-colons --show-keys "$repo_root/packaging/pacman/pentad.asc" | awk -F: '$1 == "fpr" { print $10; exit }')
pacman-key --add "$repo_root/packaging/pacman/pentad.asc"
pacman-key --lsign-key "$fingerprint"
