#!/bin/sh
# Installs Pentad on Arch Linux with one command:
#   curl -fsSL https://maxxxbond.github.io/pentad/install.sh | sh
# It trusts the [pentad] signing key, adds the repository to /etc/pacman.conf, and installs Pentad with the
# Quickshell build that the repository keeps in step with Arch's Qt. It shows the plan (what it removes, installs
# and updates, with versions) and asks first; pass --yes (curl ... | sh -s -- --yes) to skip the question.
# Every step can be repeated safely. Set NO_COLOR to print without colours.
# The release workflow publishes this file next to the repository; edit it in packaging/pacman/install.sh.

# Everything runs inside main, so a download cut short runs nothing.
main() {
  set -eu
  repository=https://maxxxbond.github.io/pentad
  fingerprint=BAA6670DFC93673A500A22139E24C4499A8B4410
  retired_fingerprint=17F12EB62F7BC091FE25022500326A8AA7050737
  conf=/etc/pacman.conf

  # Colours only on a terminal that wants them.
  if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
    esc=$(printf '\033')
    bold="$esc[1m" dim="$esc[2m" red="$esc[31m" green="$esc[32m" yellow="$esc[33m" cyan="$esc[36m" reset="$esc[0m"
  else
    bold='' dim='' red='' green='' yellow='' cyan='' reset=''
  fi

  say() { printf '%s\n' "$*"; }
  heading() { printf '\n%s%s%s\n' "$bold" "$*" "$reset"; }
  fail() { printf '%sPentad installer:%s %s\n' "$red$bold" "$reset" "$*" >&2; exit 1; }

  assume_yes=
  for argument in "$@"; do
    case "$argument" in
      -y|--yes) assume_yes=1 ;;
      -h|--help) say 'Usage: curl -fsSL https://maxxxbond.github.io/pentad/install.sh | sh [-s -- --yes]'; return 0 ;;
      *) fail "unknown argument: $argument" ;;
    esac
  done

  command -v pacman >/dev/null 2>&1 || fail 'this installer is for Arch Linux and needs pacman.'
  arch=$(uname -m)
  [ "$arch" = x86_64 ] || fail "the [pentad] repository has x86_64 packages only, not $arch."
  # Hyprland draws with OpenGL ES 3.0 or newer. Only a warning: eglinfo (mesa-utils) is often missing, and the
  # packages install anyway.
  if command -v eglinfo >/dev/null 2>&1; then
    gles=$(eglinfo -B -p gbm 2>/dev/null | sed -n 's/^ *OpenGL ES profile version: *OpenGL ES \([0-9]*\.[0-9]*\).*/\1/p' | head -n 1)
    case "$gles" in
      [012].*) printf '%s!%s This graphics card offers OpenGL ES %s only. Hyprland, and so Pentad, needs 3.0 or newer:\n  Intel HD Graphics 2000, NVIDIA GeForce 8 or AMD Radeon HD 2000 and newer.\n' \
        "$yellow$bold" "$reset" "$gles" ;;
    esac
  fi
  if [ "$(id -u)" -eq 0 ]; then
    as_root=
  elif command -v sudo >/dev/null 2>&1; then
    as_root=sudo
  else
    fail 'run this as root, or install sudo first.'
  fi

  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT

  # What is already in place, so a second run skips it. The keyring is readable without root, so the plan
  # is shown before sudo asks for a password; if it cannot be read, the key is simply added again.
  has_repository=
  grep -q '^[[:space:]]*\[pentad\][[:space:]]*$' "$conf" && has_repository=1
  # Detect the exact retired primary key, not unrelated locally trusted repository keys.
  list_key() {
    if [ -z "$as_root" ]; then
      pacman-key --list-keys "$1" >/dev/null 2>&1
    else
      gpg --homedir /etc/pacman.d/gnupg --batch --list-keys "$1" >/dev/null 2>&1
    fi
  }
  trusts_key=
  retired_key=
  list_key "$fingerprint" && trusts_key=1
  list_key "$retired_fingerprint" && retired_key=1
  # When rotating, explicitly validate and locally sign the new key even if a public
  # copy was already present. Do not remove the retired key before that succeeds.
  [ -z "$retired_key" ] || trusts_key=
  packages='pentad pentad-quickshell'
  # A bare system gets a compositor, eza for file icons and fonts for applications; pentad itself
  # brings kitty for Hyprland's Super+Q with fish, starship and its font.
  pacman -Qq hyprland >/dev/null 2>&1 || packages="$packages hyprland eza noto-fonts"

  # The versions the repository offers now, as "name version conflict..." lines.
  offered="$work/offered"
  if curl -fsSL "$repository/$arch/pentad.db" -o "$work/pentad.db" 2>/dev/null; then
    tar -xzOf "$work/pentad.db" --wildcards '*/desc' 2>/dev/null | awk '
      /^%[A-Z]+%$/ { field = $0; next }
      /^$/ { field = ""; next }
      field == "%NAME%" { if (line != "") print line; line = $0 }
      field == "%VERSION%" { line = line " " $0 }
      field == "%CONFLICTS%" { sub(/[<>=].*/, ""); line = line " " $0 }
      END { if (line != "") print line }
    ' >"$offered" || : >"$offered"
  else
    : >"$offered"
  fi
  offered_version() {
    awk -v name="$1" '$1 == name { print $2; exit }' "$offered"
  }
  # The installed packages a new one pushes out: whatever it conflicts with, and its own -git build.
  pushed_out() {
    for other in $(awk -v name="$1" '$1 == name { for (i = 3; i <= NF; i++) print $i; exit }' "$offered") "$1-git"; do
      pacman -Q "$other" 2>/dev/null || :
    done
  }

  installs='' updates='' replaces='' current=''
  for package in $packages; do
    new=$(offered_version "$package")
    [ -n "$new" ] || new=$(pacman -Si "$package" 2>/dev/null | awk -F': ' '/^Version/ { print $2; exit }')
    shown_new="${new:-latest}"
    old=$(pacman -Q "$package" 2>/dev/null | awk '{ print $2 }')
    if [ -n "$old" ]; then
      if [ "$old" = "$new" ]; then
        current="$current
  ${dim}=${reset} $package $old"
      else
        updates="$updates
  ${yellow}↑${reset} $package ${dim}$old${reset} → ${green}$shown_new${reset}"
      fi
      continue
    fi
    gone=$(pushed_out "$package")
    if [ -n "$gone" ]; then
      replaces="$replaces$(say "$gone" | while read -r name version; do
        # Pads the old package to one column, so the arrows line up.
        pad=$((36 - ${#name} - ${#version})); [ "$pad" -gt 1 ] || pad=1
        printf '\n  %s−%s %s %s%s%s%*s→  %s+%s %s %s%s%s' "$red" "$reset" "$name" "$dim" "$version" "$reset" "$pad" '' \
          "$green" "$reset" "$package" "$green" "$shown_new" "$reset"
      done)"
    else
      installs="$installs
  ${green}+${reset} $package ${green}$shown_new${reset}"
    fi
  done

  pentad_version=$(offered_version pentad)
  pentad_version=${pentad_version%-*}
  say "${bold}${cyan}Pentad${reset}${bold} ${pentad_version:-installer}${reset} ${dim}from $repository${reset}"
  if [ -n "$replaces" ]; then
    heading "Replaces ${dim}(removed → installed in its place)${reset}"
    say "${replaces#?}"
  fi
  [ -z "$installs" ] || { heading 'Installs'; say "${installs#?}"; }
  [ -z "$updates" ] || { heading 'Updates'; say "${updates#?}"; }
  [ -z "$current" ] || { heading "Already up to date"; say "${current#?}"; }
  heading 'Also'
  [ -n "$trusts_key" ] || say "  ${cyan}•${reset} trusts the signing key ${dim}$fingerprint${reset}"
  [ -z "$retired_key" ] || say "  ${cyan}•${reset} removes the retired Pentad key ${dim}$retired_fingerprint${reset}"
  [ -n "$has_repository" ] || say "  ${cyan}•${reset} adds [pentad] to $conf"
  say "  ${cyan}•${reset} updates the rest of the system ${dim}(pacman -Syu --needed $packages)${reset}"
  if say "$replaces" | grep -q 'pentad-quickshell'; then
    say ''
    say "${dim}pentad-quickshell is Quickshell rebuilt for the Qt in Arch right now, so a Qt update can no longer${reset}"
    say "${dim}leave the shell on a build for the old Qt.${reset}"
  fi
  say ''

  if [ -z "$assume_yes" ]; then
    # Under curl | sh the script itself arrives on stdin, so the answer comes from the terminal.
    [ -r /dev/tty ] || fail 'no terminal to ask on; run it again with: sh -s -- --yes'
    printf '%sContinue?%s [Y/n] ' "$bold" "$reset"
    read -r answer </dev/tty || answer=n
    case "$answer" in
      ''|y|Y|yes|Yes) ;;
      *) say 'Nothing was changed.'; return 0 ;;
    esac
  fi

  if [ -z "$trusts_key" ]; then
    curl -fsSL "$repository/pentad.asc" -o "$work/pentad.asc" || fail "could not download $repository/pentad.asc"
    # The key is checked against the fingerprint in this script before pacman trusts it.
    found=$(GNUPGHOME="$work" gpg --batch --with-colons --show-keys "$work/pentad.asc" 2>/dev/null |
      awk -F: '$1 == "pub" { primary=1; next } $1 == "fpr" && primary { print $10; primary=0 }')
    [ "$found" = "$fingerprint" ] || fail "the downloaded key is ${found:-unreadable}, not $fingerprint; nothing was changed."
    # A keyring without its own secret key cannot sign the key it trusts; pacman-key --init makes one.
    $as_root gpg --homedir /etc/pacman.d/gnupg --batch --list-secret-keys 2>/dev/null | grep -q '^sec' ||
      $as_root pacman-key --init
    $as_root pacman-key --add "$work/pentad.asc"
    $as_root pacman-key --lsign-key "$fingerprint"
  fi
  # The old project-specific key is retired, not a fallback. Only after the
  # replacement has been verified and locally signed, and after the plan was accepted.
  if [ -n "$retired_key" ]; then
    $as_root pacman-key --delete "$retired_fingerprint"
  fi

  if [ -z "$has_repository" ]; then
    # shellcheck disable=SC2016  # $arch is pacman's, not the shell's
    printf '\n[pentad]\nServer = %s/$arch\n' "$repository" | $as_root tee -a "$conf" >/dev/null
  fi

  # The replacements were shown and agreed to above, so pacman is not left to ask "remove quickshell?" again
  # with a default of no: --ask 4 answers that one question with yes and leaves every other default alone.
  if [ -n "$assume_yes" ]; then
    # shellcheck disable=SC2086
    $as_root pacman -Syu --needed --noconfirm --ask 4 $packages
  else
    # shellcheck disable=SC2086
    $as_root pacman -Syu --needed --ask 4 $packages </dev/tty
  fi

  installed=$(pacman -Q pentad 2>/dev/null | awk '{ print $2 }')
  say ''
  say "${green}${bold}✓${reset} ${bold}Pentad ${installed}${reset} is installed."
  if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    say "  Run ${bold}pentad setup${reset} to start it with Hyprland and switch to it now."
  else
    say "  Start Hyprland with ${bold}start-hyprland${reset}, open a terminal with Super+Q and run:"
    say "    ${bold}pentad setup${reset}"
  fi
  say "  ${dim}Updates arrive with every \"sudo pacman -Syu\".${reset}"
}

main "$@"
