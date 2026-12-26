# Game mode

Game mode (`quickshell/logic/game-mode.mjs`, `quickshell/services/GameMode.qml`) turns on by itself when a game covers the screen and has the focus, and undoes everything when the game loses the screen. Settings → Games has one switch for the mode and one for each effect.

## Which window is a game

The first rule that matches decides: the person's own rule for the app (Settings → Games → Which apps are games), the window's Wayland content type `game`, Steam and Proton (`steam_app_<id>`) and Gamescope, the known game classes in `game-identification.mjs`, and finally a desktop entry with the category `Game` (Lutris, Heroic and Bottles write one). A fullscreen window alone is never a game: a film or slides are not.

## What changes while a game has the screen

| Switch | Key in `interface.json` | Default | Effect |
| --- | --- | --- | --- |
| Give the game its own space | `gamePlaySpace` | on | The game moves to a Play workspace (9000 and up); closing it shows the workspace it came from, if the person is still on the Play space |
| Hold notifications | `gameHoldNotifications` | on | Automatic Do not disturb with the reason `game`, only while the game has the focus. When the game closes, the summary card in the corner ("While you played", see [notifications](notifications.md)) says how many arrived. The island never shows notifications |
| Keep the screen awake | `gameKeepAwake` | on | `systemd-inhibit --what=idle` for the session |
| Switch night light off | `gameNightLightOff` | on | Only when it was on; it comes back on afterwards |
| Use the performance power mode | `gamePerformance` | on | power-profiles-daemon `performance` when it exists; the earlier profile afterwards |
| Tune the system with GameMode | `gameGamemode` | on | Registers the game's process with Feral GameMode (`RegisterGame` over D-Bus via `busctl --user`) and unregisters it afterwards. A game started with `gamemoderun` keeps its own registration. Without `gamemoded` nothing happens, and neither does it while `ananicy-cpp` runs (CachyOS starts it by default): both set process priorities |
| Hide the bar | `gameHideBar` | on | On the game's screen only: the bar face is not drawn and the bar takes no input. The window and its reserved space stay, so nothing behind the game moves |
| Turn on adaptive sync | `gameAdaptiveSync` | on | If `misc:vrr` is 0 it becomes 2 (fullscreen only); afterwards it goes back to 0 |
| Allow tearing for lower latency | `gameTearing` | off | If `general:allow_tearing` is off it turns on, and the game's window gets the `immediate` property (`hyprctl setprop address:<window> immediate 1`); afterwards allow_tearing goes back off |
| Limit for background services | `gameBackgroundShare` | 10 | The most each background service of the person's own systemd may use, in percent of the processor (5, 10, 25, 50, or 0 for no limit); see [Background services](#background-services) |

Every effect remembers what it changed and puts back only that: an option that was already on, or that cannot be read, is left alone. Hyprland options are written with `hyprctl eval 'hl.config({ … })'` on a Lua config and `hyprctl keyword` on hyprlang; they are restored with detached commands, so they come back even when the shell quits during a game.

Held notifications, the hidden bar and the awake screen follow the focus. Night light, the power profile, GameMode, VRR, tearing and the limits on background services stay until the game closes (then a short grace period), so Alt+Tab out of a game and back changes no display mode and the screen does not flicker.

With the game still open but out of focus the session is "away": the island names the game, the play time and how many notifications are waiting, and leads back to it. Preview and safe mode never start a session.

## For other programs: is a game on?

Any program can stay out of a game's way. While Pentad runs it keeps one line in `$XDG_RUNTIME_DIR/pentad-game.state`: a word and the shell's process id, such as `playing 1234`.

| Word | Meaning |
| --- | --- |
| `playing` | A game has the screen |
| `open` | A game is open behind other windows |
| `none` | No game is open, or game mode is off |

A missing file, or a process id that no longer runs, means `none`. The file is replaced, not edited, when the word changes, so watch its folder or read it again before each piece of work. New words may be added; treat an unknown one as `none`.

`pentad game status` prints the word, with exit status 0 while a game is open and 1 otherwise. `pentad game wait` returns once no game is open. For example:

```sh
pentad game wait && restic backup ~/Documents
```

```ini
# A systemd user service that skips its turn while a game is open
[Service]
ExecCondition=/bin/sh -c '! pentad game status'
```

## Background services

A program that does not ask is limited instead. While a game is open `tools/pentad_game_limits.py hold` gives every running background service a `CPUQuota` of the chosen share of all the processor's threads (`gameBackgroundShare`, 10 % by default, never less than a fifth of one thread), and looks for newly started ones every ten seconds. The quota covers everything a service starts. A share changed during a game takes effect at once. It is set with `systemctl --user set-property --runtime`, so no unit file changes and a new login starts clean; when the game closes, or the shell dies, each quota that is still Pentad's goes away.

