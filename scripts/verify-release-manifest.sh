#!/usr/bin/env bash
# Read-only verification until the caller explicitly uploads the generated manifest.
set -euo pipefail
[[ $# = 3 && $1 =~ ^v([0-9]+\.[0-9]+\.[0-9]+)$ ]] || { echo 'Usage: verify-release-manifest.sh vX.Y.Z output.json provenance-run-id' >&2; exit 1; }
tag=$1; version=${BASH_REMATCH[1]}; output=$2; run=$3
[[ "$run" =~ ^[0-9]+$ ]] || exit 2
repo=maxxxbond/pentad; pages=https://maxxxbond.github.io/pentad
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
export GNUPGHOME="$work/gnupg"; install -d -m 700 "$GNUPGHOME"
trap 'gpgconf --kill all >/dev/null 2>&1 || true; rm -rf -- "$work"' EXIT
latest=$(gh api "repos/$repo/releases/latest" --jq .tag_name)
[[ "$latest" = "$tag" ]] || { echo 'Refusing to describe a non-current release' >&2; exit 1; }
source_commit=$(bash "$root/scripts/release-tag-commit.sh" "$tag")
# A signed manifest may attest a historical release only when its successful
# official CI run actually used the exact tag commit and verified the ISO.
gh api "repos/$repo/actions/runs/$run" > "$work/run.json"
jq -e --arg commit "$source_commit" --arg repo "$repo" --arg run "$run" --arg current "${GITHUB_RUN_ID:-}" '.repository.full_name==$repo and .head_sha==$commit and (.path==".github/workflows/release.yml" or .path==".github/workflows/live-iso.yml") and (.event=="push" or .event=="workflow_dispatch") and ((.status=="completed" and .conclusion=="success") or ($run==$current and .status=="in_progress"))' "$work/run.json" >/dev/null || { echo 'Official release provenance run does not match the tag commit' >&2; exit 1; }
gh api "repos/$repo/actions/runs/$run/jobs?per_page=100" > "$work/jobs.json"
jq -e '[.jobs[]|select((.name=="live-iso / iso" or .name=="iso") and .conclusion=="success")|.steps[]|select(.name=="Boot it in QEMU" and .conclusion=="success")] | length==1' "$work/jobs.json" >/dev/null || { echo 'Exact-tag ISO smoke test not proven' >&2; exit 1; }
gh release view "$tag" -R "$repo" --json tagName,isDraft,isPrerelease,publishedAt,assets > "$work/release.json"
fingerprint() { gpg --batch --with-colons --show-keys "$1" | awk -F: '$1=="pub"{p=1;next} $1=="fpr"&&p{print $10;p=0}'; }
expected=$(fingerprint "$root/packaging/pacman/pentad.asc")
[[ "$expected" =~ ^[0-9A-F]{40}$ ]] || { echo 'Invalid checked-in signing key' >&2; exit 1; }
get() { curl -fsSL --proto '=https' --proto-redir '=https' --retry 2 --max-time 60 "$1" -o "$2"; }
get "https://raw.githubusercontent.com/$repo/$source_commit/packaging/pacman/pentad.asc" "$work/tag.asc"
get "$pages/pentad.asc" "$work/pages.asc"
get "https://raw.githubusercontent.com/$repo/$source_commit/README.md" "$work/tag-readme.md"
get "https://raw.githubusercontent.com/$repo/$source_commit/packaging/live/README.md" "$work/tag-live-readme.md"
get "https://raw.githubusercontent.com/$repo/$source_commit/packaging/live/smoke-test.py" "$work/tag-live-smoke.py"
grep -Fq EndeavourOS "$work/tag-live-readme.md" && grep -Fq Calamares "$work/tag-live-readme.md" && grep -Fq 'pgrep -x calamares' "$work/tag-live-smoke.py" || { echo 'ISO installation contract changed; review documentation and smoke test' >&2; exit 1; }
grep -Fq "$expected" "$work/tag-readme.md" || { echo 'Released README lacks independently verified fingerprint' >&2; exit 1; }
[[ "$(fingerprint "$work/tag.asc")" = "$expected" && "$(fingerprint "$work/pages.asc")" = "$expected" ]] || { echo 'Signing key differs between checkout, released tag and published repository' >&2; exit 1; }
gpg --batch --quiet --import "$root/packaging/pacman/pentad.asc"
installer_url="https://raw.githubusercontent.com/$repo/$source_commit/packaging/pacman/install.sh"
get "$installer_url" "$work/tag-install.sh"
[[ "$(sed -n 's/^  fingerprint=//p' "$work/tag-install.sh")" = "$expected" ]] || { echo 'Tagged installer fingerprint mismatch' >&2; exit 1; }
get "$pages/install.sh" "$work/install.sh"
[[ "$(sed -n 's/^  fingerprint=//p' "$work/install.sh")" = "$expected" ]] || { echo 'Published installer fingerprint mismatch' >&2; exit 1; }
get "$pages/x86_64/pentad.db" "$work/pentad.db"
get "$pages/x86_64/pentad.db.sig" "$work/pentad.db.sig"
gpg --batch --verify "$work/pentad.db.sig" "$work/pentad.db"
# The signed database must actually offer this version, not simply have a matching key.
pkg=$(jq -er --arg v "$version" '[.assets[].name | select(startswith("pentad-"+$v+"-") and test("^pentad-[0-9]+\\.[0-9]+\\.[0-9]+-[0-9]+(\\.[0-9]+)*-x86_64\\.pkg\\.tar\\.zst$"))] | if length==1 then .[0] else error("expected one shell package") end' "$work/release.json")
# Only extract a fixed known package record to stdout; do not extract untrusted paths.
record=${pkg%-x86_64.pkg.tar.zst}/desc
tar -xzOf "$work/pentad.db" "$record" > "$work/desc"
[[ "$(awk '/^%FILENAME%$/{getline; print}' "$work/desc")" = "$pkg" ]] || { echo 'Signed database does not offer the exact release package' >&2; exit 1; }
gh release download "$tag" -R "$repo" --dir "$work" --pattern "$pkg" --pattern "$pkg.sig" --pattern "pentad-$version.tar.gz" --pattern "pentad-$version.tar.gz.sha256" --pattern "pentad-live-$version.iso.sha256"
gpg --batch --verify "$work/$pkg.sig" "$work/$pkg"
actual=$(sha256sum "$work/$pkg" | cut -d ' ' -f1)
[[ "$actual" = "$(jq -er --arg n "$pkg" '.assets[]|select(.name==$n)|.digest|sub("^sha256:";"")' "$work/release.json")" && "$actual" = "$(awk '/^%SHA256SUM%$/{getline;print}' "$work/desc")" ]] || { echo 'Package digest mismatch' >&2; exit 1; }
marker="pentad-live-$version.iso.sourceforge.json"
if jq -e --arg n "$marker" '.assets[]|select(.name==$n)' "$work/release.json" >/dev/null; then
  gh release download "$tag" -R "$repo" --dir "$work" --pattern "$marker"
else printf 'null\n' > "$work/$marker"; fi
# Confirm the bytes of every small download and tarball against the release API.
for file in "$pkg.sig" "pentad-$version.tar.gz" "pentad-$version.tar.gz.sha256" "pentad-live-$version.iso.sha256" "$marker"; do
  [[ "$file" != "$marker" ]] || jq -e --arg n "$marker" '.assets[]|select(.name==$n)' "$work/release.json" >/dev/null || continue
  digest=$(jq -er --arg n "$file" '.assets[]|select(.name==$n)|.digest' "$work/release.json")
  [[ "$digest" = "sha256:$(sha256sum "$work/$file" | cut -d ' ' -f1)" ]] || { echo "Release asset digest mismatch: $file" >&2; exit 1; }
done
[[ "$(bash "$root/scripts/release-tag-commit.sh" "$tag")" = "$source_commit" && "$(gh api "repos/$repo/releases/latest" --jq .tag_name)" = "$tag" ]] || { echo 'Tag or latest release changed during verification' >&2; exit 1; }
jq -n --arg sourceCommit "$source_commit" --argjson runId "$run" --arg installerUrl "$installer_url" --arg installerSha256 "$(sha256sum "$work/tag-install.sh" | cut -d ' ' -f1)" --argjson installerBytes "$(stat -c %s "$work/tag-install.sh")" --slurpfile release "$work/release.json" --arg tag "$tag" --arg fingerprint "$expected" \
  --arg t "pentad-$version.tar.gz.sha256" --rawfile ts "$work/pentad-$version.tar.gz.sha256" \
  --arg i "pentad-live-$version.iso.sha256" --rawfile is "$work/pentad-live-$version.iso.sha256" \
  --slurpfile mirror "$work/$marker" '{release:$release[0],tag:$tag,fingerprint:$fingerprint,checksums:{($t):$ts,($i):$is},mirror:$mirror[0],sourceCommit:$sourceCommit,provenance:{kind:"tagged-release",sourceCommit:$sourceCommit,runId:$runId},installer:{url:$installerUrl,sha256:$installerSha256,bytes:$installerBytes},isoContract:{base:"endeavouros",installer:"calamares"}}' > "$work/input.json"
# Only v0.6.0's exact historically reviewed digest set may bootstrap without
# pre-upload proof artifacts. Future releases must have proofs from the exact run.
bootstrap="$root/packaging/release-bootstrap/$tag.json"
proofs=()
if [[ "$tag" = v0.6.0 && -f "$bootstrap" ]]; then
  jq -e --arg c "$source_commit" --argjson r "$run" '.schema==1 and .kind=="reviewed-bootstrap" and .tag=="v0.6.0" and .sourceCommit==$c and .runId==$r' "$bootstrap" >/dev/null
  [[ "$(gzip -dc "$work/pentad-$version.tar.gz" | sha256sum | cut -d ' ' -f1)" = "$(jq -er .tarUncompressedSha256 "$bootstrap")" ]] || { echo 'Historical tarball content does not match the independently rebuilt exact tag' >&2; exit 1; }
  cmp -s "$work/tag-install.sh" "$work/install.sh" || { echo 'Historical public bootstrap differs from exact tagged installer' >&2; exit 1; }
  # Equality between two downloads is not an independent trust pin. Require
  # the observed executable URL, digest and byte count to match reviewed facts.
  jq -e --slurpfile pin "$bootstrap" '.installer == $pin[0].installer' "$work/input.json" >/dev/null || { echo 'Historical installer does not match the independently reviewed stable pin' >&2; exit 1; }
  # The old workflow kept its package artifact and actual QEMU report, but not
  # the new per-output proof files. Require their reviewed immutable metadata
  # and recheck decoded contents rather than treating mutable Release assets as proof.
  gh api "repos/$repo/actions/runs/$run/artifacts?per_page=100" > "$work/artifacts.json"
  for field in packageArtifact isoSmokeArtifact; do
    jq -e --slurpfile pin "$bootstrap" --arg field "$field" '[.artifacts[]|select(.name==$pin[0][$field].name and .expired==false and .size_in_bytes==$pin[0][$field].bytes and .digest==$pin[0][$field].digest)] | length==1' "$work/artifacts.json" >/dev/null || { echo 'Historical CI artifact absent, expired or changed' >&2; exit 1; }
  done
  gh run download "$run" -R "$repo" -n pacman-packages -D "$work/historical-package"
  cmp -s "$work/$pkg" "$work/historical-package/$pkg" && cmp -s "$work/$pkg.sig" "$work/historical-package/$pkg.sig" || { echo 'Historical CI package bytes differ from published package' >&2; exit 1; }
  gh run download "$run" -R "$repo" -n live-iso-smoke-test -D "$work/historical-smoke"
  [[ "$(sha256sum "$work/historical-smoke/summary.json" | cut -d ' ' -f1)" = "$(jq -er .isoSmokeArtifact.summarySha256 "$bootstrap")" ]] || { echo 'Historical ISO smoke report changed' >&2; exit 1; }
  jq -e --arg v "$version" '.ready==true and .login=="yes" and .hyprland=="yes" and .pentad=="yes" and .installer=="yes" and .expectedVersion==$v and .installedVersion==$v' "$work/historical-smoke/summary.json" >/dev/null || { echo 'Historical ISO smoke report does not prove exact version' >&2; exit 1; }
  # SourceForge received a separate checksum file from the official run. It must
  # corroborate exactly the reviewed GitHub ISO checksum. The legacy mirror JSON
  # itself is NOT trusted as a checksum-bound download location.
  sf_checksum="https://downloads.sourceforge.net/project/pentad/pentad-live-$version.iso.sha256"
  [[ "$sf_checksum" = "$(jq -er .sourceforgeChecksum.url "$bootstrap")" ]] || exit 1
  get "$sf_checksum" "$work/sourceforge.iso.sha256"
  [[ "$(stat -c %s "$work/sourceforge.iso.sha256")" = "$(jq -er .sourceforgeChecksum.bytes "$bootstrap")" && "$(sha256sum "$work/sourceforge.iso.sha256" | cut -d ' ' -f1)" = "$(jq -er .sourceforgeChecksum.sha256 "$bootstrap")" ]] && cmp -s "$work/sourceforge.iso.sha256" "$work/pentad-live-$version.iso.sha256" || { echo 'Historical SourceForge checksum changed or disagrees' >&2; exit 1; }
  proofs+=("$bootstrap")
  jq '.provenance.proofs="reviewed-bootstrap"' "$work/input.json" > "$work/provenance.json"
else
  for kind in tarball package iso; do
    gh run download "$run" -R "$repo" -n "release-proof-$kind" -D "$work/proof-$kind"
    proofs+=("$work/proof-$kind/$kind.json")
  done
  if jq -e '.mirror.sha256 != null' "$work/input.json" >/dev/null; then
    gh run download "$run" -R "$repo" -n release-proof-mirror -D "$work/proof-mirror"
    proofs+=("$work/proof-mirror/mirror.json")
  fi
  jq '.provenance.proofs="ci-artifacts"' "$work/input.json" > "$work/provenance.json"
fi
node "$root/scripts/release-manifest.mjs" "$work/provenance.json" "$work/manifest.json"
node "$root/scripts/release-asset-proof.mjs" verify "$work/manifest.json" "${proofs[@]}"
# Output only after the immutable build evidence and observed release match.
( set -o noclobber; cat "$work/manifest.json" > "$output" )
