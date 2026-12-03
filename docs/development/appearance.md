# Light, dark and automatic appearance

Settings → Appearance → Mode is **Dark**, **Light** or **Automatic** (`theme.appearance`: `dark`, `light`, `auto`). Automatic is light from `theme.lightFrom` until `theme.darkFrom` (local `HH:MM`, 07:00 and 19:00 by default) and dark for the rest of the day. A range that passes midnight works too.

## How it resolves

- `theme/Theme.qml` keeps the saved document in `Theme.document` and the document with the appearance in effect in `Theme.config`. While the mode is automatic a one-minute timer resolves it again, so the switch also happens after a suspend.
- Everything that draws reads `Theme.config.appearance` and `Theme.tokens`, which are only ever `dark` or `light`. The wallpaper accent candidates and the recolored wallpaper follow the resolved theme, so they change at the switch too.
- The quick settings tile "Dark theme" shows "Automatic" in automatic mode. Pressing it picks a fixed mode, the opposite of the one in effect.
- The rules are in `logic/appearance.mjs`. The palettes are in `logic/theme.mjs`: the light one carries the same sage tint as the dark one. On the light theme the accent is deepened in OKLCH, keeping its hue and growing its chroma up to 1.3 times, until it has Lc 60 (APCA) on the highest tonal level, so accent fills carry the light ink at Lc 75 or more and read as a richer tone rather than a grey one (`deepenedOn` in `logic/theme.mjs`). Colours taken from elsewhere and drawn as ink, such as the cover colour on the music card, go through `Theme.readable()`, which does the same on the raised level. The dark theme keeps accents as they are.

## Apps

With `theme.appThemes` on (Settings → Appearance → Applications → Match apps to the theme, on by default), `shell/AppAppearance.qml` runs `tools/pentad_appearance.py dark|light` once the saved theme is loaded and whenever the appearance in effect changes. The helper:

- sets `org.gnome.desktop.interface color-scheme` to `prefer-dark` or `prefer-light` (`default` on schemas older than GNOME 47). GTK 4, libadwaita, Qt 6 through the desktop portal, Firefox and Chromium follow it.
- switches `gtk-theme` for GTK 3 apps only between two installed variants of the current theme (`Adwaita` and `Adwaita-dark`, `Foo` and `Foo-dark`). A theme without a variant is left alone.
- writes nothing when the values already match, and does nothing when `gsettings` is missing.

Qt apps that use qt5ct, qt6ct or Kvantum keep the colours chosen there. Nothing runs in preview or safe mode.
