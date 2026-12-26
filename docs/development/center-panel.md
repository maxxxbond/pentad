# Center panel

A click on the island (or a file held over the bar's centre) opens the center panel: one sheet, the
island unfolded. It has no cards: hairlines divide it into regions, and every hairline runs through
from the top to the bottom. It replaces the activity menu's tabs (Media, LocalSend or Phone, Stash,
Cloud).

## What goes where (scheme A, 2026-12-10)

The bar splits its jobs by one rule: things on the left, what goes on now in the centre, the system on
the right. The center panel therefore shows processes: the player, the sound mix and a focus session while
it or its break runs. Weather and sending are not placed by default (sending moves to the left). The calendar and tasks are in the right
panel's organizer (pinned to its bottom, where focus sessions also start), and the Stash stands at the top
of the left drawer, with the tools sheet resting at the bottom under it. The island takes no drag: a file is
dropped on the bar's left group, which opens the left drawer (`DragIngress`). The panel lays out `nowSheet()`; the agenda is still a widget a sheet
can place. Its Soon tab keeps four rows and uses the overflow count to open Calendar at the first day that has an omitted event.

The panel is a notch: it shows one scene at a time, and the island grows into it. The island publishes
every process it knows on `services.activity.processes` (`LiveIsland` `panelActivities`), and
`notchTabs()` makes the row (`features/center/NotchTabs.qml`): the music first (also idle, while the
player is kept), then the recording, shared screen, match, timer, tools, colours, downloads and file jobs,
most urgent first (`centerProcesses()`, at most four). Important notifications (`logic/important.mjs`: listed people, apps and words, calls, critical ones) that are still unread add one more item at the row's end, and while the notch is closed the island shows them as its last cell, a toned disc with a dot or their count (`features/bar/ImportantLight.qml`). Its scene (`features/center/ImportantScene.qml`) lists them with the notification center's own cards; rows in view for a second are read when the scene is left, and while the screen is shared the rows say only that something waits. `withStarters()` fills the rest of the row, up to four items, with quiet starters (Focus, Timer, Record) for what this shell can start and what does not run yet; a press opens it on its band (`features/center/FocusTile.qml`: pull the knob to a length and let go, or press the knob for the usual length; a focus session and the timer then show as their own items on the same band, which runs down with the time left; a recording closes the notch to pick its area), and a starter is never shown by itself. While the notch is open the island widens to the
notch (`services.activity.notchWidth`, published by `CenterPanel`) and shows a plain bar face; the row
stands on the bar and its lit item is the top of a tab. The notch is not a window of its own: the bar's
window draws all of it (`shell/ActivityStage.qml`, an item of `BarWindow`), so the tab and the card are
one shape with one set of numbers. The bar's window grows down once before the notch opens and shrinks
once after it has closed; it is never resized while something moves, its exclusive zone stays the bar's
height, and its input mask is the bar plus the notch's outline. The notch has two layers:
`ActivityStage` wraps the panel in the bar's colour (the attached surface, 12 px around the card), and
the panel (`drawsOwnSurface`) draws one card in the notch's tint (`notchFill`: the cover's or the
process's colour over `surfaceRaised`) that hangs from the lit item like a folder from its tab
(`notchGeometry`, see the controls contract). The panel owns the row too (`NotchTabs`, placed into the
bar's crown strip `crownHost`, which is clipped at the bar's edge), reads where the lit item stands
straight from it and is at least as wide as the row. The notch unrolls from the tab's top in one move: the tab first, from its top down
(`NotchTabs.wipe`), then the card under the bar's edge, with the card's content riding its lower edge
(`ActivityStage` `unrolled`, the panel's `notchHead` and `headShown`). The island of that output makes
room in step with it (`services.activity.notchLead`, `notchOutput`; `notchLead` in
`logic/center-panel.mjs`) and says how wide it is so far (`notchRoom`): until the room is whole the row
shows only inside the island's own capsule (`barReveal`), so it never stands over the bar's neighbours.
The island's face goes in the first half of that lead and the row comes in the second (`rowFace`).
Springs here and in every attached surface step once for each frame their window shows
(`components/PentadFrameClock.qml`), not by Qt's animation timer, which ticks about 60 times a second
on any screen once several windows are open.
Inside the notch the player has no card fill of its own (`MusicCard.cardFill` transparent): its sound
wave lies on the tint without a backdrop and fades out before the song text. A click on an item switches
the scene in place. The music's scene is the player with its widgets and the song text with its tools; a
process's scene (`features/center/ProcessScene.qml`) follows `sceneView()`: a recording says what it
takes and with which sound, with its time large and the live sound as a strip of level bars; a download
leads with the game's cover and name and adds the speed and the time left (`game-hub.mjs`
`downloadRate`); focus and the timer are the focus band, lit as far as the time left reaches (the knob pauses the timer, Stop resets it); a game stands in the middle with its
clock, Save last 30 s and Back to the game. Each scene ends with up to three actions (Stop a recording,
Open in Steam, Pause/Resume/Stop the timer, Show in Tools, Show notifications). Pressing the island
asks for a scene on `services.activity.scene`: the player opens the player's, a process its own, and a
press on the scene already shown closes the panel. The button on the island's hover card still acts
directly. Focus keeps its card and passing notices stay on the island.

