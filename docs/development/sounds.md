# Interface sounds

Pentad plays a few short sounds of its own: a screenshot, copied text, a saved clip, a recording that starts or stops, a notification, a device that connects or leaves, an error, a mechanical click while winding the Focus or Timer dial, and (off by default) a tick for each volume step. Settings → Sound → Interface sounds turns them off, sets their level and switches each group.

## The files

`quickshell/assets/sounds/*.oga` are original sounds, made by `scripts/generate-sounds.py` (the unpitched dial click by `scripts/generate-ratchet.py`) and licensed with Pentad (GPL-3.0-only). There are no recordings or sample packs in them. Each one is short (under half a second) and quiet, with its own shape: sine taps with a brief FM edge, pops whose pitch falls, swipes, a camera tick for screenshots, two notes a sixth apart for devices and muted knocks for errors. Every pitch comes from E major pentatonic, so the set sounds like one instrument.

To change a sound, edit its function in the script and run it again:

```sh
python3 scripts/generate-sounds.py   # needs numpy, scipy and ffmpeg with libvorbis
```

The noise is seeded and the encoder runs bit-exact, so an unchanged script writes the same files.

## When they play

`quickshell/logic/sounds.mjs` holds the rules and `quickshell/services/Sounds.qml` watches the shell:

| Sound | When |
| --- | --- |
| `screenshot` | the capture overlay saves or copies; a game screenshot |
| `copied` | a text tool, OCR, a QR code or the ruler put text on the clipboard; a tool job returns text |
| `clip-saved` | an instant replay clip is saved |
| `record-start`, `record-stop` | a screen or game recording begins and is saved |
| `notification`, `notification-urgent` | a new notification pops up (critical ones are urgent); low urgency, updates of a shown one and apps that ask for `suppress-sound` stay quiet |
| `volume` | the output level moves by a key or the bar wheel, not by the sound popup's slider |
| `device-connected`, `device-disconnected` | a Bluetooth device or gamepad connects or leaves; quiet while a game plays |
| `error` | a capture tool or a tool job fails (a cancel is not an error) |

Do not disturb, focus and game mode already keep notifications from popping up, so they are quiet too. Game captures keep their own switch, Games → Instant replay → Sound when saved. Nothing plays in preview or safe mode, nor in the first three seconds after start.

Sounds play with `pw-play` (PipeWire) as a `Notification` stream at the chosen share of the output volume. Without `pw-play` the shell is silent and works as before. The service is withheld from widgets; it is not part of the widget API.


## Focus and Timer dial

A tap uses the owner's existing default (including seconds for an ordinary clock timer).
Drag only the button to a five-minute detent, then release to start; drag back to rest or
press Escape to cancel. With keyboard focus, arrows select a duration, Home/End reach
5/90 minutes, Enter or Space starts it, and Escape discards the selection. During
countdown the button ends a focus session, or pauses/resumes a timer; **Stop** resets only
the timer. The two owners never start or stop one another.

**Sound → Interface sounds → Timer dial** controls the original 26 ms click. It is
silent with interface sounds off, muted/unavailable output, reduced motion, preview or
safe mode. Programmatic updates, releasing, countdown, and changing the checkbox do not
tick. Normal dragging clicks once per tooth in either direction. A single unusually fast
pointer event is bounded to one beat now and two pending during the gesture; no catch-up
plays after release. At most one player runs at a time.
