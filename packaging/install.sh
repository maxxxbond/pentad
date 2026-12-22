#!/bin/sh
set -eu

usage() {
  printf '%s\n' 'Usage: packaging/install.sh [--prefix DIR] [--runtime DIR] [--uninstall]' \
    '' \
    'Installs Pentad for the current user in ~/.local, or in /usr/local when run as root.' \
    '  --prefix DIR   install under DIR instead (also PREFIX=DIR); packagers add DESTDIR=...' \
    '  --runtime DIR  install an already built Quickshell runtime instead of building one' \
    '  --uninstall    remove Pentad from the prefix; your settings in ~/.config/pentad stay'
}

fail() {
  printf '%s\n' "$1" >&2
  exit 1
}

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
action=install
runtime=
while [ "$#" -gt 0 ]; do
  case "$1" in
    --prefix) [ "$#" -ge 2 ] || { usage >&2; exit 2; }; PREFIX=$2; shift 2 ;;
    --runtime) [ "$#" -ge 2 ] || { usage >&2; exit 2; }; runtime=$2; shift 2 ;;
    --uninstall) action=uninstall; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done
if [ -z "${PREFIX-}" ]; then
  if [ "$(id -u)" -eq 0 ]; then PREFIX=/usr/local; else PREFIX=${HOME:?HOME is not set}/.local; fi
fi
prefix=$PREFIX
destdir=${DESTDIR:-}
case "$prefix" in
  /*) ;;
  *) printf 'PREFIX must be an absolute path: %s\n' "$prefix" >&2; exit 2 ;;
esac
launcher=$destdir$prefix/bin/pentad
share=$destdir$prefix/share/pentad
calendar_entry=$destdir$prefix/share/applications/org.pentad.Calendar.desktop
fonts=$destdir$prefix/share/fonts/pentad
legacy_helper=$destdir$prefix/lib/pentad/tools/recolor_wallpaper.py

# Replacing or removing files under a running shell breaks it; staged installs (DESTDIR) are never live.
if [ -z "$destdir" ] && [ -d "$share/quickshell" ] && command -v qs >/dev/null 2>&1; then
  running=$(qs list --path "$share/quickshell" --json 2>/dev/null) || running=
  case "$running" in
    *'"id"'*) fail "Pentad is running from $share/quickshell. Stop it with 'pentad stop', run this again, then 'pentad start'." ;;
  esac
fi

# On Arch, offer to install what Pentad cannot start without; optional packages stay in pentad doctor.
offer_required_packages() {
  command -v pacman >/dev/null 2>&1 || return 0
  if command -v python3 >/dev/null 2>&1; then
    missing=$(python3 "$share/quickshell/helpers/pentad_doctor.py" --root "$share/quickshell" --required-packages) || true
  else
    missing=python
  fi
  [ -n "$missing" ] || return 0
  as_root=sudo
  [ "$(id -u)" -ne 0 ] || as_root=
  suggestion="${as_root:+$as_root }pacman -S --needed $missing"
  printf '\nPentad needs these packages: %s\n' "$missing"
  if [ -t 0 ] && [ -t 1 ]; then
    printf 'Install them now with "%s"? [y/N] ' "$suggestion"
    read -r answer || answer=
    case "$answer" in
      [yY]|[yY][eE][sS])
        # Word splitting is intended: the names come from the doctor's fixed package table.
        # shellcheck disable=SC2086
        $as_root pacman -S --needed $missing && return 0
        printf 'pacman did not finish; install them later with: %s\n' "$suggestion" ;;
      *) printf 'Install them later with: %s\n' "$suggestion" ;;
    esac
  else
    printf 'Install them with: %s\n' "$suggestion"
  fi
}

remove_legacy_helper() {
  rm -f "$legacy_helper"
  rmdir "${legacy_helper%/*}" "${legacy_helper%/*/*}" 2>/dev/null || true
}

if [ "$action" = uninstall ]; then
  [ -f "$launcher" ] || [ -d "$share" ] || fail "Pentad is not installed in $destdir$prefix."
  if [ -f "$launcher" ]; then
    grep -q 'pentad start' "$launcher" || fail "$launcher is not the Pentad launcher; leaving it in place."
    rm -f "$launcher"
  fi
  rm -f "$calendar_entry"
  rm -rf "$share" "$fonts"
  remove_legacy_helper
  printf 'Removed Pentad from %s%s.\n' "$destdir" "$prefix"
  printf 'Your settings and state stay in ~/.config/pentad and ~/.local/state/pentad; delete them if you no longer need them.\n'
  exit 0
