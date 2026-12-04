# Game mode

Game mode (`quickshell/logic/game-mode.mjs`, `quickshell/services/GameMode.qml`) turns on by itself when a game covers the screen and has the focus, and undoes everything when the game loses the screen. Settings → Games has one switch for the mode and one for each effect.

## Which window is a game

The first rule that matches decides: the person's own rule for the app (Settings → Games → Which apps are games), the window's Wayland content type `game`, Steam and Proton (`steam_app_<id>`) and Gamescope, the known game classes in `game-identification.mjs`, and finally a desktop entry with the category `Game` (Lutris, Heroic and Bottles write one). A fullscreen window alone is never a game: a film or slides are not.

## What changes while a game has the screen

| Switch | Key in `interface.json` | Default | Effect |
| --- | --- | --- | --- |
| Give the game its own space | `gamePlaySpace` | on | The game moves to a Play workspace (9000 and up); closing it shows the workspace it came from, if the person is still on the Play space |
| Hold notifications | `gameHoldNotifications` | on | Automatic Do not disturb with the reason `game`, only while the game has the focus. When the game closes the island shows "While you played" with what arrived during those stretches, until the notification center is opened |
| Keep the screen awake | `gameKeepAwake` | on | `systemd-inhibit --what=idle` for the session |
| Switch night light off | `gameNightLightOff` | on | Only when it was on; it comes back on afterwards |
| Use the performance power mode | `gamePerformance` | on | power-profiles-daemon `performance` when it exists; the earlier profile afterwards |
| Tune the system with GameMode | `gameGamemode` | on | Registers the game's process with Feral GameMode (`RegisterGame` over D-Bus via `busctl --user`) and unregisters it afterwards. A game started with `gamemoderun` keeps its own registration. Without `gamemoded` nothing happens |
| Hide the bar | `gameHideBar` | on | On the game's screen only: the bar face is not drawn and the bar takes no input. The window and its reserved space stay, so nothing behind the game moves |
| Turn on adaptive sync | `gameAdaptiveSync` | on | If `misc:vrr` is 0 it becomes 2 (fullscreen only); afterwards it goes back to 0 |
| Allow tearing for lower latency | `gameTearing` | off | If `general:allow_tearing` is off it turns on, and the game's window gets the `immediate` property (`hyprctl setprop address:<window> immediate 1`); afterwards allow_tearing goes back off |

Every effect remembers what it changed and puts back only that: an option that was already on, or that cannot be read, is left alone. Hyprland options are written with `hyprctl eval 'hl.config({ … })'` on a Lua config and `hyprctl keyword` on hyprlang; they are restored with detached commands, so they come back even when the shell quits during a game.

Held notifications, the hidden bar and the awake screen follow the focus. Night light, the power profile, GameMode, VRR and tearing stay until the game closes (then a short grace period), so Alt+Tab out of a game and back changes no display mode and the screen does not flicker.

With the game still open but out of focus the session is "away": the island names the game, the play time and how many notifications are waiting, and leads back to it. Preview and safe mode never start a session.

## While a game waits in the background

Every open game that is not the focused window counts, after a 1.5 s pause (coming back acts at once). Logic in `logic/game-care.mjs`.

| Setting | Key | Default | What it does |
| --- | --- | --- | --- |
| Turn the game down | `gameAwayQuiet` | on | Reads `pactl -f json list sink-inputs` and `ps`, lowers every stream of the game's process tree to a fifth, and on return puts back each stream the person did not change meanwhile. Needs `pactl` (pipewire-pulse or PulseAudio) |
| Freeze the game | `gameAwayPause` | off | `kill -STOP` the game's process until it has the focus again (`kill -CONT`). The first look after a shell start sends `-CONT` to every open game, so a crash never leaves one frozen. Online games may disconnect, hence off |

Wayland-native games stop drawing while they are hidden; a shell cannot cap another program's frame rate, so freezing is the way to free the processor and graphics card.

## Play time

`gamePlayTime` (on) counts stretches of play; ten minutes without a game on screen end a stretch. `gameBreakAfter` (0, 60, 90, 120 default, 180 minutes) reminds once per full length; `gameLateAt` (`off` default, `22:00`, `23:00`, `00:00`, `01:00`) reminds once a night between that hour and 05:00. A reminder is an island event for 8 s (`REMINDER_MS`), and the bar comes back over the game for that time instead of a notification. A game that closes after a minute or more with nothing waiting shows "Played …" for a moment.

## Staying on

`gameStayOn` (on) holds `systemd-inhibit --what=sleep` while a game is open or Steam is downloading. `gameHoldBackground` (on) holds update checks (`services.updates.held`, the check runs a minute after) and wallpaper rotation for the same reasons. Steam downloads come from `tools/pentad_game_downloads.py`, read every minute: it reads the libraries only while a `steam` or `steamwebhelper` process runs, and counts app manifests whose `StateFlags` show a running, unpaused update or download.
