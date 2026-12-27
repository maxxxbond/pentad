# Spotlight

Spotlight opens through Pentad's global shortcuts, not a CLI command: `pentad:search` toggles it, `pentad:search-release` opens it on a bare Super tap, and `pentad:clipboard` and `pentad:emoji` open it straight in clipboard history or emoji search. Pressing a mode shortcut while Spotlight shows another mode switches to it; pressing it again closes Spotlight.

Hyprland traditional configuration:

```ini
bind = SUPER, SPACE, global, pentad:search
bind = SUPER, V, global, pentad:clipboard
bind = SUPER, PERIOD, global, pentad:emoji
```

For Lua configuration, load `quickshell/defaults/hyprland-quickshell.lua`, which binds Spotlight to `SUPER + Space`, clipboard history to `SUPER + V`, emoji to `SUPER + Period`, preserves the default bare-Super action and includes workspace-hold bindings. Spotlight opening requests first close all widget menus and drawers.

Search prefixes: `= 24 * 7`, `:fire`, `cb token`, `? arch hyprland`, `> lock` (commands). Ordinary text searches applications, open windows, files and result sources, and adds DuckDuckGo. With an empty field, the launcher shows pinned, recent and installed applications.

**Wrong keyboard layout.** Turn on **Settings > Spotlight > Results > Try other layouts** to find Firefox by typing `ашкуащч` on a Ukrainian keyboard, for example. It is off by default. Spotlight checks the same physical keys on your other configured layouts, without editing the field, switching keyboards or translating text. The main keyboard must report the active layout. This supports the standard letter rows of US, UK, Ukrainian, German and Russian layouts, not custom variants or mixed scripts.

For ordinary queries of 2 to 64 characters, up to five suggestions appear after direct local matches and before web search. Only app names and open window titles or classes already in memory are compared. A match must start a word. Explicit modes, source keywords, file and web requests still use only the original text.

The launcher is an 800px dock centered at the top of the active monitor, with width constrained on narrower outputs. A 56px search capsule holds the search/back button, the field, and at its end three circular buttons: all apps, clipboard and emoji. A drop-down card with 24px continuous corners sits 8px below it and keeps one height in every state (eight rows of 44px and their section titles), so typing, switching modes, a running search or an empty answer never makes it jump. A first search still running and an empty answer say so in the middle of the sheet. Errors and confirmations ("Copied") float as a small notice at the foot of the list instead of adding a line.

Motion: opening drops the capsule in and the drop-down follows, the home tiles arrive left to right; closing fades out (the service clears its state after the fade). Only the current row has a selection fill. Pointer movement previews a new result without scrolling the list; arrow keys scroll the selected row into view. The actions menu grows from where it was opened. The Hyprland focus grab and exclusive keyboard focus switch on only once the window is mapped: a grab taken before the surface exists is cleared at once and would close Spotlight as it opens. Everything lands at once with reduced motion. Both surfaces and the actions menu are translucent; `hyprland-quickshell.lua` adds a layer rule that blurs what is behind the `pentad-spotlight` namespace (`ignore_alpha` keeps the clear rest of the overlay and the shadows unblurred). Without that rule they stay readable as near-opaque surfaces.

**Home.** With nothing typed, the first six results are tiles (pins, then recent launches, then installed apps). The remaining results are rows in the same scrollable sheet. Each group's heading appears at its start, not again when tiles turn into rows. ←/→ walk the tiles and ↓ goes from the tiles to the first row. Continuing down does not switch modes. The All apps chip or the first mode button opens the full list with its preview pane; Esc or the back button returns home.

**Results and preview.** Results are grouped under muted section titles and use full-colour icons; the selected row gets a tonal surface. A 288px preview pane on the right follows the selection: an app's open windows as pictures (click one to go to exactly that window) with their count and workspaces, or its icon and description; a picture thumbnail; a file's kind, size and modification date; the calculator result; clipboard text and images. The foot of the pane says what the keys do as clickable rows with keycaps: Enter, Shift+Enter (new window for an app that has one, copy or paste for the clipboard, show in folder for a file) and Tab for more actions. Outputs narrower than about 620px drop the pane; then the selected row shows its primary action with ↵. The emoji grid keeps its own preview.

