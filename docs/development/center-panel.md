# Center panel

A click on the island (or a file held over the bar's centre) opens the center panel: one surface,
the island unfolded, with cards on a grid of square cells. It replaces the activity menu's tabs
(Media, LocalSend or Phone, Stash, Cloud).

## Grid

`quickshell/logic/center-panel.mjs` places the cards; `tests/quickshell/center-panel.test.mjs` covers it.

- A cell is 144 × 144 px with 12 px between cells. Card sizes: S 1 × 1, M 2 × 1, L 2 × 2, XL 2 × 3,
  XXL 3 × 3. Each card lists the sizes it can be drawn at (`CARDS`). A band is two cells wide, or as
  wide as its widest card: the full player (XXL) makes its band three cells wide.
- The Stash stands in the middle, under the island. Beside it stand bands two cells wide, growing
  outward. A band stacks its cards from the top; two S cards share a row.
- A card with nothing to show takes no cells: the music card without a player, the send card without
  a paired phone in reach or LocalSend, the sound mix without a game, voice chat or music stream, the weather card
  without a weather widget whose city it can follow, the event card without a timed event today or
  tomorrow. The cards below move up, an empty band goes, and the panel narrows by whole bands.
- The panel is the box of all the cells, at least three rows tall, and stays centred under the island.
  When the screen is too narrow, the outermost bands drop first, from the wider side.
- `SurfaceHost` takes the surface width from the panel's `implicitWidth` plus the shoulders and padding.

## Default cards

| Card | Size | What it does |
| --- | --- | --- |
| Stash | XL | `StashQuick`: drop zone, recent photos and rows, "All of Stash". |
| Music | XXL | The full player (`MusicCard`): sources, cover, seek, transport and the synced lyrics. |
| Focus | S | Starts a focus session of the Settings length or ends the one that runs; time left and a ring. |
| Send | S | Files dropped on it leave the way Settings chooses (below). To the phone it also shows the battery, Find my phone and Send clipboard. |
| Sound mix | M, L | `SoundMix`; with three roles it grows to L. |
| Calendar | L | `PanelCalendar` with the day's agenda. |
| Weather | S | Temperature and condition for the first weather widget's city. |
| Next event | S | When (now, in N minutes, at a time, tomorrow) and the title; a press joins a web link. |

Each card holds its services (media, artwork, phone, mixer, weather) only while the panel is shown.
Big numbers (focus time, temperature) use the `display` text role, so a dot-matrix theme can restyle
them later.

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
