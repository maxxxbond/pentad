#!/usr/bin/env bash
# This is trusted repository code, sourced by build-repo.sh. The pin itself is
# strictly parsed data, not a PKGBUILD or shell fragment. It is disabled until a
# maintainer has independently validated the exact Capture release artifact.

capture_read_pin() {  # <pin path> <target repository architecture> [qt|iced]
  local pin=$1 target_arch=$2 variant=${3:-qt}
  local tag
  case "$variant" in
    qt) capture_name=pentad-capture ;;
    iced) capture_name=pentad-capture-iced ;;
    *) fail 'unknown Capture package variant' ;;
  esac
  local -a lines=()
  local mode version rel package_arch digest commit extra
  mapfile -t lines < "$pin" || fail "cannot read the Capture package pin: $pin"
  [ "${#lines[@]}" -eq 1 ] || fail 'Capture package pin must contain exactly one line'
  capture_file= capture_sha= capture_commit= capture_url= capture_version= capture_arch=
  if [ "${lines[0]}" = disabled ]; then
    return 0
  fi
  read -r mode version rel package_arch digest commit extra <<< "${lines[0]}"
  [ "$mode" = enabled ] && [ -z "$extra" ] &&
    [ "${lines[0]}" = "enabled $version $rel $package_arch $digest $commit" ] ||
    fail 'invalid Capture pin: expected enabled VERSION PKGREL ARCH SHA256 SOURCE_COMMIT'
  if [ "$variant" = iced ]; then
    [[ $version =~ ^([0-9]+\.[0-9]+\.[0-9]+)(alpha|beta|rc)([0-9]+)$ ]] || fail 'invalid iced Capture prerelease version'
    tag="iced-v${BASH_REMATCH[1]}-${BASH_REMATCH[2]}.${BASH_REMATCH[3]}"
    [ "$package_arch" = x86_64 ] || fail 'iced Capture supports only x86_64 packages'
  else
    [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+((a|b|rc)[0-9]+)?$ ]] || fail 'invalid Capture release version'
    tag="v$version"
  fi
  [[ $rel =~ ^[1-9][0-9]*$ ]] || fail 'invalid Capture pkgrel'
  [ "$package_arch" = any ] || [ "$package_arch" = "$target_arch" ] || fail 'Capture architecture does not match the repository'
  [[ $package_arch =~ ^[a-z0-9_]+$ ]] || fail 'invalid Capture architecture'
  [[ $digest =~ ^[a-f0-9]{64}$ && $commit =~ ^[a-f0-9]{40}$ ]] || fail 'invalid Capture SHA256 or source commit'
  capture_file="$capture_name-$version-$rel-$package_arch.pkg.tar.zst"
  capture_sha=$digest
  capture_commit=$commit
  capture_version="$version-$rel"
  capture_arch=$package_arch
  # No environment override or latest endpoint: exact release tag, exact filename, exact bytes.
  capture_url="https://github.com/maxxxbond/pentad-capture/releases/download/$tag/$capture_file"
}

