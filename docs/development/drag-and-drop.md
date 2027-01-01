# Quickshell drag-and-drop

Hold files, web images, links or text over the left part of the bar for 150 ms to reveal the sidebar tools; a drag that only passes over the bar opens nothing. Only the left group takes a drag: things live on the left, and the island (which shows only what is running) and the right side are crossed on the way and answer nothing. The bar does not draw a drag-hover highlight or capsule; the opened drawer itself exposes the available actions. Over the left zone the drawer already enters drag mode while hidden, including its first lazy construction, so it appears with quick actions. Drop on the bar or continue into the opened panel; the Stash card at the drawer's top takes a drop released on it. A drop that reaches the bar before the drawer is built is kept and handed over once it exists.

Panels opened by drag close 220 ms after the drag leaves their interaction area; a panel already open manually retains its normal dismissal policy (including the outside press used to start a drag in another app). Start the external drag first, then dwell over the left group. The dead right side of the bar and a zone that cannot use the content count as outside, with the same grace, so a pointer that strays there and comes back keeps the panel. The drawer stops being drag-owned as soon as it is used: after a drop on it or on the bar's left zone (taken or refused, so the reason stays readable), or once a plain pointer enters it. From then on it closes like a drawer opened by hand.

Content the tools cannot use (anything but a URI list or plain text, for example a web image offered only as HTML) is refused over the left zone. A drag that rests there for the dwell is told why: the bar's tooltip reads "Інструменти беруть файли, посилання й текст" / "Tools take files, links and text". The entering event of every drag is accepted so the bar keeps tracking it; later moves over a place that does not take it are refused.

The Stash strip at the top of the left drawer and the center panel's send card take drops. The Stash accepts local file URI lists, web-image HTML, bookmarks and text. It deduplicates stored entries and keeps local originals in place. Its rows and photos export CopyAction URI lists without moving: the local file while it exists, otherwise the web address (the image itself for a web image, the page for a link or a Spotify track), which also goes as `text/plain`. Notes do not drag out. The send card sends files and links through KDE Connect ([phone.md](phone.md)) or hands local files to LocalSend as separate decoded absolute paths, as Settings → Network → Sending files chooses ([center-panel.md](center-panel.md)).

The sidebar accepts URI lists and plain text including charset MIME variants. Typed compatibility checks preserve the selected tool and draft on unsupported input. A refused drop says why in a hint at the point of release for four seconds, and the reason stays in the drawer until the next attempt. General drops offer compatible tools and quick actions (see Sidebar drag mode); targeted drops populate the selected tool, requiring replace/append when a draft already exists unless they arrive through a quick action. An open Tools palette keeps its filtered rows in place during a drag. Releasing on a compatible row opens that tool with the input; merely crossing a row or releasing in the header does not launch it. Releasing on a quick action at the edge of the scrolling plan still selects the visible action and its options. Only one-step actions marked “Release to start” run on release; no drop sends an AI request. Local file type/content checks use the existing bounded reader.

Overview drags use a separate visual proxy above workspace cards. Only the current lifetime/generation token can move a window, using MoveAction. A drop onto its source workspace is a no-op; repeated/stale tokens, pinned/grouped clients and invalid destinations are rejected. Escape and disappearing source windows cancel the proxy and clear dragging state. Releasing a cancelled drag cannot activate the window. Accepted moves await the adapter's existing compositor confirmation.

## Verification

- The visual navigation fixture sends native Qt mouse press/move/release across workspace cards, verifies one move without focus loss or dismissal, then cancels another drag with Escape before release.
- Bar ingress and auto-dismiss use injected offers in a native QML fixture, including the refusal state, the grace on the dead side, the drawer leaving drag ownership once used and a drop that beats the drawer's build. LocalSend's argument handoff uses a harmless executable in the media fixture. Physical GTK/file-manager ↔ Qt round trips and actual device transfers need a manual check.

Run the native scenarios in the isolated harness, never on your own desktop:

```sh
node scripts/test-quickshell-headless.mjs --scenario drag-and-drop --report /tmp/pentad-dnd.json
node scripts/test-quickshell-headless.mjs --scenario window-navigation-visual --report /tmp/pentad-window-dnd.json
node scripts/test-quickshell-headless.mjs --scenario sidebar-tools --report /tmp/pentad-sidebar-dnd.json
```

