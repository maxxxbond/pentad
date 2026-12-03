# Interface voice

How Pentad talks: every label, hint, error and empty state in the shell and in the command-line helpers. It is written for English, the source language; a translation follows the same rules in its own language. How text reaches the screen is in [translations](translations.md).

## The voice

Pentad sounds like a calm colleague who knows the system: plain words, short sentences, no drama.

- Address the reader as "you". Pentad is "Pentad", never "we" or "I".
- Say what happened and what to do next. Leave out "please", "sorry", "oops", "simply" and exclamation marks.
- Write full words: "could not", "does not", "cannot". No contractions.
- Name the thing the reader sees ("the models file", "the keyring"), not the mechanism behind it ("the native API", "the provider stream").
- Fewer words win. A label that needs a sentence of help is usually the wrong label.

## Three kinds of text

| Kind | What it is | Form | Period |
| --- | --- | --- | --- |
| Name | Title, label, button, option, menu item, tooltip | Sentence case, verb first for actions: "Add a calendar" | No |
| State | What something is right now, on a tile, row or chip | A short phrase: "Connected", "Wi-Fi is off", "No devices", "Sensors unavailable" | No |
| Message | Something happened or needs doing: error, hint, help, description | Whole sentences | Yes, on every sentence |

A description without a verb ("Keyboard layouts, mouse and touchpad") is a phrase and takes no period.

## Patterns

**Errors.** Start with "Could not" and the action, then the next step when there is one: "Could not reach the clipboard. Install wl-clipboard." Not "failed", "unable to", "error" or "invalid". When the cause is known, say the cause instead: "The model did not answer in time."

**Validation.** Say what to enter: "Enter a valid IP address.", "The password needs at least 8 characters."

**Unavailable.** A state reads "<Thing> unavailable"; add where when it helps: "Unavailable in safe mode". Not "not available", "disabled" or "currently".

**On and off.** Things are "on" or "off", and you "turn on" or "turn off". Not "enabled", "disabled", "activate".

**In progress.** A verb in -ing with an ellipsis: "Saving…", "Scanning for networks…".

**Done.** One word where it fits: "Saved", "Copied", "Sent to {name}".

**Empty states.** "No <things>" when nothing is there, "No <things> yet" when the reader can add one, followed by one sentence on how to start.

**Confirmations.** The title asks about the action ("Discard changes?") and the button repeats the verb ("Discard"). Not "Are you sure?", "OK" or "Yes".

**Asking again.** The button is "Try again". In a sentence: "Try again." or "Try again in a moment."

## One word per thing

| Write | Not | Note |
| --- | --- | --- |
| app | application | |
| display | monitor | The hardware. "Screen" is what is shown on it: screenshot, lock screen, screen sharing |
| computer | PC, machine, device | "Device" is a peripheral or a phone |
| shortcut | keybind, hotkey | "Key binding" only for a line in the Hyprland config |
| Shut down, Restart, Log out, Lock | Power off, Reboot, Sign out | |
| log in | sign in | "Sign in" only for an account or a network |
| needs | requires | "Needs ImageMagick." |
| choose | select | For one option out of several. "Select" marks items in a list |
| Remove | | Takes it out of a list; the thing itself stays |
| Delete | | Destroys the data |
| Forget | | A saved network or device |
| Clear | | Empties a list or a field |
| click | tap | "Tap" only for a key ("tap Super") and the touchpad setting |
| answer | respond | For a service or a model: "did not answer" |
| color, canceled | colour, cancelled | American spelling |
| Username, Wi-Fi, internet, Do not disturb | User name, WiFi, Internet | |

Features keep their names without an article: Spotlight, Stash, Models, Settings. "Add to Stash", not "Add to the Stash".

## Typography

- Sentence case everywhere. Capitals only for names: Pentad, Spotlight, Hyprland, Bluetooth.
- One ellipsis character `…`, not three dots. It marks progress ("Saving…") and a command that opens something to fill in ("Choose file…").
- Curly quotes `“ ”` around a name the reader typed or chose: `Edit “{name}”`. Apostrophes stay straight.
- A middle dot ` · ` joins two facts in one compact line: "Connected · limited internet". No em dash; use a period or a colon.
- `×` for dimensions, a space before units: "5 min", "60 Hz".
- Changing parts are `{name}` placeholders in one whole sentence, never text joined from pieces.

## Command-line helpers

`pentad doctor`, `pentad setup` and the other helpers use the same words and the same error pattern. Their rows may start with a lower-case status ("not installed", "unavailable") because the row's name comes first, and they quote commands in backticks.

## When text changes

A translation is found by its English text. When an English string changes, change its key in every catalog in `quickshell/catalogs/` in the same change, and fix the translation if the meaning moved.
