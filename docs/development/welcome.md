# Welcome tour

On a fresh start Pentad opens a short tour over a scrim: the interface language, the look (dark, light or automatic and the accent), keyboard layouts and the clock, the four keys worth knowing, and a last card with Open Settings and Start using Pentad. Skip leaves at any time.

- The card is `features/welcome/WelcomeCard.qml`, the window `shell/WelcomeWindow.qml`, the start check `shell/WelcomeHost.qml` and the steps `logic/welcome.mjs`.
- Each step shows the Settings window's own fields (looked up in the settings catalog by key) and the Input page's keyboard panel, saved through the settings controller as they change. Leaving early keeps what was already chosen.
- It opens by itself only when `interface.json`, `theme.json` and `layout.json` have all been read and none of them exists yet, so a setup from before the tour never sees it. Finishing or skipping writes `"welcomed": true` to `interface.json`.
- Settings → About → Show the welcome tour opens it again. Preview and safe mode never open it by themselves.
- `pentad doctor` and `pentad setup` stay the tools for moving from another shell; the tour runs inside Pentad once it is already started (see [switching to Pentad](setup.md)).