## Stash window

Shelf is now called Stash. Only the user-visible name changed; the widget id `pentad.shelf`, the state file `shelf.json`, `services.shelf`, `features/shelf/` and the scenario names `shelf` and `shelf-files` stay as they are. The tile grid (`ShelfGrid`, `FileTile`, `ContentTile`) is retired. The Stash is one compact view, `StashView`, shown in a window of its own, plus its card in the center panel. The sections after this one describe the earlier tile grid and keep their history; where they say "tile", "card" or "grid", read "row" or "photo", and the old 50-entry limit is now 300 unpinned plus 50 pinned entries.

### Opening it

- The global shortcut `pentad:stash`. Bind it in Hyprland, for example (same style as [Spotlight](spotlight.md)):

  ```ini
  bind = SUPER, S, global, pentad:stash
  ```

- The `stash` command of the `pentad` IPC target, with the payload `{"action": "toggle"}` (the default), `"open"` or `"close"`.
- The "Увесь Сховок · N" / "All of Stash · N" button on the center panel's Stash card.
- The `pentad.shelf` bar widget button.

In `window` mode the shortcut focuses the open window instead of hiding it.

In the left panel, pull the short line under the Stash strip down to reveal the same list over
the conversation. The line snaps shut, halfway or to the bottom. Click the line to peek or
close, or use Up/Down, Home/End and Escape when it has focus. The strip's item count opens the
full sheet in place. Closing returns to the same conversation and draft. This route does not
change the global shortcut, the standalone window mode or the saved Stash settings.

The quick tab gives the newest file, note or link the first row when it is newer than the photo
shelf. Photos keep their own group. In the full list, the time and row actions share a fixed slot
so file names do not shift on hover or selection.

### Overlay and window

`interface.stashWindow` is `'overlay'` (default) or `'window'`; the header button detaches the overlay into a window or attaches it back. The query, filter, selection, unsent draft, scroll position and expanded days live in `services.stash` (`StashController`), so switching mode keeps them.

- **Overlay.** A centered layer-shell surface, 520 px wide and up to 70 % of the screen high. Esc closes it (after it clears a non-empty search first), and so does a click outside. During a drag-out it fades to 0.15 opacity and lets input through, then comes back when the drag ends or is cancelled.
- **Window.** A Quickshell `FloatingWindow` titled "Сховок" or "Stash" (it follows the shell language). Quickshell 0.3.2 offers no per-window app-id, so the window has the class `org.quickshell`. A Hyprland window rule has to match that class together with the title, so other Quickshell windows stay out of it:

  ```ini
  windowrule = float, class:^(org\.quickshell)$, title:^(Сховок|Stash)$
  windowrule = size 520 640, class:^(org\.quickshell)$, title:^(Сховок|Stash)$
  ```

  Without a rule the window tiles like any other.

### Keys

| Key | Action |
| --- | --- |
| ↑ / ↓ | Move the selection (Shift extends it) |
| Enter | Open the selected entry |
| Ctrl+C | Copy the current item, or all selected local files; a mixed selection offers the choice |
| P | Pin or unpin |
| Delete | Remove from the Stash |
| Ctrl+V | Paste text, a link, files or an image from the clipboard |
| / | Focus the search field |
| Esc | Clear the search, then close the overlay |

P and `/` also work on non-Latin layouts (for example Cyrillic ones, where P arrives as з and `/` as the period key).

A drop shows progress until the Stash confirms the save; failed drops can be retried without dragging again.
If you start the next note before a save finishes, its text stays in the composer. If opening a file
fails, the row stays selected and offers its folder or path. After a bulk removal, only the failed
entries are available for Retry; the original files outside the Stash are not deleted.

### Data

`shelf.json` is `schemaVersion: 2`. Each entry has `addedAt` (an ISO time, or an empty string for entries migrated from version 1, which show under "Раніше / Earlier"), `pinned`, and, for clipboard images saved by the Stash, `owned: true`. Owned images live in `$XDG_STATE_HOME/pentad/stash/`; removing an owned entry deletes that file and nothing else. Entries that are not owned are references to files elsewhere and are never touched. Version 1 documents migrate on load and are saved once as version 2.

