# Layout document v1

`layout.schema.json` describes `$XDG_CONFIG_HOME/pentad/layout.json` (or `~/.config/pentad/layout.json`) for editors that read JSON Schema, so hand edits get completion and early checks. Point your editor at it, for example in VS Code:

```json
"json.schemas": [{ "fileMatch": ["**/pentad/layout.json"], "url": "./packages/layout/v1/layout.schema.json" }]
```

The shell's parser (`quickshell/logic/config.mjs`) is the authority: keys the schema does not list are kept, and a document the shell refuses is reported in Settings. A widget's own settings are declared in its manifest (`settingsFields`), so the schema checks only the placement keys that start with `_`. To change the layout while the shell runs, `pentad layout` is safer than a hand edit; see [Edit the layout from a terminal](../../../docs/development/widgets.md#edit-the-layout-from-a-terminal).
