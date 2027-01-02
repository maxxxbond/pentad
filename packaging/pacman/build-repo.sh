#!/usr/bin/env bash
# Builds the signed pacman repository [pentad] into a directory that GitHub Pages serves.
#   packaging/pacman/build-repo.sh 0.2.0 PKGBUILD site   a release: builds pentad 0.2.0 with PKGBUILD
#   PACMAN_RELEASE_TAG=v0.2.0 packaging/pacman/build-repo.sh --refresh site
#                                                       pentad from that release, pentad-quickshell renewed
# PKGBUILD is the release package's PKGBUILD as it was at that tag (packaging/aur/pentad/PKGBUILD there), so an
# older release still builds with the steps it shipped with.
#
# Both modes also provide pentad-quickshell (packaging/pacman/quickshell/PKGBUILD) for the qt6-base that Arch has
# right now: Quickshell uses private Qt APIs and has to be rebuilt for every Qt release. Its pkgrel comes from
# the Qt version (6.12.1 gives 61201), so a Qt update always produces a newer package. When the published
# repository already holds that exact build, it is reused instead of built again. --refresh exits with 3 when
# nothing changed (or the release has no package yet), so the scheduled workflow skips the deployment.
# Both modes also provide pentad-tools (packaging/pacman/tools/PKGBUILD), which the pentad package depends on.
#
# The result in site/:
#   site/x86_64/pentad.db, pentad.files (+ .sig)  the repository database, signed
#   site/x86_64/<package>.pkg.tar.zst (+ .sig)    pentad, pentad-tools and pentad-quickshell, plus pinned Capture when enabled, signed
#   site/pentad.asc, site/install.sh, site/index.html  the key, the one-command installer, how to use it
# Runs as root in an archlinux:base-devel container (the workflows do this). PACMAN_GPG_PRIVATE_KEY holds the
# armored private signing key; its fingerprint must match packaging/pacman/pentad.asc, so a wrong key never signs
# a release. The key is taken out of the environment at the start and imported only for signing, after every
# build, and makepkg runs with a clean environment, so no PKGBUILD can read it. PACMAN_UNSIGNED=1 skips signing
# (the Packaging check). SRCDEST works as in makepkg. PACMAN_REPO_URL is the published repository (default
# https://maxxxbond.github.io/pentad); PACMAN_RELEASE_URL is where releases are downloaded from (default
# https://github.com/maxxxbond/pentad/releases/download).
set -euo pipefail

# Keep the secret out of the environment before even the first package-manager call.
signing_key=${PACMAN_GPG_PRIVATE_KEY:-}
unset PACMAN_GPG_PRIVATE_KEY

fail() { printf 'build-repo.sh: %s\n' "$1" >&2; exit 1; }
usage='usage: packaging/pacman/build-repo.sh <version> <PKGBUILD> <site> | --refresh <site>'

refresh=
if [ "${1:-}" = --refresh ]; then
  [ "$#" -eq 2 ] || fail "$usage"
  refresh=1
  site=$2
