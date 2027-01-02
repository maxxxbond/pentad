# Pentad settings window

A schema-driven settings window: a grouped sidebar, search, pages with sections and card rows, and a sheet for adding widgets. The window reads the existing configuration documents and writes changes only through `services.config.save`. The rules for less text and for controls are in [controls.md](controls.md).

## Purpose

- One entry point for the settings the shell actually controls: appearance, language, bar, control center, widgets, Spotlight, notifications, screenshots, session, models, shortcuts, system.
- Every page is described by data (the catalog); QML only displays it. Adding an item means changing the catalog, not QML.
- Visible text is the name, the value and any significant error. Explanations go into `PentadInfoButton` (`helpText`).
- The "Devices" group (Network, Bluetooth, Sound, Power) embeds the control center's live components and services through `panel` items, so both places share one behaviour. The "System" group adds Date & time, Default apps and About through `SettingsSystemPanel.qml` and `services.systemSettings` (`tools/pentad_system.py`: `timedatectl`, `xdg-mime`, `/proc` and `/etc/os-release`; reads run when a page opens, writes are refused in preview and safe mode). Input groups keyboard and pointer settings under Devices and dictation under Dictation.
- Image search reviews each selected area even when a default or a named engine is preselected. On confirmation, the selected PNG is copied to the clipboard and one page opens per chosen site. Rows marked **Auto-upload** submit that PNG automatically; **Open only** sites receive no image from Pentad (paste manually if desired). Closing the chooser does neither. Search refuses an annotated selection rather than sending original pixels underneath an edit.
- Appearance starts with the wallpaper, fit and transition, palette and theme. App theming sits with the theme. The desktop sample stays beside the settings on wide windows and above them on narrow ones. Dragging the color picker or transparency slider previews the change before release. The sample follows the selected display and previews the hovered wallpaper. The slider stays visible even when transparency is off. **Translucent windows** changes the background of Pentad windows and menus. Background transparency ranges from 0% to 80% and starts at 40%. Turning it off restores the original backgrounds and keeps the selected percentage. The bar and other applications have separate settings.
- The "Quick actions" tab of the "Bar" page has one show switch per tool, generated from `barTools` in `bar-tools.mjs`, plus the options of image search, OCR, the colour picker, the magnifier and translation. Overnight mode is one of the switches (off by default); its own options in `layout.barTools.overnight` (end time, OpenRGB profiles, start and end commands) have no controls yet and are edited in `layout.json`, see [session](session.md#overnight-mode).

## Finding a setting

- Network keeps status visible on Connections, Sharing and VPN & firewall. The last tab owns app routing. The Tailscale and Syncthing tray switch belongs to Bar → Layout.
- Sound keeps device selection and the app mixer together. Output effects and Voice show the active device. Profiles controls automatic switching.
- Under Shell, Ring menu and AI models sit alongside the bar, widgets and Spotlight. Desktop modes belongs to Personalization.
- Backup & restore separates the theme and layout checkpoint from a backup file. Session & performance retains its `system` id. About reads the installed build version from bundled metadata and previews the device information that Copy will put on the clipboard, excluding the hostname.
- Text snippets opens from Input or Spotlight. Focus sessions opens from Notifications or the organizer's Focus panel. Both pages support direct links and use `sidebarParent` to stay out of arrow-key traversal. In-page links use `settings.<id>` or `settings.<id>/<tab>`.
- Settings indexes English and translated labels, keywords, section and tab names. Exact labels and whole page names precede partial matches. A search hit selects the relevant tab, expands a folded row or tool, and reveals the field or the control that enables it. A match never changes a setting.
- Game hub results show the destination on hover and keyboard focus. Screenshots opens the existing editor settings dialog with its own Save action. If the editor is busy, the page still offers the entry point.

## Standard page widths

Measure the page after the sidebar or rail has taken its space. Keep at least 24 logical pixels on each side. Use the largest inner width that fits and split the remainder evenly between the sides. On odd widths the trailing side gets the extra pixel. Below a 448 px page, shrink the inner width to the remaining space.

| Page after navigation | Inner width | Ordinary columns | Controls beside a 400 px appearance preview |
| --- | ---: | ---: | ---: |
| 448–639 | 400 | 1 | Preview above |
| 640–863 | 592 | 1 | Preview above |
| 864–1055 | 816 | 2 | 400 |
| 1056–1279 | 1008 | 2 | 592 |
| 1280 and up | 1232 | 3 | 816 |

Use `settingsFrame` in `logic/settings-groups.mjs` for the title, tabs, sections and search. A full-row editor spans this frame. The widget editor reserves the live stand and its gap before picking a width and centers the pair. Vertical padding stays independent of the side margins. A resize only moves existing delegates.

## Compact layouts

- In Network → VPN & firewall → Firewall, the port and protocol share a line when they fit. The action pair moves together to the next line before the inputs split. Resizing preserves the port and protocol.
- The Models provider grid fits up to three cards. Each reserves a field width plus both card insets. Confirmation text wraps in full and the grid grows to keep the actions below it.
- The provider sheet keeps its title and actions visible. Only the form scrolls. Keyboard focus brings the active field into view and a failed save reveals the error. A label or inline error can increase the height of its row.

## File map

Logic (pure `.mjs`, tested with `node --test`), `quickshell/logic/`:

| File | Role |
| --- | --- |
| `settings-catalog.mjs` | The five groups, 26 sidebar entries and two nested pages. The legacy `bar-tools` id opens Quick actions over IPC. |
| `settings-schema.mjs` | `groups`, `controls`, `modelControls`, `fullBleedControls`, `framelessControls`, `validateCatalog`, `manifestFor` (a projection into `settingsFields` for `validateSettings`) |
| `models-settings.mjs` | The Models page: provider drafts and edits, role pickers (`roleChoices`, `roleAccepts`), the hero summary, installed models, the VRAM meter, grant rows, number formatting |
| `settings-bindings.mjs` | `readValue`, `writeValue`, `commitCheck`: read and write a path in a document without mutating the input |
| `settings-search.mjs` | `matches`, `search`: search that normalizes apostrophes and case |
| `settings-nav.mjs` | `flatPages`, `initialNav`, `selectPage`, `selectTab`, `moveSelection` |
| `settings-controller.mjs` | Pure state of the single pending request (`pendingId`, `pendingKey`, `error`) |
| `settings-list.mjs` | `moveItem`: reorders a list of options |
| `settings-shortcut.mjs` | Shortcuts: `fromQtEvent`, `normalizeShortcut`, `shortcutError`, `isShortcut`, `shortcutParts`; a modifier is required, except for `F<n>` and `Print` |
| `settings-color.mjs` | `normalizeColor`, `sameColor`, `defaultSwatches`; the `#RRGGBB` rule is the same as in `resolveTheme` (`isHexColor` in `theme.mjs`) |
| `settings-flow.mjs` | A finite-state wizard: `createFlow`, `setDraft`, `canContinue`, `next`, `back`, `progress`, `isLast` |

QML components, `quickshell/features/settings/` (registered in `qmldir`): `SettingsSidebar`, `SettingsNavItem`, `SettingsPage`, `SettingsSection`, `SettingsRow`, `SettingsField`, `SettingsOptionList`, `SettingsOptionCards`, `SettingsColorField`, `SettingsFontField`, `SettingsChipSet`, `SettingsShortcutField`, `SettingsWidgetCatalog`, `SettingsPlacementArt`, `SettingsPentadPicker`, `SettingsPentadGlyph`, `SettingsFramePreview`, `SettingsSearchResults`, `AddWidgetSheet`, `WidgetSettings`, and the Models page's `SettingsModelsHero`, `SettingsModelProviders`, `SettingsProviderSheet`, `SettingsModelRoles`, `SettingsModelPicker`, `SettingsInstalledModels`, `SettingsModelGrants`, `SettingsModelWorker`, with their parts `SettingsTintCard` (a raised card with a group hue and depth), `SettingsModelTag`, `SettingsVramMeter` and `SettingsSheetRow`. `ScreenshotSettings` is the body of the screenshot dialog (title, sections, action bar), hosted by `shell/ScreenshotSettingsWindow.qml`.

The look follows these rules:

- Borderless: no outlines around surfaces and controls. Divider lines between rows and cells are allowed: a section is one `surfaceRaised` card (`Metrics.radiusCard` = 14) with no outline, its rows (`SettingsRow`) sit on it and draw a thin `Theme.tokens.outline` line above themselves, between the two lines of the grid; a row outside a section draws its own card. Fields on a card take the next tonal level (`fill: surfaceOverlay`).
- A focus ring only from the keyboard: standard controls through `visualFocus`; custom focusable elements (chips, swatches, cards, segments, cells) are built on `Control`, so they have `visualFocus` too; moving focus with the arrows calls `forceActiveFocus(Qt.TabFocusReason)` so the ring stays. A mouse click draws no ring.
- An error is an outline in the palette's status red with transparency (`Qt.alpha(Theme.tokens.error, 0.7)`) and a light tint, plus the message text; on a row inside a section the outline is concentric (card radius − 4).
- One shape per kind of thing. What is pressed, dragged or picked is a true capsule with semicircular ends: `PentadButton`, chips (`SettingsChipSet`), dropdowns, steppers, segmented switches and page tabs (`PentadSegmented`, `PentadSmoothTabs`, with a concentric thumb) and the active navigation item (`SettingsNavItem`); a square icon button is a circle. A surface draws a capsule with `ContinuousSurface { capsule: true }`, not `extent: height / 2`: at control height a continuous corner of half the height reads as a rounded rectangle next to a real capsule. What holds content is a rounded rectangle: a card is `Metrics.radiusCard` = 14, a row inside a list on a card is `radiusMedium` = 8, the window and sheets are `Metrics.radiusPopover` = 16, and keycaps stay 6 px. The inner radius is the outer one minus the inset.
- A field on a settings row (text, number box, stepper, hex colour, the sidebar search) takes the shape `Metrics.settingsFieldCapsule` names: a capsule like the controls beside it. Set it to `false` for the shell-wide 6 px field rectangle; nothing else changes. Outside Settings `PentadTextField` stays a 6 px rectangle.
- A row is the name on the left and the control on the right (the "name above the field" layout was rejected). The sidebar has no footer; the mode (dark, light, automatic) lives in the header corner of the Wallpaper & appearance page and in the quick settings tile.
- The grid. Page sections share as many columns as fit inside the standard page width at `Metrics.settingsColumnMin` per card. Galleries and editors with their own grids span the row. Spacing comes from one scale, `Metrics.space1`–`space6` (4, 8, 12, 16, 24, 32), and a card has two vertical lines, `Metrics.settingsRowInset` (24) inside each edge. A label starts on the leading line and a control ends on the trailing line, whatever the control is; separators run from line to line; section captions, the page's reset action and search hits start on the leading line. The gutter outside the leading line belongs to the changed marker.
- Rows. A single-line row is `Metrics.settingsRowMinHeight` (44) tall and every control on a row is `Metrics.controlSmall` (28) tall. A control keeps its own width and hangs from the trailing line: a switch, a segmented switch (`segmentMinimumWidth` lowered so short labels stay compact), a dropdown as wide as its longest choice (`fitContent`), a value. A field, and a slider together with its number box, is `Metrics.settingsFieldWidth` (240) wide. A unit after the number box is caption-sized and sits on the number's baseline. When the label and the control do not fit side by side, the control drops under the label and starts on the leading line; a control up to 96 px wide never drops, its label elides instead. Wide editors (cards, lists, chips) always sit under the label and take the whole width; a toolbar above an editor that has no card of its own (the wallpaper gallery) keeps the two lines and the control height. A row has no icon: the help mark follows the label directly, and `SettingsRow.controlWidth` names the width of content that has no implicit width of its own.
- The accent marks indicators only (the changed marker, the icon of the active navigation item, active sections in the placement thumbnail, the selection check) and does not fill containers.
- Selection is tonal elevation: the active navigation item lifts by `Metrics.stateSelected` (a layer of the foreground over the sidebar), its label reaches full strength at medium weight and only its icon takes the accent. Hover and press lay `Metrics.stateHover` and `Metrics.statePressed` over whatever is there, the same in the sidebar and in the search results; the fill fades over `Motion.short`.
- Captions (sidebar groups, sections, search result groups) are sentence case, 12 px, medium and muted, never uppercase. The text of a section caption starts on the leading line of the grid, where the row labels below it start. Row labels are regular weight; the changed marker is a 6 px dot centred in the leading gutter, level with the label, with the same air towards the card edge and towards the label.
- Motion is quiet: the page content fades in on a page or tab change and when the search closes; a hairline closes the page header off only while content is scrolled under it. Reduced motion turns all of it off.

The controller is `quickshell/services/SettingsController.qml`, available as `services.settings`. Properties: `open`, `pageId`, `tabId`, `query`, `pendingId`, `pendingKey`, `error`, `flow`, `widgetId` (the widget instance whose page replaces the catalog page) and `status` (`""`, `saving`, `saved`, `undo`, for the page header). Functions: `openPage(pageId?)`, `close()`, `setQuery(text)`, `commit(item, value)`, `runAction(name)`, `openWidget(instanceId)`, `closeWidget()`, `resetPage(pageId | page)` (one entry at a time, no undo) and `undo()` (reverts the last change; available for 5 s after "Saved").

The page heading reserves the same space for every save state, even when idle. It shows a save in progress only while a request is pending, keeps **Saved** beside the Undo action, and shows **Not saved** for a rejected change without replacing the field's own error.

Pure state helpers: `logic/settings-state.mjs` (`modifiedItems`, `enabledWidgetCount`). The `.mjs` logic imported by QML must not use `structuredClone`, object spread `{ ...x }` or module-level `flatMap`: the QML engine does not support them (`tests/quickshell/qml-engine-compat.test.mjs`). The scenarios `settings-primitives`, `settings-field` and `settings-window` run through `scripts/test-quickshell-headless.mjs`.

Settings opens as a resizable floating window. On Hyprland it starts centered at 90% of the focused screen’s logical width and height. A runtime window rule (`services/WindowMode.qml`, `settingsRuleCommand` in `logic/window-mode.mjs`) matches Pentad's app id and the window's translated title, so Hyprland maps Settings floating instead of tiling it first: the other windows on the workspace do not move when it opens or closes. The rule is sent again after every config reload. Settings → Windows → **Settings window** set to Tiled sends no rule and skips the placement, so Hyprland's layout takes Settings like any other window; switching from Floating to Tiled reloads the Hyprland config to drop the rule. Placement runs once per opening and leaves subsequent moves and resizes alone. Other compositors control placement. The window is `quickshell/shell/SettingsWindow.qml`, wired into `quickshell/shell.qml` through `Loader { active: services.settings.open }`, like `ScreenshotSettingsWindow`.

The first call to `services.settings.openLayoutEdit()`, or to `layoutSession()` (the `pentad layout` command), creates `services.settings.layoutEditSession`. Settings keeps the preview document, the write queue and the Undo history in that session when the window closes. Reopening shows the queued layout until it is confirmed. Drag state belongs to the window. Failed writes discard the optimistic document. A conflict reloads the stored layout.

IPC: the `settings` command in `quickshell/shell/IpcBridge.qml` with the payload `{ page? }`. `page` must be a string, otherwise the reply is `{ ok: false, reason: 'invalid-payload' }`. The reply is `{ ok }`; an unknown `page` does not open the window.

## Catalog contract

```
Page   = { id, group: 'personalization'|'devices'|'shell'|'behavior'|'system', icon, label, keywords: string[], sidebarParent?: string, tabs?: Tab[], sections: Section[] }
Tab    = { id, label }
Section= { id, tab?: string, collapsible?: boolean, untitled?: boolean, label, help?, items: Item[] }
Item   = { key: string,            // unique within the page; also the manifest field key
           kind: 'text'|'integer'|'number'|'boolean'|'select'|'color',   // data type, as in plugin-manifest.mjs
           control: 'toggle'|'segmented'|'dropdown'|'slider'|'stepper'|'text'|'font'|'color'|'options'|'cards'|'shortcut'|'list'|'chips'|'catalog'|'panel'|'button'|'link'|'value'
                  |'modelsHero'|'modelProviders'|'modelRoles'|'installedModels'|'modelGrants'|'modelWorker',
           document: 'theme'|'layout'|'interface'|'spotlight'|'notifications'|'session'|'wallpaper'|'models',
           path: string,           // a dotted path inside the document
           label, help?, keywords?: string[],   // English; no icon: a row starts with its label
           options?: {value, label}[], min?, max?, step?, default?,
           unit?: string,          // slider/stepper only: the unit next to the numeric field
           prefix?: string,        // text only: a prefix before the field
           art?: string,           // cards: the preview key (also allowed in options[i].art)
           action?: string,        // for control 'button' | 'link', run by SettingsController
           visibleWhen?: { key: string, equals: unknown } }
```

The newer controls:

- `untitled` on a section hides its caption (the label stays for search and accessibility); the Models page's overview and provider cards use it.
- The Models page's editors (`modelControls` in `settings-schema.mjs`): `modelsHero`, `modelProviders`, `modelRoles`, `installedModels`, `modelGrants` and `modelWorker`. Each requires `document: 'models'`, takes the whole row with no label (`fullBleedControls`) and edits the document through `services.modelSettings` instead of `commit`; the first four bring their own cards (`framelessControls`), the last two sit on the section's card. They are skipped by `manifestFor`. The provider sheet is a flow of the window, like the widget sheet: `services.settings.flow = 'model-provider'` with `services.modelSettings.sheet = { providerId, presetId, keyFirst }`.

- Options of a `segmented` control may carry `icon` (a path under `assets/icons`) and `iconOnly: true`: the icon stands for the label, which names it on hover and for assistive tech. A row of icons always has `help` that says what each icon means.
- `corner: true` on a `segmented` item shows it in the page header's corner instead of on its card, so it stays in reach while the page scrolls; Wallpaper & appearance puts the theme there. Its `visibleWhen` partners stay on their cards.
- `combined` and `combinedValue` make one choice stand for two settings: picking `combinedValue` turns the boolean `combined` on and keeps `path` as it was, any other value turns it off and writes `path`. Font & motion's Panel motion is `motionStyle` with `reducedMotion` as its "Reduce motion" choice.
- `demo: 'transition'` on a dropdown puts `SettingsTransitionDemo` beside it, which plays the chosen wallpaper change with the desktop's shaders; `presetsFrom: 'saved-accents'` on a `color` control shows the Pentad sage and `theme.savedAccents` as its presets; `lookDemo` is a screen that plays the font and the panel motion (`SettingsLookDemo`).
- The `desktop` hero (`SettingsDesktopHero`) shows every screen in its proportions with its wallpaper and the interface colours. A press on a screen sets `services.settings.wallpaperTarget`, which the gallery chooses for; the image under the pointer in the gallery (`wallpaperHover`) is previewed on the screens it would change. Hold the eye (pointer or Space) to preview just the wallpaper on the selected screen, or on every screen for the shared target. Only the existing wallpaper surface rises above apps, icons and panels; it takes no input. Release or Escape restores the original stacking without moving or minimising anything. Losing focus, closing Settings or a display hotplug cancels the hold. The old `wallpaper` page id opens Wallpaper & appearance (`pageAliases`).
- `cards`: selection cards with a preview (`kind: 'select'`, `options` required; `art` sets the preview and `SettingsOptionCards.artDelegate` draws it); the arrows move the selection, with radio semantics.
- `color`: presets and a `#RRGGBB` field (`kind: 'color'`); commit on Enter/blur, Esc restores the value, and the error appears under the field.
- `shortcut`: keycaps and a record button (`kind: 'text'`); a modifier is required, except for `F<n>` and `Print`; Esc cancels; `default` must be a valid shortcut.
- `list`: a reorderable list with a per-item switch (`kind: 'select'`; drag or Alt+Up/Down); it is not projected in `manifestFor` (the value is an array), and items cannot be removed.
- `language`: the interface language (`kind: 'select'`, `optionsFrom: 'interface-languages'`): the button shows the language's own name, or "Auto · <language>" with the language Auto resolves to; the popup lists Auto, English and every catalog by its own name with its English name as a hint (model in `logic/language-picker.mjs`), marks catalogs from the user's folder, and shows a filter once the list is long.
- `font`: a choice of installed families (`kind: 'text'`): the button shows the current family in its own face, and the popup has a filter and a list of `Qt.fontFamilies()`, each row in its own font.
- `chips`: multi-select with chips (`kind: 'select'`, `choices: {value, label}[]` required, `sentinel` and `sentinelLabel` set the "Auto" chip); the value is a sentinel string or a non-empty array of codes in selection order (`logic/settings-chips.mjs`: `toggleChoice`, `isSentinel`, `selectedChoices`); used for `spotlight.emoji.languages`.
- `panel`: a live device panel (`panel: 'wifi'|'bluetooth'|'bluetooth-devices'|'bluetooth-nearby'|'sound'|'mixer'|'power'|'brightness'|'datetime'|'default-apps'|'about'|'idle'|'network-overview'|'network-known-wifi'|'network-wired'|'network-tethering'|'network-hotspot'|'network-vpn'`, list in `panels` of `settings-schema.mjs`), drawn by `SettingsDevicePanel.qml` (system panels by `SettingsSystemPanel.qml`, `network-*` panels by `SettingsNetworkPanel.qml`). It has no `document`/`path`, is full-bleed with no caption, and is skipped by `manifestFor` and the default checks. Wi-Fi, sound and the mixer reuse `NetworkControls`, `AudioControls` and `ApplicationMixer`; power and brightness are rows on one card (`logic/settings-devices.mjs`). Panels are destroyed with the page, so the Wi-Fi scan and the mixer probes stop when it is left; brightness borrows the bar windows' adapters and never releases them. Bluetooth goes through `services.quickSettings` (`pairBluetoothDevice`, `forgetBluetoothDevice`, `setBluetoothDiscovering`); the nearby card scans only while it exists and only stops a scan it started. Pairing has no agent yet, so devices that ask for a PIN fail with a message. A panel's power switch (Wi-Fi, Bluetooth) and the nearby card's search state go on the section heading: `SettingsPage` hands each field the section's `accessorySlot` as `headerSlot`, the panel declares the control itself with `parent: headerSlot`, so its state stays in the panel, and without a slot the switch falls back to a row of its own. With Wi-Fi switched off the Wi-Fi card keeps only its heading.

The Network page's `network-*` panels read and change NetworkManager through `services.networkSettings` (`services/NetworkSettings.qml`), which runs `tools/pentad_network.py` (JSON on stdin, `nmcli`/`mmcli` with argument arrays). Each panel acquires the service while it exists; while held, `nmcli monitor` triggers a re-read and a 15 s timer catches link speed and signal, so nothing runs with the page closed. Panels: status (the link that carries the internet, connectivity, active VPNs, addresses on demand), saved Wi-Fi with joining a hidden network, Ethernet devices, internet from a phone (USB tethering detected by the `rndis_host`/`cdc_ether`/`cdc_ncm`/`cdc_eem`/`ipheth` driver, Bluetooth PAN for paired phones, mobile broadband through ModemManager with an APN form), a Wi-Fi hotspot, and VPN (WireGuard and, with the plugin, OpenVPN profiles imported from a file chosen through the portal or dropped on the card; links NetworkManager only observes, such as Tailscale, are listed read-only). A row opens `SettingsNetworkDetails.qml` in place: live addresses, auto-connect, the saved Wi-Fi password on request, metered, IPv4/IPv6 method and manual addresses, DNS (automatic, Cloudflare, Google, Quad9, AdGuard or custom), MAC address mode, and removing saved profiles. For Ethernet and VPN profiles, Remove connection opens an untimed confirmation with Cancel focused; choose Remove to apply it or Escape to back out. Other profile types retain the existing hold-to-forget action. Pure grouping, labels and form validation live in `logic/network-settings.mjs`. Secrets never reach a command line: the helper writes them to `nmcli connection edit` on stdin. Safe mode reads only; preview runs nothing.

The control centre's Wi-Fi page and Settings selector share `features/system/NetworkControls.qml`.
Selecting the connected row opens read-only details in the control centre or expands a short
summary in Settings. Disconnect is a separate action. A missing password opens the existing
credential editor. A timeout, interrupted link or other failed connection instead offers Retry and
Rescan, with a way to enter a new password if needed. WPA2-Personal keys are checked in the editor
before a request goes to NetworkManager; other protocols keep the backend's own validation.

The VPN page (`PrivateNetworkPage.qml`) and the Network details page (`NetworkDetailsPage.qml`) read `services.privateNetworks` (`services/PrivateNetworks.qml`), which runs `tools/pentad_vpn.py`: `status` reads Tailscale (`tailscale status --json`: this computer's address, exit node, devices with direct or relayed paths), Mullvad, NetBird and Cloudflare WARP, each only if its CLI is installed; `action` turns one on or off and sets the Tailscale exit node (a non-root user needs `sudo tailscale set --operator=$USER` once, and the page says so); `check` runs the connection check (link rate, a ping to the router, a name lookup of NetworkManager's connectivity host, NetworkManager's connectivity check, Tailscale paths). Nothing contacts an outside service to learn the public address. NetworkManager VPN and WireGuard profiles on that page use `services.quickSettings`. The service polls every 5 s only while a page holds it. Pure text and parsing live in `logic/network-instrument.mjs`.
- `catalog`: cards of installed widgets (`kind: 'select'`, the value is the array of `layout.widgets` placements): a section thumbnail, the name from the manifest, the module id, an `enabled` switch, a gear (`openWidget`), delete, drag or Alt+arrows for order, and the last card triggers the `widgets.add` action. The row has no card and no caption (`bare`); it is not projected in `manifestFor`.
- `slider` has a numeric field (clamped to `min`/`max`/`step`) and `unit`; `text` has an optional `prefix`.
- Row: `SettingsField` binds `modified` (the value differs from `default`) and `resetRequested()` (commits `default`) only if `SettingsRow` declares them.
- The catalog does not yet contain `cards`/`shortcut`/`list` entries: there are no matching keys in `parseDocument`; the shortcut rows of the "Shortcuts" page remain a read-only view.

Validation reuses `validateSettings` from `plugin-manifest.mjs`: `manifestFor(page)` projects the data items onto `settingsFields` (the English `label`). Type checks are not duplicated.

Copy rules (checked by `tests/quickshell/settings-copy.test.mjs`):

- every label (groups, pages, tabs, sections, items, options) is non-empty English;
- no name is longer than 32 characters, in English or in any catalog's translation.

The window shows labels, help and keywords through `services.text`, so they are translated by the catalogs in `quickshell/catalogs/`; a missing translation shows the English text. A catalog can add search words for a page or row under `keywords` (see [translations](translations.md)).

## The `models` document

`models` is a configuration document like `theme` or `wallpaper`: `$XDG_CONFIG_HOME/pentad/models.json`, defaults in `defaults/models.json`, validated by `parseModels` (`logic/models.mjs`) through `parseDocument`, and read through `services.config.documents.models`. It holds the model providers, the model chosen for each role, per-widget grants, the local-only switch and the worker settings; see [models](models.md) for the format and for what the Models page shows. `services/Services.qml` feeds `worker.idleExitSeconds` and `worker.cacheMiB` to the worker and the whole document to `services.capabilities`. Keys that look like secrets are refused in this document; providers reference keys in the keyring or name an environment variable.

The Models page (`id: 'models'`, group Behavior) is backed by `services/ModelSettings.qml` (`services.modelSettings`), a host-internal service that is withheld from every widget. A page editor calls `acquire()` while it is visible and `release()` when hidden or destroyed; while it is held, a 5 s timer reads the loaded models, the VRAM and the worker's counters, and the model lists and key statuses are read when the page opens and when a provider changes. Its network, keyring and worker requests go through host-internal methods of `services/Capabilities.qml` (`hostListModels`, `hostLoadedModels`, `hostVram`, `hostSecretStatus`, `hostStoreSecret`, `hostClearSecret`, `hostWarmRole`, `hostWorkerStats`, `hostClearCache`), which `CapabilityFacade` never forwards. Its edits use the rules in `logic/models-settings.mjs` and `config.save('models', …)` with one reload and retry on `conflict`, and refuse to write while `documentStates.models` is not `ready`. The local-only switch is an ordinary `toggle`; `SettingsController.commit` applies the same readiness check and retry to the documents in its `guardedDocuments` (`models`). The `settings-models` fixture covers the page against a fake worker and config store.

## How to add a page or an item

1. Make sure the key exists in `parseDocument` in `logic/config.mjs` and in `defaults/*.json`. Keys are not invented.
2. An item on an existing page: add an `Item` object to the `items` of the right section in `settings-catalog.mjs` (there is a `toggle(...)` helper for a switch). Set an English `label` (and `help` if it needs one); for `select`/`segmented`/`dropdown`, `options`; for `slider`, `min < max` and `step > 0`; `default` must match `defaults/*.json`.
3. A new page: add a `Page` with a unique `id`, a `group` from the five groups, an `icon` (a path relative to `quickshell/assets/icons/`, and the file must exist) and English `keywords`. A new group needs changes to `groups` (`settings-schema.mjs`) and `groupCaptions`.
4. A hidden item: `visibleWhen: { key, equals }` with a key from the same page.
5. An action (`button`/`link`): set `action` and add a branch to `SettingsController.runAction`.
6. Run `node --test tests/quickshell/settings-*.test.mjs`. The schema, search and copy tests will check the catalog; no QML change is needed.

## Option keys and their consumers

Every key below is validated in `parseDocument` (`logic/config.mjs`), and older documents without it get the default, which keeps the previous behaviour. `tests/quickshell/settings-catalog.test.mjs` checks that each catalog `default` matches `defaults` in `config.mjs`.

| Key | Values (default) | Read by |
| --- | --- | --- |
| `layout.clockFormat` | `24h`, `12h` (`24h`) | `widgets/clock/Controller.qml` through `timePattern` in `logic/clock.mjs` |
| `layout.clockDate` | `day-month`, `month-day`, `hidden` (`day-month`) | the same controller through `datePattern`; `hidden` leaves a one-line clock |
| `layout.showBatteryPercent` | boolean (`false`) | `features/bar/StatusCluster.qml`, next to the battery icon |
| `layout.showDeviceBattery` | boolean (`true`) | `features/bar/StatusCluster.qml`, gamepad and headset charge from `services.deviceBatteries` |
| `layout.workspaceCount` | 1–8 (`5`) | empty numbered workspaces offered by `workspaceChoicesForOutput` (`logic/workspaces.mjs`) in the bar switcher and the workspaces widget |
| `interface.firstDayOfWeek` | `auto`, `monday`, `sunday`, `saturday` (`auto`) | `services/Organizer.qml` through `weekStart` (`logic/organizer.mjs`); `auto` takes the locale's day |
| `interface.levelOverlay` | boolean (`true`) | `features/system/LevelOverlay.qml`; the brief volume, brightness and keyboard-layout OSD; errors still show when it is off |
| `interface.notificationTimeout` | 2–30 seconds (`7`) | `popupPolicy` in `logic/notifications.mjs`; an app's own timeout and critical urgency still win |
| `interface.notificationPopups` | 1–5 (`3`) | the same policy; older popups move to the center |
| `interface.notificationStyle` | `toast`, `bold`, `line`, `source` (`toast`) | the same policy, read as `services.notifications.cardStyle` by `features/notifications/NotificationCard.qml`; popups and the center share the look |
| `interface.notificationStack` | `deck`, `list` (`deck`) | the same policy, read as `services.notifications.stackStyle` by `features/notifications/NotificationCenter.qml`: a folded stack counts itself on the icon (deck) or lists its next two notifications (list) |
| `interface.stashWindow` | `overlay`, `window` (`overlay`) | `services/StashController.qml` (`services.stash.mode`): a centered overlay or a normal tiling window; changed with `setMode` |
| `interface.sendFiles` | `auto`, `kdeconnect`, `localsend`, `ask` (`auto`) | `features/center/CenterPanel.qml`: where files dropped on the send card go (`logic/center-panel.mjs` `sendTarget`); auto sends to a paired phone in reach, else opens LocalSend |
| `interface.superKeyLogo` | `pentad`, `tux`, `text` (`pentad`) | `services.cheatsheet.superKeyLogo`, bound in `services/Services.qml`, for the Super key in the [keybind cheatsheet](cheatsheet.md) and the [submap hint](submap-hint.md): the Pentad logo, the Tux penguin, or the word "Super". Set on the Shortcuts page, "Key appearance". The property only ever holds one of the three values; a document without the key gives `pentad` |
| `spotlight.calculator`, `spotlight.webSearch` | boolean (`true`) | `createDefaultProviders` in `logic/spotlight-providers.mjs` |
| `spotlight.webEngine` | an id from `webSearchEngines` (`duckduckgo`) | the same factory; the query leaves the machine only when the user picks the web row |
| `spotlight.clipboardEnter` | `paste`, `copy` (`paste`) | `activate` in `services/Spotlight.qml`: `paste` copies the entry, closes and sends the paste keys to the window Spotlight opened over; `copy` keeps the older copy-only Enter |
| `spotlight.pasteShortcut` | `auto`, `ctrl-v`, `ctrl-shift-v`, `shift-insert` (`auto`) | `pasteKeys` in `logic/spotlight-providers.mjs`; `auto` uses Ctrl+Shift+V for known terminal classes |
| `wallpaper.transition` | `fade`, `wipe`, `disc`, `pixelate`, `iris`, `random`, `none` (`fade`) | `shell/WallpaperWindow.qml` through `pickTransition` in `logic/wallpaper.mjs`: `fade` cross-fades the two image layers; `wipe`, `disc`, `pixelate` and `iris` draw a shader from `assets/shaders/` over them only while the change runs; `random` picks one of those five for each change. Reduced motion makes every change instant |
| `theme.palette` | `own`, `wallpaper` (`own`; an older `pentad` reads as `own`) | `resolveTheme` in `logic/theme.mjs`: `own` grows the palette from the user's colour, except the Pentad sage, which keeps the built-in palette; `wallpaper` grows it from a colour of the current image, which `services/Wallpaper.qml` keeps the accent on. The older `wallpaper.accentFromWallpaper` switch is moved here once by `migrateAccentSource` |
| `theme.savedAccents` | up to 8 `#RRGGBB` (`[]`) | the user's colours on Wallpaper & appearance, after the Pentad sage; a colour picked in the colour field joins them (`rememberAccent`) |
| `wallpaper.tint` | `none`, `theme`, `dots` (`none`) | `services/Wallpaper.qml` (`tinting`): the desktop and its monitor previews share a native Qt tint, only while `theme.palette` is `own`; raster Qt uses a cached still (ImageMagick or Pillow). Dot matrix uses the same fixed tonal map and a separately cached static poster on all renderers (ImageMagick); videos/GIFs use a still. |
| `wallpaper.rotate` | `off`, `15m`, `30m`, `1h`, `3h`, `1d` (`off`) | `services/Wallpaper.qml` through `rotateSeconds` in `logic/wallpaper.mjs`: a timer calls `step('random')` on the interval, reusing the chosen transition. It is idle in preview and safe mode and while the folder has fewer than two images |

## Voice typing

Input → Voice typing distinguishes the chat microphone from system-wide dictation. The
`interface.voiceTypingProvider` selection (`auto`, `handy`, `voxtype`, `off`) is saved with the
other interface preferences. Auto chooses an available provider; an explicit choice never silently
falls back to the other app if it is removed or busy. Off hides the chat microphone only; provider
services and their own shortcuts are not disabled or changed.

The system helper checks CLI flags and, for Voxtype, idle status with a running user process or
service. These are availability hints, not proof that the provider has loaded a working model or
that a particular microphone can capture. Where readable, provider configuration supplies the
explicit dictation shortcut; compositor-managed shortcuts are identified as such, not guessed.
The Configure action opens Handy or Voxtype's interactive configuration. Start daemon explicitly
starts an existing user `voxtype.service` without enabling it at login. On Arch and CachyOS, each
provider independently checks the exact package name and upstream metadata in the locally
configured pacman repositories. When found, Install uses the existing Pentad native
package installer with the system authorization prompt; no terminal or AUR helper is required.
Otherwise, where an AUR helper and terminal are available, Install in terminal presents the fixed
package and full Arch update for explicit confirmation. A terminal launch alone is not success:
Pentad waits for the transaction receipt, verifies that the provider executable is present, and
refreshes provider status. The known AUR names are `handy-bin` and `voxtype-bin`; Pentad does not
bootstrap a helper, add package repositories, or silently install an unrelated same-name package.
Unsupported providers show a disabled Install action with the reason and the official
[Handy instructions](https://github.com/cjpais/Handy#quick-start) or
[Voxtype installation guide](https://github.com/peteonrails/voxtype/blob/dev/docs/INSTALL.md).
Pentad does not run setup on page opening, choose
models, download anything by itself, grant input-device access, or take ownership of other apps'
global shortcuts. Voice settings respect the provider's own audio processing and storage preferences.

Click the chat microphone once to record and again to finish. With Voxtype, Pentad requests output
to a private temporary file, inserts only a completed draft, and removes its file. The Try dictation
card uses the same Voxtype session for a temporary, unsent preview; Handy instead uses its own
paste settings and requires that the chat field stay focused. An installed Handy with supported
CLI flags may still need model configuration. Closing chat/settings during recording abandons the
Pentad draft and ends the session; review the transcript before explicitly sending it. System-wide
voice typing is provided by the configured external app rather than a new Pentad global hotkey.

## Screen and sleep timers

The Power page embeds `SettingsIdlePanel`, backed by `SystemSettings.idle` and
`tools/pentad_idle.py` through the existing system helper. The two selectors edit independent
hypridle inactivity timers: display power-off and suspend. Neither changes the lock timer.
Display power-off includes a resume command so keyboard or pointer activity can wake the displays.
New display listeners use Hyprland's Lua DPMS dispatcher; existing legacy DPMS commands are retained.

The helper reads `$XDG_CONFIG_HOME/hypr/hypridle.conf` (falling back to `~/.config`). It supports
ordinary multiline `general` and `listener` blocks, variables, direct DPMS and suspend commands,
and the conventional `$suspend_cmd` variable. Other listeners, commands, conditions, comments,
file permissions and custom timeout values are preserved. “Never” comments out the selected
listener with `# pentad-idle-disabled: `; choosing a time restores its original commands and options.
Changing a variable-based timeout replaces only that listener's value, leaving shared variables alone.

Writes use a bounded lock, a content revision and atomic replacement; a conflicting edit is rejected
and the UI refreshes the confirmed values. Includes (`source`), duplicate matching listeners,
unsupported syntax, symlinks, invalid UTF-8 and oversized files are read-only. Missing config or
hypridle shows an unavailable state with Refresh; Pentad does not create an autostart or enable a
service. Users with a custom `hypridle --config` path or custom timer scripts should edit those
manually. All helper tests use temporary files and fake programs.

Saved changes take effect after the user restarts hypridle or signs in again. The panel reports
this requirement after a successful change. It does not restart services, invoke the stored commands,
or change the user's running session. Preview launches no helper and safe mode allows reads only.

Regression coverage lives in `tests/tools/test_pentad_idle.py`, `test_pentad_system.py`,
`tests/quickshell/settings-system.test.mjs` and the isolated `settings-window` fixture. The fixture
checks both languages, confirmed values while saving, conflicts, Never, missing dependencies,
recovery, keyboard and pointer popup dismissal. Its gallery flags select the theme and reduced motion.

## How saving works

- A single pending request. `commit(item, value)` first calls `canCommit`; if `pendingId` is not empty, it returns `''` and changes nothing, and the pending request is not lost.
- `commitCheck(documents, item, value)` builds a copy of the document through `writeValue` and runs it through `parseDocument`. An invalid value (`layout.barHeight = 50`, `theme.accent = 'red'`) is rejected with a `message`, and the write does not start; the controller sets `error`.
- Writes go only through `services.config.save(name, document)`. `services.config.documents` is not mutated. `reduceCommit` takes the request id that `save` returned; an empty id means the request was not sent.
- `commandFinished(requestId, result)` clears the pending state (`reduceFinished`). Success clears the error; a failure or a `conflict` (the file was changed elsewhere) keeps the error text, and the row returns to the confirmed value. Foreign `requestId`s are ignored.
- Checkpoints (`config.checkpoint`) are taken for the `layout` and `theme` documents; the identifiers are kept in the controller's memory, and `config.restore` needs at least one checkpoint.
- Settings → System → Move to a new computer (`features/settings/SettingsMovePanel.qml`, `services/Backup.qml`, `logic/backup.mjs`, `tools/pentad_backup.py`) saves one `pentad-backup-<date>.tar.gz` in the home folder: the setting documents (not `displays`, which belongs to one set of monitors, nor the state documents), the wallpapers the wallpaper settings name, and the explicitly installed pacman packages and Flatpak apps. No secret goes in: the keyring is never read, `secret://` references and values under password, token, secret or API key names are emptied, and user names are cut out of links. Restoring reads the file without unpacking it, says what it holds, keeps the replaced settings in `$XDG_STATE_HOME/pentad/backups/before-restore-<date>.tar.gz`, copies the wallpapers (never over a different file), and saves each document through `config.save` after `parseDocument`, which migrates documents from older versions; one that does not parse is skipped and named. Installing the listed apps is a separate button that opens a terminal. Widgets installed from a link are not in the file yet; install them again from Settings → Widgets.

## Adding a widget

`AddWidgetSheet` (the `widgets.add` action sets `flow = 'add-widget'`, and `SettingsWindow` loads the sheet): one sheet with a card for every installed widget (`registryFromCatalog` from `logic/settings-widget-flow.mjs`), with the name, a short purpose when known, and a thumbnail and label for the supported sections. The info button gives the module id. Choosing a new card or explicitly selecting Add another on an already placed widget builds a placement through `buildPlacement` (the first supported slot of the first section, default parameters), commits `layout.widgets` and, after `commandFinished`, opens the new widget's page (`openWidget`), which has the "General" and "Placement" tabs. The gear on an already placed widget opens its existing settings (or the Widgets page for multiple instances) without saving anything. Esc or a tap outside the sheet closes it. There is no step-by-step wizard.

## Step state machine (`settings-flow.mjs`)

The pure module is kept for future multi-step editors; no QML uses it at the moment. Every function returns a new object and does not mutate its input.

| Function | Action |
| --- | --- |
| `createFlow(steps, draft)` | `{ steps, draft, index: 0, errors: [] }`; `step = { id, icon, label, isNew?, validate(draft): string[] }` |
| `setDraft(flow, patch)` | merges `patch` into the draft and clears `errors` |
| `canContinue(flow)` | `true` if there are steps and the current step's `validate` returns an empty array |
| `next(flow)` | with errors, stays on the step and returns `errors`; otherwise moves on; on the last step the state does not change |
| `back(flow)` | one step back, not below 0 |
| `progress(flow)` | `{ index, total, ratio }` (the index starts at 1; an empty flow gives zeros) |
| `isLast(flow)` | `true` on the last step |

The controller marks the active flow in `flow` (`'add-widget'` after the `widgets.add` action); the module has no separate `finish` function.

## Verification

The table records the original window implementation. Screen and sleep timer coverage was added
later; its interactions passed in dark/100% and light/200% with reduced motion. The light run still
reproduces the existing `font-second-click-closes` failure, also present with the unchanged views.

| Check | Status | Command or reason |
| --- | --- | --- |
| Logic and catalog: schema, bindings, search, navigation, controller, list, wizard, copy | passed (10 files, 89 tests) | `node --test tests/quickshell/settings-*.test.mjs tests/quickshell/config.test.mjs tests/quickshell/plugin-manifest.test.mjs` (110 tests in total, 110 passed, 0 failed when this was written; `settings-widget-flow.test.mjs` was added by parallel work) |
| Catalog copy (Uk/En pairs, length, allow-list) | passed (7 tests) | `node --test tests/quickshell/settings-copy.test.mjs` |
| Config and plugin-manifest regression | passed (21 tests in `config.test.mjs` and `plugin-manifest.test.mjs` together) | the same command as in the first row |
| All QML files in `features/settings/`, `SettingsController.qml`, `SettingsWindow.qml`, `IpcBridge.qml` | unverified | no graphical run: Quickshell was not launched |
| `tests/settings-*.qml` | unverified | a run needs Quickshell |
| Visual match to the three reference images (A, B, C) | unverified | needs an isolated headless harness and a human review |
| Keyboard, focus, a narrow window (<720) and 200% scale | unverified | the same |
| IPC `settings` on a live shell | unverified | live IPC is off limits to automated checks |

## Known gaps

- Restore works only after a checkpoint in the same session: checkpoint identifiers live in the controller's memory. `config.restore` errors are not shown to the user.
- The shortcut rows of the "Shortcuts" page are a read-only view; their values come from the catalog, not from the real bindings, so they may drift apart. The page's one setting is the Super key symbol (`interface.superKeyLogo`).
- The `session` keys come from `defaults/session.json` (`showMediaOnLock`, `showWeatherOnLock`, `preferredPlayerId`), because `parseDocument` has no branch for `session`: session values do not go through meaningful validation in `commitCheck`.
- The control-center list (`controlCenterItems`) shows element ids; widgets take their name from the manifest and fall back to the id only without a manifest.
- `settings-flow.mjs` has no `finish` and is not used by QML since the wizard was replaced by the sheet.
- The original verification table does not cover all graphical behavior; see the timer coverage above.