Not limited: apps the person opened, the session's own services (`session.slice`), sound, game streaming and VR services, and the unit the game runs in. A service with a `CPUQuota` of its own keeps it, so `CPUQuota=1000%` in a unit opts it out. System services, such as an Ollama installed system-wide, need root and are not reached; memory and graphics card use are not limited either.

## While a game waits in the background

Every open game that is not the focused window counts, after a 1.5 s pause (coming back acts at once). Logic in `logic/game-care.mjs`.

| Setting | Key | Default | What it does |
| --- | --- | --- | --- |
| Turn the game down | `gameAwayQuiet` | on | Reads `pactl -f json list sink-inputs` and `ps`, lowers every stream of the game's process tree to a fifth, and on return puts back each stream the person did not change meanwhile. Needs `pactl` (pipewire-pulse or PulseAudio) |
| Freeze the game | `gameAwayPause` | off | `kill -STOP` the game's process until it has the focus again (`kill -CONT`). The first look after a shell start sends `-CONT` to every open game, so a crash never leaves one frozen. Online games may disconnect, hence off |

Wayland-native games stop drawing while they are hidden; a shell cannot cap another program's frame rate, so freezing is the way to free the processor and graphics card.

## Play time

`gamePlayTime` (on) counts stretches of play; ten minutes without a game on screen end a stretch. `gameBreakAfter` (0, 60, 90, 120 default, 180 minutes) reminds once per full length; `gameLateAt` (`off` default, `22:00`, `23:00`, `00:00`, `01:00`) reminds once a night between that hour and 05:00. A reminder is an island event for 8 s (`REMINDER_MS`), and the bar comes back over the game for that time instead of a notification. A game that closes after a minute or more with nothing waiting shows "Played …" for a moment.

### Between rounds

A game adapter can also keep up to 6 numbers (`stats`, with `card` naming up to 3 for the island; see `packages/game-adapters/v1/README.md`). `pentad_game_adapters.py run` prints them whenever they change; `services/GameAdapters.qml` keeps them per adapter until its next run, `GameHub.statsFor` finds them for a game, and the island's game card, the summary after the game (`summary.stats`) and the Now tab's This session card show them, named in the interface language (`logic/game-adapters.mjs` statLines).

A game adapter can report the end of a round (moment kind `round`, weight 0, see `packages/game-adapters/v1/README.md`). While rounds were reported in the last 15 minutes, a break reminder that comes due waits for the next one, for at most five minutes (`logic/game-care.mjs` waitsForRound, heldReminder; `services/GameMode.qml` roundEnded, called by `services/GameHub.qml`). The late-hour reminder does not wait.

## Staying on

`gameStayOn` (on) holds `systemd-inhibit --what=sleep` while a game is open or Steam is downloading. `gameHoldBackground` (on) holds update checks (`services.updates.held`, the check runs a minute after) and wallpaper rotation for the same reasons. Steam downloads come from `tools/pentad_game_downloads.py`, read every minute: it reads the libraries only while a `steam` or `steamwebhelper` process runs, and counts app manifests whose `StateFlags` show a running, unpaused update or download.

## The shell from a gamepad

Settings → Games → "Control the shell with a gamepad" (`gamepadShell` in `interface.json`, on by default) lets a gamepad reach the shell outside games (`quickshell/logic/gamepad.mjs`, `quickshell/services/Gamepad.qml`).

