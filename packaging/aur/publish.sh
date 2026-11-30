#!/usr/bin/env bash
# Publishes one AUR package from packaging/aur/<package>/PKGBUILD at the given version.
#   packaging/aur/publish.sh pentad 0.2.0
#   packaging/aur/publish.sh pentad-git 0.2.0
# Runs as root in an archlinux:base-devel container (the release workflow does this). It sets pkgver and
# pkgrel=1, fills in checksums, builds the package to prove it works, regenerates .SRCINFO and pushes both
# files to ssh://aur@aur.archlinux.org/<package>.git. AUR_SSH_PRIVATE_KEY holds the key registered on the
# AUR account. AUR_REMOTE overrides the remote (tests), AUR_DRY_RUN=1 stops before the push.
set -euo pipefail

fail() { printf 'publish.sh: %s\n' "$1" >&2; exit 1; }

[ "$#" -eq 2 ] || fail 'usage: packaging/aur/publish.sh <package> <version>'
package=$1
version=$2
here=$(cd -- "$(dirname -- "$0")" && pwd)
[ -f "$here/$package/PKGBUILD" ] || fail "no PKGBUILD for $package in $here"
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "not a release version: $version"
[ "$(id -u)" -eq 0 ] || fail 'run this as root in an Arch container; makepkg itself runs as an unprivileged user'
remote=${AUR_REMOTE:-ssh://aur@aur.archlinux.org/$package.git}

pacman -Syu --noconfirm --needed base-devel git openssh pacman-contrib nodejs >/dev/null

if [ -z "${AUR_REMOTE:-}" ]; then
  [ -n "${AUR_SSH_PRIVATE_KEY:-}" ] || fail 'AUR_SSH_PRIVATE_KEY is empty'
  install -d -m 700 /root/.ssh
  printf '%s\n' "$AUR_SSH_PRIVATE_KEY" > /root/.ssh/aur
  chmod 600 /root/.ssh/aur
  ssh-keyscan -t ed25519 aur.archlinux.org > /root/.ssh/known_hosts 2>/dev/null
  [ -s /root/.ssh/known_hosts ] || fail 'could not read the host key of aur.archlinux.org'
  export GIT_SSH_COMMAND='ssh -i /root/.ssh/aur -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes'
fi

work=$(mktemp -d)
chmod 755 "$work"  # the unprivileged builder has to reach $work/build
trap 'rm -rf "$work"' EXIT
# Cloning a package that does not exist yet gives an empty repository; the first push creates it.
git clone -q "$remote" "$work/aur"

# Build in a copy owned by an unprivileged user; only PKGBUILD and .SRCINFO go back to the AUR.
id builder >/dev/null 2>&1 || useradd -m builder
build=$work/build
mkdir "$build"
cp "$here/$package/PKGBUILD" "$build/PKGBUILD"
sed -i -e "s/^pkgver=.*/pkgver=$version/" -e 's/^pkgrel=.*/pkgrel=1/' "$build/PKGBUILD"
chown -R builder: "$build"
su builder -s /bin/bash -c "cd '$build' && updpkgsums && makepkg --nodeps --noconfirm && makepkg --printsrcinfo > .SRCINFO"
cp "$build/PKGBUILD" "$build/.SRCINFO" "$work/aur/"

cd "$work/aur"
git add PKGBUILD .SRCINFO
if git diff --cached --quiet; then
  echo "$package is already up to date on the AUR"
  exit 0
fi
pkgver=$(sed -n 's/^\tpkgver = //p' .SRCINFO)
git -c user.name="${AUR_GIT_NAME:-maxxxbond}" \
  -c user.email="${AUR_GIT_EMAIL:-190284497+maxxxbond@users.noreply.github.com}" \
  commit -q -m "Update to $pkgver"
if [ "${AUR_DRY_RUN:-}" = 1 ]; then
  git show --stat HEAD
  exit 0
fi
git push -q origin HEAD:master
echo "Published $package $pkgver to the AUR"
