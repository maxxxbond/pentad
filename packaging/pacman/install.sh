#!/bin/sh
# Installs Pentad on Arch Linux with one command:
#   curl -fsSL https://maxxxbond.github.io/pentad/install.sh | sh
# It trusts the [pentad] signing key, adds the repository to /etc/pacman.conf, and installs Pentad with the
# Quickshell build that the repository keeps in step with Arch's Qt. It shows the plan and asks first; pass
# --yes (curl ... | sh -s -- --yes) to skip the question. Every step can be repeated safely.
# The release workflow publishes this file next to the repository; edit it in packaging/pacman/install.sh.

# Everything runs inside main, so a download cut short runs nothing.
main() {
  set -eu
  repository=https://maxxxbond.github.io/pentad
  fingerprint=17F12EB62F7BC091FE25022500326A8AA7050737
  conf=/etc/pacman.conf

  say() { printf '%s\n' "$*"; }
  fail() { printf 'Pentad installer: %s\n' "$*" >&2; exit 1; }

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
  if [ "$(id -u)" -eq 0 ]; then
    as_root=
  elif command -v sudo >/dev/null 2>&1; then
    as_root=sudo
  else
    fail 'run this as root, or install sudo first.'
  fi

  # What is already in place, so a second run skips it.
  has_repository=
  grep -q '^[[:space:]]*\[pentad\][[:space:]]*$' "$conf" && has_repository=1
  trusts_key=
  $as_root pacman-key --list-keys "$fingerprint" >/dev/null 2>&1 && trusts_key=1
  packages='pentad pentad-quickshell'
  # A bare system gets a compositor, a terminal for Hyprland's Super+Q and fonts for applications.
  pacman -Qq hyprland >/dev/null 2>&1 || packages="$packages hyprland kitty noto-fonts"

  say 'This installs Pentad from its signed pacman repository:'
  [ -n "$trusts_key" ] || say "  - trust the signing key $fingerprint"
  [ -n "$has_repository" ] || say "  - add [pentad] to $conf"
  say "  - pacman -Syu --needed $packages"
  say ''
  say 'pentad-quickshell is Quickshell rebuilt for the Qt in Arch right now. It replaces Arch'"'"'s quickshell'
  say 'package, so a Qt update can no longer leave the shell on a build for the old Qt.'
  if [ -z "$assume_yes" ]; then
    # Under curl | sh the script itself arrives on stdin, so the answer comes from the terminal.
    [ -r /dev/tty ] || fail 'no terminal to ask on; run it again with: sh -s -- --yes'
    printf 'Continue? [Y/n] '
    read -r answer </dev/tty || answer=n
    case "$answer" in
      ''|y|Y|yes|Yes) ;;
      *) say 'Nothing was changed.'; return 0 ;;
    esac
  fi

  if [ -z "$trusts_key" ]; then
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    curl -fsSL "$repository/pentad.asc" -o "$work/pentad.asc" || fail "could not download $repository/pentad.asc"
    # The key is checked against the fingerprint in this script before pacman trusts it.
    found=$(GNUPGHOME="$work" gpg --batch --with-colons --show-keys "$work/pentad.asc" 2>/dev/null |
      awk -F: '$1 == "fpr" { print $10; exit }')
    [ "$found" = "$fingerprint" ] || fail "the downloaded key is ${found:-unreadable}, not $fingerprint; nothing was changed."
    # A keyring without its own secret key cannot sign the key it trusts; pacman-key --init makes one.
    $as_root gpg --homedir /etc/pacman.d/gnupg --batch --list-secret-keys 2>/dev/null | grep -q '^sec' ||
      $as_root pacman-key --init
    $as_root pacman-key --add "$work/pentad.asc"
    $as_root pacman-key --lsign-key "$fingerprint"
  fi

  if [ -z "$has_repository" ]; then
    # shellcheck disable=SC2016  # $arch is pacman's, not the shell's
    printf '\n[pentad]\nServer = %s/$arch\n' "$repository" | $as_root tee -a "$conf" >/dev/null
  fi

  # pentad-quickshell conflicts with Arch's quickshell. --noconfirm alone would answer "remove quickshell?" with
  # no; --ask 4 answers that one question with yes and leaves every other default alone.
  if [ -n "$assume_yes" ]; then
    # shellcheck disable=SC2086
    $as_root pacman -Syu --needed --noconfirm --ask 4 $packages
  else
    # shellcheck disable=SC2086
    $as_root pacman -Syu --needed $packages </dev/tty
  fi

  say ''
  if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    say 'Pentad is installed. Run "pentad setup" to start it with Hyprland and switch to it now.'
  else
    say 'Pentad is installed. Start Hyprland with "start-hyprland", open a terminal with Super+Q and run:'
    say '  pentad setup'
  fi
  say 'Updates arrive with every "sudo pacman -Syu".'
}

main "$@"
