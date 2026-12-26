# Text snippets

Type a short keyword such as `;mail` in a text field and it turns into the text saved for it. Settings → System → Snippets holds the list and the switch; Spotlight finds a snippet by its keyword or text and with the source keyword `snip`, and Enter copies it and pastes it into the window you came from.

## Rules

- A keyword has 2 to 32 characters, starts with a sign and has no spaces. A text is at most 4000 bytes, the limit of one string in the Wayland protocol, and there are at most 200 snippets.
- It expands as soon as its last letter is typed, so no keyword may begin with another one: only the shorter could ever expand. The editor says so.
- It expands only when it stands on its own: not inside a word, and not after its own sign (`;;mail`). Moving the cursor behind a keyword that is already there does nothing.

## Never in a password field

The focused app says what kind of field it has. A keyword expands only when that is ordinary text, a web address, an email address or a name, and the field is not marked hidden or sensitive. Passwords, PINs, numbers, dates and terminals are left alone, and so is a field that does not say what it is. A password field that the app has switched to plain text with its "show password" button may report itself as ordinary text; the app decides that. Spotlight's own field and the snippet editor are marked sensitive, so keywords can be typed there.

## How it works

`tools/pentad_snippets.py` registers as the seat's input method (`zwp_input_method_v2`) and speaks the protocol directly over the Wayland socket with Python's standard library. It never asks for the keyboard grab: keys go from the compositor to the app as always, and a helper that stops or hangs cannot hold up typing. The app reports the text around the cursor, and the helper answers with "delete the keyword, insert the text". The two are sent as separate commits because Hyprland gives an app on the older `text-input-v1` the insertion before the deletion when they arrive together.

What is typed is compared in memory, never written, printed or sent. The helper answers only with a state: `ready`, `busy`, `unsupported` or `failed`. It runs only while the switch is on and there is at least one snippet, and never in preview or safe mode. After a failure the service tries again three times, 10 seconds apart.

A seat has one input method. If Fcitx, IBus or a similar program is running or set up in the environment, the helper leaves the seat to it and Settings says that another input method is in use, with a button to try again. When Fcitx is installed but not running, the helper waits 15 seconds first, so that it does not take the seat at login. Spotlight works either way.

## Where it works

An app must support Wayland text input and report the text around the cursor. Checked in an isolated Hyprland 0.57.2 session (GTK 4, Qt 6 and Firefox) and a wlroots one (Chromium):

| App | Result |
| --- | --- |
| GTK fields, Firefox text fields and text areas | Expands |
| Qt fields | Expands on Hyprland. Not on wlroots, which drops the text that Qt sends late |
| GTK, Qt and Firefox password fields | Never expands |
| Chromium 159 | Did not report the text around the cursor, so nothing expands. Apps built on it (Electron) are likely the same |
| Apps running through XWayland, terminals | Cannot expand |

Spotlight is the way in for apps where typing does not expand.

## Data

The list is the `snippets` document (`$XDG_CONFIG_HOME/pentad/snippets.json`), part of the backup in Settings → System → Move to a new computer. It is personal text, so it stays out of the settings journal, `services.snippets` is withheld from widgets, and error messages never repeat a snippet.

## Files

| File | Role |
| --- | --- |
| `quickshell/logic/snippets.mjs` | The document, the keyword rules and their messages, the Spotlight items |
| `quickshell/services/Snippets.qml` | `services.snippets`: runs the helper, saves changes, reports the state |
| `quickshell/features/settings/SettingsSnippets.qml` | The list and the editor in Settings |
| `tools/pentad_snippets.py` | The input method |

## Verification

```sh
timeout 60 node --test tests/quickshell/snippets.test.mjs
timeout 60 python3 -m unittest discover -s tests/tools -p test_pentad_snippets.py
```

The helper's tests run it against a small fake compositor socket. They cover the field kinds, words around the keyword, the two commits, another input method on the seat and that no typed text is printed.