The limits are 300 unpinned plus 50 pinned entries, and the document stays at or below 1 MiB. An addition that would break either limit is refused with a visible message and leaves the document unchanged. Nothing is cleaned automatically.

`tools/pentad_stash_clipboard.py` (operations `paste`, `copy` and `delete`) talks to the clipboard through `wl-clipboard`, and `delete` removes only files inside the stash directory. `wl-clipboard` is optional: when it is missing, the Stash shows "Немає доступу до буфера обміну. Встановіть wl-clipboard." / "Can't reach the clipboard. Install wl-clipboard." under the list and nothing else breaks. An empty clipboard says so ("Буфер обміну порожній." / "The clipboard is empty."), and any other failed paste or copy reads "Не вдалося виконати дію з буфером обміну." / "The clipboard action failed.". A paste takes at most 100 files, one image up to 32 MiB or text up to 64 KiB; anything bigger is refused with `item-too-large` ("Це завелике для Сховку." / "This is too large for the Stash."), while `too-large` ("Сховок переповнений…" / "Stash is full…") is reserved for the 1 MiB document cap. Copy sends text and links as `text/plain`, files as `text/uri-list` and owned or downloaded photos as an image whose type follows the file extension (`image/png`, `image/jpeg`, `image/webp`…, and `image/png` for an unknown extension).

### Quick tab

The center panel's Stash card is a compact drop-and-grab view, not a second Stash. It shows a 92 px drop zone only while a drag hovers the card or while the Stash is empty; at rest beside entries the zone takes no room. Below it come up to 6 recent photos, the 3 latest other rows and the "Увесь Сховок · N" button, which opens the Stash and closes the menu. A drag that started in the Stash does not drop back onto the bar's centre, so a Stash item never lands in the Stash again. The activity menu may not be built yet when a drag reaches the bar's centre (see [popups](popups.md)): the drag starts building it during the dwell, and a drop that arrives first opens the menu, which finishes the build before the drop reaches the Stash card.

### Verification

```sh
node scripts/test-quickshell-headless.mjs --scenario stash-window --report /tmp/pentad-stash-window.json
node scripts/test-quickshell-headless.mjs --scenario shelf --report /tmp/pentad-shelf.json
node scripts/test-quickshell-headless.mjs --scenario shelf-files --report /tmp/pentad-shelf-files.json
```

`stash-window` covers sections, keys, the composer, both frames, the mode switch and the drag-out pass-through; `shelf` covers the service (pins, notes, paste, copy, owned deletes, limits, v1 migration), the web-drop, download and automatic Stash-copy paths through `StashView`, and the quick tab; `shelf-files` covers thumbnails and native drag-and-drop between windows.

## Shelf preview and export correction

Both the activity menu and the standalone widget then used the same Nautilus-inspired grid: Adwaita MIME/folder icons, two-line labels, transparent resting tiles and tonal selection in Pentad's palette. Control-click selects multiple files. A single click selects; double-click/Enter opens; Delete/removal only removes a reference. The standalone popup scrolls its grid.

`ShelfFiles` runs `pentad_shelf_preview.py` asynchronously. Gio supplies availability and content type; GNOME DesktopThumbnailFactory uses the standard mtime-checked thumbnail cache and installed thumbnailers, including Evince for PDF. Metadata and thumbnails stay outside the persisted Stash document. Missing originals are dimmed and cannot start an export. Unsupported previews retain the file icon. The helper accepts at most 350 local URIs (the largest Stash plus headroom), reports each file's `size` with its metadata, streams each file’s metadata as soon as its query completes, before the next query, then streams thumbnails and has cancellation/deadline bounds.

Drag-out explicitly captures a visual, marks Drag active and calls native `startDrag(CopyAction)`. It does not bind native drag lifetime to a pointer handler that loses its grab. The activity surface suppresses focus-grab dismissal during export and remains loaded until export completes.

