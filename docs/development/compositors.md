# Other compositors

Pentad is built for Hyprland. It also starts on Niri, Sway and MangoWC, with fewer features. This
support is experimental: Sway and Niri are checked in a headless session, MangoWC is not checked on
a running compositor yet.

## Shared desktop model ownership

[Pentad Core](https://github.com/maxxxbond/pentad-core) owns the pure `src/shell-desktop-model.mjs` normalizer (GPL-3.0-only, originally extracted from Pentad). Shell's old `logic/compositor.mjs` path is a pure re-export of the byte-identical offline snapshot and its pinned Core revision/SHA-256 under `logic/core/`. The `tests/quickshell/core-desktop-owner.test.mjs` regression verifies the digest and identity of every existing export. Changes go to Core first; then refresh the pin in a reviewed Shell PR. Native IPC adapters, session generations, window target validation and actual grants stay in Shell. The normalized model is descriptive, not a permission provider. No runtime download or unpublished package dependency is introduced.

## How it works

Everything the shell asks the compositor goes through one service, `services.compositor`
(`quickshell/services/Compositor.qml`). It names the compositor from the session's environment
(`logic/compositor.mjs`) and exposes monitors, workspaces and windows in one shape, plus the actions
the shell needs: focus a window or a workspace, move a window, close, float, fullscreen, switch the
keyboard layout.

- On Hyprland it hands out Quickshell's own Hyprland objects, unchanged.
- On the others it reads the compositor's IPC (`niri msg --json event-stream`, `swaymsg`, `mmsg`) and
  converts it (`logic/compositor-niri.mjs`, `compositor-sway.mjs`, `compositor-mango.mjs`).

`services.compositor.capabilities` says what the session can do. A feature that needs something
only Hyprland has checks its flag and steps aside. New code never imports `Quickshell.Hyprland`;
it reads `services.compositor` or `services.hyprland`.

`PENTAD_COMPOSITOR=hyprland|niri|sway|mango` overrides the detection.

## Keys

Hyprland lets the shell register its own shortcuts. The other compositors own the keys, so every
action of Settings > Shortcuts becomes a compositor bind that runs `pentad hotkey <action>`.

- **Sway**: the binds are applied to the running session when the shell starts and when a key
  changes. Nothing to set up.
- **Niri**: Pentad writes `~/.config/pentad/niri-binds.kdl`. Add once to `~/.config/niri/config.kdl`:
  `include "~/.config/pentad/niri-binds.kdl"` (use the full path if your Niri does not expand `~`).
- **MangoWC**: Pentad writes `~/.config/pentad/mango-binds.conf`. Add once to
  `~/.config/mango/config.conf`: `source=~/.config/pentad/mango-binds.conf`.

A key that the compositor's own config already uses stays with whichever bind the compositor reads last.

## What is missing outside Hyprland

- Live window pictures in the window switcher and the Board: cards show the app icon.
- Game mode, the game hub's display and window rules, window placement plans, pinned windows.
- Settings pages that write compositor options: Displays, Input, the keybind cheatsheet.
- Bare Super to open search, touchpad gestures for the Board, night light.
- `pentad setup` and `pentad doctor` know Hyprland only.
- Hide from screen sharing in the window menu. Niri can keep a window out of a screencast only with a
  `block-out-from "screencast"` window rule in its own config, not at run time; Sway and MangoWC have
  no such property.

Workspaces follow the compositor: Niri's are per output and appear as needed; MangoWC's tags are
shown as workspaces, and a window with several tags counts for the first.
