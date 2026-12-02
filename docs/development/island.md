# Live island activities

The island in the middle of the bar shows the current track by default. Other activities take its place
when they need the user's eye, in the order `quickshell/logic/island-activities.mjs` sets:

1. A passing event, for `TRANSIENT_MS` (3.2 s): a charger plugged in (the battery went from discharging to
   charging) or a Bluetooth device connected (with its battery when the device reports one).
2. A screen recording started from the bar, with its running time. Clicking the island stops it.
3. Screen sharing, from Hyprland's `screencast` event.
4. The timer.
5. Running file tasks from the left menu's tools.

With none of these the island shows the player, or the logo when nothing plays.

Sources: `services.desktop.state.value.recording`, `services.hyprland.screencasting`,
`services.power.state` (UPower), `services.quickSettings.state.value.bluetoothDevices` and
`services.fileTools.activeCount`. The first reading of the battery and of the Bluetooth list is the
state at start-up, so it never announces itself. Every source is optional: without UPower, Bluetooth or
a recorder the island simply never shows that activity.

The view is `features/bar/IslandActivity.qml`, inside `LiveIsland.qml`. Icons come from the bundled
Material pack `assets/icons/material/activity/` (hashes in its `sources.json`).