`--scenario shelf-files` verifies image and PDF thumbnail generation, visible preview delivery, MIME/folder metadata, multi-selection, a stable source tile and actual URI delivery to another native Wayland window. The test generates compositor pointer events through KWin's libei/EIS API. Its driver refuses to run unless both the Wayland socket and explicitly created D-Bus socket belong to the disposable headless test directory. No events reach the user's compositor or bus.

```sh
node scripts/test-quickshell-headless.mjs --scenario shelf-files --report /tmp/pentad-shelf-files.json
```

The native fixture proves cross-window export through the compositor. A separate physical GTK/Nautilus destination acceptance check remains useful for application-specific handling.

## Universal Stash

Web-image drops create persistent cards from the offered HTML image, srcset, title and source URL. Right after the drop, and once per session for older cards without a file, the Stash saves its own copy of the highest offered srcset candidate (helper operation `cache`) into `$XDG_STATE_HOME/pentad/stash`, so the card shows the real photo and drags out as a file. That copy is `owned`: removing the card deletes it, and a copy whose entry went away or whose save failed is deleted at once. When the automatic copy fails, the card keeps its web address and offers Download, which saves to XDG Downloads/Pentad instead; that file belongs to the user and stays when the card is removed. Both transfers use unique names, temporary files, a 50 MiB limit and a 60-second deadline. The helper validates image headers and decodes a thumbnail before publishing the file. Cards with a local file open and export it while retaining Open source.

Ordinary links preserve their offered anchor or Netscape title for reading later; text stays plain text and opens in a selectable full-note reader. Spotify track drops become link cards with a disabled Loader stub. No Spotify metadata fetch, playback or audio download occurs. Empty URI-list offers fall back to other useful formats. LocalSend remains local-file-only. Existing version 1 file entries retain their format; new optional kinds share the entry and 1 MiB document limits.

The content helper uses Python HTMLParser and GdkPixbuf; source HTML is never executed. Both Stash surfaces shared the same card grid and scrolled their content. Native Stash checks cover queued card creation, explicit download, failed-image retry, local-file export, disabled Spotify stub and successful image rendering; existing native file round trips remain covered by shelf-files.

Actual third-party downloads still depend on the offered URL being available without the browser session; failures keep the card and offer retry.

## Compact composition

The shared Stash used a header/count, a contained file canvas and a stable selection action strip. All local files and saved web/text entries use the same 150 px tile rhythm. Names occupy two readable lines with quieter type/source metadata. Inline remove buttons are replaced by contextual and selection actions. Right-click/Menu opens relevant actions; Shift selects a range, Control toggles items, arrows move selection and Delete removes references. Notes, explicit downloads, retry and the disabled Spotify loader remain available through the shared action strip. The canvas accepts drops across its full area and empty state. The activity and widget presentations both scrolled the shared Stash.

## Stash drop geometry regression

The compact layout placed the accepting DropArea inside a zero-sized child of a Column. Native Qt drag hit testing skipped that branch, although direct receiveDrop calls and outbound exports passed. ShelfGrid now uses a full-sized Item for hit testing and an internal Column for implicit content height. The DropArea fills the root without contributing to layout sizing.

The shelf-files native fixture exported from a PentadScrollView and dropped into a real ShelfGrid, first empty and then populated, instead of a generic recipient DropArea; it now exports from a `StashView` row or photo and drops into an empty and then a populated `StashView`, plus the quick tab. Both multi-file and downloaded-image URI deliveries pass.

## Drag feedback and quieter Stash

The resting header shows only its title and item count. The empty canvas uses one invitation; selection actions appear only while something is selected. Persistent saved-count prose and drag-out instructions are removed. During native hover, the bar highlights the destination and the Stash tints its canvas, dims tiles and shows a non-interactive release target. A successful Stash command produced a short confirmation; failed commands retain the error. Motion respects reduced-motion preferences.

## Sidebar file and text tools

PDF tools, Image converter, Image text, Video and audio, Archive and Checksum share `features/sidebar/FileToolView.qml`. Each declares its actions in `logic/file-tools.mjs`; `tools/pentad_file_tool.py` runs one action per job. A dropped or chosen file stays a reference: the bounded reader now returns images, PDFs, video, audio and archives by URI without reading them, so `maxBytes` limits only inline text. Every file item also carries `application/x-pentad-local-file`, which Archive and Checksum accept instead of listing every MIME type.

