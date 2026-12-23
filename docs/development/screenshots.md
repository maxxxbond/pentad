# Native screenshot editor

Pentad has its own region selector and annotation editor, written in Quickshell/QML.
Left-click the bar screenshot button to capture a region and choose what to do
with it. Right-click it for quick-copy mode and screenshot settings. CLI entry points are
`pentad screenshot capture`, `edit`, `copy`, `window`, `monitor`, and `settings`, with the
same `--development`/`--path` options as other commands.

Every capture, whatever starts it (a shortcut, the bar button, the CLI or a tool
asking for an area), first closes Pentad's menus and overlays and only then
freezes the monitors, so a menu that was open never covers the frame. Settings
windows the user opened stay in the picture. Region modes freeze every connected
monitor at once. Selecting a region chooses that monitor and closes the other
overlays. Up to eight monitors are supported; one region does not span monitor
boundaries. Window mode selects the active window's visible rectangle; if no
eligible active window exists, the selector allows a manual region instead.

The editor includes brush, line, arrow, rectangle, ellipse, text, highlight,
opaque redaction, crop, annotation selection/move/delete, color/size editing,
and undo/redo. Double-click a text annotation with the selection tool to edit
it. Mouse wheel zooms around the pointer; middle-button drag pans. Crop mode
allows moving the crop and dragging its corners/edges. Changing a crop does
not discard annotations outside it, so widening it recovers them. Exported
PNG contains only the current crop and visible annotation pixels.

Lines and arrows bend. A new one stays selected and shows its handles: round ends, and a small
dot in the middle of each piece that becomes a bend point when dragged. The path passes through
its bend points as a smooth curve (a Catmull-Rom spline drawn as cubic Béziers), up to 16 of them.
Double-click on the path adds a bend point and double-click on a bend point removes it; Delete
removes the bend point that was grabbed last, or the whole annotation when none was. Shift while
drawing or dragging an end keeps the angle to a multiple of 15°. For lines and arrows the
properties card (see Toolbar) adds the cap at the start and at the end (none, arrowhead, dot,
crossbar) and a solid or dashed line. The choice is remembered per tool until the editor closes. The handles work with the select, line and arrow tools.
`quickshell/logic/screenshot.mjs` (`pathSegments`) and `tools/pentad_screenshot.py`
(`path_segments`) compute the same curve, so the saved picture matches the editor.

The Layers button in the toolbar opens a list of the annotations beside the chosen area, topmost
first. A row selects its annotation, dragging a row changes the stacking order, and double-click
renames it (up to 64 characters; without a name a layer shows its kind, a text its first line). The
eye hides a layer: it is not drawn, not hit and not exported. The lock keeps a layer from being
selected on the canvas, moved or deleted, and clicks pass through it to what lies under. Reordering,
hiding, locking and renaming are undoable like any other edit. Names and the lock are editor state
and never reach the exporter.

Three tools mark up a walkthrough. A numbered step is a filled circle placed with one click; its
number continues from the highest one on the picture, and the text size sets its diameter. Blur
pixelates a rectangle of the screenshot itself, so it always lies under every drawing whatever its
place in the layer list; the stroke size sets the square size (`blurBlock`, 6 to 64 pixels). A focus
area (type `spotlight`) dims everything outside it, and several areas share one dim layer that is
drawn above the blurs and under the other annotations. The exporter draws in the same order:
screenshot, blurs, dim, then the rest.

Default editor keys are V/B/L/A/R/O/T/H/X/C for select/brush/line/arrow/rectangle/
ellipse/text/highlight/redact/crop; Ctrl+Z and Ctrl+Shift+Z undo/redo; Delete
removes the selection. Ctrl+C copies and keeps the editor open, Ctrl+S saves,
Enter copies and closes. In text entry, Enter commits text, Shift+Enter adds a
line and Escape cancels text entry. Escape otherwise cancels the current
gesture or asks to discard changed work before closing. Text is limited to
4096 characters and exceeding the limit reports an error rather than
silently truncating input.

Screenshot settings are stored in the regular revision-checked
`screenshots.json` config document. They include local/global keys, save
directory, auto-save after copying and last-used annotation style. An empty
key disables its action. Duplicate normalized keys within the same group are
rejected. Empty save directory uses the XDG Pictures directory plus `Pentad`,
falling back to `~/Pictures/Pentad` when xdg-user-dir is unavailable.

