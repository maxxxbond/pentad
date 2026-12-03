# Shortcuts

Every feature that can be started from the keyboard is an action of one registry, and every action
can have a global key. People set the keys in Settings > Shortcuts; nothing has to be written into
the Hyprland config by hand.

| Piece | File |
| --- | --- |
| The registry: actions, groups, defaults, the `hotkeys` document, conflict rules, the commands for Hyprland | `quickshell/logic/hotkeys.mjs` |
| Runtime: reads `hyprctl binds -j`, applies the keys, re-applies after a config reload | `quickshell/services/Hotkeys.qml` |
| One `GlobalShortcut` (`pentad:<id>`) per action, and what each action does | `quickshell/shell/FeatureShortcuts.qml` |
| The Settings page, one card per group | `quickshell/features/settings/SettingsHotkeys.qml` |
| Text actions on the selection | `quickshell/logic/instant-text.mjs`, `quickshell/services/InstantText.qml` |

## Add a hotkey to a feature

1. Add an entry to `ACTIONS` in `logic/hotkeys.mjs`: a stable `id` (it becomes `pentad:<id>`), a
   `group` from `GROUPS`, an English `label` and `defaultKeys` (`''` for none). Give a feature a
   default only when the key is easy to remember and rarely taken.
2. Add its line to `run()` in `shell/FeatureShortcuts.qml`. Actions with `command` (a Desktop
   command), `instant` (a text action) or `tool` (a Tools panel tool) need no line.
3. Add the label to the catalogs that have it, if you translate it.

Every tool of the Tools panel gets an action on its own (`tool-<name>`, no default).

## How keys reach Hyprland

Pentad does not edit the user's Hyprland files. While it runs, `services/Hotkeys.qml` compares the
chosen keys with `hyprctl binds -j` and sends the difference: `hyprctl eval` with `hl.bind` and
`hl.unbind` for a Lua config, `hyprctl --batch` with `keyword bindd` and `keyword unbind` for
`hyprland.conf`. Hyprland forgets runtime binds when it reloads its config, so a `configreloaded`
event applies them again. A command that keeps failing is tried twice and then left; the page shows
the keys that do not work.

Pentad's binds carry the description `Pentad: <label>`. In a Lua config Hyprland reports a bind's
argument as a function reference, so this description is how Pentad finds its own binds again.
`defaults/hyprland-quickshell.lua` uses the same descriptions.

## Conflicts

- A default takes a key only when nothing else uses it. When the user's Hyprland config already
  binds it, the action has no key and the page says which bind has it.
- A key the user records takes the combination over: the other bind is removed while Pentad runs,
  and the row says what it took the key from. Clearing the key or going back to the default gives
  it back after the next Hyprland reload.
- Two Pentad actions never share a key: recording a key another action has moves it.
- Hyprland's Lua `unbind` matches the bind's text literally (`CTRL + SUPER + S` is not removed by
  `SUPER + CTRL + S`, https://github.com/hyprwm/Hyprland/discussions/16095), so Pentad unbinds every
  order of the modifiers, spaced and compact, with each spelling of the key Hyprland reported.
- The window switcher keys are fixed: the switcher closes when Alt is released.

## The `hotkeys` document

`~/.config/pentad/hotkeys.json`: `{ "schemaVersion": 1, "keys": { "<id>": "Super+Shift+S" } }`.
An entry is a choice; `""` turns the action off; a missing entry means the default. Unknown ids are
kept, since a tool may be installed later.