`tools/pentad_gamepad.py` reads the evdev nodes of gamepads with plain reads, never a grab, so games, Steam and every other reader still get every event. It needs only Python's standard library; on a systemd system the seat's user may read gamepad nodes (the `uaccess` tag), and a pad it cannot open is reported in Settings. Pads made by programs (`/sys/devices/virtual`, such as Steam's virtual pads) are skipped, because they copy a real one. Pads are looked for again every two seconds.

| Button | Outside a surface | In a surface | In the game hub |
| --- | --- | --- | --- |
| Guide, pressed | Opens the game hub | Opens the game hub | Closes it |
| Guide, held for 0.8 s | Opens Steam Big Picture (`steam://open/bigpicture`) | The same | Closes the hub, opens Big Picture |
| View + Menu held for half a second | Opens the game hub, over a game too | Opens the game hub | Closes it |
| LB / RB | Nothing | The previous or next surface: Windows (the Win+Tab board), Games, Island | The previous or next tab |
| D-pad, left stick | Nothing | Moves the selection; held down it repeats | Moves the focus |
| A | Nothing | Opens or runs the selection; on the island, goes back to the waiting game | Presses what has the focus |
| B | Nothing | Back; closes the surface at its first page | Back, then closes |
| X | Nothing | Nothing | Now: saves the stretch chosen on the strip. Games: the game's clips |
| Menu | Nothing | The selected result's actions in Spotlight | Nothing |

Nothing answers while a game has the screen (game mode is playing) or any other window is fullscreen and no Pentad surface is open, except View + Menu, which opens the hub; nothing answers while the screen is locked (`$XDG_RUNTIME_DIR/pentad-lock.state` reads `locked`, or hyprlock, swaylock, gtklock or waylock runs). The guide button is Pentad's while Settings → Games → Guide button (`gamepadGuide`) is Pentad, the default; Steam reacts to it as well until "Guide button focuses Steam" is off in Steam's controller settings. Set to Steam, the guide button is left to Steam and View + Menu opens the hub. A game always keeps the guide button.

A pad plugged in over USB shows on the island like a Bluetooth device; the pads already there when the helper starts do not.

Settings → Games → Gamepad lists each pad the helper reads with its family's icon (Xbox, PlayStation, Nintendo or other, from the USB vendor), its connection and its battery (the HID device's `power_supply`). Bluetooth pads sit under `/sys/devices/virtual/misc/uhid`, so the helper keeps those while it skips other virtual pads (Steam's copies). The pad that was pressed gives a soft rumble (evdev `FF_RUMBLE`, carried by the light motor: one tap when the tab changes, a soft tap and a firmer one when the hub opens, each pulse its own effect with a kernel-side delay) unless `gamepadRumble` is off; every pad and press carries its evdev node (`id`, `pad`) so a rumble request can name one pad, and the Settings test button rumbles only its row's pad. A DualSense's light bar follows `gamepadLightbar`: the accent color lit at full strength (default; a soft theme color looks dull as light, so the hue is kept and saturation and brightness raised), a color of the person's own (`gamepadLightbarColor`, chosen with the shared color picker), dark, or left alone; the helper writes a light-bar-only HID output report to the pad's hidraw node, which the seat may write, so it needs no root and the kernel driver's own reports leave it as set. Adaptive triggers and the fine haptics are left to games.

The hub's button hints name the buttons of the pad pressed last (the helper tags each press with its pad's family): A B X Y and LB RB on an Xbox pad, ✕ ○ □ △ and L1 R1 on a PlayStation pad, B A X Y and L R on a Nintendo pad, whose south button reads B. The d-pad, the stick and the arrow keys move the hub's focus by where things are on screen (logic/game-library.mjs `spatialMove`): to the nearest item that way, one in line with the focus first.

## The game hub

On compact outputs the hub fits the tab rail, controller hints, clock and Settings within the screen; the tightest widths put the clock and Settings on a separate line. The four tabs keep the same keyboard and controller commands at every size.

Alt+Z or the guide button opens the game hub over the whole focused screen (`quickshell/shell/GameOverlayHost.qml`, `quickshell/features/gamecapture/GameHubView.qml`, rules in `quickshell/logic/game-library.mjs`). Alt+Z opens it on Now; the gamepad on Now while a game is open and on Games otherwise. The keyboard works like the pad: Tab and Shift+Tab change the tab, the arrow keys move the focus, Enter presses, Esc goes back and then closes.

