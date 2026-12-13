# Changelog

## [0.3.3](https://github.com/maxxxbond/pentad/compare/v0.3.2...v0.3.3) (2026-12-13)


### Features

* **bar:** menus open as separate cards under a transparent bar ([b7601c8](https://github.com/maxxxbond/pentad/commit/b7601c82b95d1d229b1726e19d96d41070ae9a86))
* **bar:** one plate height and one layer padding on the transparent bar ([a0ee1c5](https://github.com/maxxxbond/pentad/commit/a0ee1c58b0d369c1f9542f8281050a37d83db5e4))
* **bar:** panels from the screen edge, the notch flows out of the island ([7a24a88](https://github.com/maxxxbond/pentad/commit/7a24a8821e16134b7144e1d5acb88d6bae6cde65))
* **bar:** the notch is drawn by the bar's own window ([6dcc5fb](https://github.com/maxxxbond/pentad/commit/6dcc5fb27732ac6a8c753387bb9aabba1d84d242))
* **bar:** transparent bar, Board follows the swipe, keyboard reach ([fc0bde4](https://github.com/maxxxbond/pentad/commit/fc0bde40bfb1c75dbadf63b9d1f74a264e70f839))
* **capture:** close and move pinned captures from the keyboard ([8bfdfcb](https://github.com/maxxxbond/pentad/commit/8bfdfcb0af4e60eb5db51b081afcab6a6b5c55aa))
* **center:** two layers flow out of the island under a transparent bar ([71b3fee](https://github.com/maxxxbond/pentad/commit/71b3fee41ccc5ae96fff5e7d25f6e2876461d897))
* **games:** install Epic's launcher from the hub, say why Fortnite won't start ([6391207](https://github.com/maxxxbond/pentad/commit/6391207dc8fa5f5feadd14136d8622f6247ca8e8))
* **games:** install Steam, Heroic and Lutris from Game stores ([5de7aa6](https://github.com/maxxxbond/pentad/commit/5de7aa6eecc0534360ede55fcb17b4b858de9f2c))
* **layout:** edit widgets on the real menus with live previews ([3dabca9](https://github.com/maxxxbond/pentad/commit/3dabca91ca8cb790fced8f7d3479eab502aaa09b))
* **overview:** drop a window on a new workspace while dragging ([6bb6a85](https://github.com/maxxxbond/pentad/commit/6bb6a858f22ceb485aaea6e942487c70e830b76c))
* **system:** compressed memory (zram) switch in Settings ([c6cfb97](https://github.com/maxxxbond/pentad/commit/c6cfb97a546ab5b869cf1c190037280463b26df9))


### Fixes

* **audio:** list playback streams in the app volumes, not capture streams ([73b7b10](https://github.com/maxxxbond/pentad/commit/73b7b1005b8f989625c93c36ca0b94355cb09cc4))
* **bar:** the island menu hangs apart from a transparent bar too ([bdd3506](https://github.com/maxxxbond/pentad/commit/bdd350617a2001358015e7b0094127ce8bb0f607))
* **bar:** the island takes no drag, only the left group opens the drawer ([be818c2](https://github.com/maxxxbond/pentad/commit/be818c26aabdbfa92e4232b3fce86c1b07a14ca7))
* **center:** new data no longer rebuilds the notch's row ([31d0367](https://github.com/maxxxbond/pentad/commit/31d0367c72885271af46c61dce4ea12aac2346bb))
* **center:** the idle player's card no longer covers the notch ([c0d6dd7](https://github.com/maxxxbond/pentad/commit/c0d6dd73aa6aba36bf233b8b742b38b68469d17c))
* **games:** install Epic's launcher from Settings, not the games row ([56cee03](https://github.com/maxxxbond/pentad/commit/56cee030b904ee53a89bf7e870b873c772fe14c4))
* **games:** make a Fortnite that can't start obvious in the hub ([d4c6b4f](https://github.com/maxxxbond/pentad/commit/d4c6b4ff543e0041d8540cffebede0cb21e6be99))
* **island:** don't show Sharing screen for the shell's own window previews ([267fc1c](https://github.com/maxxxbond/pentad/commit/267fc1ca22ac6e0b04e075814ee72cdeefde3067))
* **island:** only the open island says where the notch's tab stands ([98133b0](https://github.com/maxxxbond/pentad/commit/98133b0e096635f6ef38c45d02ff238ed19bfb61))
* **island:** pressing another item opens the notch on it, without a glide ([6b37e60](https://github.com/maxxxbond/pentad/commit/6b37e60c66266a307fb8475caf6ad6550d0cd19e))
* **island:** the notch's tab rises from the pressed item ([6c0a082](https://github.com/maxxxbond/pentad/commit/6c0a0827f7741f01e5ca0c8f1922871c7c3e8511))
* **island:** the panel's neck stays under the tab while the notch opens ([a0130c2](https://github.com/maxxxbond/pentad/commit/a0130c2028a53a49f75bdf590dd01c6fdd592cd1))
* **lock:** the session dock appears once the layout and logind answer ([808a533](https://github.com/maxxxbond/pentad/commit/808a53338f739c7e8be92c0c34c5ac763483f1b5))
* **lock:** true layout label, show-password eye, faillock ban countdown ([8b23224](https://github.com/maxxxbond/pentad/commit/8b23224fb0eeb1dccfdf8c1bc3f537646ce0a5cb))
* **packaging:** keep the live ISO under the 2 GiB release asset limit ([#103](https://github.com/maxxxbond/pentad/issues/103)) ([77d5068](https://github.com/maxxxbond/pentad/commit/77d50685911a33af9e8327f5f409b3e70d3e6b99))
* runtime errors and start-up warnings found by a long fuzz run ([443af6e](https://github.com/maxxxbond/pentad/commit/443af6e506fb99e67928ff5d7225f2c48125173e))
* **screenshot:** a region or screen shot keeps Win+Tab in the picture ([cbe0015](https://github.com/maxxxbond/pentad/commit/cbe0015c7142668d042e5bb4e4c16029a66f69c7))
* **screenshot:** keep the overlay shown while its frame reloads ([9ea9448](https://github.com/maxxxbond/pentad/commit/9ea9448e7a2ad46891a38a08fcbe83924129c7b7))
* start-up warnings in the island and tray, and two broken fixtures ([5d10109](https://github.com/maxxxbond/pentad/commit/5d101097dd69ffba8b3d1b5c54c43933571bc6b7))
* **widgets:** moved widgets no longer break with a _zones error ([3f8a601](https://github.com/maxxxbond/pentad/commit/3f8a60192576f58e197b8be24397b376fa431696))


### Chores

* release 0.3.3 ([d7893da](https://github.com/maxxxbond/pentad/commit/d7893dac1483eeeacec3b983012d1ccf9b0052c8))

## [0.3.2](https://github.com/maxxxbond/pentad/compare/v0.3.1...v0.3.2) (2026-12-10)

### Highlights

* **A notch that grows from the island.** Click the island: what runs now (the player, a recording, downloads with speed and time left, the timer, a game) sits in a row on the bar, and the card for the lit item hangs from it as one shape. Karaoke hangs from the song's tab as a small notch with the line being sung and the next one; hover it to grow it into the full player.
* **Important notifications.** Choose people, words and apps in Settings → Notifications → Important, or press the star on a notification card. Calls and critical notifications count too. While one waits, the island ends with a small light; press it to read them, or Mark all as read. Names are hidden while you share the screen.
* **A bar that gets out of the way.** Settings → Bar → Behavior → Hide automatically lets the bar slide away; it comes back at the top edge, while Super is held or while a menu is open. Super+F2 gives the bar the keyboard: arrows move, Enter opens, Escape leaves (change the key in Settings → Shortcuts).
* **Who is using your camera and microphone.** A small capsule on the bar shows a green dot for the camera, orange for the microphone and red for screen sharing. Hover it to see the apps; press it to mute the microphone or stop sharing.
* **Never late for a meeting.** Fifteen minutes before a calendar event a chip beside the clock counts down. Two minutes before it starts, the meeting moves to the island with Join for Meet, Zoom, Teams and other calls.
* **A terminal that looks like Pentad.** Pentad now comes with kitty, fish, starship and fastfetch, styled to match the desktop: capsule prompt, calm colours, file icons and the Pentad mark in fastfetch. Your own config files always win.

### New

* **Tray drawer.** Right-click a tray icon you rarely need and choose Move to drawer. It hides behind a small arrow on the bar; Keep in bar brings it back. A hidden app that needs attention still shows up.
* **Touchpad gestures.** Three fingers up open the Board, three down close it. Three fingers sideways switch workspaces (off by default). Turn each one on or off in Settings → Input → Touchpad.
* **Spotlight.** The sheet keeps one height while you type, errors and "Copied" show as a small notice, and opening, closing and moving between results are animated.
* **Left drawer.** The Stash, widgets and tools are three cards; the Stash keeps its card on top while you drag and says Keep in Stash. Files go out through the island's Send card.

### Fixes

* Pentad starts again after the update that broke the plugin host.
* Settings and other Pentad windows no longer keep the keyboard after you click into a window on another screen.
* The island's player keeps one size from song to song, and its song text fades at the edges.
* `pentad update` no longer ends with an error when its own notification hangs.
* The live session and `pentad doctor` say when the graphics card is too old for Hyprland, and the live session says why it ended. The README lists the hardware Pentad needs.
* Dropdown lists stay inside their window, the Default apps boxes share one width, and notification stacks fold more neatly.

## [0.3.1](https://github.com/maxxxbond/pentad/compare/v0.3.0...v0.3.1) (2026-12-10)

### Highlights

* **The island's menu shows what goes on now.** Click the island: the full player stands on top in the cover's colours, with the live sound wave behind its controls and the song text with search and timing below. Hover the cover to see the other players and switch with a click on a side, the wheel or the arrow keys. Under the player Pentad lists what runs right now (a recording, the timer, a match, downloads, a tool at work) and a quiet line with your phone's and headset's charge and the weather. The calendar and tasks stay at the bottom of the right panel.
* **Things live on the left.** The Stash now opens at the top of the left drawer, with a Send to row under it: drop a file or a Stash entry on your phone or on LocalSend to send it. A file dropped on the bar opens the drawer and is kept in the Stash.
* **Your phone in the control center.** A paired phone shows under the accessory batteries with its charge, Find my phone and Send clipboard.
* **Firewall settings.** Settings → Network has a firewall card, and a phone link blocked by the firewall gets a one-click Allow.
* **Try Pentad from a USB stick.** Releases now come with a live ISO that boots straight into Pentad.

### New

* Spotlight opens, selects and resizes with motion, and its menu pops from where you opened it.
* The password dialog says plainly when too many wrong passwords locked the account.

### Fixes

* A link or file dragged from another app no longer shows a second card next to that app's own drag picture.
* The firewall page and `pentad doctor` read the firewall without asking for a password.
* Spotlight matches descriptions by whole words and starts new text at the best match.
* The karaoke switch shows a singer's microphone.
* The live session starts with a Pentad greeting and a plain background.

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
