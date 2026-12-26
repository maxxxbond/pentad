# Widgets: visual rules

A widget is described by `quickshell/widgets/<name>/manifest.json` (schema and validation live in `quickshell/logic/plugin-manifest.mjs`, `apiVersion: 1`) and draws its QML `entry` file. `allowedSlots` decides where it can be placed: on the bar (`navigation`, `telemetry`, `center`, `tools`, `system`), inside the right menu (`sidebar-right`), in the left menu's tool catalog (`sidebar-left`, for a manifest with a `tool` block) or on the panel that opens from the island (`island-panel`, sized in cells by `cardSizes`; see [the API README](../../packages/widget-api/v1/README.md#island-panel)). A widget in a panel slot is rendered inside the panel's surface, so it has to look like the rest of that surface: the same icons, sizes, radii and animations. What follows is what that means for an author.

## Create an external widget

The step-by-step guide is [Create a widget](create-a-widget.md), and a complete widget to copy is [`examples/greeting`](../../packages/widget-api/v1/examples/greeting/). This section is the short form.

An external widget does not need a Pentad source change or a build step. Create a directory named `example.greeting` under `$XDG_CONFIG_HOME/pentad/plugins/` (or `~/.config/pentad/plugins/` when unset), containing these two files. Install only QML you trust: external widgets run with your user's privileges, not in a sandbox. Safe mode excludes external widgets.

`manifest.json`:

```json
{
  "id": "example.greeting",
  "name": "Greeting",
  "version": "1.0.0",
  "apiVersion": 1,
  "entry": "View.qml",
  "allowedSlots": ["sidebar-right", "system"],
  "pentads": ["right", "right-menu"],
  "defaults": { "message": "" },
  "settingsFields": [
    {
      "key": "message",
      "kind": "text",
      "label": "Message"
    }
  ]
}
```

`View.qml`:

```qml
import QtQuick
import qs.components

Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    required property var controller

    implicitWidth: label.implicitWidth
    implicitHeight: label.implicitHeight

    PentadText {
        id: label
        anchors.centerIn: parent
        text: root.settings.message || root.services.text("Hello!")
        textFormat: Text.PlainText
        role: "body"
    }
}
```

Pentad finds the new folder while it runs; changed QML loads after a restart. Add the widget in Settings → Widgets. Discovery makes a widget available; it does not enable a placement automatically. Each placement has a unique `instanceId` and its own settings. For a manually edited layout, add an entry like this to the existing `widgets` array, preserving the other entries:

```json
{ "instanceId": "greeting-1", "moduleId": "example.greeting", "slot": "sidebar-right", "enabled": true, "settings": {} }
```

The host supplies all five properties and merges settings before loading the view. An external widget's `services` holds only the documented members (`apiVersion`, `preview`, `safeMode`, `text`, `audio`, `media`, `toolWorkspace`, `capabilities`); everything else is host-internal and `undefined` for it. This is an API boundary, not a sandbox: see [Isolation (TODO)](../../packages/widget-api/v1/README.md#isolation-todo). A controller is optional: `controller` is `null` when absent or not yet loaded. Use `qs.components` and `qs.theme` imports for shared UI; do not use relative paths into the Pentad source tree from an external widget. The [API reference](../../packages/widget-api/v1/README.md) covers tool inputs, services and validation, and the [external fixture](../../quickshell/tests/fixtures/external-widget/) demonstrates shared media access.

## Install a widget from a link

Settings → Widgets → From a link installs an external widget from a public git repository: paste the repository link (or a folder link on GitHub, GitLab or Codeberg, such as `https://github.com/someone/widgets/tree/main/clock`), choose Look up, check the widget it lists and choose Install. Then add it from the catalog like any other widget.

