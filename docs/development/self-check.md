# Setup check

Pentad checks by itself whether its features work on this computer and says so once, with a button to fix it. The same list, in Settings → Setup check and on the welcome tour's "What Pentad can do" step, shows every feature with its key.

- The rules and words are `logic/self-check.mjs`, the service `services/SelfCheck.qml`, the list `features/settings/SettingsSetupCheck.qml`, the helper `tools/pentad_selfcheck.py`.
- `CAPABILITIES` in `logic/self-check.mjs` names the features: their shortcuts (`logic/hotkeys.mjs`), their rows of `pentad doctor` (`FEATURES` in `tools/pentad_doctor.py`) and the folders they save to. Add a feature there; a test checks that the names exist.

## What it finds

| Problem | Source | Fix |
| --- | --- | --- |
| Another shortcut holds a Pentad key | the plan in `services/Hotkeys.qml` | Use the key for Pentad, as Settings → Shortcuts does |
| Alt+Tab is not bound to Pentad | Hyprland's binds | None; the row names `pentad setup` |
| A program is missing | the doctor's features | Install, through the widget installer (`pacman`, one password) |
| Pentad cannot save to a folder: a file in the way or no write access | the helper, for screenshots, recordings and game clips | Check again |
| Key bindings call another desktop shell that does not run (`OTHER_SHELLS` in the helper) | the helper, from the Hyprland config and the running processes | Check again; the row names the file |
| The keyboard layout is not the one saved in Settings | `hyprctl getoption` against `input.json` | Use the one in Settings, or keep the current one |

Only what the person set in Pentad is compared for the layout, and a shortcut they turned off is their choice. The helper creates nothing to test a folder, and a link that leads nowhere is the person's own arrangement, so it is not a problem here. A helper that does not answer raises no alarm.

## When it speaks

- The helper runs 20 seconds after start-up, again when the list opens and after a fix. Nothing polls. Shortcuts are read by Hotkeys anyway, so a key that is taken later is noticed at once.
- Only what a person misses at once is worth a notification (`notify`); the rest waits in the list. The clips folder is told only while instant replay is on. Several new problems make one notification that opens the list.
- Each problem is told once. `setupSeen` in `interface.json` holds what was told, also across restarts; a problem that went away and came back is told again. What the list has shown is not told again either.
- It waits for the welcome tour and for a game to end. `setupNotices` in `interface.json` (Settings → Setup check → Tell me about setup problems) turns the notifications off.
- Nothing is changed or installed without a press. Preview and safe mode check nothing.
