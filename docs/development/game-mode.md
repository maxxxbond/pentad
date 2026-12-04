# Game mode

Game mode (`quickshell/logic/game-mode.mjs`, `quickshell/services/GameMode.qml`) turns on by itself when a game covers the screen and has the focus, and undoes everything when the game loses the screen. Settings → Games has one switch for the mode and one for each effect.

## Which window is a game

The first rule that matches decides: the person's own rule for the app (Settings → Games → Which apps are games), the window's Wayland content type `game`, Steam and Proton (`steam_app_<id>`) and Gamescope, the known game classes in `game-identification.mjs`, and finally a desktop entry with the category `Game` (Lutris, Heroic and Bottles write one). A fullscreen window alone is never a game: a film or slides are not.

## What changes while a game has the screen

| Switch | Key in `interface.json` | Default | Effect |
| --- | --- | --- | --- |
| Give the game its own space | `gamePlaySpace` | on | The game moves to a Play workspace (9000 and up); closing it shows the workspace it came from, if the person is still on the Play space |
| Hold notifications | `gameHoldNotifications` | on | Automatic Do not disturb with the reason `game`; one summary afterwards counts what arrived |
| Keep the screen awake | `gameKeepAwake` | on | `systemd-inhibit --what=idle` for the session |
| Switch night light off | `gameNightLightOff` | on | Only when it was on; it comes back on afterwards |
| Use the performance power mode | `gamePerformance` | on | power-profiles-daemon `performance` when it exists; the earlier profile afterwards |
| Tune the system with GameMode | `gameGamemode` | on | Registers the game's process with Feral GameMode (`RegisterGame` over D-Bus via `busctl --user`) and unregisters it afterwards. A game started with `gamemoderun` keeps its own registration. Without `gamemoded` nothing happens |
| Hide the bar | `gameHideBar` | on | On the game's screen only: the bar face is not drawn and the bar takes no input. The window and its reserved space stay, so nothing behind the game moves |
| Turn on adaptive sync | `gameAdaptiveSync` | on | If `misc:vrr` is 0 it becomes 2 (fullscreen only); afterwards it goes back to 0 |
| Allow tearing for lower latency | `gameTearing` | off | If `general:allow_tearing` is off it turns on, and the game's window gets the `immediate` property (`hyprctl setprop address:<window> immediate 1`); afterwards allow_tearing goes back off |

Every effect remembers what it changed and puts back only that: an option that was already on, or that cannot be read, is left alone. Hyprland options are written with `hyprctl eval 'hl.config({ … })'` on a Lua config and `hyprctl keyword` on hyprlang; they are restored with detached commands, so they come back even when the shell quits during a game.

With the game still open but out of focus the session is "away": the effects are undone after a short grace period and the island names the game and leads back to it. Preview and safe mode never start a session.
