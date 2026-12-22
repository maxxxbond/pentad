# Light, dark and automatic appearance

Settings → Appearance → Mode is **Dark**, **Light** or **Automatic** (`theme.appearance`: `dark`, `light`, `auto`). Automatic is light from `theme.lightFrom` until `theme.darkFrom` (local `HH:MM`, 07:00 and 19:00 by default) and dark for the rest of the day. A range that passes midnight works too.

## How it resolves

- `theme/Theme.qml` keeps the saved document in `Theme.document` and the document with the appearance in effect in `Theme.config`. While the mode is automatic a one-minute timer resolves it again, so the switch also happens after a suspend.
- Everything that draws reads `Theme.config.appearance` and `Theme.tokens`, which are only ever `dark` or `light`. The wallpaper accent candidates and the recolored wallpaper follow the resolved theme, so they change at the switch too.
- The quick settings tile "Dark theme" shows "Automatic" in automatic mode. Pressing it picks a fixed mode, the opposite of the one in effect.
- The rules are in `logic/appearance.mjs`. The palettes are in `logic/theme.mjs`: the light one carries the same sage tint as the dark one. On the light theme the accent is deepened in OKLCH, keeping its hue and growing its chroma up to 1.3 times, until it has Lc 60 (APCA) on the highest tonal level, so accent fills carry the light ink at Lc 75 or more and read as a richer tone rather than a grey one (`deepenedOn` in `logic/theme.mjs`). Colours taken from elsewhere and drawn as ink, such as the cover colour on the music card, go through `Theme.readable()`, which does the same on the raised level. The dark theme keeps accents as they are.

## Wallpaper gallery

The wallpaper gallery keeps its full screen picker on wide layouts and uses a dropdown on narrow
ones. Choosing a screen is separate from changing wallpaper. If the selected screen disconnects,
it stays identified as unavailable until you explicitly pick a different target; the gallery never
falls back to applying on all screens. The narrow thumbnail grid uses one column rather than
shrinking two cards past their useful size.

## Apps

With `theme.appThemes` on (Settings → Appearance → Applications → Match apps to the theme, on by default), `shell/AppAppearance.qml` runs `tools/pentad_appearance.py dark|light` once the saved theme is loaded and whenever the appearance in effect changes. The helper:

- sets `org.gnome.desktop.interface color-scheme` to `prefer-dark` or `prefer-light` (`default` on schemas older than GNOME 47). GTK 4, libadwaita, Qt 6 through the desktop portal, Firefox and Chromium follow it.
- switches `gtk-theme` for GTK 3 apps only between two installed variants of the current theme (`Adwaita` and `Adwaita-dark`, `Foo` and `Foo-dark`). A theme without a variant is left alone.
- writes nothing when the values already match, and does nothing when `gsettings` is missing.

The same switch gives the terminal and its TUI apps the Pentad palette. `logic/terminal-theme.mjs` derives both variants from `resolveTheme()` (so the accent and a wallpaper palette carry over): sixteen ANSI colours whose chromatic ones keep Lc 45 on the surface, the foreground, cursor and selection. `shell/AppAppearance.qml` hands them to `tools/pentad_terminal_theme.py` whenever they change, which writes, for programs that are installed or already configured:

