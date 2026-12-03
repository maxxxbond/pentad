#!/usr/bin/env bash
# Builds the signed pacman repository [pentad] for one release into a directory that GitHub Pages serves.
#   packaging/pacman/build-repo.sh 0.2.0 PKGBUILD site
# PKGBUILD is the release package's PKGBUILD as it was at that tag (packaging/aur/pentad/PKGBUILD there), so an
# older release still builds with the steps it shipped with. The result in site/:
#   site/x86_64/pentad.db, pentad.files (+ .sig)  the repository database, signed
#   site/x86_64/pentad-<version>-<rel>-x86_64.pkg.tar.zst (+ .sig)  the package, signed
#   site/pentad.asc  the public signing key, site/index.html  how to add the repository
# Runs as root in an archlinux:base-devel container (the release workflow does this). PACMAN_GPG_PRIVATE_KEY
# holds the armored private signing key; its fingerprint must match packaging/pacman/pentad.asc, so a wrong key
# never signs a release. PACMAN_UNSIGNED=1 skips signing (the Packaging check). SRCDEST works as in makepkg.
set -euo pipefail

fail() { printf 'build-repo.sh: %s\n' "$1" >&2; exit 1; }

[ "$#" -eq 3 ] || fail 'usage: packaging/pacman/build-repo.sh <version> <PKGBUILD> <site directory>'
version=$1
pkgbuild=$(realpath -- "$2")
site=$3
here=$(cd -- "$(dirname -- "$0")" && pwd)
repo=pentad
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "not a release version: $version"
[ -f "$pkgbuild" ] || fail "no PKGBUILD at $2"
[ "$(id -u)" -eq 0 ] || fail 'run this as root in an Arch container; makepkg itself runs as an unprivileged user'

pacman -Syu --noconfirm --needed base-devel pacman-contrib nodejs rust >/dev/null

work=$(mktemp -d)
chmod 755 "$work"  # the unprivileged builder has to reach $work/build
trap 'rm -rf "$work"' EXIT

# Signing key first, so a missing or wrong key fails before a long build.
fingerprint=
if [ "${PACMAN_UNSIGNED:-}" != 1 ]; then
  [ -n "${PACMAN_GPG_PRIVATE_KEY:-}" ] || fail 'PACMAN_GPG_PRIVATE_KEY is empty'
  [ -f "$here/pentad.asc" ] || fail "the public key $here/pentad.asc is missing"
  export GNUPGHOME=$work/gnupg
  install -d -m 700 "$GNUPGHOME"
  printf '%s\n' "$PACMAN_GPG_PRIVATE_KEY" | gpg --batch --quiet --import
  fingerprint=$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')
  expected=$(gpg --batch --with-colons --show-keys "$here/pentad.asc" | awk -F: '$1 == "fpr" { print $10; exit }')
  [ -n "$fingerprint" ] || fail 'PACMAN_GPG_PRIVATE_KEY holds no secret key'
  [ "$fingerprint" = "$expected" ] || fail "the signing key $fingerprint is not the published key $expected"
fi
sign() { gpg --batch --yes --quiet --pinentry-mode loopback --local-user "$fingerprint" --detach-sign --no-armor "$1"; }

# Build in a copy owned by an unprivileged user, as publish.sh does for the AUR.
id builder >/dev/null 2>&1 || useradd -m builder
build=$work/build
mkdir "$build"
cp "$pkgbuild" "$build/PKGBUILD"
sed -i -e "s/^pkgver=.*/pkgver=$version/" -e 's/^pkgrel=.*/pkgrel=1/' "$build/PKGBUILD"
chown -R builder: "$build"
su builder -s /bin/bash -c "cd '$build' && updpkgsums && makepkg --nodeps --noconfirm"

arch=$(sed -n 's/^CARCH="\(.*\)"$/\1/p' /etc/makepkg.conf)
[ -n "$arch" ] || arch=$(uname -m)
packages=("$build"/"$repo"-"$version"-*.pkg.tar.zst)
[ -f "${packages[0]}" ] || fail "makepkg left no package in $build"

rm -rf "$site"
install -d "$site/$arch"
cp "${packages[@]}" "$site/$arch/"
cd "$site/$arch"
for package in *.pkg.tar.zst; do
  [ -z "$fingerprint" ] || sign "$package"
done
repo-add --quiet "$repo.db.tar.gz" ./*.pkg.tar.zst
# repo-add links pentad.db to pentad.db.tar.gz; Pages serves files, so keep real copies under both names.
for name in db files; do
  rm -f "$repo.$name"
  cp "$repo.$name.tar.gz" "$repo.$name"
  if [ -n "$fingerprint" ]; then
    sign "$repo.$name.tar.gz"
    cp "$repo.$name.tar.gz.sig" "$repo.$name.sig"
  fi
done
rm -f ./*.old ./*.old.sig
cd - >/dev/null

[ "${PACMAN_UNSIGNED:-}" = 1 ] || cp "$here/pentad.asc" "$site/pentad.asc"
sed -e "s/@VERSION@/$version/g" -e "s/@FINGERPRINT@/${fingerprint:-unsigned}/g" "$here/index.html" > "$site/index.html"
echo "Built [$repo] $version for $arch:"
ls -l "$site" "$site/$arch"