- `tools/pentad_widgets.py` makes a shallow clone into `~/.cache/pentad/widget-clones/` (https only, no submodules, no hooks, no password prompt, links checked out as plain files) and lists every `manifest.json` at the root or one or two folders down. The page checks each with the registry's own manifest validation before anything is copied; a built-in id is refused.
- Install copies the widget's folder to `$XDG_CONFIG_HOME/pentad/plugins/<id>/` through a temporary folder and a rename, with `.pentad-source.json` recording the link, the folder and the commit. Files over 5 MB, trees over 20 MB and symbolic links are refused.
- Update fetches the newest commit of the same link and replaces the folder when it changed; the new QML loads after the shell restarts. Remove deletes only widgets installed this way. A widget folder you made by hand is never replaced or removed.
- External widgets run with your user's rights and no sandbox, so the page says to install only from people you trust. Safe mode neither loads nor installs them.
- A repository may also hold a shared layout, `pentad-layout.json` (see below), at the root or one or two folders down. Look up lists it beside the widgets; its Apply button waits until every widget it names is installed and says which ones, with their links, are still missing.

## Share a layout

A shared layout is the file `pentad-layout.json`: the widgets of each section in order, the sizes and frames chosen for them, optionally their settings, and where to install the widgets that do not ship with Pentad.

```json
{
  "format": "pentad-layout", "version": 1, "name": "Desk",
  "zones": {
    "left": [{ "moduleId": "pentad.telemetry" }],
    "right": [{ "moduleId": "someone.rates", "size": "label", "frame": { "margin": 4, "background": "subtle" } }, { "moduleId": "pentad.clock" }]
  },
  "sources": { "someone.rates": { "url": "https://github.com/someone/widgets", "path": "rates" } }
}
```

- `pentad layout export [--name NAME] [--with-settings] > pentad-layout.json` writes the current layout. Widget settings stay out unless `--with-settings` is given, and even then a manifest's credentials, secret references and keys named like a password, token or API key stay out. Widgets installed from a link get their `sources` from `.pentad-source.json`. Sidebar tools are not part of a layout.
- `pentad layout import FILE` applies it, or names the missing widgets with their links (`--skip-missing` applies the rest). Settings → Widgets → From a link does the same for a repository that holds the file.
- Applying works like a preset: widgets the file does not name leave their sections, the named ones take their places in order, and a frame or setting a widget refuses is left out without failing the rest. The change goes through the layout session, so Edit layout's Undo walks it back.
- `logic/layout-share.mjs` (`exportLayout`, `parseLayout`, `missingWidgets`, `applyLayout`) holds the format; `tools/pentad_widgets.py` only finds the file (`layouts` in the inspect reply) and never applies it.

## Edit a widget in Edit layout

Pressing a widget in Edit layout chooses it: the tray shows its size and Take off, and in place of the presets a card (`features/layout/WidgetCard.qml`) with the widget's own settings (from `settingsFields`, through `SettingsForm`) and its frame (outer margin, inner padding, background). All settings opens the widget's page in Settings. The card writes every edit as a `set` or `frame` operation of `logic/layout-ops.mjs` through the layout session, the same way `pentad layout` does, so Undo walks it back with the moves.

## Edit the layout in Settings

Settings → Widgets → Layout lists the bar's three sections and the right menu in the order they are drawn; the left menu is fixed and not listed. Choosing a widget opens, under its row, Move up and Move down (within its own slot), Move to… (the other sections its manifest names), its size and the same card as in Edit layout. Each section's Add a widget list holds the installed widgets that may go there and do not stand there yet. All of it goes through the layout editor's session (`quickshell/services/LayoutEditSession.qml`), so Edit layout, this list and `pentad layout` share one Undo. The Catalog below it is unchanged.

## Edit the layout from a terminal

`pentad layout` changes the layout through the running shell, with the same checks and the same Undo as Edit layout:

```sh
pentad layout list                                  # each section, with instance ids and sizes
pentad layout add pentad.weather --to right --before clock-main
pentad layout move weather-main --to left           # --from SECTION when it stands in several
pentad layout size weather-1 full                   # --in SECTION when it stands in several
pentad layout set pentad.weather units=fahrenheit   # any setting the manifest declares
pentad layout frame clock-main --margin 4 --background subtle
pentad layout remove weather-1                      # --from SECTION; with none left the placement is off
pentad layout undo
pentad layout export --name Desk > pentad-layout.json   # see Share a layout
pentad layout import pentad-layout.json
```