else
  [ "$#" -eq 3 ] || fail "$usage"
  version=$1
  pkgbuild=$(realpath -- "$2")
  site=$3
  [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "not a release version: $version"
  [ -f "$pkgbuild" ] || fail "no PKGBUILD at $2"
fi
here=$(cd -- "$(dirname -- "$0")" && pwd)
# The packages are put together inside $work, so a relative site has to be resolved before anything changes directory.
site=$(realpath -m -- "$site")
repo=pentad
published=${PACMAN_REPO_URL:-https://maxxxbond.github.io/pentad}
[ "$(id -u)" -eq 0 ] || fail 'run this as root in an Arch container; makepkg itself runs as an unprivileged user'

pacman -Syu --noconfirm --needed base-devel pacman-contrib git >/dev/null

work=$(mktemp -d)
chmod 755 "$work"  # the unprivileged builder has to reach the build directories in $work
trap 'rm -rf "$work"' EXIT
arch=$(sed -n 's/^CARCH="\(.*\)"$/\1/p' /etc/makepkg.conf)
[ -n "$arch" ] || arch=$(uname -m)
# shellcheck source=packaging/pacman/capture-pin.sh
source "$here/capture-pin.sh"
capture_read_pin "$here/capture.pin" "$arch"
capture_qt_file=$capture_file
capture_read_pin "$here/capture-iced.pin" "$arch" iced
capture_iced_file=$capture_file
packages=$work/packages
mkdir "$packages"

# Signing key first, so a missing or wrong key fails before a long build. The key moves from the environment into
# an unexported variable, so nothing this script starts inherits it; it is checked in a keyring that is removed
# again at once, and imported for signing only after the builds.
fingerprint=
if [ "${PACMAN_UNSIGNED:-}" != 1 ]; then
  [ -n "$signing_key" ] || fail 'PACMAN_GPG_PRIVATE_KEY is empty'
  [ -f "$here/pentad.asc" ] || fail "the public key $here/pentad.asc is missing"
  check=$work/check
  install -d -m 700 "$check"
  printf '%s\n' "$signing_key" | GNUPGHOME=$check gpg --batch --quiet --import
  fingerprint=$(GNUPGHOME=$check gpg --batch --with-colons --list-secret-keys | awk -F: '$1 == "sec" { primary=1; next } $1 == "fpr" && primary { print $10; primary=0 }')
  expected=$(GNUPGHOME=$check gpg --batch --with-colons --show-keys "$here/pentad.asc" | awk -F: '$1 == "pub" { primary=1; next } $1 == "fpr" && primary { print $10; primary=0 }')
  GNUPGHOME=$check gpgconf --kill all 2>/dev/null || true
  rm -rf "$check"
  [ -n "$fingerprint" ] || fail 'PACMAN_GPG_PRIVATE_KEY holds no secret key'
  [[ $fingerprint =~ ^[0-9A-F]{40}$ ]] || fail "expected exactly one primary signing key"
  [ "$fingerprint" = "$expected" ] || fail "the signing key $fingerprint is not the published key $expected"
fi
sign() { gpg --batch --yes --quiet --pinentry-mode loopback --local-user "$fingerprint" --detach-sign --no-armor "$1"; }

# Builds a PKGBUILD as an unprivileged user in a copy of its directory, as publish.sh does for the AUR.
id builder >/dev/null 2>&1 || useradd -m builder
build_package() {  # <PKGBUILD> <name for the build directory> [sed expressions for the copy]
  local source=$1 build=$work/$2
  shift 2
  mkdir "$build"
  cp "$source" "$build/PKGBUILD"
  [ "$#" -eq 0 ] || sed -i "$@" "$build/PKGBUILD"
  chown -R builder: "$build"
  # updpkgsums fills in the checksum of a downloaded release archive and leaves a git source at SKIP.
  # A clean environment: the PKGBUILD runs code from its sources and must see none of this job's variables.
  runuser -u builder -- env -i HOME=/home/builder USER=builder LOGNAME=builder PATH=/usr/local/bin:/usr/bin \
    LANG=C.UTF-8 ${SRCDEST:+"SRCDEST=$SRCDEST"} bash -c "cd '$build' && updpkgsums && makepkg --nodeps --noconfirm"
  cp "$build"/*.pkg.tar.zst "$packages/"
}

# Downloads one file into $packages; with "verify" its signature has to be good and made by the published key.
fetch() {  # <base URL> <file name> [verify]
  curl -fsSL "$1/$2" -o "$packages/$2" || return 1
  [ "${3:-}" = verify ] || return 0
  curl -fsSL "$1/$2.sig" -o "$packages/$2.sig" || return 1
  local keyring=$work/verify
  if [ ! -d "$keyring" ]; then
    install -d -m 700 "$keyring"
    GNUPGHOME=$keyring gpg --batch --quiet --import "$here/pentad.asc"
  fi
  GNUPGHOME=$keyring gpg --batch --quiet --verify "$packages/$2.sig" "$packages/$2" 2>/dev/null ||
    fail "$1/$2 does not carry a good signature from packaging/pacman/pentad.asc"
}

# Never reuse a binary signed by a retired key. A missing or different published public
# key means rebuild Quickshell from source; if the same key is published and a cached
# binary has a bad signature, fetch still fails closed rather than silently accepting it.
published_key_matches() {
  local keyfile=$work/published.asc keyring=$work/published-key
  install -d -m 700 "$keyring"
  curl -fsSL "$published/pentad.asc" -o "$keyfile" 2>/dev/null || return 1
  local found
  found=$(GNUPGHOME=$keyring gpg --batch --with-colons --show-keys "$keyfile" 2>/dev/null |
    awk -F: '$1 == "pub" { primary=1; next } $1 == "fpr" && primary { print $10; primary=0 }') || return 1
  [ "$found" = "$fingerprint" ]
}

built=
if [ -n "$refresh" ]; then
  # pentad comes from the latest release, which the release workflow attached it to, never from the published
  # site: a refresh that overlapped a release could otherwise put the previous version back.
  [ "${PACMAN_UNSIGNED:-}" != 1 ] || fail '--refresh signs the database again and needs the signing key'
  [[ ${PACMAN_RELEASE_TAG:-} =~ ^v([0-9]+\.[0-9]+\.[0-9]+)$ ]] || fail 'PACMAN_RELEASE_TAG has to name the latest release, for example v0.2.0'
  version=${BASH_REMATCH[1]}
  release_url=${PACMAN_RELEASE_URL:-https://github.com/maxxxbond/pentad/releases/download}/$PACMAN_RELEASE_TAG
  pentad_file=$repo-$version-1-$arch.pkg.tar.zst
  if ! fetch "$release_url" "$pentad_file" verify 2>/dev/null; then
    echo "The release $PACMAN_RELEASE_TAG has no signed $pentad_file yet; the release workflow publishes it."
    exit 3
  fi
  # The site is out of date when it does not list this pentad yet.
  if ! curl -fsSL "$published/$arch/$repo.db" -o "$work/published.db" 2>/dev/null ||
     ! tar -xzOf "$work/published.db" --wildcards '*/desc' | grep -qx "$pentad_file"; then
    built=1
  fi
  # A package-only or Qt refresh must not silently remove a published debug
  # split for the same shell build. Never carry symbols from an older release.
  debug_file=$repo-debug-$version-1-$arch.pkg.tar.zst
  if [ -f "$work/published.db" ] &&
      debug_desc=$(tar -xzOf "$work/published.db" "$repo-debug-$version-1/desc" 2>/dev/null); then
    debug_sha=$(printf '%s\n' "$debug_desc" | awk -v file="$debug_file" '
      $0 == "%FILENAME%" { names++; if ((getline line) > 0 && line == file) name_ok=1 }
      $0 == "%SHA256SUM%" { sums++; if ((getline line) > 0) sum=line }
      END { if (names != 1 || sums != 1 || !name_ok || length(sum) != 64 || sum !~ /^[a-f0-9]+$/) exit 1; print sum }
    ') || fail 'published debug split has invalid metadata'
    published_key_matches && fetch "$published/$arch" "$debug_file" verify ||
      fail 'could not retain the existing signed same-version debug package; refusing to remove it'
    [ "$(sha256sum -- "$packages/$debug_file" | cut -d ' ' -f1)" = "$debug_sha" ] ||
      fail 'published debug split SHA256 does not match the repository'
    echo "Reusing the published $debug_file."
  fi
else
  pacman -S --noconfirm --needed nodejs rust >/dev/null
  build_package "$pkgbuild" pentad -e "s/^pkgver=.*/pkgver=$version/" -e 's/^pkgrel=.*/pkgrel=1/'
  built=1
fi

# pentad-quickshell for the Qt release Arch has now.
qt=$(pacman -Si qt6-base | sed -n 's/^Version *: *\([0-9.]*\)-.*/\1/p')
[[ $qt =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || fail "could not read the version of qt6-base: $qt"
qs_pkgrel=$((BASH_REMATCH[1] * 10000 + BASH_REMATCH[2] * 100 + BASH_REMATCH[3]))
qs_pkgbuild=$here/quickshell/PKGBUILD
qs_version=$(sed -n 's/^pkgver=//p' "$qs_pkgbuild")
qs_file=pentad-quickshell-$qs_version-$qs_pkgrel-$arch.pkg.tar.zst
if [ "${PACMAN_UNSIGNED:-}" != 1 ] && published_key_matches && fetch "$published/$arch" "$qs_file" verify 2>/dev/null; then
  echo "Reusing the published $qs_file (built for Qt $qt)."
else
  rm -f "$packages/$qs_file" "$packages/$qs_file.sig"
  echo "Building $qs_file for Qt $qt."
  # shellcheck disable=SC1090,SC2154  # depends and makedepends come from the PKGBUILD
  mapfile -t qs_deps < <(source "$qs_pkgbuild"; printf '%s\n' "${depends[@]}" "${makedepends[@]}")
  pacman -S --noconfirm --needed "${qs_deps[@]}" >/dev/null
  build_package "$qs_pkgbuild" quickshell -e "s/^pkgrel=.*/pkgrel=$qs_pkgrel/"
  [ -f "$packages/$qs_file" ] || fail "makepkg did not produce $qs_file"
  built=1
fi

# pentad-tools, which the pentad package depends on, at the revision pinned in its PKGBUILD.
tools_pkgbuild=$here/tools/PKGBUILD
tools_file=pentad-tools-$(sed -n 's/^pkgver=//p' "$tools_pkgbuild")-$(sed -n 's/^pkgrel=//p' "$tools_pkgbuild")-any.pkg.tar.zst
if [ "${PACMAN_UNSIGNED:-}" != 1 ] && published_key_matches && fetch "$published/$arch" "$tools_file" verify 2>/dev/null; then
  echo "Reusing the published $tools_file."
else
  rm -f "$packages/$tools_file" "$packages/$tools_file.sig"
  # shellcheck disable=SC1090,SC2154  # depends and makedepends come from the PKGBUILD
  mapfile -t tools_deps < <(source "$tools_pkgbuild"; printf '%s\n' "${depends[@]}" "${makedepends[@]}")
  pacman -S --noconfirm --needed "${tools_deps[@]}" >/dev/null
  build_package "$tools_pkgbuild" tools
  [ -f "$packages/$tools_file" ] || fail "makepkg did not produce $tools_file"
  built=1
fi

# Independently stage each pinned variant, keeping legacy and preview disjoint.
capture_read_pin "$here/capture.pin" "$arch"
capture_stage
capture_read_pin "$here/capture-iced.pin" "$arch" iced
capture_stage

if [ -n "$refresh" ] && [ -z "$built" ]; then
  echo "The published repository is current for Qt $qt and the package pins."
  exit 3
fi

rm -rf "$site"
install -d "$site/$arch"
# Every build is done: only now does the signing key go into a keyring, which the EXIT trap removes with $work.
if [ -n "$fingerprint" ]; then
  export GNUPGHOME=$work/gnupg
  install -d -m 700 "$GNUPGHOME"
  printf '%s\n' "$signing_key" | gpg --batch --quiet --import
  signing_key=
fi
cd "$packages"
for package in *.pkg.tar.zst; do
  [ -z "$fingerprint" ] || [ -f "$package.sig" ] || sign "$package"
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
cp -- * "$site/$arch/"
cd - >/dev/null

[ "${PACMAN_UNSIGNED:-}" = 1 ] || cp "$here/pentad.asc" "$site/pentad.asc"
install -m 644 "$here/install.sh" "$site/install.sh"
capture_install_html=
if [ -n "$capture_qt_file" ]; then
  capture_install_html='<h2>Pentad Capture</h2><p>Capture is available as a separate signed package. After configuring the repository and key above, install it with <code>sudo pacman -Syu pentad-capture</code>. No Pentad shell installation is required.</p>'
fi
if [ -n "$capture_iced_file" ]; then
  capture_install_html+='<h2>Pentad Capture (Rust preview)</h2><p>The experimental CPU-rendered alpha is a separate signed package. After configuring the repository and key above, install it with <code>sudo pacman -Syu pentad/pentad-capture-iced</code>. No Pentad shell installation is required; the Qt fallback is not replaced.</p>'
fi
sed -e "s/@VERSION@/$version/g" -e "s/@QT@/$qt/g" -e "s/@FINGERPRINT@/${fingerprint:-unsigned}/g" \
  -e "s|@CAPTURE@|$capture_install_html|" "$here/index.html" > "$site/index.html"
echo "Built [$repo] $version for $arch with pentad-quickshell for Qt $qt${capture_qt_file:+ and pinned Capture}${capture_iced_file:+ and pinned Capture Rust preview}:"
ls -l "$site" "$site/$arch"
