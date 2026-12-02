# Calendars and reminders

Settings → Date & time → Calendars subscribes to calendars that live elsewhere: ICS links (a `webcal://` or `https://…/something.ics` address that a service publishes) and CalDAV accounts (Nextcloud, Fastmail, iCloud, Radicale, Baïkal and others). Their events appear in the calendar of the control center, each calendar in its own colour, and a notification appears before an event starts. Pentad only reads; it never creates or changes events.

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

## Fetching

The service runs `pentad_calendar.py` with one JSON request on stdin when the list changes, at start and every 15 minutes, for three months back and a year ahead. One fetch reads every enabled calendar; a calendar that fails keeps the events it showed and reports why (sign-in failed, offline, not a calendar, keyring locked), and the organizer marks it as unavailable.

The helper understands what calendars commonly publish: folded lines, `TZID` time zones, `DTEND` or `DURATION`, all-day events, `RRULE` with `DAILY`, `WEEKLY`, `MONTHLY` and `YEARLY`, `INTERVAL`, `COUNT`, `UNTIL`, `BYDAY` (including "last Friday") and `BYMONTHDAY`, `EXDATE`, moved occurrences (`RECURRENCE-ID`), cancelled events and `VALARM` triggers relative to the start. Responses over 10 MB are refused, as is anything that is not `http`, `https` or `webcal`.

## Reminders

Every half minute the service looks for reminder moments that passed since the last look: the calendar's own alarms, or, for timed events without one, the default reminder (0 turns it off). Each sends one notification from the app "Calendar" with the title and "In 10 min · Room 1". A moment more than ten minutes late (after a suspend) or for an event already started is skipped, nothing is sent for moments before Pentad started, and a reminder is never repeated after a refresh. "Remind me of events" turns them all off.

Preview mode shows sample events and never reaches the network.
