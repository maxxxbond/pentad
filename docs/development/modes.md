# Modes

Settings → Modes holds up to twelve personal modes. Work restores the Classic layout;
Play and Study use Quiet with automatic Do not disturb. All three are editable, and none
needs an installed app or a picture chosen in advance. Modes are separate from
[game mode](game-mode.md), which reacts automatically to a game.

A mode can change the wallpaper, widget arrangement and Do not disturb, and open up to
twelve installed apps. Each part can be left unchanged. The editor offers bundled icons,
the existing file picker, built-in and saved layout presets, and installed desktop entries.
Editing an active mode changes its next activation. Remove is unavailable for the active
mode; turn it off first. Duplicate creates an independent mode.

The control center's Modes tile opens a choice with Off first. The tile is offered in Edit
grid, initially hidden to preserve the existing grid. Spotlight's command search (`>`)
offers “Work mode”, the other saved names and “Turn off mode”.

## Documents and ownership

`$XDG_CONFIG_HOME/pentad/modes.json` is a schema version 1 document:

```json
{
  "schemaVersion": 1,
  "items": [
    {
      "id": "study",
      "name": "Study",
      "icon": "material/coffee-symbolic.svg",
      "wallpaper": "",
      "layout": "quiet",
      "dnd": "on",
      "apps": []
    }
  ]
}
```

IDs are stable and unique; names are unique without case and have at most 48 characters.
Only `id` and `name` are required for an item. Icon defaults to the first bundled choice;
wallpaper and layout default to `""`, DND to `"leave"`, apps to `[]`. Wallpaper is an absolute
or `~/` picture path. Layout is a built-in or saved preset ID. DND is `leave`, `on` or `off`.
Apps are desktop IDs with the `.desktop` suffix, never executable commands. An empty list
of modes stays empty. An invalid document is preserved and changes are unavailable until
it is repaired; it is never replaced with defaults on a save.

`$XDG_STATE_HOME/pentad/mode-state.json` stores `activeId`, the original `snapshot`, the
values the mode `set`, its temporary DND `policy`, and an optional `pending` journal.
Config writes this through `pentad-files.py` with revision checks, an atomic rename and
0600 permissions, just like its other state documents. Config watches both documents.
Preview and safe mode neither write, probe resources, nor launch apps. `services.modes`
is withheld from widget facades, like snippets; it is not an external widget API.

The first activation snapshots the complete wallpaper document, the layout's widgets and
the saved DND switch. Switching directly to another mode retains that **original** snapshot.
Before applying the next mode, parts owned by the previous mode return to the snapshot;
the next mode's explicit choices then apply. If a part differs from what the previous mode
set, it is a hand edit and stays unless the next mode explicitly changes that part.

Off restores only parts whose current value still equals what the mode set. Wallpaper
comparison includes per-display choices, rotation and fill. Layout comparison includes
widget settings and placements but does not touch other layout preferences or saved
presets. A change to one part does not prevent the other parts from returning. Apps
always remain open.

## Write-ahead recovery

`logic/modes.mjs` builds a journal with before/after steps and the next committed state.
`services/Modes.qml` persists it **before** any desktop change, then performs one effect
at a time through Wallpaper, Config and Notifications. It commits the next state last.
It never writes another service's files directly.

After a crash or restart, each step compares the current value with both sides: the before
value can advance, the after value has already completed, and any third value is kept as a
competing edit. This also handles a successful write whose reply was lost. A write failure
stops the operation, reloads the relevant documents and leaves the journal recoverable.
Try again resumes it; startup tries once. There is no background retry loop. A failed
journal write has no side effects. An invalid state file blocks changes rather than
inventing a new snapshot. An active ID removed by a hand edit remains recoverable with Off.

Missing pictures, presets and apps are skipped independently and named in the Modes
panel, control center choice and `mode list`. Problems also enter the notification center;
the remaining parts still apply. A conflicting value found during recovery is reported as
Changed by you. A missing `gtk-launch` is reported as skipped apps.

## Do not disturb

`on` adds the automatic reason `mode` through `notification-focus.mjs`, like a focus
session, and does not change the saved switch. `off` adds no reason and temporarily pauses
the saved switch through the notification controller. Other automatic reasons (focus
session, fullscreen, sharing, schedule, game) remain independent. Ending the mode releases
its overlay, revealing the current saved switch again, including edits made during an
earlier mode.

A manual notification switch change releases the overlay through a journal and relinquishes
ownership of DND. Modes waits for that saved-switch edit to reach the notification archive
before committing, so restart cannot lose it. An in-flight notification history save finishes
first; the mode then uses that same writer. The overlay stays in effect until the archive
write succeeds. Switch requests under an active overlay are queued while Modes is busy
or reloading settings. The notification archive always carries the saved switch, never the temporary
pause or automatic reason.

## Apps and backups

The existing application index and window-class matching from Spotlight identify apps
that already have windows, including windows on other workspaces. Modes leaves existing
windows alone and launches missing ones through bounded `gtk-launch -- DESKTOP_ID`
argument arrays (`tools/pentad_modes.py`). It never closes apps or moves windows.

An activation claims its launches by committing the journal first. Recovery never replays
launches: if the shell crashes after that claim but before launching, some apps may remain
closed. This at-most-once choice avoids duplicate windows after a restart. Turning the mode
off and on explicitly tries again.

Backups include mode definitions and their pictures, with paths remapped on restore.
The active mode snapshot stays on this computer and is excluded from backups.

## CLI and IPC

```text
pentad mode                  # list
pentad mode list --json       # active ID, pending/error/skipped status and saved modes
pentad mode Work              # ID, original name or translated name; quote names with spaces
pentad mode off
pentad mode retry             # resume an unfinished journal
```

The launcher retains `--development` / `--path` handling. `pentad_modes.py payload` encodes
names as JSON, so quotes and shell metacharacters stay data. It sends IPC command `modes`
with `{ "action": "list" }`, `{ "action": "on", "name": "Work" }`, `{ "action": "off" }`
or `{ "action": "retry" }`. Changes reply `accepted` when queued, not when saved. List
reports the eventual state and skipped parts. CLI does not edit documents offline.

## Verification

`tests/quickshell/modes.test.mjs` covers document validation, exact restoration, hand edits,
mode-to-mode transitions, each crash boundary, missing resources, app matching and commands.
`modes-service.test.mjs` executes the adapter's actual JavaScript against Config-shaped
fakes, including real Config parsing, failed writes, lost replies and DND archive ordering.
Notification tests cover temporary pauses and independent automatic reasons. CLI tests in
`tests/tooling/test_modes_cli.py` use fake IPC and launchers only.

The `quickshell/tests/modes.qml` fixture uses fake services for write ordering, switching,
restore, conflicts, retry, manual DND, startup recovery and editor construction. Reviewers
run it in the isolated headless harness. Also check the editor, file-picker cancel, add,
duplicate, remove, application chips, Settings search, Spotlight dispatch and control-center
open/back/outside/Escape behavior. Check English and Ukrainian, dark/light, reduced motion,
long names and empty/missing resources at scales 1, 1.25, 1.5 and 2. UI behavior is not
established by model tests or a scratch build.