- kitty: `dark-theme.auto.conf`, `light-theme.auto.conf` and `no-preference-theme.auto.conf` in kitty's config directory. kitty 0.38 and newer read them on their own and follow the color scheme above through the Settings portal. Next to them goes a `kitty.conf` with Pentad's look and no colours: JetBrainsMono Nerd Font 11 (from `ttf-jetbrains-mono-nerd`, which also has the prompt's glyphs), wide padding, a slightly translucent background for Hyprland's blur, a beam cursor with a short trail, rounded tabs, Ctrl+C that copies a selection and Ctrl+plus/minus/0 zoom, so a fresh kitty matches the shell instead of showing kitty's defaults. Without that portal (common on Hyprland) kitty always takes the no-preference file, so it carries the appearance in effect and is rewritten at every switch; running kittys get SIGUSR1 to reload when a file changed.
- fish: `themes/pentad.theme` with `[light]`, `[dark]` and `[unknown]` variants (Newer fish takes `[unknown]` when the terminal does not report its background; it carries the appearance in effect, like kitty's no-preference file), and `conf.d/pentad-theme.fish`, which runs `fish_config theme choose pentad --no-override` in interactive shells. fish picks the variant that matches the terminal's background, and colours the user set themselves stay.

- fastfetch: `fastfetch/config.jsonc` (its mark is a `//` comment, since JSONC has no `#` comments) shows the Pentad mark drawn in text: the facets are filled with the word "pentad" in the mark's own emerald colours, deepened on the light theme until they read. Keys are in the accent with an arrow before each value. The text comes from `scripts/generate-ascii-logo.py`, which turns `docs/assets/brand/mark.svg` into `logic/ascii-logo.mjs`; run it again when the mark changes.
- btop: `btop/themes/pentad.theme` in the appearance in effect, rewritten at every switch, with an empty `main_bg` so btop draws on the terminal's own translucent background; box outlines take the separator colour and the graphs run from the accent or the status colours. `btop.conf` belongs to btop, which rewrites it on exit, so only its `color_theme` line changes, and only while it still names btop's `Default` theme or there is no `btop.conf` yet: a theme picked in btop's menu stays. Running btops get SIGUSR2 when either file changed, which btop 1.3.1 and newer take as a reload; the helper asks `btop --version` first, because older btops quit on that signal.
- lazygit: `lazygit/config.yml` with `gui.theme` in the appearance in effect and `gui.darkTheme`/`gui.lightTheme` for both (lazygit 0.66 and newer ask the terminal whether it is light or dark and pick one; older ones read `gui.theme`). That is written only while there is no `config.yml` or it is still Pentad's. Next to a `config.yml` the user wrote, the colours go to `lazygit/pentad-theme.yml` instead, and `fish/conf.d/pentad-lazygit.fish` sets `LG_CONFIG_FILE` to `pentad-theme.yml,config.yml` in interactive fish: lazygit merges them in that order, so everything the user set, colours included, wins. An `LG_CONFIG_FILE` the user set already is left alone.
- yazi: two flavors, `yazi/flavors/pentad-dark.yazi/flavor.toml` and `pentad-light.yazi/flavor.toml`, and a `theme.toml` that names them under `[flavor]` when there is none. yazi asks the terminal for its background and takes the matching flavor, like fish. The flavors set the bars, markers, borders and popups; file type colours stay yazi's own, which use the ANSI colours above.
- the prompt: with fish installed, `kitty.conf` starts fish (the login shell stays as it is). `conf.d/pentad-prompt.fish` starts starship and makes `ls` run `eza --icons=auto --group-directories-first` when those are installed, and hides fish's greeting unless one is set; a `fish_prompt` or `ls` defined in `config.fish` runs later and wins. `starship.toml` holds Pentad's prompt: the last command's time, the folder and the git branch as capsules, the input on the next line, with its colours in a `[palettes.pentad]` table that follows the appearance in effect. The Nerd Font icons come from JetBrainsMono Nerd Font. `pentad` depends on kitty, fish, starship, `ttf-jetbrains-mono-nerd` and fastfetch, so a fresh install has this look; eza stays optional (`pentad doctor` lists it under Terminal look, the one-command installer adds it on a bare system). The live ISO carries all of them.

A file is replaced only while it starts with the line `# Generated by Pentad. Delete this line to keep your own edits.`; a theme the user wrote, a symlink, or a file whose mark was removed is left alone. Turning the switch off stops the writes and leaves the files as they are.

Qt apps that use qt5ct, qt6ct or Kvantum keep the colours chosen there. Nothing runs in preview or safe mode.
