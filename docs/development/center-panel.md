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
of the left drawer, with the tools sheet resting at the bottom under it. A file held over the island opens the left drawer, and a drop there lands in
the Stash strip (`DragIngress`). The panel lays out `nowSheet()`; the agenda is still a widget a sheet
can place.

Under the player one card (`features/center/ProcessCard.qml`, layout id `now`) lists what runs now: the
island publishes every process it knows on `services.activity.processes` (`LiveIsland` `panelActivities`,
also those a bar widget shows), and `centerProcesses()` keeps the recording, shared screen, match, timer,
tools, colours, downloads and file jobs, most urgent first, at most four rows of 44 px drawn with the
island's own disc. Focus keeps its card, music its player, passing notices stay on the island. Below the
rows a quiet 32 px line (`statusParts()`) shows the phone's charge, each accessory's and the weather.
With nothing running the line stands alone under the player; with nothing known the card takes no room.

The phone itself lives in the right panel under the accessory batteries (`features/system/PhoneDevice.qml`:
charge, Find my phone, Send clipboard), and sending files lives in the left drawer: a Send to row under
the Stash (`features/shelf/SendRow.qml`) with a capsule for the phone and one for LocalSend that take a
drop from the Stash or from anywhere.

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
- `SurfaceHost` takes the surface width from the panel's `implicitWidth` plus the shoulders and padding.

## Default widgets

| Widget | Place | What it does |
| --- | --- | --- |
| Player | middle region | The full player (`MusicCard` with `sheet`): flat on the sheet in an arrangement of its own: the cover, the title on up to two lines with the artist under it, the play button at the top right in the cover's colour, the time with the lyrics and karaoke toggles on one line, the seek wave along the bottom. With several audio sources, their names and a dot for each show over the cover only while the pointer or the keyboard is on it; a press on a side, the wheel or the arrow keys switch. The song text under it is three lines, the one being sung bright between its neighbours; offset and search stay in the sidebar's player. |
| Agenda | list region, not placed by default | `AgendaList`: Today (what is still ahead today), Tasks (the organizer's tasks, a press marks one done), Soon (what starts within a week). Four rows; two beside a player with nothing under it, where the floor is as low as that short list. |
| Sound mix | under the player | `SoundMix`, while a game, voice chat or music plays and the song text is off. |
| Focus | band, while a session runs | A knob on a road of dots, five minutes each: pull it right and a band stretches from its anchor, the value counts the minutes, letting go starts. A press starts the Settings length or ends the session that runs; the knob then stands where the time left reaches and the band runs down with it. |
| Weather | band, not placed by default | The city as its name, the temperature as its value, the condition with today's high and low, for the first weather widget's city. |
| Send | band, not placed by default | Files dropped on it leave the way Settings chooses (below). To the phone its value is the phone's charge with a line under it; Find my phone and Send clipboard stand in the line's place while the pointer is on the widget. |
| Stash | not here | The Stash stands at the top of the left drawer (`SidebarView`, `StashQuick`): the newest photos, the latest entries that drag out, and All of Stash. It takes drops, and gives way when the tools sheet opens or a tool is open. |

Each widget holds its services (media, artwork, phone, mixer, weather) only while the panel is shown.
Text uses the contract's roles only: values are `title` (20 px), names `body`, notes `caption`.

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

## Not yet

- Choosing, moving and resizing cards (an edit mode with dashed empty cells) and storing the layout.

## With nothing playing

The player keeps its place (Settings → Sound → Player). It shows "Nothing playing" on the player's left
line and text buttons: Music app (the app set to open music files, or the Music folder), Spotify (the installed
app, native or Flatpak, else the web player) and YouTube Music (in the browser). Each service has its
own switch; with the whole setting off the player's region goes away while nothing plays.

## The room under the player

While the player is shown, the room under it never collapses: it holds its own widgets (the sound
mix), or else the first two band widgets move up into it, half the player's width each. The song
text covers that room when it is switched on, so the sheet keeps its height and nothing jumps.