fi

staging=
work=$(mktemp -d "${TMPDIR:-/tmp}/pentad-install.XXXXXX")
clean_install() {
  if [ -n "$staging" ] && [ -e "$staging.old" ] && [ ! -e "$share/quickshell" ]; then
    mv -T "$staging.old" "$share/quickshell" ||
      printf 'Could not restore the previous runtime; it is still at %s.\n' "$staging.old" >&2
  fi
  rm -rf "$work" ${staging:+"$staging"}
}
trap clean_install EXIT
trap 'exit 130' INT TERM
if [ -z "$runtime" ]; then
  if [ -f "$script_dir/runtime/shell.qml" ]; then
    # A release tarball ships the runtime prebuilt.
    runtime=$script_dir/runtime
  elif [ -f "$script_dir/quickshell/shell.qml" ]; then
    command -v node >/dev/null 2>&1 || fail 'Building Pentad from source needs Node.js (only while installing). Install Node.js, or use a release tarball, which needs no build.'
    node "$script_dir/scripts/build-quickshell.mjs" --output "$work/quickshell"
    runtime=$work/quickshell
  else
    fail "Neither a prebuilt runtime nor the Pentad source was found in $script_dir."
  fi
fi
[ -f "$runtime/shell.qml" ] || fail "Not a Pentad Quickshell runtime: $runtime"
# Spotlight's live file index is optional: without cargo, Spotlight finds files with plocate or fd.
if [ ! -x "$runtime/helpers/pentad-find" ] && [ -f "$script_dir/native/pentad-find/Cargo.toml" ]; then
  if command -v cargo >/dev/null 2>&1; then
    mkdir -p "$work/runtime-native"
    cp -R "$runtime/." "$work/runtime-native/"
    runtime=$work/runtime-native
    "$script_dir/scripts/build-native.sh" "$runtime/helpers"
  else
    printf '%s\n' 'Rust (cargo) is not installed, so Spotlight finds files with plocate or fd instead of its live index.'
  fi
fi

mkdir -p "$share"
staging=$(mktemp -d "$share/.quickshell-new.XXXXXX")
cp -R "$runtime/." "$staging/"
chmod -R u+rwX,go+rX,go-w "$staging"
# Swap the whole tree so files removed upstream do not linger from an older version.
if [ -e "$share/quickshell" ]; then
  mv "$share/quickshell" "$staging.old"
fi
mv -T "$staging" "$share/quickshell" || fail 'Could not put the new runtime in place.'
rm -rf "$staging.old"
install -Dm755 "$script_dir/scripts/pentad" "$launcher"
install -Dm644 "$script_dir/packaging/org.pentad.Calendar.desktop" "$calendar_entry"
remove_legacy_helper
# Geist Mono as a system font, for terminals and editors. Links, so the font follows the runtime.
mkdir -p "$fonts"
for font in GeistMono-Variable.ttf GeistMono-Italic-Variable.ttf; do
  ln -sfn "$prefix/share/pentad/quickshell/assets/fonts/$font" "$fonts/$font"
done

printf 'Installed Pentad in %s%s.\n' "$destdir" "$prefix"
[ -z "$destdir" ] || exit 0
# Until the prefix is in PATH, the next steps must name the launcher by its full path to work.
pentad=pentad
case ":$PATH:" in
  *":$prefix/bin:"*) ;;
  *)
    pentad=$prefix/bin/pentad
    printf '\n%s/bin is not in your PATH. Add it in your shell profile, for example:\n  export PATH="%s/bin:$PATH"\n' "$prefix" "$prefix"
    ;;
esac
offer_required_packages
printf '%s\n' '' 'Next steps:' \
  '  1. Start Hyprland: run start-hyprland from a TTY, or pick Hyprland in your display manager.' \
  "  2. In a terminal inside Hyprland, switch the session to Pentad:  $pentad setup" \
  '     It shows every edit and asks first: Pentad starts with Hyprland, and a fresh config also gets its key bindings.' \
  "  3. Check what Pentad finds on this system:  $pentad doctor" \
  "     On Arch, $pentad doctor --install installs what the optional features use." \
  '  To wire it up by hand instead, in hyprland.lua:' \
  "       hl.on(\"hyprland.start\", function () hl.exec_cmd(\"$pentad start\") end)" \
  "     or in hyprland.conf:  exec-once = $pentad start" \
  "     Key bindings to include: $prefix/share/pentad/quickshell/defaults/hyprland-quickshell.lua"
