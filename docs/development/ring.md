# The Ring and the shelf at the pointer

Two small surfaces that open where the pointer is.

## The Ring

A round menu of the person's own actions: eight places around the pointer, each a piece that runs something
or a group that opens up to five more pieces outside its place.

- Model: `quickshell/logic/ring.mjs` (the `ring` config document, geometry, the pick from a pointer position).
- Runtime: `quickshell/services/Ring.qml`. Window: `quickshell/shell/RingWindow.qml`. View:
  `quickshell/features/ring/RingView.qml`, also the preview in Settings > Ring.
- Keys: the `ring` action of the hotkey registry (default `Super+\``) and `ring-button`, a mouse button chosen
  in Settings > Ring. A mouse button is stored as `Mouse3` to `Mouse8` and bound as `mouse:274` to `mouse:279`.

How it is used: hold the key or button, move towards a piece, let go. Only the direction picks a place, so
the pointer does not have to stop on it. A short press without a move leaves the ring open to be clicked. Esc,
a press beside the pieces, the key again or the middle of the ring close it without running anything. With the
keyboard, the arrows go round the pieces and Enter runs.

Near a screen edge, the Ring shifts inward to fit. Its centre stays fixed once you move the pointer,
click, or start selecting with the keyboard.

A piece is one of:

| Kind | Runs |
|---|---|
| `action` | an action of the hotkey registry, the same as its key would |
| `app` | a desktop entry, through `gtk-launch` |
| `command` | the person's command line, in a shell |
| `keys` | a key combination in the window that had the keyboard (Hyprland `sendshortcut`; other compositors cannot) |
| `group` | nothing itself; holds up to five pieces, never another group |

The ring closes before the piece runs, so a capture does not catch it and the window in use has the keyboard
again. Preview and safe mode open the ring and run nothing. The Ring is withheld from widgets
(`logic/widget-services.mjs`): it runs commands.

On a compositor without global shortcuts, `pentad hotkey ring` opens the ring in click mode: there is no key
release to wait for.

### Dropping files on the Ring

Start dragging a file, then press either Shift key. On Hyprland, **Settings → Ring →
Shift while dragging** is on by default. It loads a separate plugin even when drag
animation is off. The status under the switch reports build and load failures.
On other compositors or without the plugin, use the regular Ring shortcut
during the drag. Release the file over a visible piece. Leaving the output, cancelling the
drag or dropping in the centre dismisses the Ring. Releasing the shortcut never runs a
command during a drag.

The temporary pieces reuse the Tools panel's drop plan. Compatible pinned tools keep
their directions. Free places show Stash, Tools, available sending destinations and
suggestions such as image conversion. Drag over Tools to reveal up to five compatible
tools, or over a first-ring tool to reveal its quick actions. Release on the inner piece
to open it with the file, or move outward and release on a specific action. Returning
to the centre clears the choice. A source that withholds its data until release
gets general targets. The receiving panel checks the actual input before applying a
preset. Sending requires a local file list and an explicit drop on the named destination.
Apps, commands and key sequences never receive the offer.

## The shelf at the pointer

The `shelf` action (default `Super+Shift+B`) opens a small card beside the pointer. It is never larger than
the card itself, so it does not cover the screen. Model: `quickshell/logic/pointer-shelf.mjs`; service:
`quickshell/services/PointerShelf.qml`; window: `quickshell/shell/ShelfWindow.qml`; view:
`quickshell/features/shelf/PointerShelfCard.qml`.

- Pressed while something is being dragged, the card is a drop target ("Keep in Stash").
- What is dropped is kept in the Stash, and the card becomes a stack of what this shelf collected. More can be
  dropped on it; dragging the stack out carries all of it at once.
- Pressed with nothing held, the card is a short list: the newest of the Stash, or of the clipboard history,
  with a switch between them.

The shell cannot see a drag that began in another app until the drag is over one of its own surfaces. So the
card opens under the pointer and waits a moment: a drag that enters makes it the target, otherwise it becomes
the list. The compositor is asked where the pointer is (Hyprland answers); without an answer the card opens in
the upper middle of the screen.
