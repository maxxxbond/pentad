#!/usr/bin/env bash
# Builds the Calamares package for the live ISO (packaging/live/calamares/PKGBUILD) into OUT_DIR, where
# build.sh picks it up. Runs as root on Arch Linux; makepkg itself runs as an unprivileged build user.
#
#   sudo packaging/live/build-calamares.sh OUT_DIR
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
out=$(realpath -m -- "${1:?Usage: build-calamares.sh OUT_DIR}")

[ "$(id -u)" -eq 0 ] || { echo 'Run this as root: it installs the build dependencies.' >&2; exit 1; }

# shellcheck source=/dev/null
# shellcheck disable=SC2154  # set by the PKGBUILD
deps=$(source "$here/calamares/PKGBUILD"; printf '%s\n' "${depends[@]}" "${makedepends[@]}")
# shellcheck disable=SC2086
pacman -S --noconfirm --needed base-devel $deps

id calamares-build >/dev/null 2>&1 || useradd -r -m -d /var/tmp/calamares-build calamares-build
work=$(runuser -u calamares-build -- mktemp -d /var/tmp/calamares-build/pkg.XXXXXX)
cp "$here/calamares/PKGBUILD" "$work/"
chown -R calamares-build: "$work"
runuser -u calamares-build -- bash -c 'cd "$1" && MAKEFLAGS="-j$(nproc)" makepkg --nodeps --noconfirm' _ "$work"

mkdir -p -- "$out"
cp -- "$work"/calamares-[0-9]*.pkg.tar.zst "$out/"
rm -rf -- "$work"
ls -l -- "$out"
