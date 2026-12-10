# Phone link

Pentad talks to a paired phone through KDE Connect. Nothing is needed beyond KDE Connect itself (the
`kdeconnect` package, its daemon running, the phone paired in KDE Connect's own settings) and `busctl`.

- **Where.** The phone is a device, so it lives in the right panel: when a paired device is in reach, the
  first line of the device list (`features/system/DeviceBatteryList.qml`) shows it with its charge and
  the "Find my phone" and "Send clipboard" buttons (each only when the phone offers that plugin).
  Sending files to it is a destination: while something is dragged over the left drawer, the drop plan
  shows the phone beside "Keep in Stash" ([drag-and-drop.md](drag-and-drop.md)). The center panel no
  longer has a send card (2026-12-10).
- **Notifications** from the phone need nothing from Pentad: the KDE Connect daemon posts them to the
  desktop notification server, which is Pentad's, so per-app rules and do not disturb apply to them.
- **Service.** `services/Phone.qml` (`services.phone`, forwarded to built-in widgets) reads the device list
  once at start-up and then every ten seconds only while a consumer holds it (`acquire`/`release`; the
  right panel and the left drawer hold it while shown, each through `features/send/FileSender.qml`). `ring`, `sendClipboard` and `share(deviceId, uris, done)` run the
  matching KDE Connect plugin. Preview mode shows a sample phone and starts no process.
- **Helper.** `tools/pentad_phone.py` answers one JSON request (`list`, `ring`, `clipboard`, `share`) with
  `busctl --user` calls to `org.kde.kdeconnect`. Device ids are checked against `[A-Za-z0-9_]`, and only
  `file://` and `http(s)://` URLs are shared. Tests: `tests/tools/test_pentad_phone.py`.
- **Logic.** `logic/phone.mjs` parses the list, picks the first reachable device and validates drops.

Valent (the GNOME implementation of the KDE Connect protocol) has its own D-Bus interface and is not
supported yet.
