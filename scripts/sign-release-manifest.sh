#!/usr/bin/env bash
# Sign a verified manifest with the release signing key; never replace an existing signature.
set -euo pipefail
[[ $# = 2 && $1 =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ && -f "$2" ]] || exit 2
tag=$1; manifest=$2; root=$(cd "$(dirname "$0")/.." && pwd)
repo=maxxxbond/pentad
work=$(mktemp -d); export GNUPGHOME="$work/gnupg"; install -d -m 700 "$GNUPGHOME"
trap 'gpgconf --kill all >/dev/null 2>&1 || true; rm -rf -- "$work"' EXIT
expected=$(gpg --batch --with-colons --show-keys "$root/packaging/pacman/pentad.asc" | awk -F: '$1=="pub"{p=1;next} $1=="fpr"&&p{print $10;p=0}')
[[ "$expected" =~ ^[0-9A-F]{40}$ && "$(jq -er .signing.fingerprint "$manifest")" = "$expected" && "$(jq -er .tag "$manifest")" = "$tag" ]] || exit 1
[[ "$(bash "$root/scripts/release-tag-commit.sh" "$tag")" = "$(jq -er .sourceCommit "$manifest")" ]] || exit 1
gpg --batch --quiet --import "$root/packaging/pacman/pentad.asc"
metadata=$(gh release view "$tag" -R "$repo" --json assets)
existing=$(jq -er '[.assets[]|select(.name=="pentad-release.json")]|if length==0 then "missing" elif length==1 then .[0].digest else error("duplicate manifest") end' <<< "$metadata")
existing_sig=$(jq -er '[.assets[]|select(.name=="pentad-release.json.sig")]|if length==0 then "missing" elif length==1 then .[0].digest else error("duplicate signature") end' <<< "$metadata")
if [[ "$existing" != missing ]]; then
  [[ "$existing" = "sha256:$(sha256sum "$manifest" | cut -d ' ' -f1)" ]] || { echo 'Existing release manifest differs; do not overwrite' >&2; exit 1; }
elif [[ "$existing_sig" != missing ]]; then echo 'Signature without matching manifest' >&2; exit 1; fi
if [[ "$existing_sig" != missing ]]; then
  gh release download "$tag" -R "$repo" --dir "$work" --pattern pentad-release.json.sig
  [[ "$existing_sig" = "sha256:$(sha256sum "$work/pentad-release.json.sig" | cut -d ' ' -f1)" ]] || exit 1
  bash "$root/scripts/verify-manifest-signature.sh" "$manifest" "$work/pentad-release.json.sig" "$root/packaging/pacman/pentad.asc"
  cp "$work/pentad-release.json.sig" "$manifest.sig"
  exit 0
fi
[[ -n ${PACMAN_GPG_PRIVATE_KEY:-} ]] || { echo 'Release signing key unavailable' >&2; exit 1; }
printf '%s\n' "$PACMAN_GPG_PRIVATE_KEY" | gpg --batch --quiet --import 2>/dev/null
unset PACMAN_GPG_PRIVATE_KEY
actual=$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1=="sec"{p=1;next} $1=="fpr"&&p{print $10;p=0}')
[[ "$actual" = "$expected" ]] || { echo 'Release signing key mismatch' >&2; exit 1; }
gpg --batch --pinentry-mode loopback --local-user "$expected" --detach-sign --output "$manifest.sig" "$manifest"
bash "$root/scripts/verify-manifest-signature.sh" "$manifest" "$manifest.sig" "$root/packaging/pacman/pentad.asc"
