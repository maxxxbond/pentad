# Session restore

`services/SessionRestore.qml` (`services.sessionRestore`), set by `interface.sessionRestore` (`off`, `ask` (default),
`auto`; Settings → Session → Restore apps).

- **Saving.** A minute after Hyprland's window list last changed, `tools/pentad_session.py save` reads
  `hyprctl -j clients` and, per process that owns windows, the command that started it (`/proc/<pid>/cmdline`, or
  `flatpak run <FLATPAK_ID>` for Flatpak apps) and the workspace of each of its windows. Special workspaces, Pentad,
  Quickshell and Pentad's helpers are left out. The delay keeps the windows closing during a logout from overwriting
  the session, and an empty save keeps the previous file. The file is `$XDG_STATE_HOME/pentad/session.json` (mode 600).
- **Restoring.** Four seconds after start-up, if the desktop has no windows (a fresh login, not a shell reload),
  `ask` posts a notification with a Restore button (`notify-send --wait --action`) and `auto` restores at once. Each
  saved command starts once; for 45 s new windows are matched by class, in order, to the saved windows and moved to
  their workspaces with `services.hyprland.dispatchMove` (named workspaces as `name:<name>`). Apps that restore their
  own windows (browsers) keep doing so; their windows still land on the saved workspaces.
  The helper answers the start-up `load` with the session only once per login (a marker in `$XDG_RUNTIME_DIR` named
  after the Hyprland instance), so restarting Pentad later on an empty desktop neither asks again nor reopens anything.
- What it cannot do: reopen documents or tabs an app does not restore itself, or tell apart windows of one app that
  appear in a different order than they were saved.