**Image converter.** Resize takes a longest side in pixels (1–32768), the existing presets, or a width × height box. Fit keeps every pixel in frame; Fill crops the center to the box's proportions. Neither enlarges the source. Link dimensions to use the selected image's proportions. Resize can apply to a batch. For an off-center crop, keep one still raster image and choose Crop. Drag the corners, move the frame, or drag outside to draw a new frame. Arrow keys move one source pixel, Shift + arrows resize, Ctrl makes either step ten pixels. Choose Free, a ratio preset, or a custom ratio. Output edge is optional: crop and downsize in a single export. Adjustments only edit a draft; pressing Resize or Crop creates a fresh sibling file, never replacing an original.

The read-only `image.frame` probe uses the same ImageMagick orientation as the worker's `image.crop`, produces a bounded stripped preview, and pins the selection to the local file identity and timestamp. Changed files require a fresh selection. Interactive crop and center-fill require a single raster frame according to the decoder and the format-specific checks below. An animated PNG is detected from its chunks, even under a plain .png name, and rejected for all resize modes; some ImageMagick PNG coders otherwise silently discard its animation. AVIF/HEIF must identify a single still: timed tracks, sequence brands, independent image collections and ambiguous containers are refused, regardless of filename. Ordinary stills with linked tiles or alpha can be edited when the corresponding encoder is installed. JPEG Multi-Picture Format (MPO/MPF in the APP2 header) is also refused for all resizing and framing, including an ordinary .jpg filename: some JPEG readers expose only its primary image. This is MPF detection, not a general detector of all proprietary Motion Photo or other appended media formats. Originals are never overwritten.


The helper links inputs into a private work directory under neutral names, runs `qpdf`, Ghostscript, Poppler, ImageMagick, Tesseract, zbar, ffmpeg, 7-Zip or tar with argument lists, and publishes each result beside the first input under a fresh name (`report-compressed.pdf`, `photo (2).webp`). It never overwrites or deletes originals; an unwritable folder falls back to `~/Downloads/Pentad`. PDF passwords travel through a 0600 qpdf argument file, never the command line. Cancel sends SIGTERM; the helper stops its CLI process group and removes partial output, and the CLI dies with the helper if the shell kills it. Results that are not smaller (compression) are discarded and reported. Translate is the only networked tool and runs `trans` only when Translate is pressed.

Encode / decode, Timestamp converter, Color converter, Text case and YAML ↔ JSON are pure `logic/text-tools.mjs` functions, except YAML, which calls `yq`.

```sh
python3 -m unittest tests.tools.test_file_tool tests.tools.test_read_input
node --test tests/quickshell/file-tools.test.mjs tests/quickshell/text-tools.test.mjs
node scripts/test-quickshell-headless.mjs --scenario sidebar-file-tools --report /tmp/pentad-sidebar-file-tools.json
```

For built-in text and file results, **Use in another tool** opens the same compatible catalog without copying a result or displacing an input that already awaits confirmation. A completed Activity result can be used again directly from its row. The compatible choices are recomputed from the current installed built-in catalog and restricted to the same output. Chat and Translate are explicit text destinations that stage a draft only; their own Send/Translate action remains required. A file result passes the already published local file reference, not an inline image or another copy. Existing file operations validate the file again on Run. Activity retains its 20,000 UTF-16-unit text history budget with an explicit completeness flag and Unicode-safe preview. A legacy entry at the exact limit is uncertain. Only a known complete text result can be used as text in another tool; a clipped result is labelled as a preview, with explicit Copy preview or access to the full published file where available. No job is rerun automatically, and a helper preview is never copied automatically as if it were the full result. An active destination job keeps its draft until an explicit Replace; ordinary drag-and-drop and the widget API's receive method are unchanged.