The phone itself lives in the right panel under the accessory batteries (`features/system/PhoneDevice.qml`:
charge, Find my phone, Send clipboard). Files go out through the sheet's Send card (see Sending files);
the left drawer has no send row of its own.

## Sheet

`quickshell/logic/center-panel.mjs` lays the sheet out; `tests/quickshell/center-panel.test.mjs` covers it.

- Three floors. The top floor holds the regions: list widgets (290 px wide) and the player (420 px)
  between them. The second floor is the band of small widgets. The bottom floor is the Stash shelf.
- Under the player sits the song text while it is switched on and the track has some; otherwise up to
  two small widgets (the sound mix by default). The floor grows when they need more room.
- The band's cells follow the regions above them, so a divider below continues one above: a list
  region gives one cell, the player gives two halves. With fewer widgets than cells the last widget
  takes the rest; with more, the extra ones fold into the last cell as one-line rows (icon, name,
  value), three to a cell.
- A widget with nothing to show takes no room: the player without a player, the agenda without the
  organizer, the send widget without a paired phone in reach or LocalSend, the sound mix without a
  game, voice chat or music stream, the weather widget without a weather widget whose city it can
  follow. The sheet narrows by whole regions and stays centred under the island; with nothing but the
  Stash it is as wide as the player.
- Without the player, a list standing alone takes the player's width, so the band under it keeps two
  whole cells instead of folding its widgets into lines. A list with no rows in its open tab stands as
  low as its header and two rows.
- When the screen is too narrow, the outermost lists drop first, from the side with more of them.
- `ActivityStage` takes the surface width from the panel's `implicitWidth` plus the shoulders and padding.

## Default widgets

