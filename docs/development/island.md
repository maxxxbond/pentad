# Live island activities

The island in the middle of the bar shows the current track by default. Other activities take its place
when they need the user's eye, in the order `quickshell/logic/island-activities.mjs` sets:

1. A passing event, for `TRANSIENT_MS` (3.2 s): a charger plugged in (the battery went from discharging to
   charging), a Bluetooth device connected (with its battery when the device reports one), or the result
   of a capture tool (see below).
2. A screen recording started from the bar, with its running time. Clicking the island stops it.
3. A capture tool at work on an area that is already chosen (reading text, translating, preparing an image
   search, reading a QR code), with a turning ring in place of the icon.
4. Screen sharing, from Hyprland's `screencast` event.
5. The timer.
6. Running file tasks from the left menu's tools.

With none of these the island shows the player, or the logo when nothing plays.

Capture tools never end in silence. `Desktop` emits `toolFinished(kind, result)` for every request it
tracks (record, OCR, translate, image search, QR scan, ruler), and the Screenshot service emits `exported`
after a copy or save that closes the overlay. `quickshell/logic/tool-feedback.mjs` turns those into a tone,
a title and a detail: "Text copied · 43 words" (the count is known when the resident worker read the text),
"Recording saved · <file>", "No text found · Try a larger area", "No API key · Set it in settings". A
cancelled selection, a recording that has only started and an engine list about to open say nothing. The
bar button that started the tool reads the same answer: it flashes a check or an error mark for
`FLASH_MS` (1.5 s), pops on success and shakes once on failure (neither moves with reduced motion). The
scripts' own notifications stay, since they carry the copied text.

Sources: `services.desktop.state.value.recording`, `services.desktop.state.value.toolWorking`, `services.hyprland.screencasting`,
`services.power.state` (UPower), `services.quickSettings.state.value.bluetoothDevices` and
`services.fileTools.activeCount`. The first reading of the battery and of the Bluetooth list is the
state at start-up, so it never announces itself. Every source is optional: without UPower, Bluetooth or
a recorder the island simply never shows that activity.

The view is `features/bar/IslandActivity.qml`, inside `LiveIsland.qml`. Icons come from the bundled
Material pack `assets/icons/material/activity/` (hashes in its `sources.json`).