**Mouse.** Hover moves the selection only after the pointer itself moves, so rows sliding under a resting cursor never take it from the keyboard. Moving out of Spotlight does not close it. Clicking outside or using Escape still closes it. The row under the pointer shows Pin (apps) and ⋯; ⋯, a right-click or Tab open the result's actions as a small menu at the pointer (beside the selection from the keyboard), and a press anywhere else closes it. A file row drags out into any app as a `text/uri-list`: while the compositor holds the drag the overlay lets the pointer through, and Spotlight closes once the drag ends.

**Opening an app or window.** One running instance is focused by its current compositor identity after Spotlight has released its layer. Multiple matching windows open a keyboard/pointer chooser with the output and workspace on each row. A new app (or explicit Shift+Enter) is launched once, without a workspace command; application/compositor rules still determine its placement. Closing, reusing an address, losing the output or reopening Spotlight during the fade cancels the old handoff.

Surfaces use Pentad theme tokens and Geist, without outlines or accent fills. The workspace overview remains a separate feature.

| Shortcut | Action |
| --- | --- |
| ↑ / ↓, Ctrl+N / Ctrl+P | Select a result or action. From the first result below the home tiles, ↑ returns to the tile you left. |
| Enter, click result | Run the primary action |
| Alt+1…9 | Run a visible result by position |
| Shift+Enter | New window (app with a window), the other clipboard choice, show a file in its folder |
| Tab, Ctrl+K, right-click result, ⋯ | Open the actions menu |
| ← / → (home) | Walk the home tiles |
| Ctrl+Space | Open selected result details |
| Ctrl+Shift+P | Pin/unpin an application |
| Ctrl+C | Copy a supported result when no input or preview text is selected |
| Ctrl+Delete | Delete selected clipboard entry |
| Esc | Return from actions/details, then close Spotlight |

Pinned applications and how often and how recently each result was chosen are stored atomically in `$XDG_STATE_HOME/pentad/spotlight.json` (normally `~/.local/state/pentad/spotlight.json`): applications, commands, source items and opened files, at most 200, so a file's path is kept there once it was opened from Spotlight. Ranking uses frecency: the count of uses, faded with a two-week half-life, modestly boosts close matches of every kind. Home browsing puts pins and recent launches first. Windows, calculations, typed shell commands, search terms and clipboard contents are not written to this file.

Details open on demand in the same panel: application description/executable, calculator expression/result, emoji shortcode/Unicode, or clipboard text/image. Clipboard images are decoded lazily: the last eight stay in memory until Spotlight closes, so returning to one shows it at once, and once a picture loads the next image entry in the direction of travel is decoded ahead. Closing or changing the query invalidates stale previews and action completions. Result widgets remain stable during arrow navigation, with a 140ms moving selection marker. Panel expansion takes 180ms and page transitions 160ms; external entry/exit uses shared surface motion. GTK reduced motion disables transitions.

Clipboard requires `cliphist` and `wl-copy`, with a clipboard watcher configured in the session. Native clipboard calls are binary-safe, use argv directly and have an 800ms watchdog. History refreshes on each clipboard query. Provider failures do not prevent other searches.

## Commands

`>` switches to commands: every Settings page, the bar tools (screenshot, recording, text recognition, colour picker, Do not disturb, night light and the other toggles), Lock screen, Log out, Restart and Shut down, and the command sources of widgets. Text that matches no command can be run: **Run** starts it with `sh -c` in the background, **Run in terminal** opens it in the terminal. The terminal is `xdg-terminal-exec` when installed, then `$TERMINAL` when it is a known terminal, then the first of kitty, foot, Alacritty, Ghostty, WezTerm, Konsole, GNOME Terminal, Ptyxis, Console, Xfce Terminal, Tilix and xterm that is installed.

## Windows

Open windows match by title or application and switch on Enter (Hyprland `focuswindow`). The list is read when Spotlight opens, without the window it opened over. Settings > Spotlight > Open windows turns them off.

## Sources

