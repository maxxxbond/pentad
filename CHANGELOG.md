# Changelog

## [0.3.1](https://github.com/maxxxbond/pentad/compare/v0.3.0...v0.3.1) (2026-12-10)


### Features

* **bar:** the island's panel lists what runs now under the player ([31237ef](https://github.com/maxxxbond/pentad/commit/31237ef2f629c33eb1369ae0929f6c93b8b0c1ea))
* **bar:** the island's panel shows what goes on now, the Stash moves to the left drawer ([ae76d7e](https://github.com/maxxxbond/pentad/commit/ae76d7e4e0c7cd530eaa082879d6a6766a635290))
* **bar:** the phone sits in the control center, files go out from a Send to row in the left drawer ([84b3090](https://github.com/maxxxbond/pentad/commit/84b3090c171c09d87057e0558f7dbd88d7a72c13))
* **network:** firewall settings and a one-click fix for a blocked phone ([b221385](https://github.com/maxxxbond/pentad/commit/b221385c2f48e03dca7e87c8ed91990857e76bf9))
* **packaging:** live ISO to try Pentad from a USB stick ([77081b6](https://github.com/maxxxbond/pentad/commit/77081b6aa46563fd8864e4b908a54a07584387da))
* **packaging:** live ISO to try Pentad from a USB stick ([e531d90](https://github.com/maxxxbond/pentad/commit/e531d90cde552a681962455ea4a5eadd84d255b5))
* **polkit:** the password dialog says plainly when too many wrong passwords locked the account ([ef61627](https://github.com/maxxxbond/pentad/commit/ef6162771d525d31213ec3c87664253eecff4da1))
* **spotlight:** motion for opening, selection, size and the menu ([bb4c2c4](https://github.com/maxxxbond/pentad/commit/bb4c2c45ef81972a75c5378be10049883debfc2c))


### Fixes

* **bar:** a short idle player and no repeated value in the island's panel rows ([683f22c](https://github.com/maxxxbond/pentad/commit/683f22cf4889d17d756db1fc59478529d6e8162a))
* **bar:** the tools rest at the bottom under the Stash, the island's panel shows only what goes on now ([8078d8d](https://github.com/maxxxbond/pentad/commit/8078d8d3b6f88418941b599fd6b58866a3f766cd))
* **doctor:** no firewall notes when the rules cannot be read without a password ([6b6f96f](https://github.com/maxxxbond/pentad/commit/6b6f96f7b1e270bc9a0b4b8558daf0aed735c31d))
* **drag:** no second card beside another app's drag picture ([c61cf41](https://github.com/maxxxbond/pentad/commit/c61cf4177a0c8e58aabb57101845ddb27a86b2d0))
* **network:** read the firewall over D-Bus instead of firewall-cmd, which asks for a password ([f0cbbee](https://github.com/maxxxbond/pentad/commit/f0cbbee75c885750133a2a333c0c9eefcbe2cf07))
* **network:** the firewall page no longer asks for a password on every read ([0c7edc7](https://github.com/maxxxbond/pentad/commit/0c7edc79286f96d77ccbef8c7000baac0cc8b6b0))
* **packaging:** Pentad greeting and a plain start in the live session ([2a2813c](https://github.com/maxxxbond/pentad/commit/2a2813c2ee86ab1abf05a43b031a32aebe9aed73))
* **player:** sources over the cover in the island's full player, a karaoke mic for karaoke ([3afba51](https://github.com/maxxxbond/pentad/commit/3afba51a42af85b5e968ae4d1f388a21555cc99f))
* **player:** the island's panel shows the full player again ([9f8fa81](https://github.com/maxxxbond/pentad/commit/9f8fa81854e07ccdd81ba5a300c7e5f412b00a15))
* **player:** the island's player takes the cover's colour again and its title has two lines ([6163f35](https://github.com/maxxxbond/pentad/commit/6163f353ec67c8448db58fd17afcca3189f17b53))
* **spotlight:** match descriptions by word, start new text at the best match ([a2a735d](https://github.com/maxxxbond/pentad/commit/a2a735dae8e6068ab5f75494357fd44ec828d668))


### Chores

* release 0.3.1 ([168b118](https://github.com/maxxxbond/pentad/commit/168b1186f333bae55afb03315216c55d8a81fd3e))

## [0.3.0](https://github.com/maxxxbond/pentad/compare/v0.2.0...v0.3.0) (2026-12-09)

### Highlights

* **Games feel at home.** A full-screen game hub opens with Alt+Z or the pad's guide button: your games as a console shelf, clips and screenshots you can watch and trim with the gamepad, per-game graphics profiles and play time.
* **Instant replay and game capture.** Save the last moments of a game, record with Alt+F9, take a screenshot with Alt+F1; clips go to a folder per game and can be exported small enough for chat.
* **The bar does more.** Click the window title for that app's menu: new window, its own actions, float or tile, move to a workspace, its shortcuts and quit. Any control center tile can sit in the bar: right-click it in the control center and turn on Show in bar.
* **A new island and its menu.** The island is a compact disc with one fact and a ring for progress; hover it for a bubble, click it for a menu of cards with the player, your calendar, focus, weather and the Stash.
* **Calmer Settings.** Every setting has one home, rare rows fold under More options, and lengths of time, time ranges, looks and switch groups get their own pictures instead of plain fields.

### New

**Games and gamepad**
* Control the whole shell with a gamepad, with the pad's own button names, rumble and the DualSense light bar.
* Game hub on Alt+Z or the guide button: Games shelf with covers or square tiles, clips and screenshots that open inside the hub, replays you can show in the folder.
* Per-game graphics profiles and FSR upscaling for any game; NVIDIA support for launches and capture.
* Games from Steam, Heroic and Lutris in Spotlight; its games mode lists only games.
* Game adapters replace the built-in CS2 highlights: a game's events now come from a small manifest you can add yourself.
* While you play: calm Alt+Tab, a list of what you missed, play time, and the island on other screens shows the game.
* Vertical clip exports carry the game, the moment and the system under the picture.

**Capture**
* Instant replay from 15 seconds to 20 minutes, recordings, screenshots, and a clip editor.
* Per-game folders with a size limit, 10 MB chat export, game-only sound and a mark in the bar while it records.
* Choose the audio source for captures; the shortcut recorder works again.

**Bar**
* App menu on the window title (click the title).
* Control center tiles in the bar: right-click a tile → Show in bar; left-click toggles it, right-click in the bar opens or removes it.
* Focus and work sessions get widgets of their own instead of riding on the island.

**Island and its menu**
* A compact island: a disc with one fact, a capsule from the bar on hover, a card that drops below the bar on click.
* Progress fills a ring with a glint; several jobs show as ring segments.
* A second activity shows as a bubble beside it; connected devices and gamepads are announced inside it.
* Sound mix: game, voice chat and music each with their own level and output device.
* The island's menu is built from control center cards: the player with its song text, the calendar (Today, Tasks, Soon), focus with a band you pull to set the minutes, weather, sending files and the Stash.
* With nothing playing, start music from the menu: your music app, Spotify or YouTube Music (Settings → Sound → Player).

**Spotlight**
* A search capsule with a drop-down that hugs it, a home view and full mouse use.
* An app result switches to its open window; Shift+Enter opens a new one.

**Notifications**
* One card per app with a count, notices as capsules and an Open action; a stack folds into a deck of up to three sheets.

**Settings**
* One home per setting; Session folds into System, Language becomes Language & region, the control center is edited in place, game settings live in the game hub.
* New field styles: a scale of stops for lengths of time, a band over the day for time ranges, picture cards for looks, chips for groups of switches, choices that say what they cost, More options for rare rows.
* Shortcuts list only the keys you set; add the rest from chips.
* Search opens a hit where its setting lives.
* Bar tools open their options from the tool's tile.
* Tiled or floating windows in Settings → Windows.
* One Colors section in Appearance with one color picker, shell colors shown as two pictures of the desktop, and your own accent kept while you try wallpaper colors.

**Look and feel**
* Interface sounds for captures, notifications and devices, short and quiet, each with its own shape.
* Palette changes fade through a blur.
* Corners are drawn around what they bend around, across the shell.
* A calmer lock screen built from the control center and Spotlight.

**Install and updates**
* The installer shows what it removes, installs and updates, with versions.
* `pentad channel dev` follows the dev branch without sudo; `pentad channel stable` goes back.
* The launcher starts the shell again when Quickshell dies.
* The welcome tour recommends a bar menu mode from the computer's memory.

### Faster
* The lock screen blurs the wallpaper at a quarter of the screen size.

### Fixes
* Super+L locks the screen even when hypridle is not running.
* Setup loads Pentad's keys when the replaced shell's bindings go through a Lua variable.
* Bluetooth pads connected through uhid are found, and their connect sound plays once.
* Notification and volume cards stay at the top edge while a game hides the bar.
* A recoloured wallpaper changes together with the shell.
* Spotlight's hover selects a row only after the pointer moves.
* Old configs fold the area tools into Capture.

## [0.2.0](https://github.com/maxxxbond/pentad/compare/v0.1.0...v0.2.0) (2026-12-04)


### Highlights

* **Install with one command.** On Arch, run `curl -fsSL https://maxxxbond.github.io/pentad/install.sh | sh`. It adds Pentad's signed package repository and installs Pentad with its key bindings, the Geist font and three wallpapers. If something is missing later, `pentad doctor --install` puts it back.
* **Put widgets where you want them.** Open Settings → Widgets → Edit layout. The bar turns into five drop zones: drag a widget, and a ghost shows where it will land before you let go. Don't want to arrange by hand? Pick a ready preset (Classic, Quiet, Monitor or Studio), or save your own arrangement as a preset. On first start, the welcome tour asks which widgets you want in each section.
* **Light theme.** Settings → Appearance → Mode: Dark, Light or Automatic. Automatic goes light at 07:00 and dark at 19:00. GTK, Qt and browser apps switch along with the shell.
* **Capture: pick the area first, decide later.** Press the Capture button on the bar and draw an area. Then choose what it becomes: a screenshot, a recording, copied text or a colour. From there you can annotate it, pin it on top of all windows, select text right on the picture, translate it, scan a QR code or send it to the Stash. Super+Shift+S still opens the editor directly. A recording counts down 3-2-1 first and saves an MP4 with sound. Every screenshot you save goes into a history that you can search by the words in it.
* **A key for every feature.** Settings → Shortcuts lists everything you can start from the keyboard: Spotlight, the Board, every capture mode, every tool, text actions, Lock. Click a row and press a key. No Hyprland config to edit. If a key is already taken, Pentad tells you by what.
* **Tools you can walk away from.** Open the Tools panel (Super+T, or click the left half of the bar) and drop a file onto a tool. You see the result before you run it, and you switch actions on a dial. The job keeps running after you close the panel: progress shows in the island and in Activity, and the finished job turns into a card that shows its result.
* **Made for games.**
  * **Game mode by itself.** Start a game and Pentad moves it to its own Play space, holds notifications, keeps the screen awake and picks the performance profile. It can also hide the bar, turn on adaptive sync and allow tearing. Close the game and everything goes back. Each effect has its own switch in Settings → Games.
  * **Instant replay.** Turn it on in Settings → Games. Press Alt+F10 and the last moments of the screen (15 seconds to 2 minutes) are saved as a clip in Videos/Clips. Needs `gpu-screen-recorder`.
  * **Your games in Spotlight.** Games from Steam, Heroic (Epic, GOG, Amazon) and Lutris show up in Spotlight with their covers. Type `games` and a space to see only them.
  * **Controller and headset battery.** A connected gamepad, headset or earbuds show their charge on the bar and in the control center.


### New

**Bar and island**

* The island in the middle of the bar now shows whatever needs you right now: a recording with its time (click to stop), a tool job, a focus session, a game waiting in the background.
* An updates icon appears when Arch, AUR or Flatpak updates are waiting. It turns amber when there is Arch news you haven't read. Click it to see the news and the list and to start the upgrade in a terminal.

**Spotlight (Super+Space)**

* Type `>` for commands: any Settings page, Lock, Log out, Restart, and toggles like Do not disturb.
* Open windows show up in the results. Press Enter to switch to one.
* Files are found instantly, even with a million of them in your home folder.
* Quick sources: `ssh` for your SSH hosts, `code` for recent VS Code folders, `tmux` for sessions, `notes` for Obsidian, `shot` to find a screenshot by the text in it.
* Results you pick often move up.

**Windows and workspaces**

* Super+Tab opens the Board: a card for each workspace you use, with its windows. Type to find a window, or drag windows between workspaces.
* Alt+Tab shows real window previews in their own proportions. Alt+` switches between the windows of one app.
* After login, Pentad can reopen your apps on the workspaces where they were (Settings → Session → Restore apps).

**Settings and system**

* Settings got a new look: every page starts with the main control you came for, and buttons clearly show which action is the main one.
* Settings → Input: keyboard layouts, key repeat, mouse speed, natural scrolling and tap to click.
* Settings → Displays: drag screens into place, set resolution, refresh rate, scale and rotation. If the picture breaks, it reverts by itself after 15 seconds. Each set of screens (laptop alone, laptop at the desk) keeps its own layout.
* Notifications: quiet or turn off a specific app. Do not disturb turns on by itself in fullscreen, while you share the screen, or on a schedule.
* Focus sessions: open the Focus tab under the calendar and start 15 to 90 minutes. Notifications stay quiet, the island counts down, a short break follows. The same tab shows how much time each app took today.
* Calendars: add an ICS link or a CalDAV account (Nextcloud, Fastmail, iCloud) in Settings → Date & time → Calendars. Events appear in the control center, with a reminder before they start.
* Battery care: warnings at 20%, 10% and 5%, a shorter screen-off delay on battery, and a charge limit of 80% in Settings → Power where the laptop supports it.
* Pentad asks for your administrator password itself, in a card that matches the shell.
* Phone: with KDE Connect, a paired phone shows its battery in the activity menu. From there you can find it, send it the clipboard, or drop files on it.

**Look and motion**

* Panels grow out of the bar like jelly and settle on real springs. Prefer something calmer? Settings → Appearance → Panel motion → Smooth.
* Icons and shapes morph into each other instead of jumping.
* The lock screen turns each typed character into a clean shape.
* Settings → Wallpaper → Shell colors → Wallpaper repaints the whole shell in your wallpaper's colours, keeping text easy to read.
* Google's 3D emoji work everywhere once `noto-fonts-emoji-3d` is installed.
* Kitty and fish themes that match the Pentad colours.

**Stash and drag and drop**

* The Stash (Super+B) previews videos, PDFs and documents.
* A dragged file travels as a small card with its preview and name.

**Widgets**

* Install someone else's widget from a git link: Settings → Widgets → From a link.
* A widget can bring its own translations.

**Experimental**

* Drag motion everywhere: a dragged file leans and trails the pointer in every app, not just Pentad. Turn it on in Settings → System → Experimental.


### Faster

* Pentad starts faster: it reads its settings in one go instead of dozens of small reads.
* The bar uses less CPU while it shows system stats.
* Panels open instantly because they stay ready between openings.


### Fixes

* Every control can be reached from the keyboard, and the focus ring is always visible.
* Spotlight launches apps again, shows their icons on every setup and keeps each kind of result under one heading.
* The workspace circle on the bar stays on its number, and an empty desktop has a name.
* Screenshots keep open menus and the Stash overlay in the picture.
* The media player hides the source switcher when only one player is open and shows every player's cover.
* Calendars survive broken feeds, old recurring events and redirects.
* A maximised window no longer turns on Do not disturb.
* Restored windows go back to their workspaces, and the restore offer comes once per login.
* Update checks keep running after a failed first check.
* Installing on a fresh system sets up the pacman keyring and English text recognition.
* Widgets install without your personal git settings, and text from outside is always shown as plain text.
* A closed panel never keeps the keyboard.
* The whole shell looks consistent: the same disabled state, focus ring, spacing in Settings and wording.


## 0.1.0 (2026-11-30)


### Features

* **packaging:** publish releases on GitHub and the AUR ([bf7b704](https://github.com/maxxxbond/pentad/commit/bf7b704e7c6dc554a326ff4409483832c97478cb))
* **packaging:** publish releases on GitHub and the AUR ([525177d](https://github.com/maxxxbond/pentad/commit/525177d84a1edf2a88c2c9d1d26b63d806d16ff7))


### Fixes

* **packaging:** let the AUR builder reach its build directory ([132231f](https://github.com/maxxxbond/pentad/commit/132231fdf62e1cf058596a2701a03f94f5033f4c))
* **release:** make the first release 0.1.0 ([9f983c2](https://github.com/maxxxbond/pentad/commit/9f983c24f34a62463cec119e43d8408cd8209da6))
* **release:** make the first release 0.1.0 ([0f31fe0](https://github.com/maxxxbond/pentad/commit/0f31fe00b6f44f693f7e042d94b41ca2e3bf3eae))
