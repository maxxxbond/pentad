# Live island activities

The island in the middle of the bar shows the current track by default. Other activities take its place
when they need the user's eye, in the order `quickshell/logic/island-activities.mjs` sets:

1. A passing event, for `TRANSIENT_MS` (6 s, or `ACTION_MS`, 8 s, when its card has a button): a charger plugged in (the battery went from discharging to
   charging), a Bluetooth device connected (with its battery when the device reports one), or the result
   of a capture tool (see below).
2. A screen recording started from the bar, with its running time. Clicking the island stops it.
3. A capture tool at work on an area that is already chosen (reading text, translating, preparing an image
   search, reading a QR code), with a turning ring in place of the icon.
4. Screen sharing, from Hyprland's `screencast` event.
5. The timer.
6. Running file tasks from the left menu's tools.

With none of these the island shows the player, or the logo when nothing plays.

Things that last have bar widgets of their own, placed in front of the clock by default: **Focus and
timer** (`pentad.focus`: a focus session, its break, the timer) and **Downloads and tasks** (`pentad.work`:
Steam downloads and file jobs). While one is placed and on, the island leaves its kinds out
(`widgetKinds`, `kindsElsewhere`), so music, a recording and passing events keep the island. A widget
with nothing to show takes no room in the bar; switched off, its activities return to the island. Both
are `features/bar/ActivityWidget.qml`, drawn like the island's row: a disc whose rim shows how far (a
countdown, the progress ring) and one fact; the tooltip says the rest. Pressing Downloads and tasks opens
the Activity feed; Focus and timer opens the menu the clock opens.

A passing event grows a card out of the bar under the island at once, and hovering
an activity shows its card. Every card has one layout (`cardOf` in `logic/island-activities.mjs`,
drawn by `features/bar/IslandCard.qml`): a header with the icon, the title and one quiet fact at its
end, at most two lines of text, and at most two buttons, the activity's own action
as the primary one. The card is always 360 px wide and hangs from the middle of the island with its
bubble; when it belongs to the bubble, the bubble lights up. While the pointer rests on the island or
its card, the card stays. Notifications never show in the island: their popups stay in the corner
on the right. A game in the background shows its name, time and the notifications waiting
(Notifications and Resume); the summary after a game carries what waited during it (Notifications and
Clips with their counts), so it is one card instead of two. An activity with nothing new grows
nothing.

Capture tools never end in silence. `Desktop` emits `toolFinished(kind, result)` for every request it
tracks (record, OCR, translate, image search, QR scan, ruler), and the Screenshot service emits `exported`
after a copy or save that closes the overlay. `quickshell/logic/tool-feedback.mjs` turns those into a tone,
a title and a detail: "Text copied · 43 words" (the count is known when the resident worker read the text),
"Recording saved · <file>", "No text found · Try a larger area", "No API key · Set it in settings". A
cancelled selection, a recording that has only started and an engine list about to open say nothing. The
bar button that started the tool reads the same answer: it flashes a check or an error mark for
`FLASH_MS` (1.5 s), pops on success and shakes once on failure (neither moves with reduced motion). The
scripts' own notifications stay, since they carry the copied text.

A QR scan that reads a Wi-Fi code (`WIFI:T:WPA;S:…;P:…;;`, parsed by `quickshell/logic/wifi-code.mjs`)
says "Wi-Fi <name> · Code copied" and keeps the result on the island longer, with **Connect** as its
action. Pressing it asks `Network.connectCode` to join the network: the one in range with that name and
kind (a saved one first), after one scan of every radio when it is not listed yet. While NetworkManager
connects the island says "Connecting…", then "Connected to <name>" or why not ("Network not in range",
"The password was not accepted", "Wi-Fi is off"). WPA, WPA2 and WPA3 personal and open networks are
supported; WEP and enterprise codes are not, and a hidden network has to be in range to be found. The
password goes only to NetworkManager: it stays off the island's lines, the notification and the logs.

Sources: `services.desktop.state.value.recording`, `services.desktop.state.value.toolWorking`, `services.hyprland.screencasting`,
`services.power.state` (UPower), `services.quickSettings.state.value.bluetoothDevices` and
`services.fileTools.activeCount`. The first reading of the battery and of the Bluetooth list is the
state at start-up, so it never announces itself. Every source is optional: without UPower, Bluetooth or
a recorder the island simply never shows that activity.

The view is `features/bar/IslandActivity.qml`, inside `LiveIsland.qml`. Icons come from the bundled
Material pack `assets/icons/material/activity/` (hashes in its `sources.json`).

## Sound mix

A right click on the island opens its menu even while a game waits there (a left click resumes the
game). The menu's Media page carries the sound mix, `features/system/SoundMix.qml`: one level for each
kind of sound that plays, in this order, and only for the kinds that play now:

- **Game**: the streams of a game that game mode knows (`services.gameMode.audioGames`), matched by the
  window's process id, or by the stream's program or application name against the game's class or
  title, or a stream with `media.role` Game.
- **Voice chat**: `media.role` Communication or Phone, or a known voice chat program (Discord and its
  clients, TeamSpeak, Mumble and others).
- **Music**: `media.role` Music, or a known music player (Spotify, Rhythmbox, Amberol and others).

Anything else (a browser, a notification sound) keeps its own level in the sound popup's app list. The
rules are in `quickshell/logic/sound-mix.mjs`. A role's level is its loudest stream; moving it sets every
stream of the role, and its icon mutes them all.

With more than one output device, the end of each level shows the device the role plays on. Pressing it
(or the wheel over it) sends every stream of the role to the next device through
`services.audio.setStreamOutput`, which writes `target.object` for the stream into PipeWire's default
metadata with `pw-metadata`; WirePlumber moves the stream and remembers the device for that application.
Sending a stream to the default device clears the target, so it follows the default again. A stream
marked `node.dont-move` stays where it is and the menu reports that the device did not answer in time.
Without `pw-metadata` (package `pipewire`) the move fails with a message and nothing else changes.