Global keys (Super+Shift+S edit, Super+Ctrl+S quick copy, Alt+Print window,
Print monitor by default) are set in Settings > Shortcuts with every other
hotkey; see [shortcuts](shortcuts.md). The `globalKeys` saved in
`screenshots.json` stand in for those defaults until a key is chosen there.
The old "Export shortcuts" fragment is gone: Pentad applies the keys to
Hyprland itself while it runs.

Runtime requirements: Python 3 with Pycairo, grim, and wl-copy. No Satty,
Swappy or ImageMagick is required by this editor. Capture/export helpers are
short-lived, use argv rather than shell interpolation, keep source PNGs in
private session directories, and support bounded cancellation. PNG output
uses original image pixels independently of screen scale and zoom. Copy and
save outcomes are tracked independently; export errors keep the editor open
with retry available. Rendered PNGs contain no editor history or metadata for
hidden annotations. The editor has no blur/pixelation or scrolling capture.
Text recognition and area recording are bar tools that use the same selection
overlay; see "Choosing an area for other tools" below.

Validation: pure JS model/settings/window-geometry tests, Python tests using
generated PNGs and fake capture/clipboard commands, QML parsing/static lint,
and the packaging build. Live capture, clipboard ownership, compositor
unmapping, multi-output keyboard focus and text-rendering agreement need a
manual check in a real session.

The Node suite also runs `tests/quickshell/screenshot-qt.test.mjs`, which
compiles a small QCoreApplication/QJSEngine check when C++ and Qt development
packages are available. It imports the screenshot modules and configuration
in Qt's JavaScript engine, then exercises editing, shortcuts and window APIs.
It creates no GUI, shell or service connections. This catches syntax such as
object spread that Node accepts but Qt does not. On systems without the
development packages the test reports an explicit skip.

## Behavior notes

**Look.** The editor uses bundled Material SVGs, borderless continuous surfaces,
a wrapping toolbar and a properties card beside it that holds only what the
current tool or the selected annotation has. Copy success shows a temporary check icon; saved paths and recoverable
errors stay visible.

