#!/bin/bash
# Produce a self-contained, reproducible source tarball; never activate a display manager.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
if [[ $# != 1 || "$1" != /* || -e "$1" || -L "$1" ]]; then
    echo "Usage: $0 /absolute/path/new-pentad-greeter-source.tar.gz" >&2
    exit 2
fi
output=$1
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
DESTDIR="$tmp/stage" "$here/install.sh"
bundle="$tmp/pentad-greeter"
install -d -m755 "$bundle/assets/fonts" "$bundle/assets/wallpapers" "$bundle/LICENSES" "$bundle/tests"
stage="$tmp/stage/usr"
for name in README.md greeter.toml.example; do install -m644 "$here/$name" "$bundle/$name"; done
for name in install.sh build-source.sh pentad-greeter pentad-greeter-session pentad-greeter-sync pentad-greeter-appearance-helper; do
    install -m755 "$here/$name" "$bundle/$name"
done
cp -a "$stage/lib/pentad-greeter/pentad_greeter" "$bundle/"
cp -a "$stage/share/pentad-greeter/icons" "$bundle/assets/"
install -m644 "$stage/share/pentad-greeter/Geist-Variable.ttf" "$bundle/assets/fonts/"
install -m644 "$stage/share/pentad-greeter/emerald.jpg" "$bundle/assets/wallpapers/"
install -m644 "$stage/share/licenses/pentad-greeter/LICENSE" "$bundle/LICENSE"
for name in geist-OFL-1.1.txt material-symbols-Apache-2.0.txt; do
    install -m644 "$stage/share/licenses/pentad-greeter/$name" "$bundle/LICENSES/$name"
done
for name in test_core.py test_appearance.py test_install.py qt_fixture.py; do
    install -m644 "$here/tests/$name" "$bundle/tests/$name"
done
# No VCS state, caches, personal configs, Quickshell runtime or machine-specific files.
tar -C "$tmp" --sort=name --owner=0 --group=0 --numeric-owner --mtime="@${SOURCE_DATE_EPOCH:-0}" -cf - pentad-greeter | gzip -n >"$tmp/source.tar.gz"
# Refuse to overwrite a file created concurrently.
( set -o noclobber; cat "$tmp/source.tar.gz" >"$output" )
echo "Standalone source bundle staged; no installation or login takeover performed."
