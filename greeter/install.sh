#!/bin/bash
# Stage or install standalone files only. Does not switch display managers,
# create a login account, modify PAM, change greetd configuration or restart services.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(dirname -- "$here")
if [[ -f "$here/assets/fonts/Geist-Variable.ttf" && -f "$here/LICENSE" ]]; then
    assets="$here/assets"
    license_root="$here"
else
    assets="$root/quickshell/assets"
    license_root="$root"
fi
dest=${DESTDIR:-}
if [[ -z "$dest" && $EUID -ne 0 ]]; then
    echo "Install into a staging directory with DESTDIR, or have an administrator install inspected files." >&2
    exit 2
fi
if [[ -n "$dest" && "$dest" != /* ]]; then
    echo "DESTDIR must be absolute" >&2
    exit 2
fi
install -d -m755 "$dest/usr/bin" "$dest/usr/lib/pentad-greeter/pentad_greeter/ui" \
    "$dest/usr/share/pentad-greeter" "$dest/usr/share/licenses/pentad-greeter" "$dest/usr/share/doc/pentad-greeter"
for name in pentad-greeter pentad-greeter-session pentad-greeter-sync; do
    install -m755 "$here/$name" "$dest/usr/bin/$name"
done
install -m755 "$here/pentad-greeter-appearance-helper" "$dest/usr/lib/pentad-greeter/"
for name in __init__.py app.py ipc.py policy.py session.py appearance.py appearance_client.py appearance_helper.py; do
    install -m644 "$here/pentad_greeter/$name" "$dest/usr/lib/pentad-greeter/pentad_greeter/$name"
done
for name in Main.qml LockClock.qml LockMetrics.qml; do
    install -m644 "$here/pentad_greeter/ui/$name" "$dest/usr/lib/pentad-greeter/pentad_greeter/ui/$name"
done
install -m644 "$assets/fonts/Geist-Variable.ttf" "$dest/usr/share/pentad-greeter/"
install -m644 "$assets/wallpapers/emerald.jpg" "$dest/usr/share/pentad-greeter/"
install -m644 "$here/greeter.toml.example" "$dest/usr/share/pentad-greeter/"
for name in brand/logo-symbolic.svg brand/logo-symbolic-dark-ink.svg material/chevron-right-symbolic.svg material/window/keyboard-symbolic.svg material/controls/contrast-symbolic.svg material/controls/bedtime-symbolic.svg material/controls/restart-alt-symbolic.svg material/controls/power-settings-new-symbolic.svg; do
    install -D -m644 "$assets/icons/$name" "$dest/usr/share/pentad-greeter/icons/$name"
done
install -m644 "$license_root/LICENSES/material-symbols-Apache-2.0.txt" "$dest/usr/share/licenses/pentad-greeter/"
install -m644 "$license_root/LICENSE" "$dest/usr/share/licenses/pentad-greeter/LICENSE"
install -m644 "$license_root/LICENSES/geist-OFL-1.1.txt" "$dest/usr/share/licenses/pentad-greeter/geist-OFL-1.1.txt"
install -m644 "$here/README.md" "$dest/usr/share/doc/pentad-greeter/README.md"
echo "Pentad Greeter files staged. Existing login service is unchanged."
