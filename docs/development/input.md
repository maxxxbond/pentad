# Keyboard, mouse and touchpad

Settings → Input edits Hyprland's `input` options: keyboard layouts and their variants, the shortcut that switches layouts, key repeat, Num Lock at start, pointer speed and acceleration, natural scrolling, swapped buttons, and the touchpad's tap to click, natural scrolling, ignore while typing and scroll speed. The page is `features/settings/SettingsInputPanel.qml`, the service `services/InputSettings.qml`, the rules `logic/input-settings.mjs`.

## Hyprland stays the source

- When the page opens, each option is read live with `hyprctl getoption input:<key> -j`, and `hyprctl devices -j` tells whether a touchpad is connected.
- Only what you change on the page is stored, as overrides in `~/.config/pentad/input.json`:

  ```json
  { "schemaVersion": 1, "overrides": { "kb_layout": "us,ua", "kb_variant": ",winkeys", "repeat_delay": 300 } }
  ```

- Overrides are applied at start, after each change and after every Hyprland config reload: one `hyprctl eval 'hl.config({ input = { ... } })'` on a Lua configuration, or `hyprctl keyword input:<key> <value>` per option on hyprlang.
- A changed row carries the amber marker. Resetting it removes the override and runs `hyprctl reload`, so the value from your Hyprland configuration comes back; the other overrides and the display profile are applied again after the reload.
- The Hyprland configuration files are never written. Safe mode shows the values and changes nothing.

## Layouts

Layout and variant names come from the XKB registry (`/usr/share/X11/xkb/rules/evdev.lst`), which the bar's layout indicator already reads. Up to four layouts; the first one is used when a session starts. The switch shortcut is the `grp:` option inside `kb_options`; other XKB options there are kept. Super+Space is not offered because Pentad uses it for search.