| Widget | Place | What it does |
| --- | --- | --- |
| Player | middle region | The full player (`MusicCard` with `sheet`): flat on the sheet in an arrangement of its own: the cover, the title on up to two lines with the artist under it, the play button at the top right in the cover's colour, the time with the lyrics and karaoke toggles on one line, the seek wave along the bottom. With several audio sources, their names and a dot for each show over the cover only while the pointer or the keyboard is on it; a press on a side, the wheel or the arrow keys switch. The song text under it is three lines, the one being sung bright between its neighbours; offset and search stay in the sidebar's player. |
| Agenda | list region, not placed by default | `AgendaList`: Today (what is still ahead today), Tasks (the organizer's tasks, a press marks one done), Soon (what starts within a week). Four rows; two beside a player with nothing under it, where the floor is as low as that short list. |
| Sound mix | under the player | `SoundMix`, while a game, voice chat or music plays and the song text is off. |
| Focus | band, while a session runs | A knob on a road of dots, five minutes each: pull it right and a band stretches from its anchor, the value counts the minutes, letting go starts. A press starts the Settings length or ends the session that runs; the knob then stands where the time left reaches and the band runs down with it. |
| Weather | band, not placed by default | The city as its name, the temperature as its value, the condition with today's high and low, for the first weather widget's city. |
| Send | band, not placed by default | Files dropped on it leave the way Settings chooses (below). The headline is the current action or outcome; the phone's charge sits in a small battery chip. Find my phone and Send clipboard still occupy the bottom action rail. |
| Stash | not here | The Stash stands at the top of the left drawer (`SidebarView`, `StashQuick`): the newest photos, the latest entries that drag out, and All of Stash. It takes drops, and gives way when the tools sheet opens or a tool is open. |

Each widget holds its services (media, artwork, phone, mixer, weather) only while the panel is shown.
Text uses the contract's roles only: values are `title` (20 px), names `body`, notes `caption`.

Outside the sheet, the player's source strip keeps its carousel only where the actual names fit.
A narrow strip gives the current source the whole middle slot; that button opens the other choices and
the arrows still cycle. Browsers that report a distinct identity use it; otherwise same-family
sources are numbered rather than guessing which profile is playing.

## Sending files

Settings → Network → Sending files → "Send files with" (`interface.sendFiles`): Automatic (default),
KDE Connect, LocalSend or Ask each time. `sendTarget` in `logic/center-panel.mjs` turns the choice into
where a drop goes, falling back to the way that works right now, so a drop never lands nowhere:

- Automatic: a paired phone in reach that takes files gets them through KDE Connect, else LocalSend
  opens with them (the user picks the device there).
- KDE Connect or LocalSend: that way while it works, else the other.
- Ask each time: with both available the files wait on the card for one of two buttons (20 s, or
  until the panel closes); with one available it is used.

LocalSend counts as available when `localsend` is on `PATH`, checked each time the panel opens. It gets
the files as separate decoded absolute paths, never a shell string.

The Stash's item menu sends the same way (`logic/stash-actions.mjs`, which reuses `sendTarget`): "Send to
{phone}", "Send with LocalSend", or both with Ask each time. The selection goes out as its local files,
or the web address of a link or of a web image not saved yet; notes stay behind, and LocalSend takes the
files only. With KDE Connect running and no phone in reach the row is there but disabled; without
KDE Connect or LocalSend there is no row. The menu holds the phone list (`services.phone.acquire`) only
while it is open, and the result shows for a moment under the list. The Stash does not read the
firewall: a phone kept out by it reads as not connected there, and the send card offers to let it in.

## Not yet

- Choosing, moving and resizing cards (an edit mode with dashed empty cells) and storing the layout.

## With nothing playing

The player keeps its place (Settings → Sound → Player; `features/center/IdlePlayer.qml`). It shows the
song that played last (`services/Media.qml` keeps it in `$XDG_STATE_HOME/pentad/last-played.json`): cover,
source, title, artist and, when it was paused, the place it stopped. Play starts the source's app and
presses play once its MPRIS player appears (`Media.playWhenReady`, 20 s window); a song from a browser or
a file opens its own link instead. Under it the music sources sit as round marks, then a + disc that
opens Settings → Sound. Before anything has played it says "Nothing playing" and the sources carry their
names.

Sources (`logic/music-sources.mjs`, stored as `interface.musicSources = { shown, custom }`) are the
presets (Music app, Spotify, YouTube Music, Deezer, Tidal, SoundCloud, Apple Music, Bandcamp) and the
user's own, added by name and an app id or an https link. Without a stored list the older
`idleSpotify` / `idleYouTubeMusic` switches decide. Brand marks are Simple Icons (CC0,
`docs/third-party/simple-icons.md`). With the whole setting off the player's region goes away while
nothing plays.

## The room under the player

While the player is shown, the room under it never collapses: it holds its own widgets (the sound
mix), or else the first two band widgets move up into it, half the player's width each. The song
text covers that room when it is switched on, so the sheet keeps its height and nothing jumps.
