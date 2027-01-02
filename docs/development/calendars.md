# Calendars and reminders

Settings → Date & time → Calendars subscribes to calendars that live elsewhere: ICS links (a `webcal://` or `https://…/something.ics` address that a service publishes) and CalDAV accounts (Nextcloud, Fastmail, iCloud, Radicale, Baïkal and others). Their events appear in the calendar of the control center, each calendar in its own colour, and a notification appears before an event starts. Subscriptions are read-only. Creating, editing and deleting an event in Pentad Calendar changes only its local calendar; it does not write to an ICS link or CalDAV account.

The page is `features/settings/SettingsCalendars.qml`, the service `services/Calendars.qml`, the rules `logic/calendars.mjs` and the helper `tools/pentad_calendar.py`.

## What is stored where

`~/.config/pentad/calendars.json`:

```json
{
  "schemaVersion": 1,
  "sources": [
    { "id": "work", "kind": "caldav", "label": "Work", "url": "https://cloud.example/remote.php/dav", "user": "max", "color": "#4FA3F7", "enabled": true },
    { "id": "holidays", "kind": "ics", "label": "Holidays", "url": "webcal://example.org/holidays.ics", "user": "", "color": "#F2C94C", "enabled": true }
  ],
  "reminders": true,
  "defaultReminder": 10
}
```

- A CalDAV password goes to the desktop keyring (Secret Service, through `tools/pentad_secrets.py`) as `secret://pentad/calendars/<id>` before the calendar is saved, and is removed with it. It only travels on the helper's stdin, never in argv or a file.
- A private ICS link usually carries its own key in the address, so treat `calendars.json` like any other private file.
- A link with a user name becomes a CalDAV account, unless it is a `webcal://` link or ends in `.ics`. The CalDAV address may be the calendar itself or the server's root; the helper finds the calendars from the current user principal and its calendar home.
- Fetched events are kept in memory only.

## Compact and desktop views

The control center keeps the compact month with the day's events below it. Select an event to open the desktop planner, or the count next to it to open that day's agenda.

In the desktop Month view, a dot beside a date means that events are present even when their names cannot fit. Select the date or the overflow count to open the day agenda. In Week view, tightly packed overlapping events share a count at their time range; select it to open the day's agenda at the first event in that group. A short appointment's time marker stays at its real start; its click target can be larger. A fall-back week shows the repeated hour twice with UTC offsets. Other days in that week skip the extra row. On smaller windows, search and calendar sources are behind the search button rather than squeezing the planner beside open event details. Use Tab to enter the dates and arrows to move between dates; Home and End reach the week edges. Activate a focused date to open its agenda from the main grid or jump to it from the calendar list.

## Shared desktop planner views

[Pentad Calendar](https://github.com/maxxxbond/pentad-calendar) owns the seven portable planner view files listed in `quickshell/features/calendar/calendar-ui-v1.json`. The Shell includes an offline, GPL-3.0-only snapshot of that source revision and adapts only the component and theme imports to its host modules. The workspace and sidebar remain host-specific because their services, localization and navigation differ. The editor keeps Save and Cancel outside its scrolling form, so they do not disappear below long notes on a narrow window.

Update shared views in Calendar first, then refresh the pinned source revision and both sets of SHA-256 digests in Shell. The offline test `tests/quickshell/calendar-owner.test.mjs` rejects independent edits to these views; it reverses the two local import adaptations and validates the original source digest too. There is no runtime download and no new dependency. Original authorship and GPL-3.0-only licensing are retained; Calendar's origin is documented in its `NOTICE.md`.

## Local calendar

Local entries use the existing revision-checked `$XDG_STATE_HOME/pentad/organizer.json` (by default `~/.local/state/pentad/organizer.json`), alongside tasks and the selected tab. Existing version 1 files without `localEvents` open with an empty local calendar. Up to 256 series are stored. No account, external application or network access is required.

A local series has `uid`, `title`, `allDay`, `start`, `end`, `note`, `repeat` and `reminderMinutes`. For all-day events both dates are civil `YYYY-MM-DD` dates; the end is **exclusive** (March 21 through March 22 is stored as March 21–23). Timed dates require an explicit offset and are saved as UTC instants. Daily, weekly and monthly repeats follow the device's local civil clock; shorter months skip missing dates and spring-forward skips nonexistent times. A timed repeat keeps its elapsed duration; an all-day repeat keeps its number of calendar days. There are no per-instance overrides, named event time zones, recurrence end dates or arbitrary recurrence rules for local events. Edit/delete always applies to the **whole series**. Recurring entries may span at most 31 calendar days; browsing expands only the visible interval, not the entire history.

Closing a changed form or requesting a normal window close first offers to keep editing or discard it. Forced termination cannot be intercepted. Calendar dates and local times that cannot be read identify the affected field. If an event changes while you edit it, compare the latest values before reapplying your edits. Fields you did not touch keep the latest values; applying that decision does not save until you press Save again. A refreshed subscription updates open details for a matching event; if that occurrence is removed, the details close rather than leaving a stale record on screen.

`Organizer.saveLocalEvent(input)` (omit the UID for create; provide an existing local UID for edit) and `removeLocalEvent(uid)` return a request ID. Wait for its matching `commandFinished(id, result)`: a successful file write returns `{ ok: true, uid }`; a stale revision, read-only store, busy save or invalid input returns a failure instead of confirming the edit. The organizer's combined grid has one row per overlapping occurrence. Only local rows carry `editable: true` and a non-empty `localUid`; fetch the original entry by that UID before editing a repeating event.

## Fetching

The service runs `pentad_calendar.py` with one JSON request on stdin when the list changes, at start and every 15 minutes, for three months back and a year ahead. One fetch reads every enabled calendar; a calendar that fails keeps the events it showed and reports why (sign-in failed, offline, not a calendar, keyring locked), and the organizer marks it as unavailable.

The helper understands what calendars commonly publish: folded lines, `TZID` time zones, `DTEND` or `DURATION`, all-day events, `RRULE` with `DAILY`, `WEEKLY`, `MONTHLY` and `YEARLY`, `INTERVAL`, `COUNT`, `UNTIL`, `BYDAY` (including "last Friday") and `BYMONTHDAY`, `EXDATE`, moved occurrences (`RECURRENCE-ID`), cancelled events and `VALARM` triggers relative to the start. Responses over 10 MB are refused, as is anything that is not `http`, `https` or `webcal`.

## Reminders

Every half minute the service looks for reminder moments that passed since the last look: the calendar's own alarms, or, for timed events without one, the default reminder (0 turns it off). Each sends one notification from the app "Calendar" with the title and "In 10 min · Room 1". A moment more than ten minutes late (after a suspend) or for an event already started is skipped, nothing is sent for moments before Pentad started, and a reminder is never repeated after a refresh. "Remind me of events" turns them all off.

A local event uses its own explicitly chosen lead time (0 = at the start; null = off), independent of a subscription's default. All-day local reminders count back from local midnight. The same scheduler and “Remind me of events” switch apply even if the drawer is closed or looking at a different month. Local calendar data reaches neither the fetch helper nor the keyring.

Preview mode shows sample events and never reaches the network. Preview and safe mode do not persist local edits or send desktop reminders.
