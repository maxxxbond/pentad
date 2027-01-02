# Packaging Pentad

The user-facing install steps are in the [README](../README.md#install). This page is for packagers and for reference.

## install.sh

`packaging/install.sh` installs from a source checkout or from a release tarball:

- In a checkout it builds the Quickshell runtime into a temporary directory first. That needs Node.js (any current LTS; the build uses only its standard library), but not pnpm or `node_modules`.
- In a release tarball it installs the prebuilt `runtime/` and needs no Node.js.
- `--runtime DIR` installs an already built runtime, for example one from `node scripts/build-quickshell.mjs --output DIR`.

Without `PREFIX` it installs into `~/.local`, or into `/usr/local` when run as root. Package builders stage the layout with `DESTDIR` and `PREFIX` (or `--prefix`):

```sh
DESTDIR="$pkgdir" PREFIX=/usr packaging/install.sh
```

After a real install (not a `DESTDIR` stage) on a system with `pacman`, it asks `pentad doctor --required-packages` for missing required packages. On a terminal it offers `sudo pacman -S --needed …` and runs it only after a yes; without a terminal it prints the command. Optional packages are never offered here. An install swaps the whole runtime directory, so files removed upstream do not linger. Outside `DESTDIR`, install and `--uninstall` refuse to run while Pentad is running from that prefix. `--uninstall` removes the launcher and the runtime, and keeps the user's settings and state in `~/.config/pentad` and `~/.local/state/pentad`.

## Experimental standalone Greeter

[Pentad Greeter](https://github.com/maxxxbond/pentad-greeter) is a separate
repository and source package; this shell repository keeps only the optional
Settings appearance integration. The normal shell package, installer and setup
path do not install or activate the separate graphical login manager. They leave
the existing greetd command, PAM, Noctalia Greeter and display-manager service
unchanged. Greeter is not a Pentad shell dependency, nor a package that
`pentad doctor --install` should silently install. Follow the separate
project's staging and isolated VM procedure. Real graphical authentication
and recovery must be verified before an administrator chooses to change the
existing greetd command.

## Install tree

- `PREFIX/bin/pentad`: the launcher. It finds the runtime at `../share/pentad/quickshell` relative to itself, following symlinks, so any prefix works without `--path`.
- `PREFIX/share/pentad/quickshell`: the runtime, with QML, assets, defaults, `LICENSE` and `LICENSES/`, and the Python helpers in `helpers/`.

Earlier versions also installed the recolor helper as `PREFIX/lib/pentad/tools/recolor_wallpaper.py`. The launcher now uses the copy in `helpers/`, and `install.sh` removes the old file.

## Dependencies

`pentad doctor` checks startup requirements and session conflicts. On Arch, `pentad doctor --install` offers only missing required packages. `pentad doctor --features` lists optional dependencies by feature without installing them. Its `FEATURES` table in `tools/pentad_doctor.py` is the source of truth. `tests/tooling/test_doctor.py` checks that the Arch package lists every package the doctor suggests. `pentad setup` (`helpers/pentad_setup.py`) reuses the doctor's probes to switch the user's Hyprland session from another shell after showing the plan: it edits files only inside `~/.config/hypr`, writes mask links into `~/.config/systemd/user` (`systemctl --user mask`) and `Hidden=true` overrides into `~/.config/autostart`, and keeps backups and a manifest (schema 2) in `~/.local/state/pentad/setup/`. Both helpers import `helpers/pentad_lua.py`, a small Lua lexer that decides which lines are complete statements and whether a file is balanced; the three files must ship together. After writing, setup runs one `hyprctl reload` (Hyprland reloads before it answers `ok`), reads `hyprctl -j configerrors`, and rolls back when errors appear that were not there before; a rollback and `--undo` reload the same way. Hyprland also reloads on its own whenever a loaded config file is replaced, so a run causes several reloads, and every reload runs the top-level code of the user's Lua config again. The optional "switch now" step sends SIGTERM to the old shell (never SIGKILL), stops its unit with `systemctl --user stop`, and starts Pentad with `hyprctl dispatch` (`hl.dsp.exec_cmd('pentad start')` under a Lua config, `exec pentad start` under hyprlang).

Required at runtime:

| What | Why | Arch package |
| --- | --- | --- |
| Hyprland | the compositor Pentad runs in | `hyprland` |
| Quickshell 0.3.2 or newer | the shell runtime | `quickshell` |
| Qt 5 Compatibility module | telemetry's alpha mask (`Qt5Compat.GraphicalEffects`) | `qt6-5compat` |
| Qt SVG | icons | `qt6-svg` |
| Python 3 | helpers for files, screenshots, Spotlight and wallpapers | `python` |

The default UI typeface, [Geist](https://github.com/vercel/geist-font), ships in `quickshell/assets/fonts/` (SIL Open Font License 1.1, `LICENSES/geist-OFL-1.1.txt`) and Pentad loads it itself, so no font package is needed; it is not in the official Arch repositories. Installing Geist system-wide only matters for the hyprlock fallback lock screen.

Optional. A missing program only turns off the feature that uses it. The Arch packages also depend on `grim`, `wl-clipboard`, `cliphist` and `python-cairo`, so Print works right after an install and Super+V only has to be activated once:

| Feature | Programs (Arch package) |
| --- | --- |
| Screenshots | `grim`, `wl-copy` (`wl-clipboard`), Pycairo (`python-cairo`); NumPy (`python-numpy`) speeds up region detection |
| Stash paste and copy | `wl-copy`, `wl-paste` (`wl-clipboard`) |
| Screen recording | `wf-recorder`; `pactl` (`libpulse`) for audio sources, `ffmpeg` to combine system audio and a microphone |
| Instant replay (off until turned on in Settings → Games) | `gpu-screen-recorder` |
| FPS and 1% lows after a game | `mangohud` |
| Clipboard history | `cliphist`, `wl-copy` |
| Opening apps and links | `gtk-launch` (`gtk3`), `xdg-open` (`xdg-utils`) |
| Emoji | Noto Color Emoji (`noto-fonts-emoji`); for the 3D style `noto-fonts-emoji-3d` with fontTools (`python-fonttools`), see below |
| Volume, audio output | `wpctl` (`wireplumber`), `pactl` (`libpulse`) |
| Audio visualizer | `cava` |
| Network and VPN, Bluetooth, Tailscale | `nmcli` (`networkmanager`), `bluetoothctl` (`bluez-utils`), `tailscale` |
| Isolated Tailscale app routes | `tailscale`, `ip` (`iproute2`), `nft` (`nftables`), `sudo` and the [optional system service setup](../docs/development/quickshell.md#isolated-tailscale-setup) |
| Network settings: mobile modem, OpenVPN import, iPhone USB tethering | `mmcli` (`modemmanager`, running), `networkmanager-openvpn`, `usbmuxd` |
| Power profiles, brightness | `power-profiles-daemon` with `busctl` (`systemd`), `brightnessctl` or `ddcutil` |
| Night light, color picker | `hyprsunset`, `hyprpicker` |
| Session, lock screen, keep awake, overnight mode | `busctl`, `loginctl`, `systemd-inhibit` (`systemd`), `hypridle` (starts `pentad lock`), `hyprlock` (fallback locker); overnight mode also uses `openrgb` and openrazer when present |
| Settings: date and time, default apps | `timedatectl` (`systemd`; changes ask polkit), `xdg-mime` (`xdg-utils`) |
| Lyrics, weather, album art | `curl` |
| Notices from tools | `notify-send` (`libnotify`) |
| File picker, shelf previews | PyGObject (`python-gobject`) with xdg-desktop-portal, or `zenity` for the picker |
| Image tools, wallpaper colors | `magick` (`imagemagick`) |
| Audio and video, PDF, archives | `ffmpeg`, `qpdf`, `gs` (`ghostscript`), `pdftoppm` and `pdftotext` (`poppler`), `7z` (`7zip`), `zstd` |
| Text recognition, QR scanning, phone link QR | `tesseract` with `tesseract-data-eng`, `zbarimg` (`zbar`), `qrencode` |
| Styled QR code widget and all barcode reading | Compatible [Pentad Tools](https://github.com/maxxxbond/pentad-tools) executable with QR and barcode protocol 1 and native encoder/decoder |
| Portable sidebar file jobs | Reviewed Pentad Tools with host protocol 1 installed in the same Python environment that runs Shell; an isolated CLI install alone is insufficient |
| Subtitles, trim silence (media tool) | `whisper-ctranslate2` and, to trim, `auto-editor`; neither is in the Arch repositories, so install both with `pipx install whisper-ctranslate2 auto-editor`. The compatible Whisper CLI must already have the small model cached locally. File jobs request offline/cache-only transcription; they do not download models or retry online |
| Model provider keys in the keyring | `secret-tool` (`libsecret`) with a Secret Service such as GNOME Keyring or KWallet |
| Translation, YAML widget, LocalSend | `trans` (`translate-shell`) or `jq`, `yq` (`go-yq`), `localsend` |
| Phone link (battery, find my phone, send clipboard and files) | KDE Connect (`kdeconnect`, its daemon running and the phone paired) with `busctl` (`systemd`) |
| Firewall settings (what may reach this computer, one-click fix when the firewall keeps the phone out) | firewalld (`firewalld`, running), with a polkit agent for the password |
| Sound filters and the equalizer | PipeWire with WirePlumber 0.5 or newer; `noise-suppression-for-voice` for noise suppression, `swh-plugins` for the gate, compressor and limiter, `lsp-plugins-ladspa` for automatic loudness and the de-esser, `deepfilternet-ladspa` for DeepFilterNet. Settings → Sound offers to install them |
| Update checks and Arch news in the bar | `checkupdates` (`pacman-contrib`); AUR updates through `paru` or `yay` and Flatpak updates when they are installed |
| Battery status, low-battery warnings, charge limit | `upower` (the charge limit needs UPower 1.90 and a battery whose firmware supports thresholds) with `busctl` (`systemd`) |

Pentad serves desktop notifications and draws the wallpaper itself: the one chosen in Settings → Wallpaper, or until then one of the three it ships in `quickshell/assets/wallpapers/` (original artwork under Pentad's license, drawn by `scripts/generate-wallpapers.py`). Another notification daemon (mako, dunst, swaync) or wallpaper daemon (hyprpaper, swaybg, swww) conflicts with it; `pentad doctor` warns when one is running. Bind keys to `pentad wallpaper random|next|previous` or `pentad wallpaper set <file>`.

Google's 3D emoji (`noto-fonts-emoji-3d`, the style of Android 17) come as an sbix font with the same family name as the flat Noto emoji. Qt Quick draws sbix glyphs blank, and fontconfig prefers that font, so on its own it leaves Pentad and other Qt programs without emoji. With fontTools (`python-fonttools`) installed, `pentad start` rewrites the same pictures in the CBDT format of the flat Noto font to `~/.local/share/fonts/pentad/` and hides the other "Noto Color Emoji" files with `~/.config/fontconfig/conf.d/90-pentad-emoji-3d.conf`, so every program uses the copy. It converts again after the package is updated, and removes both files after it is uninstalled. The first start after an install takes about two seconds longer; later starts only compare the file's size and date.

The native screenshot editor needs no external annotation application. `xdg-user-dir` is used when available to find the Pictures folder. Right-click the screenshot button to configure shortcuts and export a Hyprland Lua fragment; the fragment is not activated automatically.

The styled QR widget is a client of Pentad Tools, not an independent renderer.
It checks `pentad-tools list` once when first used and accepts only its QR
protocol 1 catalog. Preview and export pass JSON through stdin to
`pentad-tools qr --protocol 1`. No QR payload goes into process arguments;
themes and both image formats are owned by the standalone application.
If the owner is absent or incompatible, the widget explains the dependency
and offers Retry. The basic phone-link QR remains unchanged. The bar, resident worker and sidebar file tool use the same read-only barcode owner; missing or incompatible Tools reports unavailable instead of using an old decoder. One decoded text code is copied exactly, through stdin rather than arguments. Multiple, empty or binary codes open a transient chooser; copying a selected Base64 payload is explicit. The Arch packages depend on `pentad-tools`, which the `[pentad]` repository builds from a pinned revision (`packaging/pacman/tools/PKGBUILD`) for the system Python, so the worker can import it and the live ISO gets it too. Host-only replay branding and editing remain explicit routes. Do not substitute an unpinned
source checkout or download code at runtime.

## Arch package

`packaging/arch/PKGBUILD` builds `pentad-git` from the checkout it lives in:

```sh
cd packaging/arch
makepkg -si
```

Its dependency `pentad-tools` comes from the `[pentad]` repository; without that repository, build it first with `makepkg -si` in `packaging/pacman/tools`.

`makepkg` updates the `pkgver` line from git; do not commit that change.

## pacman repository

`packaging/pacman/build-repo.sh <version> <PKGBUILD> <site>` builds the signed repository `[pentad]` that GitHub Pages serves. It runs as root in an `archlinux:base-devel` container, checks the private key in `PACMAN_GPG_PRIVATE_KEY` in a throwaway keyring and stops unless its fingerprint is that of `packaging/pacman/pentad.asc`, then takes the key out of its environment. It builds the release package as an unprivileged user with a clean environment, so the PKGBUILD never sees the key, imports the key only after every build, signs the package, and creates the database with `repo-add` and signs that too. `site/` then holds `x86_64/pentad.db`, `pentad.files`, the packages and their signatures, `pentad.asc`, the one-command installer `install.sh` (a copy of `packaging/pacman/install.sh`) and an `index.html` from `packaging/pacman/index.html`. `PACMAN_UNSIGNED=1` skips signing; `SRCDEST` lets it build a local source archive under the release's name.

### pentad-quickshell

The repository also carries `pentad-quickshell`, built from `packaging/pacman/quickshell/PKGBUILD`. Quickshell uses private Qt APIs and has to be rebuilt for every Qt release; a build for Qt 6.12.0 under Qt 6.12.1 prints "Quickshell was built against Qt 6.12.0 but the system has updated to Qt 6.12.1" and can crash. Arch rebuilds its own `quickshell` only some time after a Qt update, so `pentad-quickshell` (which `provides` and `conflicts` with `quickshell`) is built for the `qt6-base` in Arch at build time. Its `pkgrel` comes from that Qt version (6.12.1 gives 61201), so every Qt release yields a newer package that `pacman -Syu` picks up. A build that the published repository already holds for the current Qt and the current signing key is downloaded, its signature checked, and reused. When the published key differs, rebuild from source instead of trusting or resigning old-key binaries.

`build-repo.sh --refresh <site>` (with `PACMAN_RELEASE_TAG=vX.Y.Z`) takes the signed `pentad` package attached to that release instead of building it, renews `pentad-quickshell` when Qt changed, and exits with 3 when the published site is already current. The Pacman repository workflow (`.github/workflows/pacman-repository.yml`) runs it every hour and deploys only when something changed; it shares a concurrency group with the release's pacman job, so the two never deploy over each other. To follow a new Quickshell release, change `pkgver` and `_commit` in its PKGBUILD together.

The `pentad` packages install a pacman hook, `/usr/share/libalpm/hooks/pentad-quickshell.hook` (from `packaging/pacman/hook/`). After Qt or Quickshell is updated it runs `qs --private-check-compat` and, on a mismatch, prints what to do for the Quickshell package that is installed. It never fails the transaction. `pentad doctor` reports the same mismatch.

### install.sh

`curl -fsSL https://maxxxbond.github.io/pentad/install.sh | sh` shows its plan and asks on the terminal (`sh -s -- --yes` skips the question), checks the downloaded key against the fingerprint written in the script before `pacman-key` trusts it, adds `[pentad]` to `/etc/pacman.conf` once, and runs `pacman -Syu --needed pentad pentad-quickshell` (plus `hyprland eza noto-fonts` when Hyprland is missing; `pentad` itself depends on kitty, fish, starship, `ttf-jetbrains-mono-nerd` and fastfetch). With `--yes` it passes `--noconfirm --ask 4`, which answers only pacman's "replace quickshell?" question with yes. The whole script is one function called on its last line, so a download cut short runs nothing. When the signing key changes, update the fingerprint in the script too (a test checks it against `pentad.asc`). For the 0.5.0 rotation the installer shows the retired project key in its plan and removes it only after the new key is verified and locally signed. Users must verify the new fingerprint independently before rerunning it.

The Packaging workflow runs `build-repo.sh` on pull requests with a throwaway key, building both packages from source, then installs from the result with `install.sh` (pointed at that repository and key) over Arch's `quickshell`, runs it a second time, and checks `qs --private-check-compat`. [Releasing](../docs/development/releasing.md#pacman-repository) describes the release side and the key.

## AUR packages

`packaging/aur/` holds the two AUR packages. Publishing them is paused while AUR registration is closed; [Releasing](../docs/development/releasing.md#aur-packages) explains how to turn it back on. Once published, edit them here, never on the AUR: the release workflow overwrites the AUR copies.

- `pentad/PKGBUILD` builds the latest release from its tag's source archive (`$url/archive/refs/tags/v$pkgver.tar.gz`). It needs Node.js only to build.
- `pentad-git/PKGBUILD` builds the newest commit on `main`; `pkgver()` names it after the version and commit, so it needs no update on the AUR when `main` moves. It provides and conflicts with `pentad`.

Both build the runtime with `scripts/build-quickshell.mjs` in `build()` and install it through `packaging/install.sh --runtime`, so the layout matches the other install methods. Their `depends` and `optdepends` must equal those in `packaging/arch/PKGBUILD`; `tests/tooling/test_packaging_aur.py` checks that.

`packaging/aur/publish.sh <package> <version>` publishes one of them. It runs as root in an `archlinux:base-devel` container, sets `pkgver` and `pkgrel=1`, fills in the checksum with `updpkgsums`, builds the package as an unprivileged user to prove it works, regenerates `.SRCINFO`, and pushes `PKGBUILD` and `.SRCINFO` to `ssh://aur@aur.archlinux.org/<package>.git` with the key in `AUR_SSH_PRIVATE_KEY`. `AUR_REMOTE` points it at another repository and `AUR_DRY_RUN=1` stops before the push. The Packaging workflow runs it against a local repository; while publishing is paused that job runs only when started by hand. [Releasing](../docs/development/releasing.md) describes when it runs.

## Release tarball

```sh
node scripts/package-release.mjs [--output DIRECTORY]
```

It writes `pentad-<version>.tar.gz` and a `.sha256` file to `dist/release/` by default. The tarball contains the prebuilt `runtime/`, `scripts/pentad`, `packaging/install.sh`, the README and the licenses, so users install it with `packaging/install.sh` and no build tools. It is reproducible: file times come from the last commit, or from `SOURCE_DATE_EPOCH`. The release workflow attaches it and its checksum to every GitHub release.

## Standalone Capture pin

`[pentad]` can also contain independently released Capture through the disabled-by-default `packaging/pacman/capture.pin`. Both the Shell release and hourly repository refresh stage the same exact reviewed Capture asset before signing the repository. No `latest` Capture lookup, separate signing secret, or automatic user installation is involved. See [the activation procedure](../docs/development/releasing.md#standalone-capture-in-the-signed-repository). The generated repository page exposes the standalone install command only after a pin is enabled and its asset validated.
