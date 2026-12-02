#!/bin/sh
# Builds Pentad's native helpers (today only pentad-find, Spotlight's live file index) into DIR.
# Without Rust's cargo it prints a note and exits 0: Spotlight then finds files with plocate or fd.
# --require makes a missing cargo or a failed build an error, for packages that promise the helper.
set -eu

require=
if [ "${1-}" = --require ]; then require=1; shift; fi
[ "$#" -eq 1 ] || { printf '%s\n' 'Usage: scripts/build-native.sh [--require] DIR' >&2; exit 2; }
destination=$1
source_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)/native/pentad-find

skip() {
  if [ -n "$require" ]; then printf '%s\n' "$1" >&2; exit 1; fi
  printf '%s\n' "$1" 'Spotlight will find files with plocate or fd instead of its live index.'
  exit 0
}

[ -f "$source_dir/Cargo.toml" ] || skip "The pentad-find source is missing from $source_dir."
command -v cargo >/dev/null 2>&1 || skip 'Rust (cargo) is not installed, so pentad-find was not built.'
cargo build --release --locked --manifest-path "$source_dir/Cargo.toml" \
  || skip 'pentad-find did not build.'
target=${CARGO_TARGET_DIR:-$source_dir/target}
install -Dm755 "$target/release/pentad-find" "$destination/pentad-find"
printf 'Built pentad-find into %s\n' "$destination"