QR code has **Save and use in another tool** alongside the usual PNG/SVG save and Copy SVG actions. The native Save dialog chooses the actual file; after the installed Tools renderer reports successful publication, the ordinary local file reader verifies the saved reference. The catalog offers only compatible built-in local file tools (PNG: Images, Image text, Archive, Checksum; SVG: Images, Archive, Checksum, when installed). It never passes an inline SVG preview to a file-only tool, creates a hidden export, or runs a second operation automatically. Cancel or refusal leaves the explicitly saved file intact. Another pending input is never displaced; a running destination requires Replace before changing its draft.

The headless scenario drops staged fixtures through the real sidebar and checks PDF page extraction, state across tool switches, password protection and a wrong password, rejection of an image on the PDF tool, WebP conversion, QR reading, ZIP extraction, checksum comparison and each text tool. Video jobs, OCR with real scans and the FileDialog picker are covered only by the helper tests or need a manual check.

## Sidebar drag mode

Anything dragged over the open drawer switches it into drag mode, and nothing is covered or moved: the input goes where the eye already is.

- **In the catalog** the list stays in place. Tools that take the input wear the dashed drop rim (pinned tiles and rows alike) and the rest step back to the disabled opacity. The search field and filters, useless mid-drag, give their place to a summary (`DropSummary.qml`): a thumbnail, the item's name and kind, and up to four quick-action tiles (`quickActions` in `logic/file-tools.mjs`: Compress PDF, To JPG, Make GIF, Extract here, Zip…). The header keeps its height, so the rows do not shift. The wheel is silent during a drag, so resting on the top or bottom edge of the list scrolls it until there is nothing further that way.
- **With a tool open** the tool's own area becomes one drop zone (`DropActions.qml`, a `PentadFileDrop`) titled "Add to PDF tools", under the tool's header and the same summary, whose tiles are the quick actions followed by the other tools that take the input. When the open tool cannot use the input, the zone reads "Find a tool" and sends the drop to the catalog.

File types are guessed from names while hovering, because the reader only runs after release; the reader's verdict still decides. A row or tile that does not take the input refuses the hover and lets the drag through to the drawer, so hovering never promises what the drop would refuse. A source that hands its data over only on release rules nothing out: every tool takes the hover and the drop decides.

Releasing on a quick action opens that tool with the input (replacing earlier files) and the action and its options selected, with keyboard focus on the run button, so Enter starts it. Nothing runs on drop. Releasing elsewhere in the drawer keeps the general flow, and the catalog then shows the same quick actions above the compatible tools; pressing one delivers the pending input. Leaving one drop target for another keeps drag mode for 120 ms, so moving between targets never flickers.

At rest, the catalog shows four pinned tiles (favorites, then recent tools, then suggestions) and tools grouped by category. Searching, filtering or pending input flattens the list. Tool jobs from `services.jobs` appear in the left panel's Activity feed (`ActivityFeed.qml`, one `JobRow.qml` per job; folding rules in `logic/activity-feed.mjs`, see [assistant](assistant.md#the-activity-feed)): working, waiting and done, with real thumbnails from the Stash preview helper (`ToolPreviews`). A job belongs to the service and not to the tool view that started it, so the view takes the next files while the job goes on; jobs are saved in `$XDG_STATE_HOME/pentad/jobs.json` (50 jobs, 7 days, no passwords), and one that was cut off by a restart comes back as Interrupted with Retry. A running row shows a percent and a filling bar when the helper reports progress through the worker (`ctx.progress({fraction})` from `pentad_tool_core.report()`: files done out of many, encoded length for ffmpeg, bytes for checksums); otherwise the bar only shows that the job is alive. While jobs run, the bar's island is only a progress ring of one size: it fills with the newest running job, with a glint running round it so slow work never looks stuck, and with more than one job it takes turns (4 s, then 2.5 s) with the queue, the ring flowing into one segment per running or waiting job (up to 8), the running job's segment first and filling (`logic/progress-ring.mjs`). With reduced motion it stays on the queue view. Its card names the job with its percent ("+2 more" counts the rest); when a job ends it shows the result or "Stopped" for a moment, and pressing it opens the left panel on the Activity feed. Cancelled and interrupted jobs stay silent there. A job that ran for 30 s or more also ends in a desktop notification (`logic/jobs.mjs` `shouldNotify`). Hovering a done row adds Keep in Stash and Use in another tool. A tool view selects an action with the choices its last successful run used (`rememberedOptions`: choice options only, never pages, times, hashes or passwords), and Extract shows its password field only after an archive asks for one, with the cursor already in it. Done rows and every published output row are native drag sources (`FileDragSource.qml`, the Stash export pattern, `text/uri-list` with CopyAction): drag one into a browser upload, chat or file manager, or back onto a sidebar tile. While such a drag runs, `ToolWorkspace.exports` keeps the drawer open and releases its focus grab. A click opens the file; a press that slipped more than 4 px without reaching the 10 px drag threshold was a drag that fell short and opens nothing (Stash rows and photos share this source and the rule).

