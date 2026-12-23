# Translations

English is Pentad's language. How that English is worded is in [interface voice](voice.md). Every user-visible string is written in English in the code, and that English text is also the key under which a translation is found. Other languages live in catalogs: one JSON file per language. A translation is optional: a language without a catalog, a message the catalog does not have and an empty translation all show the English text.

| You want to | Go to |
| --- | --- |
| Translate Pentad on your own computer, with no source checkout | [Add a language on your computer](#add-a-language-on-your-computer) |
| Share a translation with everyone | [Contribute a language to Pentad](#contribute-a-language-to-pentad) |
| Translate a widget, yours or someone else's | [Translate a widget](#translate-a-widget) |
| Write code whose text can be translated | [Writing translatable text](#writing-translatable-text) |

A catalog can come from three places. For any text, the first one that has it wins:

1. For an external widget's own text: `catalogs/<code>.json` in the widget's folder.
2. Your folder: `~/.config/pentad/catalogs/<code>.json`.
3. Pentad's own: `quickshell/catalogs/<code>.json`.

The language is the one chosen in Settings → Language & region, which lists the languages Pentad ships and the ones in your folder, each by its own name, with a filter once the list grows. "Auto" (the default) follows the system language (`Qt.locale()` in the shell, `LANGUAGE`, `LC_ALL`, `LC_MESSAGES` or `LANG` in the command-line helpers) when a catalog for it exists, and English otherwise.

## Writing translatable text

### QML

```qml
text: services.text("Settings")
text: services.text("Open {name}", { name: app.name })
text: services.plural(count, "{count} file", "{count} files")
text: services.text("None", { context: "api key" })
```

- Write the whole sentence in English and put the changing parts in `{name}` placeholders. Do not build a sentence from translated pieces: word order differs between languages.
- `services.plural(count, one, other, args)` takes the two English forms; `{count}` is filled in. A catalog gives as many forms as its language needs.
- `context` separates two meanings of the same English text, such as "None" for an API key and "None" for a background. Use it only when a translation would differ.
- Logic modules (`quickshell/logic/*.mjs`) do not reach `services`. They take a translator (`services.i18n`, with `text`, `plural` and `keywords`) or a text function as an argument, and fall back to English when given none (`orEnglish()` and `english` in `logic/i18n.mjs`). Numbers and dates go through `decimal()` and `formatDate()` there, since the QML JavaScript engine has no `Intl`.
- External widgets get `services.text` and `services.plural` too (widget API v1), and may ship their own catalogs: see [Translate a widget](#translate-a-widget).

### Manifests and the Settings catalog

`label`, `help`, `group` and option labels are English text. The host translates them through the catalogs when it shows them. Settings labels are at most 32 characters, in English and in every catalog.

### Command-line helpers

`tools/pentad_i18n.py` reads the same catalogs:

```python
text = Text.from_env(env)
print(text("Pentad doctor"))
print(text.plural(count, "{count} file", "{count} files"))
```

## The catalog file

A catalog is one JSON file named after its language tag, such as `de.json`, `pt-BR.json` or `zh_TW.json`.

```json
{
  "name": "Deutsch",
  "locale": "de_DE",
  "plural": "one-other",
  "messages": {
    "Settings": "Einstellungen",
    "Open {name}": "{name} öffnen",
    "api key|None": "Kein Schlüssel",
    "{count} file": { "one": "{count} Datei", "other": "{count} Dateien" },
    "decimal mark|.": ",",
    "{month} {day}": "{day}. {month}",
    "{month} {day}, {year}": "{day}. {month} {year}",
    "date|March": "März",
    "short date|Mar": "März"
  },
  "keywords": {
    "page:sound": "Lautstärke, Lautsprecher",
    "item:dnd": "ruhe, stumm"
  }
}
```

- `locale` is the Qt locale used for the clock and calendar.
- `plural` names the plural rule: `one-other` (English, German and most others), `zero-one-other` (0 and 1 take the singular, as in French), `east-slavic`, `west-slavic` (Czech, Slovak), `polish` or `none` (Chinese, Japanese and others without plural forms). The forms a plural message gives are the CLDR categories the rule returns: `one`, `few`, `many`, `other`. A missing form falls back to `other`, then to English. Ask for a new rule in an issue if your language needs one.
- `"context|text"` is the translation of `text` for one context. Without it, the plain `"text"` translation is used.
- A translation may use only the placeholders of its English text. Plural forms may always use `{count}`.
- Keep tool names short: the tool drawer's tiles break lines between words only, so one word must fit a tile (about ten letters).
- `keywords` add search words to a Settings page (`page:<id>`) or row (`item:<key>`), separated by commas. The English label and the translated label are searched anyway.
- Dates: `date|<Month>` is a month name as it stands in a date ("5 March" in some languages is a different form than "March"), `short date|<Mon>` the short one, and the two `{month} {day}` messages set the order.

## Add a language on your computer

You do not need Pentad's source for this, and nothing in Pentad's own files changes.

1. Create the folder `~/.config/pentad/catalogs/` (`$XDG_CONFIG_HOME/pentad/catalogs/` when that variable is set).
2. Save your catalog there as `<code>.json`, in the format above. Give it a `name`: that is how Settings lists the language.
3. Open Settings → Language and choose it. With "Auto", Pentad picks it by itself when it matches the system language.
4. Translate as many messages as you like. Anything left out stays English. A saved change shows at once, with no restart.

A file for a language Pentad already ships does not replace the shipped catalog. It is laid over it: your messages win one by one, and the rest stay as shipped. That is the way to fix or complete a translation for yourself. The shipped catalog keeps its `locale` and `plural` rule.

The command-line helpers (`pentad doctor`, `pentad setup`) read the same folder. A file that is not valid JSON, or has no `messages`, is ignored.

To find the English text to translate, copy the keys of a shipped catalog from [`quickshell/catalogs/`](../../quickshell/catalogs/): every catalog there is keyed by the same English text.

## Contribute a language to Pentad

Once your catalog reads well, share it:

1. Put the file in `quickshell/catalogs/<code>.json`.
2. Add `{ "code": "<code>", "name": "<the language's own name>" }` to `quickshell/catalogs/index.json`. Settings → Language lists the shipped languages from this file.
3. Run `node --test tests/quickshell/i18n.test.mjs tests/quickshell/settings-copy.test.mjs`. The first checks that the catalog is well formed and uses only the placeholders of its English text; the second that Settings labels fit.
4. Open a pull request. A partial translation is welcome: missing text stays English.

To try a catalog in the command-line helpers from another folder, point `PENTAD_CATALOG_DIR` at the folder that holds it: `PENTAD_CATALOG_DIR=~/my-catalogs LANG=de_DE.UTF-8 pentad doctor`.

## Translate a widget

An external widget carries its own translations, so its author and its users can add a language without Pentad knowing the widget. The catalogs sit in the widget's folder:

```text
~/.config/pentad/plugins/example.greeting/
├── manifest.json
├── View.qml
└── catalogs/
    ├── de.json
    └── pt-BR.json
```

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

- The keys are the widget's English text: what its view passes to `services.text` and `services.plural`, and the `name`, `label`, `help`, `group` and option labels of its manifest.
- `messages` is required. `plural` names the plural rule and defaults to `one-other`. `name`, `locale` and `keywords` are not used in a widget catalog.
- The file is named after the code of the interface language, the one Settings → Language shows as chosen. Pentad reads the widget's catalog only while the interface runs in that language, so a language new to Pentad also needs an interface catalog, even a short one: see [Add a language on your computer](#add-a-language-on-your-computer).
- Text the widget's catalog does not have is looked up in the interface catalog, so common words such as "Settings" may already be translated. What neither has stays English.
- A widget's catalog never changes Pentad's own text or another widget's.
- Restart Pentad after editing a widget's catalog.

To add a language to someone else's widget, write the file, try it in your copy under `~/.config/pentad/plugins/`, and send it to the widget's author. The complete example is [`examples/greeting`](../../packages/widget-api/v1/examples/greeting/).

## Checks

- `tests/quickshell/i18n.test.mjs` tests the lookup, plurals, placeholders, language choice and the layering of a user's catalog, and checks that every catalog is listed in `index.json` and is well formed.
- `tests/quickshell/widget-catalog.test.mjs` tests a widget's own catalog and keeps the example widget's catalogs complete.
- `tests/quickshell/settings-copy.test.mjs` checks the length of Settings labels in English and in every catalog.
- Tests use a pseudo-language that wraps translated text in brackets (`tests/quickshell/i18n-helpers.mjs`, `tests/tooling/pseudo_catalog.py`, and `translated` in the QML fixtures), so they show which text goes through the translation function without depending on a real language. A layout check with it also shows whether longer text still fits.
