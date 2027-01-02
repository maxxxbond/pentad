# Pentad Widget API v1

The contract between Pentad and a widget: what a widget declares, what it receives and what it may call. It covers built-in widgets and the ones people write for themselves, which use the same manifest.

New here? Start with the [local Developer SDK](../../sdk/v1/README.md) for a scaffold and metadata checks, or [Create a widget](../../../docs/development/create-a-widget.md), a step-by-step guide, and the complete [example widget](examples/greeting/). This page is the reference.

| Part | What it is |
| --- | --- |
| [`manifest.schema.json`](manifest.schema.json) | JSON Schema of `manifest.json`, for editors and checks |
| [`contracts.d.ts`](contracts.d.ts) | The exact shapes of the manifest, the view properties and the services |
| [`examples/greeting/`](examples/greeting/) | A complete widget with settings and a translation, ready to copy |

For **headless extensions** and optional action buttons on ordinary widgets, see [Create an extension](../../../docs/development/create-an-extension.md). This additive v1 contract never needs a dummy widget or visible placement.

Contents: [A widget's folder](#a-widgets-folder) · [Manifest](#manifest) · [Island panel](#island-panel) · [View properties](#view-properties) · [Services](#services) · [Settings](#settings) · [Text and translations](#text-and-translations) · [Credentials](#credentials) · [Sidebar tools](#sidebar-tools) · [Spotlight sources](#spotlight-sources) · [Capabilities](#capabilities) · [Audio mixer](#audio-mixer) · [Checks](#checks) · [Compatibility notes](#compatibility-notes) · [Isolation](#isolation-todo)

Widgets target Quickshell 0.3.2 or newer. The API is experimental: it may still change before Pentad 1.0, and every change is listed under [Compatibility notes](#compatibility-notes).

## A widget's folder

```text
~/.config/pentad/plugins/example.greeting/
├── manifest.json        what the widget is and where it may go
├── View.qml             the entry: what it draws
├── Controller.qml       optional: state shared by one placement
└── catalogs/
    └── de.json          optional: the widget's own translations
```

External widgets load from `$XDG_CONFIG_HOME/pentad/plugins/<folder>/` (`~/.config/pentad/plugins/` when the variable is unset). A new folder is found while Pentad runs, and so is a change to `manifest.json`; changed QML loads after a restart. A manifest that is not accepted is reported in `pentad logs` on a line that starts with `Widget manifest`. Safe mode loads no external widgets. A widget becomes visible only when the user places it: discovery makes it available and enables nothing.

## Manifest

| Key | Required | What it is |
| --- | --- | --- |
| `id` | yes | Lower-case words joined by `.` or `-`, such as `ada.greeting`. An external widget cannot take the id of a built-in one. |
| `name` | yes | The English name shown in lists. |
| `version` | yes | A semantic version. |
| `apiVersion` | yes | `1`. No other value is accepted. |
| `entry` | yes | The view's `.qml` file, relative to the folder. |
| `allowedSlots` | yes | Where the widget may be placed: `navigation`, `telemetry`, `center`, `island-panel`, `tools`, `system`, `sidebar-left` ([sidebar tools](#sidebar-tools) only), `sidebar-right`. |
| `pentads` | for new widgets | The sections it may be placed in: `left-menu`, `left`, `center`, `right`, `right-menu`. Must agree with `allowedSlots`; derived from the slots when omitted. |
| `cardSizes` | with `island-panel` | The cell sizes it draws on the [island panel](#island-panel), its default first: `S`, `M`, `L`, `XL`, `XXL`. Without it the widget draws at `M` there. |
| `controller` | no | A `.qml` file for state shared by one placement. |
| `defaults`, `settingsFields` | no | [Settings](#settings). |
| `credentials` | no | [Credentials](#credentials). |
| `tool` | no | [Sidebar tools](#sidebar-tools). |
| `spotlight` | no | [Spotlight sources](#spotlight-sources). |
| `requires` | no | [Programs a widget needs](#programs-a-widget-needs). |
| `capabilities` | no | [Capabilities](#capabilities). |

Sections and slots:

| Section | Slots |
| --- | --- |
| `left-menu` (tools only) | `sidebar-left` |
| `left` | `navigation`, `telemetry` |
| `center` | `center` (the bar), `island-panel` (the panel that opens from the island) |
| `right` | `tools`, `system` |
| `right-menu` | `sidebar-right` |

The left menu is fixed: it holds the AI chat, the tools and the Stash, and draws no other widget. `left-menu` and `sidebar-left` are for a manifest with a `tool` block, which puts it in the tool catalog there. A manifest that names them without one stays valid and can be placed in its other sections; one that names nothing else has nowhere to stand. Placements an older layout kept only in the left menu are not drawn and keep their settings until the widget is given another section.

### Island panel

The panel that opens from the island lays its widgets on square cells of 144 px with 12 px gaps, around the Stash in the middle. A widget there takes one of these sizes:

| Size | Cells | Pixels |
| --- | --- | --- |
| `S` | 1 × 1 | 144 × 144 |
| `M` | 2 × 1 | 300 × 144 |
| `L` | 2 × 2 | 300 × 300 |
| `XL` | 2 × 3 | 300 × 456 |
| `XXL` | 3 × 3 | 456 × 456 |

List the ones the view can draw in `cardSizes`; the user picks among them, and the view reads the current one from `context.placementSize` and lays itself out for exactly that box. The panel draws the card surface (radius, fill, 12 px padding), so the view draws only its content. A widget can offer the island panel next to a menu, for example `"allowedSlots": ["sidebar-right", "island-panel"]`; in the menu it gets the menu's size (`icon`, `row`, `tile`) instead.

`entry` and `controller` are relative `.qml` paths inside the widget's folder. Absolute paths, URI schemes, backslashes, percent escapes, query and fragment characters, NUL, empty path segments, `.` and `..` segments are rejected.

Validate a manifest with `manifest.schema.json` before loading its QML. The runtime validator also checks duplicate setting keys, defaults against field types, numeric bounds and an optional requested slot. The JSON schema, the runtime validator and the TypeScript declarations describe these fields together. Malformed metadata (for example a numeric label or a non-positive step) is rejected before QML loads.

## View properties

The host owns placement and gives each loaded view these required initial properties:

| Property | Type | What it holds |
| --- | --- | --- |
| `instanceId` | `string` | The id of this placement. |
| `context` | `Context` | `outputId`, `slot`, `compact` and `preview`. Menu hosts add `presented`, so a view can release tracking while hidden; placement hosts can add `placementZone` and `placementSize` (on the island panel a cell size, `S`…`XXL`). A preview can add `previewState`, see [Preview states](#preview-states). Treat the last four as optional. |
| `settings` | `Record<string, unknown>` | The merged settings of this placement. |
| `services` | `WidgetServices` | See [Services](#services). |
| `controller` | object or `null` | `null` when no controller is declared or while it is loading. |

A controller receives only `instanceId`, `settings` and `services`. The host creates it for an enabled placement and disposes it when the placement is turned off or removed. A view receives the same five properties regardless of slot or output.

Keep views built from the shared Pentad components (`qs.components`, `qs.theme`) and let the host own focus, placement and lifecycle. Do not import relative paths into the Pentad source tree from an external widget.

Shared controls follow the [component naming and compatibility policy](../../../docs/development/component-naming.md). Existing `PentadToggle` and `PentadChip` names remain supported. Their additive semantic aliases `PentadSwitch` and `PentadSelectionChip` are only available on a shell version that contains them; Widget API v1 alone does not guarantee their presence. Keep the existing names for compatibility with earlier v1 hosts.

### Preview states

The live stand beside a widget's settings shows the view in its section, at its size and in its frame, and lets the user look at it `ready`, `unavailable` and `error`. While `context.preview` is true the host may set `context.previewState` to one of those three. A view that can draw them declares `readonly property bool previewStates: true` and, while `previewState` is set, draws that state with sample text instead of its own (for the bar face, `PentadWidgetFace` takes `status` and `message`). Any other value or an empty one means the view's own state. A view without `previewStates` is shown only as it is, and the stand offers no state choice for it.

### Icon-only actions and counts

On hosts that ship the new controls, use `PentadIconAction` from `qs.components` with
`presentation: "quiet"`, `"circle"` (default), or `"grouped"`. A grouped action belongs inside
`PentadIconActionGroup`, a passive shared surface; pass each action its own translated
`accessibleName`, SVG `iconSource` or `chevron`, and normal `PentadButton` action handler.
Keep the command's `variant`, enabled, checked and pending state independent from appearance.
Use `PentadCountBadge { count: number }` for a passive count, with `hideZero: false` to show zero
where meaningful. See the [control examples](../../../docs/development/controls.md#icon-only-actions)
and [section header](../../../docs/development/controls.md#section-header). These are QML types, not
manifest keys or services, so they do not require new permissions or a manifest migration.

## Services

An external widget receives exactly the documented services:

| Member | What it is |
| --- | --- |
| `apiVersion` | The string `"1"`. |
| `preview` | True while the widget is shown as a preview. Nothing may act. |
| `safeMode` | True in safe mode. |
| `text(source, args)` | Translates English `source` into the interface language. See [Text and translations](#text-and-translations). |
| `plural(count, one, other, args)` | Picks the plural form for `count`, from the English forms `one` and `other`. |
| `audio` | Playback streams and their volume. See [Audio mixer](#audio-mixer). |
| `media` | The current track: `positionMicros`, `lengthMicros`, `trackId`, `playerId`, `sourceId` and capabilities. |
| `toolWorkspace` | Drafts and inputs of [sidebar tools](#sidebar-tools). |
| `capabilities` | Shared functions such as a chat model or text recognition, bound to the instance. See [Capabilities](#capabilities). |

Every other member of the runtime's service container (`config`, `plugins`, `fileTools`, `desktop`, `chat` and the rest) is host-internal: it is `undefined` for an external widget (`chat` is `null`) and only built-in widgets receive it. See [Isolation (TODO)](#isolation-todo) for what this boundary does and does not protect.

Each view and controller receives its own read-only `services` object. The adapters behind it are shared by all widgets; `services.capabilities` is fixed by the host to the instance that received it. Each adapter exposes a read-only `state` union (`starting`, `ready` with `value`, `unavailable` with `reason`, or `error` with `message`). Async command methods return a request ID and emit `commandFinished(requestId, result)`; `Result` carries success or a documented failure reason, including `cancelled` and `busy`. See the exact types in [contracts.d.ts](./contracts.d.ts).

## Settings

Settings fields use `key`, a human `label` and one `kind`: `text`, `integer`, `number`, `boolean`, `select`, or `color`. The host generates the controls.

```json
"defaults": { "name": "", "size": 2 },
"settingsFields": [
  { "key": "name", "kind": "text", "label": "Name", "help": "Who the widget greets." },
  { "key": "size", "kind": "integer", "label": "Size", "min": 1, "max": 4, "step": 1, "group": "Look" }
]
```

- Select options are `{ "value": ..., "label": "..." }`. Numeric fields may set `min`, `max` and a positive finite `step`.
- Fields also accept string `help` and `group`.
- `showWhen: { "key": "enabled", "equals": true }` controls a field's visibility in the generated widget settings page. The key names a setting and `equals` is a string, number or boolean. Legacy `SettingsForm` hosts use fallback labels and do not implement grouping or conditional visibility.
- `labelKey` is an older form that is shown as it is; prefer `label`.
- Put field defaults in `defaults` or on the field, preferably in one place. The settings validator fills field defaults, then manifest defaults, then supplied values, and validates the merged result so missing values retain defaults and defaults obey bounds. The generated editor uses the same precedence, including explicit empty strings, `false`, and `0`.
- Give integer fields a range containing at least one safe JavaScript integer. A manifest without such a value can still load for compatibility, but the generated editor will not offer an implicit default or Reset for that field. When a range does have a value and no default is declared, the editor's Reset uses the valid value nearest zero.
- The generated numeric editor uses a signed 32-bit Qt spin box, with three decimal places for `number` fields. If the entire range or the initial value is outside the editor's range, the field shows a value instead of a spin box. This does not narrow the manifest or stored-setting ranges.
- Unknown settings are rejected. Keys that start with `_` are reserved for placement and frame settings.

## Text and translations

English is the source language. Write `name`, `label`, `help`, `group` and option labels in English, and write the view's text through the services:

```qml
text: services.text("Hello, {name}", { name: who })
text: services.plural(count, "{count} wave", "{count} waves")
text: services.text("None", { context: "tone" })
```

The host translates all of it and shows the English text when a language has no translation. It looks in two places, in this order:

1. **The widget's own catalog**, `catalogs/<code>.json` in the widget's folder, where `<code>` is the code of the interface language (`de`, `pt-BR`). It applies to that widget alone: to its `services.text` and `services.plural`, and to the name, labels and help text of its manifest.
2. **The interface catalog**, Pentad's own or one the user added, for text the widget's catalog does not have.

```json
{
  "plural": "one-other",
  "messages": {
    "Greeting": "Begrüßung",
    "Hello, {name}": "Hallo, {name}",
    "tone|None": "Kein Ton",
    "{count} wave": { "one": "{count} Gruß", "other": "{count} Grüße" }
  }
}
```

A widget catalog has `messages` and, when its language is not `one-other`, a `plural` rule. The format, the plural rules and the `context|text` keys are the ones of the interface catalogs: see [Translations](../../../docs/development/translations.md). Only external widgets read a catalog of their own; built-in widgets are translated by the interface catalogs. A catalog is read when the widget's folder is found and when the language changes; restart Pentad after editing one.

## Credentials

Never put passwords, tokens, or API keys in a manifest or settings value. A text setting whose key looks like a credential (`password`, `secret`, `token`, `apiKey`) accepts only an empty string or a `secret://` reference. The one exception is a key ending in `Env`, such as `apiKeyEnv`, which may hold the name of an environment variable (`OPENAI_API_KEY`), never its value. Declare credentials as references such as `"credentials": { "serviceToken": "secret://plugins.example.serviceToken" }`; the secret value remains in the host credential store and is never passed to widget views.

## Sidebar tools

Manifests may opt into the sidebar tool catalog with a `tool` object. It requires `protocolVersion: 1`, a category and keywords, accepted and produced MIME type arrays, `execution` (`local`, `network`, or `ai`), `multiple`, `maxItems` (1–100), and `maxBytes` (1–10 MiB). Use MIME wildcards such as `image/*` only when the view actually handles every advertised input. These declarations drive discovery and compatibility; they are not a QML sandbox or permission boundary. Ingress must not run network or AI work automatically, and a view must require an explicit action to execute.

Tool views implement `acceptInput(items, choice)` to receive typed catalog inputs. `items` is an array of `{ kind, mimeType, compatibleTypes, value?, uri?, name?, sizeBytes? }`; `choice` is `''` to fill only an empty draft, `replace`, or `append`. The host first offers the no-choice call and shows explicit choices if the view refuses because it already has input. A tool must return `false` without mutation when it cannot accept the supplied shape or choice. Set `canAppendInput: true` only when append is meaningful. Save drafts with `services.toolWorkspace.setDraft(manifest.id, value)` so they survive tool switching. Catalog-only modules should provide defaults for any settings fields they require; a selected enabled placement reuses that placement's settings and instance identity.

The built-in file reader opens only explicitly selected local regular files, bounds total input, and decodes supported text as UTF-8. For image/PDF classification it checks common file signatures and falls back to the filename extension; this is a routing hint, not proof of the file's contents. Current built-ins accept text and JSON contents, while image/PDF inputs are reported as unsupported until a tool implements them. Remote HTTP(S) URLs are kept as URL values and are never fetched on drop.

To add an external local tool, create `$XDG_CONFIG_HOME/pentad/plugins/example.trim/` (`~/.config/pentad/plugins/example.trim/` when `XDG_CONFIG_HOME` is unset) and put `manifest.json` and `View.qml` there. A valid tool that allows `sidebar-left` appears in the searchable catalog. Tool metadata enables discovery and typed routing only: each view still validates its own input and requires an explicit Run action.

```json
{
  "id": "example.trim",
  "name": "Trim text",
  "version": "1.0.0",
  "apiVersion": 1,
  "entry": "View.qml",
  "allowedSlots": ["sidebar-left"],
  "tool": {
    "protocolVersion": 1,
    "category": "Text",
    "keywords": ["trim", "whitespace"],
    "accepts": ["text/plain"],
    "produces": ["text/plain"],
    "execution": "local",
    "multiple": false,
    "maxItems": 1,
    "maxBytes": 65536
  }
}
```

The view can keep a draft and opt into text input like this. Returning `false` on an empty `choice` preserves existing text so the host can offer Replace or Append; update the draft only after checking the type and size. Put actual transformation work behind a separate button.

```qml
TextArea {
    id: draft
    text: services.toolWorkspace.draftFor("example.trim")
    onTextChanged: services.toolWorkspace.setDraft("example.trim", text)
}

function acceptInput(items, choice) {
    if (!Array.isArray(items) || items.length !== 1 || !items[0] || typeof items[0].value !== "string") return false
    if (!["", "replace", "append"].includes(choice)) return false
    if (draft.text && !choice) return false
    const incoming = items.map(item => item.value).join("\n")
    const next = choice === "append" && draft.text ? draft.text + incoming : incoming
    let bytes
    try { bytes = encodeURIComponent(next).replace(/%[0-9a-f]{2}|./gi, "x").length }
    catch (error) { return false }
    if (bytes > 65536) return false
    draft.text = next
    return true
}
```

## Spotlight sources

A widget can add results to Spotlight with a `spotlight` object. Each source names a list command that Spotlight runs when it opens (at most once per `cacheSeconds`, default 60), and Spotlight filters, ranks and remembers the items itself. A source sees what the user types only when it asks to with `query` and the user typed its keyword first.

```json
"spotlight": {
  "protocolVersion": 1,
  "sources": [
    { "id": "hosts", "title": "Servers", "keyword": "srv", "list": ["./list-servers.py"], "cacheSeconds": 300 }
  ]
}
```

- `list` is an argv array, never a shell string. `./name` runs a program in the widget's folder, which is also the working directory; a bare name is looked up on `PATH`. The program prints, within 5 seconds and 4 MiB, a JSON array of items, an object with `items`, or one JSON item per line.
- An item is `{ "id", "title", "subtitle", "icon", "keywords", "actions" }`; only `title` and one action are required. Actions are `{ "label": "Connect", "terminal": ["ssh", "box"] }` (runs in the user's terminal), `{ "label", "run": [argv] }` (starts a program), `{ "label", "open": "https://…" }` (an absolute path or an http, https, mailto, file, obsidian, vscode and similar app link) or `{ "label", "copy": "text" }`. The first action is what Enter does; Tab lists the others. Items that break these rules are dropped, at most 500 are kept.
- With `keyword`, typing it and a space lists the source alone. Items also join the general search, ranked below applications, unless `global` is `false`. With `commands: true` they answer only in the `>` command mode.
- With `query: true` the source searches by itself, for lists too large or too remote to print at once (packages, issues, a dictionary). It needs a `keyword` and stays behind it: once the user types the keyword, a space and some text, Spotlight runs `list` with that text added as the last argument (`["./search.py"]` runs as `./search.py "fire fox"`), again after each pause in typing, and shows the items in the order printed. Nothing typed without the keyword reaches the program. An answer for text the user has already changed is dropped, and at most four sources run at a time, so a slow program delays only its own results. `cacheSeconds` and `global` do not apply; `commands` cannot be combined with it.
- `icon` is an icon theme name or `./file.svg` in the widget's folder.
- An item's `icon` can also be an absolute path to a PNG, JPEG or WebP picture (a cover, an avatar): Spotlight shows it in colour, cropped to a rounded tile, where icon names and SVG files are drawn as symbols in the text colour. `image`, an absolute path to such a picture, fills the top of the preview pane while the item is selected. Both are read from disk and never fetched.
- Users can turn a widget's sources off in Settings > Spotlight (`sources.<widget id>: false` in `spotlight.json`).

Pentad's own sources use the same protocol (`helpers/pentad_sources.py`): SSH hosts (`ssh`), recent VS Code, VSCodium and Cursor projects (`code`), tmux sessions (`tmux`), Obsidian notes (`notes`), saved screenshots (`shot`) and games installed through Steam, Epic's launcher, Heroic and Lutris (`game`).

## Programs a widget needs

A widget that runs programs on the computer names them in `requires`, so the user does not have to read its README to find out what to install:

```json
"requires": [
  { "command": "yt-dlp", "package": "yt-dlp" },
  { "command": "ffmpeg", "package": "ffmpeg" },
  { "command": "gallery-dl", "package": "gallery-dl", "optional": true, "purpose": "Picture posts and galleries" }
]
```

- `command` is the program's name as it is looked up on `PATH`, with no directory. At most 16 entries, each command once.
- `package` is the Arch package that provides it. Without it Pentad only names the program, and the user installs it themselves.
- `optional: true` means the widget works without the program except for what `purpose` says. `purpose` is English, at most 80 characters, and is translated by the widget's own catalog.
- Settings → Widgets → From a link lists every widget, installed from a link or by hand, whose programs are missing. Install asks for the password through polkit once and runs `pacman -S --needed` for the named packages; a package that is not in the configured repositories is refused before anything runs, and AUR packages are not offered. Without pacman or pkexec the row only names the programs. Pentad never installs anything until the user presses Install.
- A widget still loads when a program is missing. It should still say so itself when a run fails, because the user may not have opened Settings, and on other distributions the package names may differ.

## Capabilities

A capability is a named function the host provides: a chat model, embeddings, translation, OCR, barcode reading, PDF text. A widget asks for the capability and never names a model or a backend. The user chooses those once in Pentad's settings, and every widget follows.

Compatibility: this is an additive part of API v1 and `apiVersion` stays `1`. Hosts that predate it ignore the `capabilities` manifest key and have no `services.capabilities`, so guard the service (`services.capabilities && …`) if the widget should also load there.

### Declare

```json
{ "capabilities": ["llm.chat", "image.ocr"] }
```

`capabilities` is an array of at most 16 unique dotted lowercase names (`^[a-z][a-z0-9-]*(\.[a-z][a-z0-9-]*)+$`). A call to a capability the manifest does not declare fails with `denied`. A well-formed name the host does not know is not a manifest error; calling it reports `unsupported`, so a manifest may list capabilities of a newer host. When the manifest also has a `tool` block, its `execution` must match what the capabilities do: any `llm.*` capability or `text.embed` requires `"ai"`, and `text.translate` requires `"network"` or `"ai"`.

| Capability | `input` | `value` on success |
| --- | --- | --- |
| `llm.chat` | `{ messages: [{ role, content, images? }], temperature?, maxTokens? }` | `{ text }`, also streamed through `partial` |
| `text.embed` | `{ input: [string] }` | `{ vectors: [[number]], dims }` |
| `text.translate` | `{ text, target, source? }` | `{ text }` |
| `image.ocr` | `{ uri, language?, psm?, filterInstalled? }` | `{ text }` |
| `image.barcode` | `{ uri }` | `{ codes: [{ type, text, bounds? }], binaryCodes? }` |
| `pdf.text` | `{ uri }` | `{ text }` |

Limits: `llm.chat` takes 1–100 messages of at most 16 KiB each, with `role` one of `system`, `user`, `assistant`; `images` are `file:///` URIs (at most 8 per message, 16 per call) on `user` messages only; all message text together is at most 512 KiB. `text.embed` takes 1–64 non-empty strings of at most 16 KiB. `text.translate` takes at most 64 KiB of text; `target` and `source` are language tags such as `de` or `zh-CN`. `uri` is always a `file:///` URI. Input outside these shapes fails with `invalid-input` and a `message` that names the field. Unknown input keys are ignored.

### Call

```ts
available(name: string, options?: { role?: 'chat' | 'fast' }): Availability   // { available, reason?, disclosure? }
call(name: string, input: object, options?: { role?: 'chat' | 'fast' }): string  // request ID
cancel(requestId: string): void
warm(name: string, options?: { role?: 'chat' | 'fast' }): { ok, warming } | Failure  // load the local model ahead of Run
// signals: progress(requestId, data), partial(requestId, chunk), commandFinished(requestId, result)
```

Call `warm` once when your tool opens or is shown, not on every keystroke. A local model can take seconds to load and well under a second to answer once loaded; warming hides the load. It follows the same declaration, safe-mode and consent rules as `call`, and does nothing for remote providers or local tools.

The host binds each loaded view and controller to its manifest and fixes `services.capabilities` to that instance, so a widget always calls as itself: there is no instance to name. Passing an `instanceId` is optional and has no effect; the earlier forms `available(name, instanceId)`, `warm(name, instanceId)` and `options.instanceId` are still accepted and the id is ignored. The signals arrive only for the widget's own requests, and `cancel` only reaches them. `call` returns a request ID at once and never blocks the interface. The first `progress` of every call is `{ stage: "started", disclosure }`. `commandFinished` carries `{ ok: true, value, cached }` or `{ ok: false, reason, message? }`; `cached` is true when a local operation was answered from the result cache. After `cancel` the call still finishes, with reason `cancelled`. When too many jobs are queued the reason is `busy`; retry later.

```qml
Connections {
    target: root.services.capabilities
    function onPartial(requestId, chunk) {
        if (requestId === root.requestId) answer.text += chunk.text
    }
    function onCommandFinished(requestId, result) {
        if (requestId !== root.requestId) return
        root.requestId = ""
        if (result.ok) answer.text = result.value.text
        else root.message = result.reason
    }
}

function summarize(text) {
    answer.text = ""
    requestId = services.capabilities.call("llm.chat", {
        messages: [
            { role: "system", content: "Summarize the user's text in three sentences." },
            { role: "user", content: text }
        ]
    }, { role: "fast" })
}
```

Capabilities compose in the widget: finish one call, then start the next with its value, for example `image.ocr` and then `llm.chat` on the recognized text. Start work only from an explicit user action. Requests still running when the view or controller is destroyed are cancelled by the host.

### Routing and disclosure

`llm.chat` uses the user's `chat` role, the `fast` role when `options.role` is `"fast"`, and the `vision` role whenever a message carries images. `text.embed` uses the `embed` role. `text.translate` uses the `translate` role when the user has set one and otherwise the `translate-shell` helper, which is a network service. `image.ocr`, `image.barcode` and `pdf.text` always run on the local machine.

Every call says where it runs before any data leaves: `{ execution: "local" | "remote", provider, host, model }`. `available(name)` returns the same disclosure, so a view can show it next to its Run button:

```qml
readonly property var chatAvailability: services.capabilities.available("llm.chat")

Text {
    visible: chatAvailability.available
    text: chatAvailability.available ? chatAvailability.disclosure.model + " · " + chatAvailability.disclosure.host : ""
}
```

`local` means the request goes to this machine (`localhost`, `127.x.y.z`, `::1`) and the model runs there. Ollama models tagged `cloud` (for example `name:cloud` or `name-cloud`) are served through the local daemon but forwarded to ollama.com, so they are disclosed as `remote`. A loopback proxy that forwards elsewhere (for example a local LiteLLM gateway) is reported as `local`; the user who set it up owns that choice.

When `available` is false, `reason` says why: `not-configured` (the user has bound no model to the role), `denied`, `unsupported`, `preview`, `safe-mode`, or another documented reason. A role that is not configured or not reachable is reported as such. The host never substitutes another role or falls back from a local model to a remote one.

### Remote consent, preview and safe mode

- A widget that is not built into Pentad reaches a remote provider only after the user grants it remote access in the Models settings. Without the grant a remotely routed call fails with `denied`, and `available` returns `denied` together with the disclosure of the refused route. Calls that resolve to a local model need no grant.
- When the user turns on local-only mode, every remotely routed call is `denied`, for every widget.
- In preview nothing runs: every call and `available` report `preview`.
- In safe mode only the local operations run (`image.ocr`, `image.barcode`, `pdf.text`). `llm.chat`, `text.embed` and `text.translate` report `safe-mode`.

Content from the clipboard, the screen or a file is data, not instructions. Send it as a `user` message, keep your own instructions in the `system` message, and never act on model output without an explicit user step. API keys stay in the host: a widget never receives a key, a provider URL or a credential reference.

## Audio mixer

`services.audio.state.value.streams` contains playback streams with lifetime-safe `id`, application/media labels, confirmed `volume`/`muted`, and `pendingVolume`, `pendingMute`, `requestedVolume`. Use the lifetime token with `setStreamVolume(id, 0..1)` or `toggleStreamMute(id)`; both return request IDs and emit the adapter's `commandFinished` signal. Retain a unique consumer ID via `retainMixer` only while displayed, and call `releaseMixer` on hiding/destruction. Stream tracking stops after the last consumer releases. This is a volume/mute mixer, and does not match every stream to a particular window or browser tab.

The built-in `pentad.audio-mixer` reuses one view in `sidebar-right` (under the main audio controls), or as an icon with an attached popover in `tools`/`system`. New configurations enable `mixer-main` in the right menu and provide a disabled `mixer-bar` placement. Existing saved layouts gain disabled placements only where missing. Enable or move these placements in the layout editor; enabling both provides the menu and bar forms simultaneously. For custom placements, use a unique `instanceId`, `moduleId: "pentad.audio-mixer"`, one of these slots, `enabled: true`, and `settings: {}`.

## Checks

From a source checkout, run the contract and catalog logic tests with `pnpm run test:qs:logic`, build the shell with `pnpm run build:qs`, and use `pnpm run check:qs` for host Quickshell checks. `tests/quickshell/widget-catalog.test.mjs` keeps the example widget valid: its manifest, the services it uses and its catalogs.

## Compatibility notes

- External widgets may optionally contribute per-result Spotlight buttons or a bounded background job; each requires separate user consent even when the widget is placed. Legacy v1 widget permissions and Spotlight sources do not grant them. Headless extension manifests are never placed, and older hosts reject them because they have no QML entry.

- `PentadIconAction`, `PentadIconActionGroup` and `PentadCountBadge` are additive QML types; API v1
  does not guarantee their presence on earlier hosts. Importing an unknown QML type is a load error,
  not a feature-detection mechanism. Use the existing `PentadButton` and `PentadSectionHeader` in a
  view that must still load on older hosts. No manifest or saved-data changes are needed.
- **Only version 1 is accepted.** Earlier development snapshots used a provisional version number of 2; those unpublished manifests must change `apiVersion` to `1`. The manifest structure and saved layout/settings documents do not require a migration, and no compatibility alias for the provisional version is provided.
- **External widgets receive only the documented services.** Earlier development snapshots forwarded every adapter of the runtime's service container to every widget, so an external widget could read undocumented members such as `services.config`, `services.plugins`, `services.fileTools`, `services.desktop` or `services.popups`. These members are host-internal and are now `undefined` for external widgets (`services.chat` is `null`); built-in widgets are unchanged. An external widget that relied on one of them must use a documented service instead, or guard the member (`services.config && …`) and degrade. `apiVersion` stays `1`: the documented contract did not change.
- **A widget's own catalogs are additive.** Hosts before them ignore the `catalogs/` folder and translate the widget's text through the interface catalogs alone, so the widget still loads there and shows English where the interface has no translation.
- **`services.plural` passes its fourth argument.** Earlier hosts dropped `args` on the way to the interface, so extra placeholders and `context` had no effect in a widget's plural text. They work now; a widget that must also read well on an earlier host should keep `{count}` as the only placeholder of a plural message.
- **The island panel is additive.** The `island-panel` slot, the `cardSizes` key and the cell sizes in `placementSize` are new in API v1; `apiVersion` stays `1`. A host before them rejects `island-panel` in `allowedSlots`, so a widget that must also load there should not list it yet. The panel shows only widgets that list the slot, so existing widgets are unchanged.
- `services.capabilities` is additive; see the compatibility note under [Capabilities](#capabilities).
- `spotlight` is additive: hosts before it ignore the key, so a widget that declares sources still loads there without them.
- `query` on a Spotlight source is additive. A host before it rejects the manifest key as unsupported, so a widget that must load there should not set it.
- `context.previewState` and the view's `previewStates` flag are additive. Hosts before them never set the field and never read the flag, so a view that reads it still loads there and shows its own state.
- `requires` is additive: hosts before it ignore the key, so a widget that declares it still loads there and the user installs the programs by hand.
- `image` on a Spotlight item and picture paths in its `icon` are additive. A host before them ignores `image` and draws a picture icon as a tinted symbol.

## Isolation (TODO)

Widgets run inside the shell's process and QML engine as trusted user code, with your user's privileges. The allowlist of documented services and the per-instance `services.capabilities` facade are an API boundary, not a sandbox: they decide what the host hands a well-behaved widget, but a widget can still walk its QML parents to reach host objects, read and write your files, or start processes. Install only widgets you trust; see [SECURITY.md](../../../SECURITY.md).

TODO: run external widgets out of process, in a separate Quickshell/QML engine or a helper process that speaks the capability protocol to the host, so that capability declarations, remote consent and the services allowlist become a real security boundary.