`sidebar-file-tools` also covers drag-mode tiles for PDFs and text, the open tool's drop zone and its "Find a tool" fallback, the catalog's in-place rims and dimming, the edge-scroll zones, the refusal hint, hover continuity across targets, a tile drop that replaces earlier files and preselects the action, general-drop quick actions and a WebP preset, the Activity feed and the sectioned catalog. Native drag-out to another application needs the compositor input driver and remains a manual check.

## Animated file drop

`PentadFileDrop` is an animated drop zone with no rim: its fill lifts while something is dragged over it, a circle gulps the drop, a ring fills around a percentage while the drop is taken in, a success flood draws a check, and the title and hint roll to their new text. It has three levels before a drop: at rest; `awake`, while a file is held over the shell or the surface, with the fill half lifted and the arrow bobbing gently; and `active`, with the file right over the zone, where the fill lifts fully and the circle grows, rises and inverts to solid ink with the arrow in the page colour, bobbing harder. The caller owns the `DropArea` and the work, and drives `awake`, `active`, `phase` (`idle`, `working`, `done`) and `progress` (0..1, or -1 for a step that cannot be measured, which shows a running quarter arc). With `activatable` a click, Enter or Space emits `activated()`, for example to open the file chooser. A zone too short for the circle keeps only the two lines, and a zone without a hint centres its title.

Every movement is a damped spring (`PentadSpring`, stepped by `quickshell/logic/spring.mjs`) with the stiffness and damping in `fileDropSprings`; the stepper is tested frame by frame against the engine the design came from. Springs run only while something moves and land at once with reduced motion.

It is the drop zone of every built-in surface:

- **Stash window**: after a drop is taken the zone stays up for 1.4 s with "Added to Stash" and the check, then fades to reveal the list.
- **Stash card**: as soon as the bar's activity side holds a file the Stash takes (`DragIngress` binds the panel's `dragAwake`), the zone opens to 176 px with its circle, awake, before the pointer reaches the panel; as the empty card's invitation at rest it is a 92 px strip with only the title.
- **Sidebar drag mode**: the zone exists only while a file is held, so it is always awake; the open tool's icon sits in the circle and the drawer takes over after the drop.

The dashed `PentadDropZone` was removed from `qs.components`; an external widget that used it switches to `PentadFileDrop`, setting `title` and `hint` (the old breadcrumb footer has no counterpart). `DropOutline` still draws the dashed rim on small targets such as sidebar tiles and overview workspaces.

```sh
node scripts/test-quickshell-headless.mjs --scenario file-drop --report /tmp/pentad-file-drop.json
```

The fixture shows every state and runs one zone through a whole drop; its frames appear in a strip in `<report>.png`.

## Choosing files

Choose files (catalog) and Choose/Add (inside a tool) open the desktop's own file chooser through `tools/pentad_pick_files.py`: the xdg-desktop-portal FileChooser, or zenity when no portal answers. The drawer is a layer above normal windows, so `FilePicker` hides it while the chooser is open and reopens it afterwards, including on cancel. Chosen files arrive through `ToolWorkspace.picked` and the usual reader, so they behave like a drop: Choose files finds a compatible tool, Choose fills the current tool and Add appends to its files. Qt's built-in dialog remains only as a fallback where the service is missing. The headless scenario drives this path with a fake helper; the real portal dialog needs a manual check on the desktop.

## Shift during a drag

