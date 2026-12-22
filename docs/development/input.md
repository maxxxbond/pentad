# Keyboard, mouse and touchpad

Settings → Input edits Hyprland's `input` options: keyboard layouts and their variants, the shortcut that switches layouts, key repeat, Num Lock at start, pointer speed and acceleration, natural scrolling, swapped buttons, and the touchpad's tap to click, natural scrolling, ignore while typing and scroll speed. The page is `features/settings/SettingsInputPanel.qml`, the service `services/InputSettings.qml`, the rules `logic/input-settings.mjs`.

## Hyprland stays the source

- When the page opens, each option is read live with `hyprctl getoption input:<key> -j`, and `hyprctl devices -j` tells whether a touchpad is connected.
- Only what you change on the page is stored, as overrides in `~/.config/pentad/input.json`:

  ```json
  { "schemaVersion": 1, "overrides": { "kb_layout": "us,ua", "kb_variant": ",winkeys", "repeat_delay": 300 } }
  ```

- Overrides are applied at start, after each change and after every Hyprland config reload: one `hyprctl eval 'hl.config({ input = { ... } })'` on a Lua configuration, or `hyprctl keyword input:<key> <value>` per option on hyprlang.
- A changed row has an amber reset arrow in its leading gutter. Select it with a click, or Tab to it and press Space. Resetting the row removes the override and runs `hyprctl reload`, so the value from your Hyprland configuration comes back; the other overrides and the display profile are applied again after the reload.
- The Hyprland configuration files are never written. Safe mode shows the values and changes nothing.

## Layouts

Layout and variant names come from the XKB registry (`/usr/share/X11/xkb/rules/evdev.lst`), which the bar's layout indicator already reads. Up to four layouts; the first one is used when a session starts. The switch shortcut is the `grp:` option inside `kb_options`; other XKB options there are kept. Super+Space is not offered because Pentad uses it for search.

## Touchpad gestures

With a touchpad connected, the Touchpad section also lists the gestures Pentad adds to Hyprland, each with its own switch (`gestures` in `logic/input-settings.mjs`, saved as `"gestures": { "board": true }` in `input.json`):

| Gesture | Default | What Hyprland gets |
| --- | --- | --- |
| Three fingers up / down: open / close the Board | on | `hl.gesture({ fingers = 3, direction = "vertical", action = { start = ..., update = ..., finish = ... } })`, each callback sending `hl.dsp.event("pentad-gesture,board,<phase>,...")`; on hyprlang `gesture = 3,up,dispatcher,global,pentad:gesture-board-open` and the same for `down` |
| Three fingers sideways: workspaces | off | `hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })`; on hyprlang `gesture = 3,horizontal,workspace` |

- Gestures are applied with the overrides: at start, after a switch is turned on and after every config reload. Turning one off runs `hyprctl reload`, so the gestures of your own configuration come back.
- On a Lua configuration the Board follows the fingers: the gesture's callbacks send `custom` events with the vertical travel, and `shell/NavigationShortcuts.qml` turns them into how far the Board is open (`logic/board-gesture.mjs`, 300 touchpad units from closed to open). When the fingers lift, a flick goes its own way, otherwise past the middle opens and short of it closes; a cancelled swipe goes back. Hyprlang reports no progress while the fingers move, so there the Board opens when the swipe ends. The workspace swipe is Hyprland's own and does follow them. It starts off because many configurations already have one; turn it on only if yours does not.
- `shell/NavigationShortcuts.qml` holds the two global shortcuts the Board gesture dispatches.
