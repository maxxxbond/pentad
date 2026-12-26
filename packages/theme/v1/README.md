# Pentad theme v1

A theme folder holds `pentad-theme.json`, described by `theme.schema.json`:

```json
{
  "schemaVersion": 1,
  "id": "example.evening",
  "name": "Evening",
  "theme": { "appearance": "dark", "accent": "#A695BD", "palette": "own" }
}
```

Only appearance (dark/light/auto), accent (six-digit hex), palette
(own/wallpaper), fontFamily and motionStyle (jelly/smooth) are accepted.
A font is applied only when Qt lists it as installed. All other theme-document
keys are excluded, including commands, paths, app integration, schedules and
reduced motion. Existing accessibility choices stay with the person.

Settings → Catalog installs data under `$XDG_CONFIG_HOME/pentad/themes/<id>/`.
Apply uses Config validation and revision checks, with Undo of the previous look.
Remove leaves the current look in place. Dusk and Daylight are small original
GPL-3.0-only examples. See [Catalog](../../../docs/development/catalog.md).
