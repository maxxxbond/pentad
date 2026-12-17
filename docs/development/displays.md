# Displays

Settings → Displays arranges the connected displays and sets each one's resolution, refresh rate, scale, rotation and adaptive sync. The page is `features/settings/SettingsDisplays.qml`, the service is `services/Displays.qml`, and the rules are `logic/display-layout.mjs`.

## How a change is applied

- The page edits a draft. As you drag a display near a free neighbour, the preview joins their edges and highlights the shared seam. Nearby top/bottom edges or centres align without a second jump on release. Pull further to disengage the magnet; releasing away from a magnet keeps the nearest free-edge fallback. From the keyboard, Tab reaches a display in the picture and chooses it, and an arrow key puts it on that side of all the others (`movedToSide()`), into the free spot nearest to where it stood. A larger mode, scale or rotation pushes the displays to its right and below along, so the layout never overlaps.
- **Apply** runs one `hyprctl` command per display: `hyprctl eval 'hl.monitor({ ... })'` on a Lua configuration, `hyprctl keyword monitor NAME,MODE,POSITION,SCALE,transform,N,vrr,N` on hyprlang. Displays that stay on are applied before the ones that turn off, and the last display in use cannot be turned off.
- After Apply the page asks to keep the change. If nobody presses **Keep** within 15 seconds, or Hyprland refuses a command, or Pentad exits first, the previous layout is put back.
- Scale choices are limited to values that give a whole number of layout pixels in both directions, so Hyprland applies them as they are.

## Profiles

A kept layout is saved in `~/.config/pentad/displays.json`, keyed by the set of connected displays (make, model and serial, or the connector name when a display reports none):

```json
{ "schemaVersion": 1, "restore": true, "profiles": {
  "BOE NE160QDM + Dell Inc. DELL U2723QE X": { "saved": "2026-12-01T10:00:00.000Z", "outputs": {
    "Dell Inc. DELL U2723QE X": { "enabled": true, "width": 3840, "height": 2160, "refresh": 60,
      "x": 0, "y": 0, "scale": 1.5, "transform": 0, "vrr": 0 } } } } }
```

When displays are connected or removed, or Hyprland reloads its configuration (which resets monitors to its own rules), Pentad looks up the profile for the displays now connected and applies it once. A mode a display no longer offers keeps the current mode. Settings → Displays → Restore saved layouts (`restore`) turns this off. At most 32 profiles are kept; the oldest goes first.

Pentad never writes the Hyprland configuration for this. Monitor rules in `hyprland.conf` or `hyprland.lua` still apply at start, and the profile replaces them a moment later.

## Limits

- Mirroring, 10-bit colour, HDR and custom modelines are not offered; set them in the Hyprland configuration.
- Preview mode shows two sample displays and runs nothing. Safe mode shows the displays and refuses to apply.
