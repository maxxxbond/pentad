# Focus sessions and screen time

`services/FocusSessions.qml` (`services.focusSessions`) with the rules in `logic/focus-session.mjs`.

- **Sessions.** `start(minutes)` (15, 25, 50 or 90; the default is `interface.focusLength`) runs a focus block, then
  a 5-minute break. `stop()` ends either. While the block runs, `services.notifications.focusSession` is true, which
  `logic/notification-focus.mjs` turns into the automatic Do not disturb reason `focus-session` (snoozable like the
  others, never saved). The island shows the block and the break with their countdown; clicking it ends them.
  Notifications mark the end of each phase. The session lives in memory only.
- **Entry point.** The organizer under the calendar has a third tab, Focus (`features/system/FocusPanel.qml`): the
  length picker, Start/Stop and today's screen time.
- **Screen time.** Every 30 s, and whenever the focused window changes, the time since the last sample goes to the
  app that had the focused window (its Hyprland class), unless no input came for three minutes (an idle inhibitor,
  such as a playing video, counts as presence). A sample counts for at most two minutes, so a suspend never adds hours.
  Totals per day live in `$XDG_STATE_HOME/pentad/screen-time.json`, written every five minutes and on exit, and are
  kept for 14 days. `interface.screenTime = false` stops counting. Nothing leaves the machine.
