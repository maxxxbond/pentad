# Phone link

Pentad talks to a paired phone through KDE Connect. Nothing is needed beyond KDE Connect itself (the
`kdeconnect` package, its daemon running, the phone paired in KDE Connect's own settings) and `busctl`.

- **Where.** When a paired device is in reach, the center panel (see [center-panel.md](center-panel.md))
  shows the send card for it: the device, its battery (with a charging mark), "Find my phone" and "Send
  clipboard" (each only when the phone offers that plugin); files and links dropped on the card go to
  the phone, unless Settings → Network → Sending files picks LocalSend. When no phone is in reach because
  the firewall keeps KDE Connect out, the card offers to let it in (see [firewall.md](firewall.md)).
- **Notifications** from the phone need nothing from Pentad: the KDE Connect daemon posts them to the
  desktop notification server, which is Pentad's, so per-app rules and do not disturb apply to them.
- **Service.** `services/Phone.qml` (`services.phone`, forwarded to built-in widgets) reads the device list
  once at start-up and then every ten seconds only while a consumer holds it (`acquire`/`release`; the
  center panel holds it while open). `ring`, `sendClipboard` and `share(deviceId, uris, done)` run the
  matching KDE Connect plugin; `discover()` asks KDE Connect to look for devices again. Preview mode shows a sample phone and starts no process.
- **Helper.** `tools/pentad_phone.py` answers one JSON request (`list`, `ring`, `clipboard`, `share`, `discover`) with
  `busctl --user` calls to `org.kde.kdeconnect`. Device ids are checked against `[A-Za-z0-9_]`, and only
  `file://` and `http(s)://` URLs are shared. Tests: `tests/tools/test_pentad_phone.py`.
- **Logic.** `logic/phone.mjs` parses the list, picks the first reachable device and validates drops.

Valent (the GNOME implementation of the KDE Connect protocol) has its own D-Bus interface and is not
supported yet.