capture_validate_package() {  # <archive>, checked against the parsed pin
  local archive=$1 actual member metadata=$work/$capture_name.pkginfo
  actual=$(sha256sum -- "$archive") || fail 'cannot hash Capture artifact'
  [ "${actual%% *}" = "$capture_sha" ] || fail "Capture SHA256 mismatch for $capture_file; refusing to publish"
  # Read metadata only; never extract the untrusted payload into the build
  # system and never run package scripts. Reject incorrect/duplicate fields.
  member=$(tar --zstd -tf "$archive" | LC_ALL=C awk '
    $0 == ".PKGINFO" || $0 == "./.PKGINFO" { count++; name=$0 }
    END { if (count != 1) exit 1; print name }
  ') || fail 'Capture package must contain exactly one .PKGINFO entry'
  tar --zstd -xOf "$archive" "$member" | head -c 262145 > "$metadata" ||
    fail 'Capture artifact is not a readable zstd Arch package'
  [ "$(wc -c < "$metadata")" -le 262144 ] || fail 'Capture package metadata exceeds limits'
  # repo-add parses metadata as shell variable assignments. Accept only the
  # known makepkg field names, never arbitrary keys, array subscripts, or
  # control characters from the artifact. No field value becomes shell code.
  LC_ALL=C awk -v version="$capture_version" -v architecture="$capture_arch" -v package="$capture_name" '
    /[[:cntrl:]]/ { bad=1 }
    /^#/ || /^$/ { next }
    {
      key=substr($0, 1, index($0, " = ")-1)
      allowed=" pkgname pkgbase pkgver pkgdesc url builddate packager size arch license replaces group conflict provides backup depend optdepend makedepend checkdepend xdata pkgtype "
      if (key !~ /^[a-z]+$/ || index(allowed, " " key " ") == 0) bad=1
    }
    /^pkgname = / { names++; if ($0 == "pkgname = " package) name_ok=1 }
    package == "pentad-capture-iced" && /^(conflict|replaces|provides) = / { bad=1 }
    /^pkgver = /  { versions++; if ($0 == "pkgver = " version) version_ok=1 }
    /^arch = /    { arches++; if ($0 == "arch = " architecture) arch_ok=1 }
    END { exit !(bad != 1 && names == 1 && versions == 1 && arches == 1 && name_ok && version_ok && arch_ok) }
  ' "$metadata" || fail 'Capture package metadata does not match pinned name, version and architecture or contains unsafe fields'
}

capture_in_database() {  # <repo db>; current only when exact package filename and digest are recorded
  local db=$1 metadata
  [ -f "$db" ] || return 1
  metadata=$(tar -xzOf "$db" "$capture_name-$capture_version/desc" 2>/dev/null) || return 1
  printf '%s\n' "$metadata" | awk -v filename="$capture_file" -v digest="$capture_sha" '
    $0 == "%FILENAME%" { filenames++; if ((getline line) > 0 && line == filename) filename_ok=1 }
    $0 == "%SHA256SUM%" { digests++; if ((getline line) > 0 && line == digest) digest_ok=1 }
    END { exit !(filenames == 1 && digests == 1 && filename_ok && digest_ok) }
  '
}

capture_stage() {
  # Called by both release and refresh before signing or replacing the site.
  # A disabled pin must not contact the Capture project or advertise the app.
  if [ -z "$capture_file" ]; then
    # Do not silently remove an already published Capture during a later
    # shell release/Qt renewal if someone accidentally disables the pin.
    # The initial disabled repository may, of course, have no published DB.
    if [ -f "$work/published.db" ] ||
      curl -fsSL "$published/$arch/$repo.db" -o "$work/published.db" 2>/dev/null; then
      if tar -tzf "$work/published.db" 2>/dev/null | grep -E "^(\\./)?$capture_name-[0-9][^/]*/desc\$" >/dev/null; then
        fail 'Capture was already published; update its pin rather than disabling it'
      fi
    fi
    return 0
  fi
  if [ "${PACMAN_UNSIGNED:-}" != 1 ] && published_key_matches &&
    fetch "$published/$arch" "$capture_file" verify 2>/dev/null; then
    # The published signature is necessary but not sufficient: the cached
    # package must be the same reviewed artifact as the new immutable pin.
    capture_validate_package "$packages/$capture_file"
    echo "Reusing pinned $capture_file."
  else
    rm -f "$packages/$capture_file" "$packages/$capture_file.sig"
    echo "Fetching pinned $capture_file (source $capture_commit)."
    local incoming=$work/$capture_name.download
    curl -fsSL --proto '=https' --proto-redir '=https' --max-time 300 --retry 2 \
      "$capture_url" -o "$incoming" || fail 'pinned Capture release artifact could not be downloaded'
    capture_validate_package "$incoming"
    mv -- "$incoming" "$packages/$capture_file"
    built=1
  fi
  # A pin can be enabled or updated independently of the shell or Qt. The
  # hourly refresh needs to publish its new database even if those did not change.
  if [ -n "$refresh" ] && ! capture_in_database "$work/published.db"; then
    built=1
  fi
}