| Tab | What it shows |
| --- | --- |
| Now | A deck over the running game, which stays in view above it (`overGame` in `GameHubView.qml`; `services/GameMode.qml` pickedOnScreen says the game's window is on the workspace in view): the game's time and numbers, the replay buffer as a strip with its moments (`GameHubStrip.qml`), Save for the stretch chosen on it, recording, screenshot, highlights of the day, and slim sound levels (`GameHubLevels.qml`, the island's mix from `features/system/SoundMixModel.qml`). With no game on the screen it stands over the art of the last one, with Play or Back to the game |
| Games | A banner for the focused game with Play and Clips over one row of covers: the Steam, Epic launcher, Heroic and Lutris games of `tools/pentad_sources.py games` (with `cover` and `hero` art) and the desktop entries that are games, with this week's hours and clip count. A game guarded by Easy Anti-Cheat for Linux (Fortnite) gets a red lock on its cover and a red Can't play yet block that names what the PC misses, with How to fix first ([the steps](../games/fortnite.md), `tools/pentad_anticheat.py`). Where CachyOS's `eac-setup` is installed the helper also reports how far its setup is (`setup.stage`), and that button becomes the next step (`anticheatStep` in `logic/game-library.mjs`): Set up opens the sheet at the anti-cheat row, Restart to play restarts into the anti-cheat kernel after a second press. The Game stores section (`SettingsGameStores.qml`) installs Steam, Heroic and Lutris in a terminal, where pacman asks for the password (pacman from the official repositories, the AUR helper for Heroic, otherwise Flathub into the person's own Flatpak; `tools/pentad_stores.py`), and Epic's launcher without one (`tools/pentad_epic.py`). Everything for games installs the whole set at once with `pacman -Syu --needed`: CachyOS's `cachyos-gaming-meta` and `cachyos-gaming-applications` where its repository is on, otherwise Steam, Lutris, Gamescope, MangoHud, GameMode and the 32-bit graphics driver, as far as the repositories have them |
| Replays | The newest 48 clips, recordings and screenshots, filtered by game folder; a clip opens in the editor, a screenshot in its viewer |
| Stats | This week's play time by day and by game against last week, sessions, the longest one and the average frame rate of the sessions MangoHud measured |

The Games page is in two columns. Left: the shelf, the game's name and numbers with Play and Clips, and its Steam achievements; right: its art in a card and its newest clips. Both columns start and end on the same lines. Covers and square tiles keep their places as focus moves; only the picture inside its slot grows. The focused game's text heading stays visible independent of artwork, and a store logo decorates the art without shifting the actions.

- **Colour.** The page takes the main colour of the shown game's art (sampled on a small copy with `logic/wallpaper-palette.mjs accentCandidates`) and grows the shell's palette from it the way wallpaper colours do (`resolveTheme` with `palette: 'wallpaper'`), so the contrast rules hold; a grey picture keeps the shell's colours. Settings → Games → Colour of a game's page (`gameHubColour`: `game` or `shell`).
- **Characters over the frame.** `tools/pentad_game_art.py cutout` cuts the characters out of the Steam `library_hero` (or Heroic background) once per picture into `$XDG_CACHE_HOME/pentad/game-art/`, with rembg and the ISNet model in Pentad's own environment (`$XDG_DATA_HOME/pentad/cutout`, about 400 MB, downloaded from the Cut-out model row with no password). The art is drawn 1.55 times the card's height, standing on its bottom edge, and the cut-out is drawn again without the card's clip above its top edge. A cut-out that would not stand out (nothing on the bottom edge, nothing in the top third, almost all or almost nothing kept) is marked poor and the art stays in its frame. `gameHubCutouts` turns it off.
- **Achievements** (`achievementShowcase` in `logic/game-library.mjs`), a trophy shelf of only what Steam itself records, never goals of Pentad's own: a ring of how many are unlocked of all; the rarest one unlocked, with the share of all players who have it; the last one unlocked, with when; under them the pictures, half the newest unlocked in colour, the rest the locked ones most players have, in grey. A hidden locked achievement keeps its secret, as in Steam. Names, descriptions, unlock times and what is unlocked come from Steam's own cache (`appcache/stats/UserGameStatsSchema_<app>.bin` and `UserGameStats_<account>_<app>.bin`, binary KeyValues) through `tools/pentad_game_art.py achievements`, with no account key and nothing about the player sent. The pictures (Steam's CDN, by picture name) and the shares of players (Steam's public `GetGlobalAchievementPercentagesForApp`, no key, kept a day) are fetched by the app id alone into `$XDG_CACHE_HOME/pentad/achievements/`; offline, the shelf shows empty wells and no shares. A game without Steam achievements has no block; other stores keep no achievements on the PC that Pentad could read for certain.

The sessions come from the after-game summary: each one is added to `recent` in `$XDG_STATE_HOME/pentad/play-time.json` (the newest 80, with the captures and highlights of each), so Stats needs play time and the summary on.

## Graphics when a game starts

Settings → Games → Graphics changes how a game is started, not what happens while it plays, so it lives outside game mode: FSR upscaling through Gamescope for every game (with a quality and a sharpness), a frame limit, low latency and the newest DLSS. Each game can override any of the first three under Each game, field by field; a field left at Default follows the switches above. The values are in `interface.json` (`gameUpscale`, `gameUpscaleQuality`, `gameUpscaleSharpness`, `gameFpsLimit`, `gameLowLatency`, `gameLatestDlss`, `gameProfiles`); `quickshell/logic/game-graphics.mjs` checks them.

Gamescope has to start the game itself, and game mode sees a game only once its window exists, so the settings reach a game through a launch option: `pentad play -- %command%` (`tools/pentad_play.py`). It finds the game from what the launcher puts in the environment (`SteamAppId`; `HEROIC_APP_RUNNER` and `HEROIC_APP_NAME`; Lutris' `GAME_NAME` looked up in its database), takes the game's profile and starts:

| Setting | How |
| --- | --- |
| Upscaling | `gamescope -W <screen> -H <screen> -w <game> -h <game> -F fsr --fsr-sharpness <0–20> -f -- <command>`; the game size is the focused screen divided by AMD's FSR factor (1.3, 1.5, 1.7, 2). Skipped when the game already runs in Gamescope, when `gamescope` is missing or when Hyprland cannot tell the screen size |
| Frame limit | `gamescope -r <fps>` while upscaling; otherwise `DXVK_FRAME_RATE` and `VKD3D_FRAME_RATE`, which reach Windows games under Proton |
| Low latency | `ENABLE_LAYER_MESA_ANTI_LAG=1`, `__GL_MaxFramesAllowed=1` and `dxgi.maxFrameLatency = 1; d3d9.maxFrameLatency = 1` added to `DXVK_CONFIG` |
| Newest DLSS | NVIDIA only: the `DXVK_NVAPI_DRS_NGX_DLSS_*` overrides and `PROTON_ENABLE_NGX_UPDATER=1`, as CachyOS's `dlss-swapper` sets them |
| Shader cache (always) | A 12 GB limit while at least 40 GB are free, so big games do not compile the same shaders again: `MESA_SHADER_CACHE_MAX_SIZE`, or `__GL_SHADER_DISK_CACHE_SIZE` on NVIDIA |

Variables the person set themselves are kept. If anything goes wrong the command runs unchanged: a game always starts. `pentad play --dry-run -- <command>` prints the plan instead.

While any setting would change a game, `services/GameLaunch.qml` runs `pentad_play.py hook apply`, which puts the launch option in front of `%command%` for every installed Steam game (`userdata/*/config/localconfig.vdf`), first among Heroic's wrappers (`config.json` defaults and every `GamesConfig/*.json`) and in front of Lutris' command prefix (`system.yml`, and games with a prefix of their own). When nothing would change any more it runs `hook remove`. A launcher is changed only while it is closed, because Steam and Heroic write their settings back when they quit; until then Settings says "Quit Steam to finish" and the service asks again every minute. Every file is backed up next to itself (`*.pentad-backup`) before it is written. Flatpak launchers cannot start programs outside their sandbox and are left alone. `pentad game-hook status` reports where the option stands without writing.

## Game hub

`services/GameHub.qml` with its rules in `quickshell/logic/game-hub.mjs` adds what happens around a game. Every part has a switch in Settings → Games, stored in `interface.json`.

| Part | Setting | How |
| --- | --- | --- |
| Per-game shell settings | `gameProfiles` (`replayLength`, `replayQuality`, `refresh`, `voiceLevel`, `musicLevel`) | Under Each game next to the graphics fields. While the game is open the replay buffer uses its length and quality (`replayLength: "off"`, Don't record, keeps the buffer stopped for that game; the record key still records it on purpose), the game's monitor switches to the chosen rate (`Fastest` = highest the current mode offers) and is put back when the game closes, and voice chat and music streams are set to the chosen level (roles from `logic/sound-mix.mjs`). A game's key comes from its window class (`steam_app_<id>`) or from `pentad_play.py keys PID…`, which reads the launcher variables of the game's process. |
| Automatic highlights | `gameHighlights` (`off`, `all`, `big` default, `best`; the old `3k`/`4k` read as `big`, `ace` as `best`) | Moments come from game adapters (`services/GameAdapters.qml`, `logic/game-adapters.mjs`, `tools/pentad_game_adapters.py` and `tools/pentad_adapter_rules.py`): manifests without code, installed from a link in Settings → Games after the person sees what they may do; the contract is [packages/game-adapters/v1](../../packages/game-adapters/v1/README.md). While a game is open the adapter for it runs (`pentad_game_adapters.py run <id>`, one per game) and prints each moment; `GameHub.takeMoment` saves a clip when its weight reaches the threshold (0.25, 0.6, 0.9) within the limits (`decideMoment`: 20 s apart and 20 an hour per adapter, one moment of a kind across adapters in 10 s, more than 30 a minute stops the adapter). Needs replay on. No game is known to the core: Counter-Strike 2 and Minecraft are the adapters `maxxxbond/pentad-cs2` and `maxxxbond/pentad-minecraft`. The first start after the change removes the `gamestate_integration_pentad.cfg` the built-in version wrote. |
| After a game | `gameSummary` (on), `gameFrameStats` (on) | When a game closes after a minute, the island shows how long it ran, captures made, highlights, the average and peak GPU temperature (`tools/pentad_game_stats.py temperature`, read every 20 s) and, with frame stats, the average FPS and 1% low. Frame stats need MangoHud: `pentad play` then adds `MANGOHUD=1` with logging only (`no_display`) to `$XDG_STATE_HOME/pentad/frames` unless the game runs in Pentad's Gamescope or the person has their own MangoHud setup; `pentad_game_stats.py frames SINCE` reads the newest log. Pressing the card opens the captures. |
| Play time per game | (with `gamePlayTime`) | Seconds per game and day in `$XDG_STATE_HOME/pentad/play-time.json`, 60 days kept. Spotlight's game results show today and the last seven days (`tools/pentad_sources.py`). |
| Calls through | `gameCallsThrough` (on) | While popups are held, a notification whose category is a call (`call`, `x-call.incoming` …) still shows. Notifications → Apps has a third choice, Always show, for any app. |
| Steam progress on the island | `gameDownloads` (on) | `pentad_game_downloads.py` also reports bytes done and total, and shader compiles (`fossilize_replay` with a `shadercache/<appid>` argument). Read every 4 s while something runs, else every 30 s. |
| Highlights of the day | — | A button in the game hub (Now and Replays) joins today's clips (up to 40, oldest first) into `Highlights_<date>.mp4` with 0.5 s crossfades through the `media.reel` job of the file tool (`tools/pentad_tool_media.py`). |
| Blur in clips | `replayPrivacy` (on) | Notification popups and the polkit password dialog report where and when they showed. A clip or recording that overlaps them is re-encoded by `tools/pentad_redact.py` with those places blurred before it is announced; the sound is copied unchanged. gpu-screen-recorder reads the screen directly, so popups cannot be hidden from it at the source. |
| Crashes and stutters | `gameDiagnostics` (on) | See [Game diagnostics](#game-diagnostics). |

## Game diagnostics

`services/GameDiagnostics.qml` with its rules in `quickshell/logic/game-diagnostics.mjs` and the helper `tools/pentad_game_diag.py` say why a game crashed or stuttered. Nothing leaves the computer; everything is kept under `$XDG_STATE_HOME/pentad/diagnostics` for a week.

**While a game is open** one `pentad_game_diag.py watch` per game writes a line every two seconds to `samples-<start>.jsonl`: the processors' load, what the game's own processes use (everything under Steam's `reaper`, so Wine's helpers count as the game), the three busiest other programs and the two that move the most data on disk, free memory and swapping, the kernel's pressure numbers (`/proc/pressure`), the graphics card's load, video memory and temperature (sysfs on AMD and Intel, `nvidia-smi` on NVIDIA), the processor's temperature and clock, and the error lines the game printed meanwhile. The shell tells it what it did itself (a saved clip, a screenshot, a switch away from the game) on stdin.

**The game's own output** comes through the launch option: `pentad play` starts the game as a child, sends what it prints to `logs/<start>-<game>.log` and keeps how it ended in `runs/` (exit code or signal). For Proton it sets `WINEDEBUG=fixme-all`, `DXVK_LOG_LEVEL=warn`, `DXVK_LOG_PATH=none` and `VKD3D_DEBUG=warn`, each only when the person has not set it and `PROTON_LOG` is off: errors only, far cheaper than a full Proton log. A log over 64 MB is cut.

**When the game closes** `pentad_game_diag.py report` answers with:

- `crash`, when the game did not end by itself: a sign in the kernel's log (`journalctl -k`: out of memory, a GPU reset, an NVIDIA Xid), in the last 40 lines of the game's log (a lost device, no video memory left, a missing library, anti-cheat, a page fault, a fatal error …) or a signal such as SIGSEGV. An exit code alone is never a crash, and a game that ended with code 0 never crashed, whatever it printed.
- `lag`: every stutter in MangoHud's frame log (a frame over 2.5 times the usual frame of its half minute and at least 16 ms slower; frames less than 1.5 s apart are one stutter) with what the samples around it show: full video memory, no memory left or swapping, another program taking the processor (named, and only when it is not busy all session long), Steam processing shaders, a busy disk, heat, the processor at its limit, the game loading, errors starting, or something the shell did just before. Needs the frame rate measurement (`gameFrameStats`, MangoHud).
- a text file in `reports/` for a bug report (home folder and user name removed), and marks for the replay timeline in `$XDG_STATE_HOME/pentad/timeline/diagnostics-<start>.jsonl`, one JSON object per line: `{"t": <ms>, "kind": "stutter" | "error" | "crash", "label", "source": "diagnostics", "detail": {…}}`.

A crash stays on the island as "… crashed" (or "… did not start" within the first 45 s) until it is dismissed; its scene in the notch names the cause and the line that gave it away, with Copy for report, Show log and Dismiss. Five stutters or more leave a card of their own with the main cause; fewer are only named in the summary after the game. A game that ends badly before it ever has a window is noticed through `$XDG_STATE_HOME/pentad/game-exit.json`, which `pentad play` writes when a game exits.

## Save backups before updates

`pentad play` (the launch option) calls `tools/pentad_save_backup.py` (`before_start`) as a Steam game starts. When the game's build (its app manifest `buildid`) or the Proton it starts through (the `version` file in `STEAM_COMPAT_TOOL_PATHS`) differs from the last start Pentad saw (`~/.local/state/pentad/game-starts.json`; the first start only records them), it first packs Steam's local cloud saves (`userdata/<user>/<appid>`) and the prefix's `drive_c/users/steamuser` without caches, temp folders, links and files over 256 MB into `~/.local/share/pentad/save-backups/<appid>/<date>_<update|proton>.tar.gz`, keeps the newest five, and sends a notification. More than 2 GB is skipped. Restoring is unpacking an archive by hand. Setting: Games → Back up saves before updates (`gameSaveBackups`, on); like diagnostics it asks for the launch option. Tests: `tests/tools/test_pentad_save_backup.py`.

## How a game starts (game page)

For a Steam game the game page asks `tools/pentad_launch_advice.py APPID` once per session (`services/GameLaunch.qml` advice, with the art queue): the compatibility tool Steam uses for it (`config/config.vdf` CompatToolMapping, its own or the default), its launch options without Pentad's part (`localconfig.vdf`) and its ProtonDB summary (`protondb.com/api/v1/reports/summaries/<appid>.json`; only the app id is sent, the answer is cached a week in `~/.cache/pentad/protondb`, an old answer is used offline). `logic/game-library.mjs` launchAdvice turns it into two more facts next to play time (the ProtonDB tier, the Proton version) and one tip: it does not start (borked), it runs poorly (bronze: try Experimental or GE-Proton), or recent reports are two tiers worse than the overall rating. Tests: `tests/tools/test_pentad_launch_advice.py`, `tests/quickshell/game-library.test.mjs`.

## Clips to a phone and moment tags

- **To phone.** The clip editor sends the file shown now (the clip or one of its exports) to the phone paired in KDE Connect (`services/Phone.qml` share, `tools/pentad_phone.py`); the button shows only while a phone that takes files is in reach, and the editor holds the phone list while it is open.
- **Phone link.** Without KDE Connect, Phone link lends the file to the local network: `tools/pentad_lan_share.py serve PATH` serves that one file over plain HTTP at a link with a random secret part, on the first free TCP port of 47610-47619 (one firewall rule lets phones in), answers byte ranges so a phone's player can seek, and stops after ten minutes, on Stop sharing or when another file is lent. The editor shows the link as a QR code (`qrencode`, optional; the link text works without it). The link is not encrypted: anyone on the network who sees it can fetch the file until it stops. Tests: `tests/tools/test_pentad_lan_share.py`.
- **Moment tags.** What a game adapter caught in a clip ("3 kills", "Ace") is kept by file name in `$XDG_STATE_HOME/pentad/clip-moments.json` (`tools/pentad_clip_brand.py note`). The Replays tab shows it below the thumbnail in the caption, beside the number of versions, and as a second row of chips that keeps the clips with one moment (`logic/game-library.mjs` parseMoments, tagOf, captureTags, groupsTagged); exports carry the tag of their clip. Portrait thumbnails show the whole vertical frame, while landscape thumbnails still fill the same 16:9 tile.
- **Marks on vertical videos.** Which marks a vertical export carries (the game's logo, the moment, Pentad with the system, the date, the caption, the person's own words, a film strip) and where they go is one layout per fit in `interface.videoMarks` (`logic/video-marks.mjs`). It is edited in the media tool, Video and audio → Vertical video, over a picture that `tools/pentad_clip_brand.py preview` draws with the export's own code; a mark is dragged into place and settles on the side margins, the middle, the edges of the area short-video apps leave free, or right above or below a whole picture. The clip editor's vertical exports send `marks: on` and the helper reads the layout from `interface.json`; a document without one keeps the look of the older `replayBrand` (Stamp, Film edge or the caption alone).

When two replay cards would show the same game and minute, their secondary caption shows the time to the second. If that still ties, it uses the known file size or a numbered fallback. The editor keeps short version chips for unique types; two exports of the same type add a known size or timestamp, and count within that type when those also tie. The labels are for choosing, not filenames; each chip still opens its exact file.

## Replay timeline

Moments worth finding again in a clip are marks on the replay timeline: `quickshell/logic/timeline.mjs` with the helper `tools/pentad_timeline.py` (also `pentad timeline mark|read`). A mark is one JSON line in `$XDG_STATE_HOME/pentad/timeline/*.jsonl`: `{"t": <unix ms>, "kind", "label", "source", "detail"?}`. Every writer appends to a file of its own and readers take every file and pick marks by time, so a writer never needs to know which clip a mark lands in. Files older than 30 days go.

**Kinds and who writes them:** `highlight` (every moment a game adapter catches, also when no clip is saved for it; services/GameHub.qml), `player` (the mark key, Alt+F8), `note` (a voice note, Alt+F7: the first press records the default microphone with `pw-record` into `timeline/notes/`, the second press or 30 s stops it; `detail.audio` and `detail.seconds`), `shot` (a game screenshot), `shout` (with "Mark loud moments", off by default: while a game is open the helper reads the microphone's level and marks a moment 18 dB above the room's median, at least −22 dBFS, held for 0.3 s, at most one every 20 s; no sound is kept), and `stutter`, `error`, `crash` from the game diagnostics after the game closed.

**In a clip:** an original clip or recording spans `[modified − length, modified]` (the file is last written when it is saved), so the editor reads the marks of that stretch each time it opens the clip; exports (trimmed, vertical, 10 MB, GIF) show none. The marks sit on the range bar as dots: accent for the player's own marks and notes, white for highlights and loud moments, amber for stutters and errors, red for a crash, grey for screenshots. A press on one plays from three seconds before it; N and P (or the two buttons under the bar) go to the next and previous moment; the row under the bar names the moment at the playhead, plays a voice note, and "Keep this moment" sets the kept stretch to 10 s before it and 5 s after.

**In the game hub's Now tab** the replay buffer is one line that ends when the hub opened, so a clip never shows the hub over the game (`logic/timeline.mjs` strip…; when the buffer has moved past that moment, the line ends now). It is even up to 10 minutes; a longer buffer gets a square-root scale, so the last minutes keep their room. The moments stand over it as frames; marks of one kind within 4 s of each other are one frame, and when they do not all fit the oldest keep only their dot. Choosing a moment puts the stretch 10 s before it and 5 s after; the handles, a drag or a press on the line change it.

Save calls `services/InstantReplay.qml` saveRange: gpu-screen-recorder can only save the last 10 s, 30 s, 1, 5, 10 or 30 min or the whole buffer, so the shortest of these that reaches the stretch is saved and `tools/pentad_clip_cut.py` cuts it out with `ffmpeg -c copy`. The file is named after, and dated to, the end of the stretch, so its marks still land in it. The stream is cut at a key frame, so a player that ignores edit lists shows up to two seconds more at the start. Without ffmpeg, or when the cut fails, the whole save stays.

**Pictures of moments** (`replayMomentFrames`, on): when a mark is placed while the buffer runs and a game has the screen, `grim` takes a 720 px JPEG at the lowest priority into `$XDG_CACHE_HOME/pentad/moments/<time>.jpg`; those older than 125 minutes go with the next one. A moment without a picture shows its sign instead.

## Week in games

`logic/game-library.mjs` weekRecap reads `play-time.json` for the last finished week, Monday to Sunday: hours, the week before, the game played most and its share, hours per day, sessions (one that ends before five on Monday morning still counts for Sunday), the longest, clips, highlights and the latest a session ended. On Monday, or the first day after it the shell runs with no game open, `services/GameHub.qml` offerWeek shows it once on the island (`game-week.json` in `$XDG_STATE_HOME/pentad` keeps which week it offered); pressing it opens the hub on Stats, where `GameHubWeekCard.qml` draws the card and Save picture writes it at twice its size, 1600 × 900, as `week-<monday>.png` in the clips folder. To phone sends that picture through KDE Connect. Setting: `gameWeekCard` (on).

## Friends playing

With `gameFriends` on and no game open, `services/GameHub.qml` runs `tools/pentad_steam_friends.py` every three minutes. It reads the person's Steam Web API key from `~/.config/pentad/steam-api-key` and the account last signed in from `config/loginusers.vdf`, asks `api.steampowered.com` for the friend list and the friends' summaries, and prints those in a game. `logic/game-hub.mjs` friendsStarted compares it with the last answer, so the first answer after start tells nothing and each friend and game is told about at most once in 30 minutes; the island names who started what and pressing it opens the chat with that friend (`steam://friends/message/<id>`). Problems are reported as `no-key`, `no-account`, `denied` (a private friend list) or `offline`. Tests: `tests/tools/test_pentad_steam_friends.py`, `tests/quickshell/game-hub.test.mjs`.

## Long buffers, the game-state band and two angles

Replay lengths of 1 h and 2 h (`replayLength` 3600, 7200; gpu-screen-recorder takes up to 86400 s) always keep the buffer on the disk (`logic/instant-replay.mjs` bufferStorage, `SESSION_SECONDS`), so the whole session can be saved from the overlay and scrubbed and cut in the clip editor with its marks. Saving waits 20 ms more per second of clip (`saveTimeoutMs`).

A game adapter's `round` and `death` moments are also `state` marks on the replay timeline (`detail.state` `round` or `dead`, `services/GameHub.qml` markState). The clip editor draws them as a band under the trim bar instead of dots (`logic/timeline.mjs` stateBand): rounds alternate in two shades, and a death marks the rest of its round.

A friend's Pentad clip copied into the `Friends` folder inside the clips folder is offered in the editor of a clip that covers the same moments (`logic/timeline.mjs` angleCandidates, by the time in the file names, which survives sending the file). Their angle plays muted in the corner, kept within 0.3 s of the clip open (anglePosition); − and + move it by a tenth of a second when the two computers' clocks differ.

