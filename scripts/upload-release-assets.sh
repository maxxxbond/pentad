#!/usr/bin/env bash
# No overwrite, deletion or force. An exact existing SHA-256 is idempotent.
set -euo pipefail
[[ $# -ge 3 && $1 =~ ^(check|upload)$ && $2 =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'Usage: upload-release-assets.sh check|upload vX.Y.Z files...' >&2; exit 2; }
mode=$1; tag=$2; shift 2
repo=maxxxbond/pentad
[[ "$(gh api "repos/$repo/releases/latest" --jq .tag_name)" = "$tag" ]] || { echo 'Not current stable tag' >&2; exit 1; }
metadata=$(gh release view "$tag" -R "$repo" --json assets)
new=()
for file in "$@"; do
  [[ -f "$file" ]] || { echo 'Release asset missing' >&2; exit 1; }
  name=$(basename -- "$file"); [[ "$name" =~ ^[a-zA-Z0-9._+-]+$ ]] || exit 1
  expected="sha256:$(sha256sum "$file" | cut -d ' ' -f1)"
  existing=$(jq -er --arg name "$name" '[.assets[]|select(.name==$name)]|if length==0 then "missing" elif length==1 then (.[0].digest//"invalid") else error("duplicate asset") end' <<< "$metadata")
  if [[ "$existing" = missing ]]; then new+=("$file")
  elif [[ "$existing" != "$expected" ]]; then echo "Refusing to overwrite published asset $name; create a reviewed new release" >&2; exit 1
  else echo "Existing asset matches: $name"; fi
done
[[ "$mode" = upload && ${#new[@]} -gt 0 ]] || exit 0
gh release upload "$tag" --repo "$repo" "${new[@]}"
# Assert upload results and exact digests before marking the asset set ready.
metadata=$(gh release view "$tag" -R "$repo" --json assets)
for file in "$@"; do
  expected="sha256:$(sha256sum "$file" | cut -d ' ' -f1)"
  [[ "$(jq -er --arg name "$(basename -- "$file")" '.assets[]|select(.name==$name)|.digest' <<< "$metadata")" = "$expected" ]] || exit 1
done
