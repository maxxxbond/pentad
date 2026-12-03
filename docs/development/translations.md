# Translations

English is Pentad's language. How that English is worded is in [interface voice](voice.md). Every user-visible string is written in English in the code, and that English text is also the key under which a translation is found. Other languages live in catalogs in `quickshell/catalogs/`. A translation is optional: a language without a catalog, a message the catalog does not have and an empty translation all show the English text.

The language is the one chosen in Settings → Language. "Auto" (the default) follows the system language (`Qt.locale()` in the shell, `LANGUAGE`, `LC_ALL`, `LC_MESSAGES` or `LANG` in the command-line helpers) when a catalog for it exists, and English otherwise.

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
- External widgets get `services.text` and `services.plural` too (widget API v1).

### Manifests and the Settings catalog

`label`, `help`, `group` and option labels are English text. The host translates them through the catalogs when it shows them. Settings labels are at most 32 characters, in English and in every catalog.

### Command-line helpers

`tools/pentad_i18n.py` reads the same catalogs:

```python
text = Text.from_env(env)
print(text("Pentad doctor"))
print(text.plural(count, "{count} file", "{count} files"))
```

## Adding a language

1. Copy the structure below into `quickshell/catalogs/<code>.json`, where `<code>` is a language tag such as `de`, `pt-BR` or `zh_TW`.
2. Add `{ "code": "<code>", "name": "<the language's own name>" }` to `quickshell/catalogs/index.json`. Settings → Language lists the languages from this file.
3. Translate as many messages as you like. Anything left out stays English.
4. Run `node --test tests/quickshell/i18n.test.mjs tests/quickshell/settings-copy.test.mjs`.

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

To try a catalog in the command-line helpers before installing it, point `PENTAD_CATALOG_DIR` at the folder that holds it: `PENTAD_CATALOG_DIR=~/my-catalogs LANG=de_DE.UTF-8 pentad doctor`.

## Checks

- `tests/quickshell/i18n.test.mjs` tests the lookup, plurals, placeholders and language choice, and checks that every catalog is listed in `index.json` and is well formed.
- `tests/quickshell/settings-copy.test.mjs` checks the length of Settings labels in English and in every catalog.
- Tests use a pseudo-language that wraps translated text in brackets (`tests/quickshell/i18n-helpers.mjs`, `tests/tooling/pseudo_catalog.py`, and `translated` in the QML fixtures), so they show which text goes through the translation function without depending on a real language. A layout check with it also shows whether longer text still fits.