**Keys and conflicts.** See [shortcuts](shortcuts.md#conflicts).

**Capture ordering.** A screenshot first cancels navigation and asks
PopupManager to hide menus and overlays (`prepareCapture`). The capture starts
only on its ready signal, so no Pentad menu is in the frozen frame; windows the
user opened on purpose (`captureBlockingHosts` leaves out the settings windows)
stay in it, and the screenshot settings window closes once the selector shows.
`screenClearing` keeps stale, duplicate and cancelled ready signals from starting
a capture, and the selector appears as soon as the frames arrive. Native menus
of other applications belong to those applications and are captured as they are.
`tests/quickshell/screenshot-capture.test.mjs` runs the service's real JavaScript
with fake process completions, timers and popup signals and covers
dismissal-before-capture in all four modes, duplicate requests, empty results,
preview mode, errors and recovery, stale-session cleanup and gate timeout. It
does not instantiate QML, Quickshell or a compositor.

**Capture speed.** The helper claims every session first, then runs one `grim`
per monitor at the same time with PNG compression off (`-l 0`): compressing a
4K frame costs grim several times longer than the capture, and the editor then
pays again to decode it. The helper checks the PNG header instead of decoding the
frame, and the editor decodes it off the interface thread. On a 2560×1440 plus
1080×1920 desktop this took the helper from about 300 ms to about 80 ms.

**Focus lifecycle.** A screenshot session remembers the previous client by
address and instanceId (falling back to MRU when a menu owns focus). Closing
first clears `active`, which releases layer keyboard interactivity and hides the
hosts, and only then clears frame and editor data. `ScreenshotHost` reports both
requested visibility and `backingWindowVisible`; focus is restored only after
every backing window has hidden, on the next event-loop turn. Deferred callbacks
check the session serial, preview/safe mode, any newer menu or navigation
session and the client's unchanged identity, so a late callback cannot refocus
an editor that is gone and removed windows or reused addresses are ignored.
`Hyprland.focusWindow(ref, forceDispatch)` takes an optional force flag used
only for this return: Hyprland can still report the same active client while a
layer surface owns keyboard focus, so the usual `activeAddress` no-op is
bypassed. Other callers are unaffected.

**Selector.** Region selection dims the frozen frame with a light grey glass
veil. The system cursor is hidden and replaced by a hairline crosshair with an
open centre pixel and an image-pixel coordinate readout (the region size while
dragging). Hovering a window clears the veil over it, frames it and shows a
camera badge with the window title. A dragged region and the chosen selection
are clear holes with a light frame; after selection, eight handles resize the
region from any tool, and the crop tool still moves it.

**Toolbar.** The toolbar appears only after a region is chosen. Dividers group
frame tools (select, crop), drawing tools, layers, history, and save/copy/close.
A properties card sits next to the button of the active tool (under or over a
horizontal toolbar, beside a vertical one) whenever that tool or the selected
annotation has properties. Folded it is one capsule as thick as the toolbar with
a chip per property: colour, width or text size, and for lines and arrows the
caps and a dashed-line switch, plus Delete for a selected annotation. A chip
unfolds the card around its choices (ten swatches, five size presets, or start
caps over end caps); picking a colour or a size folds it back. The wheel over
the size chip steps the size one unit at a time. With a drawing tool it sets
what the next annotation gets; with an annotation selected it changes that
annotation. A locked annotation shows its properties disabled. A grip at its
leading end drags it along the selection contour only:
`quickshell/logic/screenshot-toolbar.mjs` projects the pointer onto the nearest
edge, inside or outside the selection, and the toolbar turns vertical on the
left and right edges. Outside placements without room hug the inner side, and
everything is clamped to the output.

When several unnamed marks have the same kind, the Layers drawer gives their rows
a small colour sample and a number that stays with the mark while reordering,
renaming or undoing. A name you enter replaces the cue. Neither the number nor
the colour sample is a new annotation or appears in the exported picture.

The `screenshot-editor` headless scenario
(`node scripts/test-quickshell-headless.mjs --scenario screenshot-editor`)
renders a synthetic desktop to PNG in a private virtual KWin output and captures
window hover, crosshair, region drag, selection with the default dock, the
toolbar docked vertically on both sides and the properties card of the arrow tool. It drives canvas
state and toolbar drag signals directly instead of generating pointer input, so
real pointer delivery, the hidden cursor on Hyprland, live capture and the
clipboard need a manual check.

## Capture mode: area first, action second

`Screenshot.open('capture', output)` (the bar button, the `pentad:screenshot-capture` global
shortcut and the IPC mode `capture`) shows the usual selection and then an action bar beside the
chosen area instead of the editor toolbar. `quickshell/logic/capture.mjs` lists the actions: copy,
save, add to Stash and annotate keep the picture; recognize text, translate, search by image and scan QR code
read it; pin to screen keeps it above windows; record area records it. Copy and save export the area as it is and close. Add to Stash
saves it the same way and hands the saved file to Stash (`Shelf.addUris`). Annotate turns
the overlay into the editor on the same frame. The other actions belong to the area tools:
`Screenshot.runAction(id, rect)` emits `actionRequested(command)`, `Desktop.command` runs that tool,
and the tool's `pick()` call receives the area that is already chosen, so nothing is captured or
selected twice. Search by image shows its engine list beside the area first. The accept key copies
and closes, as in the editor.

### Modes and the Capture button

Before an area is chosen, a strip at the bottom of the overlay picks what letting go of the area does
(`captureModes` in `logic/capture.mjs`): Screenshot shows the action bar above, Record starts recording
the area and Text recognises and copies its text at once, both through `runAction`. Color leaves the
overlay and starts the live color picker. `Screenshot.captureMode` keeps the last mode for the next
capture, until the shell restarts. The hint at the top of the overlay names the mode. On narrow
outputs the strip keeps all four icon targets in reach and shows the active label when there is
room. Tab reaches the buttons; arrows move focus within the strip and Enter or Space chooses.

The bar has one Capture button for all of this (bar tool `screenshot`); the other screen tools are off
on a fresh config and can still be shown in Settings, and a saved choice to show one stays. Its menu
(`captureMenu`) starts area recording, full-screen recording, copy text, translate, search by image,
pick color and quick copy directly. Area recording uses the chosen rectangle; full-screen recording
uses the focused monitor (or the first available monitor if focus is unavailable). Right-clicking the
separate Record button offers both targets too. Both menus have a Recording audio selector: No audio,
System audio, Microphone, or System + microphone. The microphone selector includes the system
default and the available input devices; a removed selection stays visible as disconnected. Choices
are saved in `layout.barTools.recording` (`audio`, default `system`; `microphone`, default empty for the
system default), so old configurations keep system audio. Settings and recording starts are disabled
while a recording is starting, active, or finishing. Both menus scroll when the output is too small.

`tools/pentad_recording.py` owns the recorder processes. Audio sources are resolved through read-only
`pactl` queries at the start; audio capture never changes the default device, creates a virtual sink,
or reroutes application streams. System audio captures the current output's monitor. Microphone mode
uses the selected source, or resolves the system default input at the start. The choice is fixed for
that recording; a removed device stops the recording and reports an error instead of silently switching
to another microphone. Device discovery runs only while the menu is open. Without `pactl` (from
`libpulse`) audio selection reports an error; recording without audio still works.

Mixed mode also needs FFmpeg: wf-recorder captures video and system audio, while FFmpeg captures the
microphone into a private temporary directory beside the video. On stop, both processes receive SIGINT,
then FFmpeg trims the microphone's startup lead, mixes the audio and copies the video without re-encoding.
The final MP4 replaces the original only after mixing succeeds. If recording or mixing fails, the
original video stays and any microphone audio is recovered beside it as a separate `.microphone.wav`
file. Child processes have deadlines on shutdown and mixing, are reaped, and stop if their supervisor
dies. Recording files are saved in the user's Pictures directory under `Pentad`.
While a capture tool works the button turns a progress ring,
while recording it is a red stop button, and when a tool ends it flashes its result
([island](island.md) has the feedback rules). Every bar tool button gives under the pointer on press
and springs back.

While a tool reads the chosen area (copy text, translate, read a code, search by image) the area keeps a
scanner on top of the screen: a frame with viewfinder corners and a beam sweeping down through it
(`features/system/ScanOverlay.qml`, one input-transparent overlay window per output, drawing
`ScanEffect.qml`). The overlay follows `Desktop.toolArea`, the area in compositor coordinates, and draws
it only on the output holding its centre (`areaOnScreen` in `logic/tool-feedback.mjs`). The beam
crosses at least once even when the tool answers at once (`SCAN_MIN_MS`); then the area washes green
for a result or red with one shake for a failure, holds `SCAN_FINISH_MS` and fades. A cancel or an
engine list just fades. The tool works on its own crop of the frozen screen, so the scanner never shows
in what it reads. With reduced motion the beam stands still and the wash breathes.

### Long screenshot

The Long mode on the strip (and Long screenshot on the action bar and in the Capture menu) takes a
picture of more than fits on the screen. Choose the part of a window that scrolls; the overlay closes,
an accent frame stays just outside the area (`features/system/RecordOverlay.qml`), and the island says
"Scroll to capture". Scroll the area down with the wheel or the touchpad: `tools/pentad_long_capture.py`
takes a frame of it with `grim -g` every 0.15 s and keeps only the rows that scrolled in, matched
against the frame before by row (the scroll bar's strip at the right edge is ignored). Rows that stay
put, such as a sticky header or a toolbar, are kept once: from the first frame at the top and from the
last at the bottom. A jump with nothing in common, or scrolling back up, adds nothing and the island
asks to scroll slower. Pentad does not scroll the window itself: a Wayland shell has no portable way to
send scroll input to another app, so the frames follow what you scroll.

The capture ends when the island is pressed (Finish), when the area stays still for 4 s after it
scrolled, after 20 s without any scroll, after 3 minutes, or once the picture is 16384 pixels tall (the
editor's limit). The stitched picture is written as `source.png` of a new private screenshot session
(`$XDG_RUNTIME_DIR/pentad-screenshot-<id>/`, mode 0700) and opens in the editor whole
(`Screenshot.openLong`), so it is annotated, copied and saved like any other capture.
`services/LongCapture.qml` owns the helper and its lifetime; the frames never leave the helper's memory.
Works wherever grim does (Hyprland, Sway, Niri, MangoWC).

### Recording countdown and frame

Right-click Capture or Record to see the recording controls before starting. **Full screen output**
chooses the display for **Record full screen**. **Record area** still asks for a region in the Capture
overlay. The summary shows the selected full-screen display, whether a microphone is requested
and available, and Pentad's current Do not disturb status. Recording does not change Do not disturb.
If the microphone you chose is missing, reconnect it, choose another input, or deliberately change
the audio mode. A recording never falls back to silent audio on its own.

A recording starts after a 3-2-1 (`RECORD_COUNTDOWN` in `logic/capture.mjs`). `Desktop.beginRecording`
holds the request and counts down in `recordCountdown`, with the area or output in `recordTarget`;
pressing record again during the count cancels it. The exact output is checked through recorder
start; if it disconnects, the start fails rather than selecting another display. If the area no
longer fits the chosen display, repeat the selection. `features/system/RecordOverlay.qml` (one
input-transparent overlay per output) shows the number in a disc over the area's middle and, for an
area recording, a frame just outside the area: accent while counting, red and breathing while it
records (static with reduced motion). `recordingPlacement` puts the frame a few pixels outside the
area, so the video never shows it, and the countdown is gone before the recorder starts. This is a
local recording check, not a check of the screen-sharing portal used by other applications.

### Live text

The Text action in the action bar reads the area once (`Screenshot.readText`: a crop of the frozen
frame, enlarged when small, sent to the worker's `image.ocr` with `words: true`) and lights every
recognised line (`features/screenshot/ScreenshotLiveText.qml`, model in `logic/live-text.mjs`). A drag
selects words in reading order, a double click takes a line and Ctrl+A everything. A small bar right of
the text copies the selection or covers it with redaction annotations. Escape or a new area clears it.
The status card previews long failure reasons in two lines and keeps the selected area and toolbar
clear when there is room. Try again rereads the same selected area after a local crop error or a
timeout; a missing reader shows the installation hint instead. Recognition still runs locally.

### Pin to screen

Pin exports the area through the helper's `pin` action into a private file
(`$XDG_RUNTIME_DIR/pentad-pins/pin-<id>.png`, mode 0600) and `services/CapturePins.qml` keeps it as a
small window above application windows (`shell/PinHost.qml`, `features/screenshot/CapturePinView.qml`)
where the area was. Drag moves it, the wheel zooms, a double click resets the zoom, a middle click
closes it; on hover a capsule offers zoom, copy and close. At most 12 pins are kept; pins follow
their output and are removed when the shell starts.

Keyboard: a pin never takes the keyboard by itself (its layer is `OnDemand`), but a click on it does,
and the capsule then stays shown. Escape or Delete closes it, Ctrl+C copies, + and - zoom around the
middle, 0 returns to the size it was taken at, and the arrows move it by 8 px (64 px with Shift).
Without the pointer, the `capture-pin-close` shortcut (Super+Shift+Escape, editable in Settings →
Shortcuts) closes the newest pin.

## Capture history

Every saved screenshot is recorded in `$XDG_STATE_HOME/pentad/captures.json` by
`services/CaptureHistory.qml` (model: `quickshell/logic/capture-history.mjs`, at most 500 entries,
newest first). A copy that is not saved is not recorded. After a save the resident worker reads the
picture's text (`image.ocr`, the languages of the bar OCR tool), one capture at a time; without the
worker the capture is still listed and found by file name. The Captures button on the action bar
opens the list beside the chosen area. Its field needs every word of the query in the recognised
text or in the file name. A click copies the capture back to the clipboard and closes the overlay;
the corner button opens the file. Opening the list drops entries whose files are gone. The store
stays on the machine and holds paths and recognised text only, never pixels. Spotlight reads the
same store through its `captures` source (`shot`), so a word from a screenshot finds it there too.

## Choosing an area for other tools

The selection overlay doubles as the area chooser for everything that works on part of the screen
(OCR, translate, search by image, QR scan, ruler, magnifier and area recording). There is no `slurp`
or per-tool capture any more.

- `Screenshot.pick(token, { label, scale, output })` freezes the screen like a screenshot, shows the same
  overlay and, once an area is chosen, emits `picked(token, result)`; closing without a choice emits
  `pickCancelled(token)`. `result` has `path` (a private PNG of the crop, enlarged by the integer `scale`),
  `rect` (image pixels), `outputId` and `logical` (compositor coordinates, or `null` when the monitor layout
  is unknown). The caller removes the file when it is done (`tools/pentad_screenshot.py` `discard`).
- While choosing, the pointer highlights the smallest thing under it: content found in the frozen pixels
  (`image`, `text`, `panel`; `tools/pentad_screenshot.py` `proposals`, which needs numpy and quietly offers
  nothing without it), then the window, then the whole screen. The wheel steps up and down that chain; a
  click picks the highlighted level and a drag picks any area.
- The same suggestions and wheel work in the normal screenshot modes.

Checks: `python3 -m unittest tests/tools/test_pentad_pick.py` (helper), `tests/quickshell/screenshot-capture.test.mjs`
(service), `node tests/tooling/bar-tools-native.mjs` (Desktop service with a stand-in picker) and
`node tests/tooling/bar-tools-ui.mjs` (real bar and overlay in the private headless compositor; set
`PENTAD_QS_BIN` to a Quickshell binary).