On Hyprland, **Settings → Ring → Shift while dragging** (`interface.dragRing`) defaults
to on. The separate `pentad-drag-ring` plugin in `native/drag-motion/ring.cpp` observes
a Wayland drag starting and a subsequent press of either Shift key. It sends
`custom>>pentad:drag-ring` on Socket2 without consuming Shift or forwarding file data.
The [Ring](ring.md#dropping-files-on-the-ring) receives the offer through Wayland.
The helper builds this plugin directly using a C++23 compiler and pkg-config. It has its
own cache and crash guard, independent of the animation switch. Preview and safe mode
skip loading. The ordinary Ring shortcut remains available if loading fails.

## Drag motion plugin (experimental)

A Wayland drag image is a still picture that the compositor moves, so the lean and trail of the held drag card only happen over Pentad's own surfaces. `native/drag-motion` is a small Hyprland plugin that does the same for the icon of any drag, from any app: it tilts and lags the compositor-drawn drag icon by the pointer's velocity. It is optional and off by default.

Speed and direction control the icon's lag and tilt, on every output. Releasing the pointer still drops at the pointer position. Turning Hyprland animations off (`animations:enabled`) turns the effect off. Sources that provide no drag icon are left as they are. The plugin checks the compositor's build hash when it loads and refuses a Hyprland it was not built against.

### Building it by hand

With the Hyprland development headers, CMake, pkg-config and a C++ compiler, from the repository root:

```sh
cmake -S native/drag-motion -B build/drag-motion
cmake --build build/drag-motion
hyprctl plugin load "$(realpath build/drag-motion/libpentad-drag-motion.so)"
```

`hyprctl plugin unload` with the same path removes it in the same session. The plugin changes no widget configuration or stored data.

### Turning it on

Settings → System → Experimental → "Drag motion in every app" (`interface.dragMotion`). With the switch on, `services/DragMotion.qml` asks `tools/pentad_hypr_plugin.py` to:

1. build the plugin on this computer against installed Hyprland headers (`pkg-config hyprland`), into `$XDG_CACHE_HOME/pentad/hypr-plugins/drag-motion/<key>/`. The key covers the running Hyprland commit and plugin source. CMake and make are optional; the helper can compile the single translation unit directly using a C++23 compiler. Compilation does not need root.
2. load it with `hyprctl plugin load`. Hyprland forgets plugins when it exits, so the shell loads it again at every start while the switch is on. Turning the switch off runs `hyprctl plugin unload`.

Settings shows the status for each plugin independently. On native Arch-based systems with pacman, available packages and Polkit authorization, Install & retry explicitly installs only the missing compiler (`gcc`) or `pkgconf` in one transaction. Nothing is installed at startup. The helper rechecks tools and installed headers; the shell only attempts to load the selected plugin when the switch is still on, without overriding its crash guard. Unsupported package managers, unavailable packages or missing/mismatched Hyprland headers have manual guidance. Pentad does not install or upgrade Hyprland from this action.

### When it goes wrong

The shell never depends on the plugin: every failure ends as a line in Settings. A plugin runs inside Hyprland, though, so a bad one can take the compositor down. Before each load the helper writes the Hyprland instance to `$XDG_STATE_HOME/pentad/hypr-plugins.json`; a minute after the load the shell marks it healthy. If the next start finds a mark from another Hyprland instance, that Hyprland ended soon after loading the plugin, and the plugin stays off ("Hyprland stopped soon after the plugin loaded") until Try again. Safe mode and preview never load it. Built-in and external widgets cannot reach the service.

If Hyprland was updated but not restarted, the installed headers are newer than the running compositor and Hyprland refuses the plugin; logging out and back in fixes it.

### hyprpm

The repository root has a `hyprpm.toml`, so the plugin can also be managed by hand in a terminal:

```sh
hyprpm add https://github.com/maxxxbond/pentad
hyprpm enable drag-motion
```

Use one route, not both: leave the Settings switch off when hyprpm manages the plugin.

### Verification

`tests/tools/test_pentad_hypr_plugin.py` builds stand-in libraries with the local compiler against a fake `hyprctl` and `hyprland.pc`, and covers build, load, unload, the rebuild after a Hyprland update, the crash guard and each missing piece. The plugin's behaviour inside a real Hyprland and the Settings rows in the real shell need a manual check.
