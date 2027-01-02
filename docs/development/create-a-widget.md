# Create a widget

This guide takes you from an empty folder to a widget you can share, in eight steps. You need a running Pentad and a text editor. You do not need Pentad's source, a build step or anyone's approval.

A widget is a folder with two files: `manifest.json` says what the widget is, and a QML file draws it. You choose what it does and how it is composed. Pentad gives the parts that make it fit the rest of the shell: the controls, the colors, the sizes and the settings page.

For the local `pentad sdk init`, `validate`, `pack`, and `inspect` workflow, see the [Developer SDK v1](../../packages/sdk/v1/README.md). These commands inspect metadata and bytes without loading QML.

The finished widget of this guide is in the repository as [`examples/greeting`](../../packages/widget-api/v1/examples/greeting/). Copy it if you would rather start from working code.

| You want | Read |
| --- | --- |
| Every manifest key, service and limit | [Widget API reference](../../packages/widget-api/v1/README.md) |
| The visual rules: icons, shapes, motion, type | [Widgets: visual rules](widgets.md) |
| How text and translations work | [Translations](translations.md) |
| How Pentad words its interface | [Interface voice](voice.md) |

## 1. Make the folder

Widgets live in `~/.config/pentad/plugins/` (`$XDG_CONFIG_HOME/pentad/plugins/` when that variable is set). The folder name is up to you; using the widget's id keeps things easy to find.

```sh
mkdir -p ~/.config/pentad/plugins/example.greeting
```

## 2. Describe it in `manifest.json`

```json
{
  "id": "example.greeting",
  "name": "Greeting",
  "version": "1.0.0",
  "apiVersion": 1,
  "entry": "View.qml",
  "allowedSlots": ["sidebar-right"],
  "pentads": ["right-menu"]
}
```

- `id` is yours for good: lower-case words joined by dots or hyphens. Start it with your own name or project (`ada.greeting`), not with `pentad.`, which belongs to the built-in widgets.
- `name` is what people see in the widget list. Write it in English.
- `version` is a semantic version, `apiVersion` is always `1`, and `entry` is the QML file to draw.
- `allowedSlots` and `pentads` say where the widget may be placed. They must agree:

| Section (`pentads`) | Where it is | Slots (`allowedSlots`) |
| --- | --- | --- |
| `left` | The left end of the bar | `navigation`, `telemetry` |
| `center` | The middle of the bar | `center` |
| `right` | The right end of the bar | `tools`, `system` |
| `right-menu` | The right menu (the control center) | `sidebar-right` |

