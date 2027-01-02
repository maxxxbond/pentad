# Architecture map and design contract

Read the part you need before searching. It saves a search through about 810 files. File counts were last checked on 2026-11-04, line numbers on 2026-10-23. Facts marked *uncertain* were not confirmed by running anything; check them before you rely on them.

## Repository layout

| Path | What lives there |
| --- | --- |
| `quickshell/` | The shell's runtime source. The build copies it into `dist/quickshell`. |
| `packages/widget-api/v1/` | The public widget contract: `manifest.schema.json` (JSON Schema draft 7), `contracts.d.ts` (view props and services), `README.md` (the reference: manifest, view properties, services, settings, translations, `tool` metadata, Spotlight sources, capabilities) and `examples/greeting/` (a complete external widget with a catalog, kept valid by `tests/quickshell/widget-catalog.test.mjs`). The author's guide is `docs/development/create-a-widget.md`. |
| `tools/` | Python helpers that take JSON on stdin and return JSON on stdout: config store (`pentad-files.py` / `pentad_files.py`), the sidebar file tool (`pentad_file_tool.py` entry plus `pentad_tool_core`, `_pdf`, `_image`, `_media`, `_archive`), screenshots (`pentad_screenshot.py` plus `pentad_screenshot_regions.py`), wallpaper recolouring, lyrics cache, portal file picker, the Stash's content and previews (`pentad_shelf_content.py`, `pentad_shelf_preview.py`) and its clipboard bridge (`pentad_stash_clipboard.py`: paste, copy, delete of owned images), spotlight, system facts and settings for the settings window (`pentad_system.py`), the input method that expands text snippets (`pentad_snippets.py`; see [snippets](../development/snippets.md)), and the resident worker (`pentad_worker.py` with `pentad_worker_llm.py`, `pentad_worker_system.py`, `pentad_worker_cache.py` and `pentad_secrets.py`; see [worker](../development/worker.md)). The build copies the whole directory to `dist/quickshell/helpers/`. |
| `scripts/` | `pentad` (POSIX sh CLI) and the `*-quickshell.mjs` runners (see [testing](#test-layers)). `test-quickshell.mjs` copies a hard-coded list of helpers per fixture scenario. |
| `tests/` | `quickshell/*.test.mjs` (logic), `tooling/` (scripts and native runs), `files/` and `tools/` (Python `unittest`), `fixtures/`. |
| `packaging/` | `install.sh` (user, system and `DESTDIR` installs, `--uninstall`), `arch/PKGBUILD`, and the dependency list in `README.md`. `scripts/package-release.mjs` builds the release tarball. |
| `docs/development/` | Public developer documentation. `quickshell.md` (runtime, build, fixtures), `controls.md` (component contract), `popups.md` (interaction standard), `settings.md`, `widgets.md`, `models.md` and `worker.md` (model providers, capabilities, the resident worker), plus feature pages. |
| `docs/third-party/`, `LICENSES/` | Notices and license texts for icons, emoji data and other third-party material. |
| `.github/` | Issue and PR templates, plus CI and release workflows in `.github/workflows/`. |
| `.claude/` | Agent tooling: the `guard-desktop.mjs` hook (registered in `settings.json`) and the `verify-change` and `new-widget` skills. Local worktrees under `.claude/worktrees/` are gitignored; never search them. |

Local-only (gitignored) material: `CLAUDE.local.md` (personal agent notes), `ROADMAP.md`, `docs/superpowers/` (dated specs and plans, including the binding design specs), `docs/migration/`, `docs/reviews/`, `docs/references/`, `docs/previews/`, `dist/`, `artifacts/` (local Quickshell runtime, reports, screenshots).

## Inside `quickshell/`

- **`shell.qml`** is a `ShellRoot` that creates one `Services` object and hands it to the hosts (`WallpaperHost`, `OutputHost`, `IpcBridge`, `NavigationHost`, `SpotlightHost`, `ScreenshotHost`). It reads `PENTAD_SAFE_MODE` and `PENTAD_PREVIEW`. Settings, screenshot settings, magnifier and shortcut windows sit behind `Loader`s.
- **`lock.qml`** is the second entry point: the lock screen, started as its own `qs` process by `pentad lock`. It does not create `Services`; it uses `features/lock/` and `logic/lock-screen.mjs`. Its security rules are in [session](../development/session.md#security-rules).
- **`services/`** holds about 90 adapters to the system (Hyprland, audio, network, media, config, plugins, screenshot, settings, wallpaper, file tools, file picker…), many with a paired `*Request.qml` worker. **Services are not singletons**: `Services.qml` is a container passed down as a `services` property, and every adapter honours `preview` and `safeMode`. `services.text(source, args)` and `services.plural(...)` translate English text through `services.i18n`.
- **Model services** (see [models](../development/models.md) and [worker](../development/worker.md)): `services/Worker.qml` supervises the resident `tools/pentad_worker.py` (`services.worker`, protocol client in `logic/worker-protocol.mjs`); `services/Capabilities.qml` is `services.capabilities`, the widget API's shared capabilities (policy and routing in `logic/capabilities.mjs`); `services/FileTools.qml` sends `file.run` to the worker and falls back to `tools/pentad_file_tool.py`; the `models` config document is validated by `logic/models.mjs` (defaults in `defaults/models.json`) and edited on the settings window's Models page through `services/ModelSettings.qml` (`services.modelSettings`, withheld from widgets; rules in `logic/models-settings.mjs`). The worker's model ops are `tools/pentad_worker_llm.py`, keyring access is `tools/pentad_secrets.py`, the result cache is `tools/pentad_worker_cache.py`. Fixture: `worker`; benchmark: `scripts/bench-worker.py`.
- **`logic/`** holds Qt-free `.mjs` modules imported into QML as `import '../logic/x.mjs' as X`. Pure logic tests live in `tests/quickshell/`. `qml-engine-compat.test.mjs` forbids JavaScript the QML engine does not support. Never import Qt types here.
- **`components/`** is the shared UI kit: `Pentad*` controls (Button, Toggle, Slider, ComboBox, Menu, Popup, Text, Icon, ToolTip, Marquee, Control…), `PentadMorph`, `PentadLoadingIndicator`, `AttachedPopover`, `AttachedSideSurface`, `ContinuousSurface`, `MenuGrid`, `MenuPointerIntent`, `SurfaceRegion`. The contract is `docs/development/controls.md`.
- **Quick Look** shares `components/QuickLookContent.qml` between Spotlight's sheet and the in-window `components/QuickLookPopup.qml` for Stash and Activity. `logic/quick-look.mjs` handles local-file candidates and navigation. `services/SpotlightFilePreview.qml` owns the bounded `tools/pentad_shelf_preview.py` request and holds the validated descriptor while the preview is open. See [Spotlight](../development/spotlight.md#files).
- **`theme/`** holds the only singletons: `Theme`, `Metrics`, `Motion` (plus `components/GeometryDiagnostics`).
- **`features/`** holds the views by area: `bar`, `cheatsheet` (the keybind cheatsheet; its overlay is `shell/CheatsheetHost.qml`, its state `services.cheatsheet`, its data `services.keybinds`; `CheatsheetView` delegates to `CheatsheetGroupCard`, the "Key shortcuts" strip `CheatsheetShortcuts` and the keyboard map `CheatsheetKeyboard` (the cards and the map draw keys with the shared `PentadKeycap`); its models are `logic/keybinds.mjs` (also the card's size per output and the Super key's logo), `cheatsheets.mjs`, `keyboard-map.mjs` and the group hues `keybind-hues.mjs`; the Super logos are in `assets/icons/keys/`), `keyhint` (the submap hint strip, `SubmapHintView`; its window is `shell/SubmapHintHost.qml`, its state `services.submap`, its model `logic/keybind-hints.mjs`; see [submap hint](../development/submap-hint.md)), `media`, `notifications`, `overview`, `screenshot`, `settings`, `shelf` (the Stash, shown to users as "Сховок / Stash"; the folder and ids keep the old name: `StashView`, the window frames in `shell/`, `StashQuick` for the activity tab, `StashRow`, `StashPhotoStrip`, `StashComposer`; its state lives in `services.stash`, its data in `services.shelf`), `sidebar` (the left panel: tool catalog, Activity feed and assistant chats; see [assistant](../development/assistant.md)), `system`, `windowswitcher`, `center` (the island's panel, see [center panel](../development/center-panel.md)), `gamecapture` (game hub, clip editor and game toasts, see [game mode](../development/game-mode.md)), `layout` (Edit layout), `lock`, `polkit` (the administrator prompt), `ring` (see [ring](../development/ring.md)) and `welcome` (see [welcome](../development/welcome.md)). Large views delegate parts to sibling files: `QuickSettingsGrid` to `QuickSettingsEditChip`/`EditBar`/`EditTray`/`ContextMenu`; `AudioControls` to `AudioLevelSlider` (one row for output and input), `AudioAppearanceMenu`, `AudioDeviceSection`; `SettingsField` to `SettingsSliderEditor`, `SettingsWidgetCatalogEditor`, `SettingsListEditor`, plus the wallpaper gallery and accent swatches.
- **`shell/`** holds the top-level windows and hosts: `BarWindow`, `OutputHost`, `WallpaperHost`/`WallpaperWindow`, `PopupManager`, `IpcBridge`, `SettingsWindow`, `DragIngress`, `SurfaceHost` and others.
- **`widgets/`** holds the built-in widgets, each a directory with `manifest.json` and `View.qml` (some also have `Controller.qml`). The build validates every manifest and writes `builtin-registry.json`; no other registration exists. External widgets load from `$XDG_CONFIG_HOME/pentad/plugins/<id>/`.
- **`plugins/`** is the widget-hosting runtime: `PluginHost`, `PentadWidget`, `PlacementController`, `SettingsForm`, `WidgetSurface`. `PluginHost` and `PlacementController` hand each view and controller a `WidgetServices` facade, not the container: built-in widgets get every member of `services/Services.qml` except `worker` and `modelSettings`, external widgets only the documented widget API services (`externalServices` in `logic/widget-services.mjs`, the same names as `WidgetServices` in `packages/widget-api/v1/contracts.d.ts`), and both get `capabilities` as a `CapabilityFacade` fixed to the instance. A member added to `Services.qml` must be added to the lists in `logic/widget-services.mjs`; `tests/quickshell/widget-services.test.mjs` fails otherwise.
- **`defaults/`** holds the default config documents (`interface`, `layout`, `session`, `spotlight`, `theme` JSON) and optional compositor snippets that nothing activates automatically.
- **`tests/`** holds about 80 QML fixture scenarios. A fixture builds a real `Services { preview: true; safeMode: true }` with inline fakes and prints `PENTAD_TEST {json}`.
- Every folder has a `qmldir` and is imported as `qs.<folder>` (`qs.theme`, `qs.components`, `qs.features.bar`); some files use relative imports instead.

User data: config documents in `$XDG_CONFIG_HOME/pentad/*.json`, state (notifications, shelf (the Stash), activity, organizer) in `$XDG_STATE_HOME/pentad`, written through `tools/pentad-files.py` with revision checks. Treat both as user data that must survive upgrades.

## Where a change goes

| Change | Files |
| --- | --- |
| New built-in widget | `quickshell/widgets/<name>/`, `quickshell/logic/<name>.mjs`, `tests/quickshell/<name>.test.mjs`. Use the `new-widget` skill. |
| Widget setting | the manifest's `defaults` and `settingsFields`; secret-like keys default to `""` or a `secret://` reference |
| Settings window page or control | `quickshell/logic/settings-catalog.mjs`, `settings-schema.mjs`, views in `quickshell/features/settings/`; see `docs/development/settings.md` |
| Default placement of a widget | `defaults.layout.widgets` in `quickshell/logic/config.mjs`, plus `config.test.mjs` expectations |
| Shared control behaviour | `quickshell/components/`, then `docs/development/controls.md` |
| Personal desktop modes | `logic/modes.mjs`, `services/Modes.qml` (`services.modes`, withheld from widgets), `features/settings/SettingsModes.qml` / `SettingsModeEditor.qml`, `features/system/ModeChoices.qml`; config `modes`, state `mode-state`; see [modes](../development/modes.md) |
| System integration | an adapter in `quickshell/services/`, pure parsing in `logic/`, a fake in the fixture |
| Extension catalog | `logic/catalog.mjs`, page-owned `services/Catalog.qml`, `features/settings/SettingsCatalog.qml`, `tools/pentad_catalog.py`, `packages/catalog/v1/` and `packages/theme/v1/`; see [catalog](../development/catalog.md) |
| Wallpaper and its palette | `services/Wallpaper.qml`, `shell/WallpaperHost.qml`/`WallpaperWindow.qml`, `logic/wallpaper.mjs`, `logic/wallpaper-palette.mjs`, `features/settings/SettingsWallpaperGallery.qml`, `tools/pentad_recolor_wallpaper.py`, transition shaders `assets/shaders/wallpaper-*.frag` (rebuild with `scripts/build-shaders.mjs`); fixture `wallpaper` |
| New Python helper module | `tools/pentad_<name>.py`; the entry appends its own directory to `sys.path` (see [before splitting](#before-splitting-a-file)); add it to the helper lists in `scripts/test-quickshell.mjs` |
| Model provider, role or capability | `logic/models.mjs` (document), `logic/capabilities.mjs` (input, routing, consent), `tools/pentad_worker_llm.py` (provider wire formats), the capability list in `packages/widget-api/v1/` and `docs/development/models.md`, in one change |
| Assistant action, change journal or the Activity feed | `logic/assistant-tools.mjs` (the action registry and tiers), `services/Assistant.qml`, `logic/change-journal.mjs`/`services/ChangeJournal.qml`, `logic/activity-feed.mjs`/`features/sidebar/ActivityFeed.qml`; see [assistant](../development/assistant.md) |
| New worker op | a handler and `register_ops` in a `tools/pentad_*.py` module listed in `EXTENSIONS` of `pentad_worker.py`, the name in Pentad Core `src/worker-v1.mjs` and the refreshed pinned copy under `logic/core/`, a test in `tests/tools/`; see [worker](../development/worker.md#adding-an-op) |
| Widget API | `packages/widget-api/v1/` (schema, `contracts.d.ts`, README, `examples/greeting/`), `logic/plugin-manifest.mjs`, `tests/fixtures/migration/manifests.json`, `docs/development/create-a-widget.md`, compatibility notes, in one change |

## Text and translations

- What runs: English text in the code. `services.text("Open {name}", { name })` and `services.plural(count, one, other)` in QML (some views wrap them as `tr`), English `label`/`help` in manifests and the settings catalog. Logic modules take `services.i18n` or a text function and fall back to English.
- Translations: `quickshell/catalogs/<code>.json`, listed in `catalogs/index.json`, keyed by the English text. A user's own `$XDG_CONFIG_HOME/pentad/catalogs/<code>.json` adds a language or is layered over the shipped catalog (`mergeCatalogs`, `mergeLanguages` in `logic/i18n.mjs`, read by `services/I18n.qml`). An external widget's `catalogs/<code>.json` translates that widget alone (`logic/widget-catalog.mjs`: `services/Plugins.qml` reads it and keeps the translated manifest in the entry, `plugins/WidgetServices.qml` asks it first in `text` and `plural`). The language is `interface.language` (`auto` follows `Qt.locale()`); a language without a catalog, or a message the catalog lacks, shows English. The command-line helpers read the same catalogs through `tools/pentad_i18n.py`.
- `tests/quickshell/i18n.test.mjs` checks every catalog (listed in the index, placeholders, plural forms); `settings-copy.test.mjs` checks Settings label lengths in English and every catalog. Tests use a bracketed pseudo-language, not a real one.
- No language other than English belongs in code or tests. Details: [translations](../development/translations.md).

## Design contract (summary)

The binding rules come from the maintainer's design specs, which are not published; when a local copy exists (`docs/superpowers/specs/`), its sections marked "Binding user correction" win over this summary. Everyone else follows this summary and the public rules in `docs/development/controls.md`, `popups.md`, `settings.md` and `widgets.md`.

- **The stance: give the user's time back, not spend it. Calm at rest, dense on demand.** A surface stays quiet and out of the way until the user reaches for it, then puts every action a keystroke or a drag away. At rest this means restraint (no instructional text, no accent floods, no notifications clamouring, no hover-dismiss timers); once engaged it means density and speed (every verb within reach, instant feedback, no dead ends). When "calm" and "fast" conflict on a surface, resolve it this way rather than splitting the difference. The visual rules below serve this stance.
- **Borderless.** No perimeter outlines around surfaces or controls. Thin separators between rows or cells are fine. Error states get an outline in a softened palette red, plus a message.
- **Shapes.** Buttons, chips, segmented controls and the active navigation item are capsules; square icon buttons are circles; text fields and keycaps are rectangles with 6–8 px radii. One exception: a field on a settings row takes the capsule of the controls beside it (`Metrics.settingsFieldCapsule`, [settings](../development/settings.md)).
- **Colour** comes from `Theme.tokens`: twelve base roles per palette, with the inks (`textStrong`, `textFaint`) and the fill layers (`layerHover`, `layerWell`, …) derived from them. Never write a colour out or pick a strength of the foreground by hand ([design tokens](../development/design-tokens.md)).
- **Radii** come from `Metrics`, never literals: `radiusCard` 14, `radiusPopover` 16, `radiusSmall` 6, `radiusMedium` 8, `radiusTag` 4, `radiusPill` for capsules. Corners are concentric, drawn from one centre: nested outer = inner + inset (worked from the inside out, equal insets at the corner), and a concave join beside a neighbour = the neighbour's radius + the gap ([concentric corners](../development/design-tokens.md#concentric-corners)).
- **Spacing and type.** Base-4 spacing, compact by default (about 4 px between related rows, 24 px between sections). Text roles are 12/14/16/20 only (`textCaption`, `textBody`, `textSection`, `textTitle`). Geist is the UI typeface.
- **Stacked lines** of one small component (time over date, title over subtitle) sit solid: a fixed line box no taller than the pixel size, no `spacing`, separated by weight or colour rather than air. The 1.2 leading is for wrapped text only. Abbreviated dates carry no dots.
- **Accent** never floods a container, card or button background, with two exceptions: the single primary button of a surface (`PentadButton { variant: "primary" }`) and the single hero card at the top of a Settings page (`SettingsHero`), which shows the page's main state at a glance, including while moving through Settings with the keyboard. One of each per surface at most. It marks foreground, micro-indicators and slider tracks. Selected state = tonal elevation + 80 % foreground + an optional check.
- **Focus ring** only for keyboard focus (`visualFocus`; custom focusables call `forceActiveFocus(Qt.TabFocusReason)` on keyboard moves). Pointer selection never draws a ring.
- **Less visible text.** No instructional subtitles at rest; explanations go behind `PentadInfoButton` or a tooltip.
- **Popups.** A click inside keeps a popup open, an outside press closes it immediately, there are no hover-dismiss timers, Escape closes the newest child first ([popups](../development/popups.md)).
- **Settings rows** are at least `Metrics.settingsRowMinHeight` (44), label on the left, control on the right: the label starts and the control ends `Metrics.settingsRowInset` (24) inside the card, and every control on a row is `Metrics.controlSmall` tall; lists prefer cards or chips over plain text.
- **Drag and drop** is a headline feature: keep inputs and outputs draggable both ways, prefer direct drop targets over dialogs, and use the desktop portal for file picking ([drag-and-drop](../development/drag-and-drop.md)).

Before calling a UI change done, grep the diff for `border.width`, `Theme.tokens.outline`, literal colours, `Qt.alpha(Theme.tokens.text`, literal radii and literal font sizes.

## Test layers

| Layer | Command | Starts `qs`? |
| --- | --- | --- |
| Logic and static contracts | `timeout 120 node --test tests/quickshell/*.test.mjs` | No. The `*-qt` tests compile a small QJSEngine harness with `c++` and skip without the toolchain. |
| Tooling with fakes | `tests/tooling/{dev-quickshell,verify-quickshell,shelf-content,hardware-readonly,qml-recursion}.test.mjs` | No |
| `tests/tooling/quickshell.test.mjs` | part of `pnpm test` | Its build test uses a scratch output, but one test starts the fixture runner with the caller's environment: run it only in CI or an isolated session |
| Packaging, doctor, release | `python3 -m unittest discover -s tests/tooling -p 'test_*.py'`, `node --test tests/tooling/package-release.test.mjs` | No; installs into temporary prefixes with a stub `qs` |
| Python helpers | `timeout 120 python3 -m unittest discover -s tests/files -q` (also `tests/tools/test_*.py`) | No |
| Scratch build | `timeout 60 node scripts/build-quickshell.mjs --output "$SCRATCH/qs-build"` | No; validates every manifest |
| QML fixtures | `scripts/test-quickshell-headless.mjs --scenario <name> --report <path> [--appearance dark\|light] [--scale 1\|1.25\|1.5\|2] [--reduced-motion]` | Yes, in a private KWin, D-Bus and HOME. Not in quiet mode |
| Native and integration | `tests/tooling/*-native.mjs`, `scripts/verify-quickshell.mjs` | Yes; `verify-quickshell` also builds into `dist/`. Ask the user |

`ui-contract.test.mjs` compares against `ui-contract-baseline.json`, and `corner-contract.test.mjs` against `corner-baseline.json`. They fail only when a file gains a violation; fixing one needs no baseline edit. Do not regenerate a baseline to make a test pass.

## Runtime dependencies

Required: Hyprland, Quickshell 0.3.2 or newer with the Qt 5 Compatibility and Qt SVG modules, and Python 3. Everything else is optional and listed by feature in `packaging/README.md`. The `FEATURES` table in `tools/pentad_doctor.py` is the source of truth, and `pentad doctor` checks it on the user's machine. Any new call must degrade gracefully when the program is missing ([for everyone](for-everyone.md#portability)). Node.js is needed only to build from source; Node 24 and pnpm are development tooling.

## Large files

Read these by range (`grep -n` first, then `offset`/`limit`):

| File | Lines | Status |
| --- | --- | --- |
| `features/layout/LayoutEditView.qml` | 1589 | Not split yet |
| `features/sidebar/ToolCatalog.qml` | 1386 | Not split yet: catalog, Activity feed page, chats and the model picker share one state |
| `shell/SpotlightHost.qml` | 1296 | Not split yet |
| `quickshell/tests/control-center.qml` | 1154 | Fixture; the harness loads scenarios by file name, so it is not split |
| `features/bar/LiveIsland.qml` | 752 | Activity sources and service actions live in `IslandActivityState`. `IslandKaraokeWindow` and `IslandDropWindow` own their layer surfaces. |
| `services/InstantReplay.qml` | 1094 | Not split yet |
| `services/Desktop.qml` | 1079 | Not split: `tailscale-launch.test.mjs` runs its `command()` and `openTailscale()` from the source text, and the native fixtures read its internals |
| `features/gamecapture/ClipEditor.qml` | 997 | Not split yet |
| `features/screenshot/ScreenshotEditor.qml` | 939 | Not split yet |
| `quickshell/tests/control-templates.qml` | 929 | Fixture, as above |
| `services/Audio.qml` | 846 | Volume maths moved to `logic/audio.mjs`; the state machine stays, because probes, operations and identities are shared both ways |
| `services/Hyprland.qml` | 816 | Preview builders moved to `logic/hyprland-preview.mjs`; the command methods stay together, and `hyprland-overview-demand.test.mjs` runs its methods and `onRawEvent` from the text |
| `tools/pentad_screenshot.py` | 746 | Region detection moved out; everything the tests patch stays in the entry |
| `services/Screenshot.qml` | 737 | Not analysed yet |
| `features/system/QuickSettingsGrid.qml` | 693 | Split 2026-10-22; the tile delegate stays because a test reads its handler |
| `components/PentadControl.qml` | 622 | Not split: one tightly shared state, and tests read `activatePrimary` and the tooltip delays from its text |
| `components/MenuPointerIntent.qml` | 547 | Not split: its test extracts every method and the `closeTimer`/`cursorSocket` blocks from the text |

When a task makes one of these larger, consider splitting out a focused component, and mention it instead of doing it unasked.

## Before splitting a file

Moving code between files breaks things that a build and `qmllint` do not show. Check these first; each one cost a failed attempt on 2026-10-22.

- **Tests read source text.** About 20 tests in `tests/quickshell/` read QML or Python source and extract functions or blocks by regular expression (for example `tailscale-launch`, `menu-pointer-intent`, `screenshot-capture`, `control-center-icons`, `file-tools`, `ui-contract`, `corner-contract`). Before moving code, `grep -rn '<FileName>' tests/` and read what the test extracts. Code it extracts stays where it is, with the same indentation and first-match order.
- **Baselines are keyed by path.** `ui-contract-baseline.json` counts violations per file and `corner-baseline.json` counts radius literals per file and value, so moving a violating line into a new file fails them. Fix the violation instead, for example `ToolTip.delay: 700` → `Metrics.tooltipDelay`.
- **Never bind a property to its own name.** In `NewEditor { field: field }` the right-hand `field` resolves to the new object's own property, not to the parent's id, so the value stays `undefined`. Give the property a different name (`owner: field`). `qmllint` and the logic tests do not catch this; the `settings-window` fixture did.
- **Keep the parent's API.** Fixtures read ids, aliases and objectNames on the original root (`compactOutputSlider`, `menuGrid`, `control-center-*` names). Forward them with `property alias x: child.x` and keep objectNames unchanged.
- **Register new files** in the folder's `qmldir`, and never let a file instantiate its own type (`qml-recursion.test.mjs` scans for it).
- **Python helpers under `-I`.** The file tool runs as `python3 -I`, which leaves the script directory off `sys.path`. An entry that imports siblings appends (never prepends) its own directory, so the standard library still wins over anything in the helpers directory. Names that tests patch with `patch.object(module, …)` must stay in the module the tests load.
- **Verify like before.** Run the relevant headless fixtures on the unchanged commit first, then after the change, and compare check counts and runtime `TypeError`/`ReferenceError` lines in the logs. A worktree needs the main checkout's `artifacts` linked in for that, and the link must be removed before committing.

## Known stale documentation

- The `verify-change` skill's SAFE label for broad Python suites needs an isolation
  qualification: `tests/tooling/test_spotlight_sources.py` redirects `HOME`, `CONFIG`
  and `DATA` but leaves `pentad_sources.PLAY_TIME` at its import-time state path.
  Until that fixture is fixed, run broad Python suites with temporary outer
  HOME/XDG directories and no inherited display, compositor or D-Bus addresses.
  A fixture's own path patches alone do not guarantee isolation.