Result sources add items from other programs. Built in: SSH hosts from `~/.ssh/config` and the files it includes (`ssh`, Enter connects in the terminal), folders recently opened in VS Code, VSCodium or Cursor (`code`), running tmux sessions (`tmux`, Enter attaches), Obsidian notes (`notes`) [text snippets](snippets.md) (`snip`, Enter copies the text and pastes it into the window you came from) and saved screenshots found by the text recognised in them (`shot`, Enter opens the picture; see [capture history](screenshots.md#capture-history)). Typing a keyword and a space lists that source alone; otherwise up to eight items of each source join ordinary searches, ranked below applications. A source declared with `query` can also search by itself, receiving the text typed after its keyword for lists too large to print at once. Tab lists an item's other actions, such as Copy command or Copy path. Each source is listed when Spotlight opens, at most once a minute or so, and shows nothing when its program or configuration is missing. Widgets add their own sources through the `spotlight` key of their manifest ([Spotlight sources](../../packages/widget-api/v1/README.md#spotlight-sources)). Every source can be turned off in Settings > Spotlight.

## Files

Ordinary queries of two or more characters also search files by name.

**Show in folder** asks the desktop's file manager to select the indexed item by its exact
URI using [FileManager1](https://www.freedesktop.org/specifications/file-manager-interface/).
If it cannot select the item, Spotlight shows **Open folder** instead. Click it or press
Shift+Enter again to open just the containing folder.

**Live index.** When `pentad-find` is installed (packages build it; `install.sh` builds it when Rust's `cargo` is present), it keeps the names of every file and folder under the home folder in memory, skipping hidden ones, `node_modules` and `__pycache__` folders and network mounts (NFS, SMB, sshfs and the like), and follows changes with inotify, so a file saved a moment ago is found at once.

- Every word must be found in the name or in a folder above it, and at least one in the name itself: `pentad readme` finds `README.md` inside `pentad`. Case is ignored. `/` separates words too, and a `/` at the end asks for folders only (`proj/`).
- Names equal to the query rank first, then names that start with it, names where it starts a word, and names that merely contain it. Shorter names, shallower paths and recently changed files rank higher.
- When fewer than ten names match exactly, loose matches are added: the letters in order with a few skipped (`rdme` finds `readme.md`), starting at the start of a word.
- Spotlight shows the files in the order the index ranked them.

Measured on one million files in 73,000 folders (4 cores, `native/pentad-find/bench`): the first walk takes one to three seconds, the index holds about 85 MB, a search takes 10 ms at the median and 26 ms at the 95th percentile, and a file, a burst of 20,000 new files or a renamed folder of 20,000 files shows up in results 10 to 20 ms later. A search that would take longer than 60 ms returns the best matches found so far.

The index is saved to `$XDG_CACHE_HOME/pentad/file-index` (a list of names; delete it any time) and loaded before the first answer, about 0.2 s for a million names, so searches after a restart are complete at once while the folders are checked again in the background. When the inotify watch limit (`fs.inotify.max_user_watches`) is reached, the folders that could not be watched are walked again every ten minutes instead. The index starts with Spotlight and stops after ten idle minutes. Settings > Spotlight > Live file index turns it off.

The helper speaks JSON lines on its standard input and output (protocol 2): `{"id":1,"request":{"operation":"files","query":"readme","limit":60}}` answers `{"id":1,"result":{"ok":true,"files":[{"path","name","folder","directory","size","modified","score"}],"total","partial","complete","live"}}`, and `status` reports `protocol`, `count`, `watched`, `complete`, `live` and `truncated`.

**Without it**, every word must appear in the name, and `fd` walks the XDG user directories (Desktop, Documents, Downloads, Music, Pictures, Videos, as named in `user-dirs.dirs`) up to six levels deep, honouring `.gitignore` and skipping hidden entries; without `fd`, `find` does the same walk. When `plocate` is installed, its index adds matches from the rest of the home directory. Hidden paths and anything outside the home directory are always dropped, and at most 60 files are returned. Both tools are optional: without them files are simply absent. On btrfs systems `updatedb` usually skips a separately mounted `/home` (`PRUNE_BIND_MOUNTS`), so the `fd` walk is the part that always works.

Files arrive after applications, calculator and web results, so a slow disk never delays them. Enter opens a file with `xdg-open`; the actions menu adds **Show in folder** and **Copy path** (also Ctrl+C). File names and paths are passed as argument arrays, never through a shell string. Nothing about file searches is persisted.

**Find a missing application.** When no app or window matched an ordinary package name, **Search Arch Packages** opens the official package search in your browser. Click the button or select the web result, press Tab and choose the named action. This optional action sends only the typed search to Arch Linux, only on activation; it never runs the package manager or adds to launch history. Enter still acts on the selected result. Turning off web search also hides this action.

**Collect files.** Use ↑ or ↓ and Ctrl+M, or click the plus beside a file. Each checkmark tracks the original path even if you refine the query. In the results list, Ctrl+S or **Add to Stash** sends the marked references together and keeps Spotlight open at the current result. The originals are not moved or copied. Ctrl+Shift+M clears the marks; closing Spotlight discards them. Select up to 100 files at once. If Stash cannot save, the selection stays for a retry. Inside Quick Look, Ctrl+S still applies only to the previewed file.

**Quick Look.** Use ↑ or ↓ to select a local file, then press Space. Space still types in the search field. Ctrl+Space or **Preview** also works from the field. In the preview, ↑ and ↓ move between files. Press Space, Escape or click outside to close it. **Show in folder** (Shift+Enter) opens the containing folder. **Add to Stash** (Ctrl+S) saves a reference to the original.

In Stash and Activity, focus a file row or a Stash photo tile and press Space. In Stash you can also select a file and use Space, or choose **Preview** from its context menu. ↑ and ↓ browse the available files, and ← and → also work in the Stash photo grid. Closing Quick Look returns focus to the row or tile it opened from. Enter opens a focused file as usual. These previews stay inside their existing window, including the sidebar and the detached Stash.

Quick Look shows images, the first PDF page, a video still or audio cover when available, and plain text or code. Use the wheel, Page Up, Page Down, Home or End to read text. The helper samples at most 64 KiB, so large text files work. Media plays only when you choose the play button. Closing the preview stops playback and releases the file.

The existing Stash renderer handles each preview in a separate process with a five-second load deadline and a memory limit. GdkPixbuf renders images, `pdftoppm` renders PDFs, `ffprobe` reads media metadata and `ffmpeg` extracts frames and covers. QtMultimedia handles playback from the validated file descriptor. Missing tools, unreadable files and unsupported formats degrade to the available metadata or an unavailable state. The helper skips network mounts, symbolic links, special files and images or PDFs of 64 MB or more.

## Emoji languages

The complete offline emoji dictionary contains 3,979 sequences in 28 languages. Search names, keywords, English shortcodes and associations: `:вогонь`, `:fire`, `:feuer`, `:flag_ua`, `:woman technologist`. Search ignores case and accents, accepts small typos in words of at least four characters, and requires every word to match. Exact names rank ahead of broad keywords. Up to 60 results are shown; translations of the same emoji appear once. Enter copies the full Unicode sequence.

By default languages come from the system's locale preferences and **all configured keyboard layouts**, including per-device Hyprland overrides. A keyboard configured with `us,de,fr` enables English, German and French simultaneously, regardless of its active layout. English is always retained for standard shortcodes. Labels use the system language if selected, otherwise the first selected language. XKB country identifiers are mapped to languages (for example `ua` to `uk` and `dk` to `da`); layout variants such as Dvorak do not add a language. For multilingual country layouts or languages you know but do not type, use an explicit override.

Optional settings live in `$XDG_CONFIG_HOME/pentad/spotlight.json`, normally `~/.config/pentad/spotlight.json`:

```json
{
  "emoji": {
    "languages": ["de", "en", "fr"]
  }
}
```

Set `languages` to `"auto"` to restore detection, or omit the file. Settings and keyboard metadata refresh on the next emoji query after the five-second cache expires, without restarting the shell. Missing Hyprland falls back to system locales and English. Invalid settings emit a warning and use automatic selection.

Supported languages: `bn`, `da`, `de`, `en`, `en-gb`, `es`, `es-mx`, `et`, `fi`, `fr`, `hi`, `hu`, `it`, `ja`, `ko`, `lt`, `ms`, `nb`, `nl`, `pl`, `pt`, `ru`, `sv`, `th`, `uk`, `vi`, `zh`, `zh-hant`. Regional locale codes fall back to their supported parent language; Traditional Chinese regions use `zh-hant`.

Dictionaries are compressed inside the shell bundle; only selected languages are decoded/indexed on first emoji search. This is word/keyword matching, not AI interpretation of arbitrary sentences. Sources and licenses: [emoji data](../third-party/emoji.md).


On Sway, MangoWC and Niri, the visible desktop may remain mapped while a compositor reconnects. That retained view cannot authorize a window action: the adapter requires a complete current-generation snapshot and checks the window instance again when its queued command is sent. To exercise interrupted subscriptions, recycled IDs and same-turn model updates without a live desktop, run `python3 tests/tooling/workspace_activation_qt.py` with PySide6 installed.