A bar section is one line high, so a widget there is an icon or a short label. The right menu has room for rows and buttons. List only the places your widget looks right in. The left menu is fixed (the AI chat, the tools and the Stash); only a [sidebar tool](../../packages/widget-api/v1/README.md#sidebar-tools) appears there.

## 3. Draw it in `View.qml`

```qml
import QtQuick
import qs.components
import qs.theme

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
        text: root.services.text("Hello")
        textFormat: Text.PlainText
        role: "section"
    }
}
```

Every view declares the same five properties, and Pentad fills them in:

| Property | What it holds |
| --- | --- |
| `instanceId` | The id of this placement. The same widget can be placed more than once. |
| `context` | Where the view is: `slot`, `outputId`, `compact`, `preview`, on a side bar `vertical` (true: the widget stands in a column about 40 px wide, so lay it out downwards; one wider than that is left out), and in a menu `presented` (false while the menu is closed). |
| `settings` | The values of your settings fields, with defaults filled in. |
| `services` | What Pentad offers the widget: `text`, `plural`, `audio`, `media`, `toolWorkspace`, `capabilities`, `preview`, `safeMode`, `apiVersion`. |
| `controller` | Your controller object, or `null`. Most widgets do not need one. |

Set `implicitWidth` and `implicitHeight`: Pentad sizes and places the view from them.

## 4. Place it

Pentad finds a new folder at once. Open Settings → Widgets, find Greeting in the list and add it to a section. A widget is never placed by itself: finding it only makes it available.

- A change to `manifest.json` is picked up while Pentad runs.
- A change to a QML file shows after `pentad restart`.
- When the widget is not in the list, the manifest has a mistake. Run `pentad logs`: the line that starts with `Widget manifest` names the folder and the reason.
- When a placed widget shows a line of text where it should be, the view did not load or a saved setting no longer fits the manifest. `pentad logs` has the details.
- `pentad restart --safe-mode` starts without external widgets when one of them breaks the shell.

## 5. Add a setting

Declare what people can change, and Pentad builds the controls on the widget's settings page. Add this to the manifest:

```json
"defaults": { "name": "", "showCount": true },
"settingsFields": [
  {
    "key": "name",
    "kind": "text",
    "label": "Name",
    "help": "Who the widget greets. Leave it empty for a plain greeting."
  },
  {
    "key": "showCount",
    "kind": "boolean",
    "label": "Show the wave count"
  }
]
```

The kinds are `text`, `integer`, `number`, `boolean`, `select` and `color`. Give every setting a default, and read it in the view as `root.settings.name`. The view updates when the value changes.

Two rules protect the people who use your widget:

- Never put a password, token or key in a setting. A setting whose key looks like one accepts only a `secret://` reference.
- Once a version is out, do not rename or remove a setting key. A placement saved with the old key would stop loading.

## 6. Write text that can be translated

English is Pentad's language. Write every visible string in English and pass it through `services.text`, and it can be translated without touching your code.

```qml
text: root.name ? root.services.text("Hello, {name}", { name: root.name }) : root.services.text("Hello")
```

```qml
text: root.services.plural(root.waves, "{count} wave", "{count} waves")
```

- Write whole sentences and put the changing parts in `{name}` placeholders. Do not join a sentence from pieces: word order differs between languages.
- `services.plural` takes the two English forms. A translation gives as many forms as its language needs.
- Follow the [interface voice](voice.md): sentence case, plain words, a period only on whole sentences.

To ship a translation, add `catalogs/<code>.json` to the widget's folder, where `<code>` is a language tag such as `de` or `pt-BR`. The keys are your English text, from the view and from the manifest:

```json
{
  "plural": "one-other",
  "messages": {
    "Greeting": "Begrüßung",
    "Hello, {name}": "Hallo, {name}",
    "{count} wave": { "one": "{count} Gruß", "other": "{count} Grüße" }
  }
}
```

Pentad uses this catalog for your widget alone when the interface runs in that language. Text it does not have is looked up in Pentad's own catalog, and then stays English, so a partial translation is fine and a missing one breaks nothing. Anyone can add a language to your widget by sending you one file. The format and the plural rules are in [Translations](translations.md#translate-a-widget).

## 7. Make it look like Pentad

A widget sits inside Pentad's surfaces, so it has to look like the rest of them. The shared parts do most of the work:

- **Controls** come from `qs.components`: `PentadText`, `PentadButton`, `PentadToggle`, `PentadSlider`, `PentadTextField`, `PentadIcon`, `PentadChip`, `PentadListRow`, `PentadEmptyState`. They carry the hover, press, focus and disabled states and the accessible names. For new icon-only actions use the additive `PentadIconAction` styles and `PentadIconActionGroup`; for passive counts use `PentadCountBadge`. See [the controls guide](controls.md#icon-only-actions) for compatibility with earlier hosts.
- **Colors** come from `Theme.tokens` (`text`, `textMuted`, `accent`, `surfaceRaised`). Never write a color out: the palette changes with the theme and the wallpaper.
- **Sizes** come from `Metrics`: spacing `space1` to `space6` (4 to 32 px), text roles through `PentadText { role: "caption" | "body" | "section" | "title" }`, radii `radiusSmall`, `radiusMedium`, `radiusCard`.
- **Motion** comes from `Motion` tokens and the `Pentad*Animation` types, which stop under reduced motion.
- **Icons** are SVG files drawn through `PentadIcon`, never text symbols.

Import `qs.components` and `qs.theme` only. A relative path into Pentad's source will break on the next update. The full rules, with the reasons, are in [Widgets: visual rules](widgets.md).

## 8. Behave well

- **Do nothing while hidden.** Start timers, subscriptions and requests only while the widget is shown, and stop them when `context.presented` turns false.
- **Do nothing in preview.** The layout editor shows your widget with `context.preview` set. Draw as usual, and do not act: no requests, no commands.
- **Handle every state.** A service's `state.kind` is `starting`, `ready`, `unavailable` or `error`. Show something sensible for each, and an empty state when there is nothing to show.
- **Act only on an explicit step.** Network and AI work starts when the person presses a button, not when the widget loads or receives a drop.
- **Ask for functions, not backends.** For a chat model, translation, text recognition, barcodes or PDF text, declare `capabilities` in the manifest and call `services.capabilities`. The person chooses the models once for every widget. See [Capabilities](../../packages/widget-api/v1/README.md#capabilities).

## Share it

Put the folder in a public git repository. Anyone can then install it from Settings → Widgets → From a link by pasting the repository link, or the link of the folder inside a repository that holds several widgets. Update and Remove are in the same place.

Say in your README what the widget does and what it needs. Widgets run with the user's own rights and without a sandbox, so people install only what they trust; see [Isolation](../../packages/widget-api/v1/README.md#isolation-todo).

## Before you publish

- [ ] The id starts with your own name, and the version follows semantic versioning.
- [ ] `allowedSlots` and `pentads` list only places where the widget looks right, and it was tried in each.
- [ ] Every setting has a default, and no setting holds a secret.
- [ ] Every visible string is English and goes through `services.text` or `services.plural`.
- [ ] No colors, sizes or durations are written out, and icons are SVG.
- [ ] The widget does nothing while hidden or in preview, and shows a sensible state when a service is unavailable.
- [ ] It looks right in the light and the dark theme.

## Going further

- **Sidebar tools.** A widget with `sidebar-left` in `allowedSlots` and a `tool` block joins the left menu's tool catalog and can take dropped text, files and images: the `tool` block in the [reference](../../packages/widget-api/v1/README.md#sidebar-tools).
- **Spotlight sources.** A widget can add its own results to Spotlight with a small list program: [Spotlight sources](../../packages/widget-api/v1/README.md#spotlight-sources).
- **Programs it runs.** Name them in `requires`, and Settings offers to install the missing ones: [Programs a widget needs](../../packages/widget-api/v1/README.md#programs-a-widget-needs).
- **Controllers.** State shared by one placement across displays goes in a controller: [Declare configuration once](widgets.md#declare-configuration-once).
- **Contributing a built-in widget.** A widget that belongs in Pentad itself follows the same manifest and goes through a pull request: [CONTRIBUTING](../../CONTRIBUTING.md).