A widget is named by its instance id or, while one placement of it is on, by its module id. Sections are `left`, `center`, `right` and `right-menu`; `left-menu` is refused, because the left menu is fixed. Add `--json` for the shell's reply as JSON; a refusal exits with status 1 and one sentence on stderr, a usage error with status 2.

- The command builds a request (`tools/pentad_layout.py`) and the shell does the work: the `layout` IPC command in `shell/IpcBridge.qml` applies operations from `logic/layout-ops.mjs` through `services.settings.layoutSession()`. The live editor uses the same session, so one Undo walks back changes made either way, and it survives closing the editor.
- Operations are `add`, `move`, `remove`, `size`, `set` and `frame`, applied all or none; a failure names its `reason`, a `detail` and the operation's `index`. Placement keys that start with `_` stay with the editor; `set` changes declared settings only and types text the way the field needs it.
- Without a running shell, edit `layout.json` by hand: the shell reloads the file when it changes. `packages/layout/v1/layout.schema.json` gives an editor completion and checks; the shell's parser remains the authority.

## Declare configuration once

Use `settingsFields` to declare editable values; the host generates their controls. Supported kinds are `text`, `integer`, `number`, `boolean`, `select`, and `color`. Numeric fields accept `min` and `max`; select fields require scalar `{ "value": ..., "label": "..." }` options. Write `label` and `help` in English; the host translates them through the catalogs when it shows them, and shows the English text when a translation is missing. `labelKey` is an older form that is shown as it is, so prefer `label`. In the view, write text with `services.text("Open {name}", { name })` and `services.plural(count, "{count} file", "{count} files")`. An external widget ships its translations as `catalogs/<code>.json` in its own folder; see [translate a widget](translations.md#translate-a-widget).

Defaults have one precedence order everywhere: a saved placement value overrides `manifest.defaults`, which overrides a field's `default`. An empty string, `false`, or `0` is an explicit value. Prefer declaring each default in one place; give every setting the view needs a default. The runtime rejects undeclared keys, incorrect types and values outside bounds. Framework keys beginning with `_` are reserved for placement and frame settings.

Changing a default applies to placements that have not saved that value. It must not overwrite a user's saved choice. Renaming or removing an existing field needs a migration; otherwise old placements can fail validation. Keep state local to the view when it is disposable. Add a controller only for state that must be shared by the same placement across outputs: its initial properties are `instanceId`, `settings`, and `services`, and the host disposes it when the placement is disabled or removed.

Keep subscriptions and requests tied to visibility, including `context.presented` in menu hosts. Use existing service adapters instead of adding one system poller per view, honor preview/safe mode, and handle `starting`, `unavailable`, and `error` states as well as `ready`. A view that draws them can also show them on request in the live stand beside its settings: see [Preview states](../../packages/widget-api/v1/README.md#preview-states). QML logic must remain compatible with the Qt JavaScript engine; passing a Node test alone does not prove that an imported module loads in QML.

## Shared capabilities

A widget can use Pentad's shared functions, such as a chat model, embeddings, translation, OCR, barcode reading and PDF text, without knowing which backend runs them. Declare them in the manifest (`"capabilities": ["llm.chat", "image.ocr"]`) and call `services.capabilities`, which the host has already bound to the widget's instance. The user picks the models once in the [models document](models.md), the host reports where each call runs before any data leaves, and an external widget needs the user's grant to reach a remote model. The full contract (names, inputs, limits, routing, consent, preview and safe mode) is the [Capabilities section of the API reference](../../packages/widget-api/v1/README.md#capabilities); it is not repeated here. A `tool` block that declares `llm.*` or `text.embed` must have `execution: "ai"`.

Credentials stay out of settings. A text setting whose key looks like a credential holds only a `secret://` reference, with one exception: a key ending in `Env` (for example `apiKeyEnv`) may hold the upper-case name of an environment variable, such as `OPENAI_API_KEY`, never its value. Lower-case or mixed-case values are rejected.

## Sections (pentads), placement and frame

Pentad splits the layout into five sections: `left-menu`, `left`, `center`, `right` and `right-menu` (left menu, left section, center, right section, right menu). A new or updated widget declares a `pentads` array in `manifest.json`: unique, non-empty, known ids only. Old manifests without `pentads` stay valid (`validateManifest(m, { requirePentads: true })` requires the field); all built-in widgets already have it. Setting keys that start with `_` are reserved by the framework.

The left menu is fixed: it holds the AI chat, the tools and the Stash, and draws no other widget. `left-menu` stays a known section (`fixedZoneIds` in `quickshell/logic/pentads.mjs`) because a tool's manifest names it to join the catalog and older layouts store it, but no editor, preset, shared layout or `pentad layout` command places a widget there (`openZoneIds`, `placeableZones`). A placement an older layout kept only there stands nowhere: it is not drawn, its settings stay in the document, and switching the widget on or adding it to another section uses that same placement. `weather-main` and `chat-main` start this way on a clean install: they hold the city for the island panel's forecast and the chat's model.

The framework adds two blocks to every widget's settings page (`widgetSettingsPage` in `quickshell/logic/widget-settings.mjs`):

- **Placement**: the sections the widget is active in (at least one always stays enabled), an Arrange on the desktop link to Edit layout, and for each active section `Size`: Icon/Row/Tile for the right menu, Icon/Label/Full for bar sections. The order within a section is set by dragging in Edit layout, which writes `_order_<section>`; the page no longer offers it as a number.
- **Frame** (the "General" tab): outer margin 0–16 and inner padding 0–12 in steps of 4, background None/Subtle/Solid. Beside the page stands the live stand (`SettingsWidgetStand` on the shared `PentadStand`): the widget's own view in each of its sections, at its size and in its frame, on a strip of the bar or a menu's sheet, in the states Active, Unavailable and Error when the view draws them. A window too narrow for the stand shows a scaled drawing of the frame instead. The inner radius is `Metrics.radiusCard − margin`.

The values are stored in `layout.widgets[i].settings` under the keys `_zones`, `_margin`, `_padding`, `_bg`, `_order_<section>` and `_size_<section>`. They are checked by `validatePlacementSettings` (`quickshell/logic/pentads.mjs`), `config.mjs` and `validateSettings`, and applied by `logic/placement.mjs` (`placementsForSlot`): `BarSlot` and `RightPanel` show the widget in the slot of its first allowed section, order widgets by `_order_*`, add the outer margin and inner padding (`WidgetSurface` draws the `subtle`/`solid` background) and pass the `placementZone` and `placementSize` fields in `context` (widgets may take them into account). The default frame values are neutral (0 / 0 / `none`), so a widget with no stored keys looks the same as before; without `_zones` the old `slot` applies.

The bar's right side used to draw the pinned control center tiles, the tray and the status row (keyboard layout, updates, network, sound, battery and the next meeting) itself. They are built-in widgets now: `pentad.pinned-tiles`, `pentad.tray` and `pentad.status` (`quickshell/widgets/`), placed in the right section's `system` slot in front of focus, work and the clock, and allowed in the left section too. `config.mjs` adds them once to a layout saved before, where they stood; one taken off (`enabled: false`) stays off. The window title and the workspace strip stay parts of the bar for now: the bar plans its wings around their width (`BarFace.leftRestingWidth`, `titleRoom`). The bar's keyboard stops find the status row, the next meeting and the clock through `BarSlot.viewFor(moduleId)`.

### Section-to-slot mapping

The single source of truth is the `zoneSlots` table in `quickshell/logic/pentads.mjs`.

| Section | Slots (`allowedSlots`) |
| --- | --- |
| `left-menu` | `sidebar-left` |
| `left` | `navigation`, `telemetry` |
| `center` | `center`, `island-panel` |
| `right` | `tools`, `system` |
| `right-menu` | `sidebar-right` |

The split of `navigation`/`telemetry` (left section) and `tools`/`system` (right section) is settled; change it only by editing the rows of this table. `validateManifest` checks through it that `pentads` and `allowedSlots` agree: every section has at least one slot in `allowedSlots`, and every slot is covered by some section.

## Icons

- **SVG only, through `PentadIcon`.** Symbols (`› × ✓ + ●`) and font ligatures are not allowed as icons; an icon-only button is `PentadButton { iconSource }` with a localized `accessibleName`.
- **One set: Google Material Symbols Rounded, filled (FILL=1), optical size 20 px.** Take icons from the pinned packs, where every file has an upstream URL and a SHA-256 in the neighboring `sources.json`:
  - `assets/icons/material/controls/`: toggles, network, session, editing (wifi, bluetooth, flight, dark_mode, lock, power_settings_new, edit, add, remove, check…);
  - `assets/icons/material/media/`: media and navigation;
  - `assets/icons/material/screenshot/`: screenshot editor tools;
  - `assets/icons/material/tools/`: the panel tool catalog (data_object, straighten, qr_code_2, chat_bubble, extension, star, folder_open, input).
- **The root of `assets/icons/material/` is mixed** and is not a source for new widgets: it holds both the bar's filled icons and original Pentad outline drawings (bell, cross, sun, shield, moon, bed…) approved for the bar only. An outline icon next to filled ones is the same flaw that was fixed in the control center.
- `assets/icons/fluent/` and `assets/icons/tabler/` are not used for new widgets (Tabler stays with the bar telemetry).
- `assets/icons/keys/` holds Pentad's own glyphs for keycaps (the Super key's Pentad and penguin logos, see its `README.md`); they are not a general icon source.
- Two different actions in one list do not share an icon.
- Size is only a `Metrics` role (`panelIcon` 16, `statusIcon` 20, `menuActionIcon` 24, `menuIcon` 26), never a number at the call site.

**To add an icon**: put the unmodified upstream file `symbols/web/<name>/materialsymbolsrounded/<name>_fill1_20px.svg`, from the revision named in the pack's `sources.json`, into the right pack and add its `file`, `url` and `sha256` there. The license is already in the repository (`LICENSES/material-symbols-Apache-2.0.txt`); add a note about the new icon to `docs/third-party/material-symbols.md`.

## Other things shared with the surface

- **Shape:** surfaces from 24 px up use `ContinuousSurface` with a `Metrics.radius*` token; round buttons and capsules use `Rectangle { radius: Math.min(width, height) / 2 }`. A nested element has radius `R − inset`. Numeric radii are not allowed.
- **Motion:** every `duration` is a `Motion` token (`press` 60, `state` 140, `reveal` 200, `short` 160, `medium` 240, `long` 320); an animation without a duration is not allowed. Tokens become 0 under reduced motion. For things that move (position, size, a marker gliding along a track) prefer `PentadSpatialAnimation` (`speed: "fast"` for markers and handles, which settle with a small overshoot; `"default"` for panels; `"slow"` for large moves); for opacity and colour use `PentadEffectsAnimation` and `PentadColorAnimation`, which never overshoot. Their curves and durations are the expressive tokens in `quickshell/logic/motion.mjs`, exposed as `Motion.fastSpatial`, `Motion.curveFastSpatial` and so on. A surface flush with the bar or a screen edge clamps its travel at 1 and turns the overshoot into growth of its free edge, as `shell/SurfaceHost.qml` does, so no gap opens at the seam. Attached surfaces are thrown out by a real spring instead of a curve: `PentadTravel` drives their 0..1 progress and keeps its velocity on the host, so a surface turned around half way carries on at the speed it has. Such a surface is also soft: `PentadJelly` takes the free edge's speed in px per second and turns it into one underdamped `deform` value (`quickshell/logic/jelly.mjs`) that stretches the surface along its way, spreads its concave shoulders and squashes it once on landing; read it through `scaleFor()` and `shoulderFor()` with the free room on each side, so the deformation stays inside the shadow room. It is 0 under reduced motion. The springs and limits come from the motion style the user picked (Settings → Appearance → Panel motion, `Theme.tokens.motionStyle`, `motionStyles` in the same file): `jelly`, or `smooth`, which is critically damped everywhere, never passes its place or squashes, and fades the content in through `PentadJelly.reveal(travel)`. A new style is one more entry there plus its name in `logic/theme.mjs`. The bar's tooltip follows the same style when the pointer moves from one icon to the next: its side edges glide on the style's `glide` springs (`stepGlide`), the leading edge ahead of the trailing one. Its popup window is a still strip as wide as the screen and the surface moves inside it, because a Wayland popup moved or resized on every frame is placed late or only at the end, which reads as a jump. Both springs are stepped by their exact solution (`stepSpringExact`), so the motion is the same at any refresh rate. A surface that moves on every frame must not rebuild its outline on every frame: `AttachedTopSurface` and `AttachedSideSurface` draw theirs from pieces of fixed shape that are only moved and scaled inside a layer of constant size (`shown`, `along`, `across`, `stretch`, `neck`), and they deform the outline alone, never the content.
- **Motion at the screen's rate:** a `Behavior` (and any other Qt animation) is moved by one timer for the whole program, which ticks about 60 times a second on any screen once several windows are open, so on a faster screen it shows 60 steps a second. A part that is always in sight and moves (the bar, the island, the notch) follows its number through one of three shared pieces instead, each stepped once for every frame its window shows by `PentadFrameClock`: `PentadEasedValue` (`to` → `value` on the same expressive curve and time as `PentadSpatialAnimation`/`PentadEffectsAnimation`; `kind`, `speed`, and `animated` in place of a Behavior's `enabled`), `PentadSpringValue` (`to` → `value` on a spring) and `PentadSpring` with a clock of its own where several springs step together. Do not write a new frame loop; colour and plain fades may stay on a Behavior.
- **A window that changes size while shown:** the compositor shows a layer window that got smaller for one frame with its old picture squeezed into the new size. Give such a window its size through `PentadSteadySize` (`wanted` → `value`, grows only while `hold`; `quickshell/logic/steady-size.mjs`), keep the content against the edge the window is anchored by, and leave the spare room out of the input region. The bar, the shelf at the pointer, the game toast and the submap hints do; a popup that must follow a moving thing keeps a still window and moves its surface inside (the bar tooltip, the notification stack).
- **Typography:** the roles are `textBody` 14 (titles, values), `textCaption` 12 (state, metadata) and `textSection` 16; numbers use tabular digits.
- **State:** selected controls use tonal elevation and foreground emphasis; accent marks foreground and small indicators, not a filled container. Unavailable controls are dimmed and do not react to hover. Reuse the shared controls for these states.

## Verification

`tests/quickshell/control-center-icons.test.mjs` checks the pack hashes and keeps Fluent icons and outline SVGs out of the control center and widgets. `tests/quickshell/ui-contract.test.mjs` catches symbol icons and literal durations, and `tests/quickshell/corner-contract.test.mjs` catches numeric radii. Check a widget's look in an isolated harness (`node scripts/test-quickshell-headless.mjs --scenario …`), not on your desktop.

From a source checkout, run `timeout 120 node --test tests/quickshell/*.test.mjs` for logic and contract checks. The `plugin-host` isolated fixture covers an external widget, generated settings, shared services and controller disposal. Add a fixture for your own widget's empty, normal, error and recovery states. Outside quiet mode, run it through `scripts/test-quickshell-headless.mjs` with a bounded timeout and a report under `/tmp`; the ordinary fixture runner alone does not isolate the compositor. Never use a running desktop as an automated test target.
