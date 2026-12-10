# Changelog

## [0.3.2](https://github.com/maxxxbond/pentad/compare/v0.3.1...v0.3.2) (2026-12-10)


### Features

* **appearance:** kitty, fish prompt and file icons look like Pentad ([4c7cd74](https://github.com/maxxxbond/pentad/commit/4c7cd7483dfd34850b688cda74bd17cdf85afe1e))
* **bar:** a meeting moves to the island two minutes before it starts ([c80d2c1](https://github.com/maxxxbond/pentad/commit/c80d2c1e2f2143227c29c191d5081253dcce6f5d))
* **bar:** auto-hide and keyboard control ([f683435](https://github.com/maxxxbond/pentad/commit/f6834350bda8e3bc92820553510faeb57f0cedfa))
* **bar:** next meeting chip beside the clock ([a73dea6](https://github.com/maxxxbond/pentad/commit/a73dea6aa1045a0ec3b943f3697fe5929a8902ff))
* **bar:** privacy dots for the camera, microphone and screen sharing ([cbb548f](https://github.com/maxxxbond/pentad/commit/cbb548f67137d699fa6f74831645ca6823aeecdb))
* **bar:** tray drawer for the tray icons you rarely need ([7bbfecf](https://github.com/maxxxbond/pentad/commit/7bbfecf0fcea06d41e6584c03ab0be76b44716c2))
* **center:** notch that grows from the island into one scene ([b4cb3be](https://github.com/maxxxbond/pentad/commit/b4cb3be9e9f33400c9368a14ee0903ee351dc7a6))
* **input:** touchpad gestures for the Board and workspaces ([1cbafe1](https://github.com/maxxxbond/pentad/commit/1cbafe198e198c7f6e30272dcead65727000090f))
* **island:** karaoke hangs from the song's tab as a small notch ([4d53da4](https://github.com/maxxxbond/pentad/commit/4d53da4bc37bc8b1f9d83635fa40b3930a5dafaa))
* **notifications:** choose important people, words and apps in Settings, star a card to mark it ([3100610](https://github.com/maxxxbond/pentad/commit/3100610c15a7a5a4a7c5d5b93dd1ab1b7927fff5))
* **notifications:** important notifications light the notch's last cell ([3065c11](https://github.com/maxxxbond/pentad/commit/3065c113e7bfed068455ddfee7182372b63d66cc))
* **spotlight:** one sheet height in every state, a notice for errors, motion ([01f73f0](https://github.com/maxxxbond/pentad/commit/01f73f0796cfa80f8de396b4a96fa15fe20ca374))
* **terminal:** fastfetch shows the Pentad mark written in letters ([69f96da](https://github.com/maxxxbond/pentad/commit/69f96daa873490658cf3268b9676d31bdc969b1d))
* **terminal:** kitty, fish and starship come with Pentad, calmer fish colours ([0fb7fea](https://github.com/maxxxbond/pentad/commit/0fb7feaca86fdf8133523083f74c20ee79602633))
* **terminal:** styled kitty with fish and starship, fish theme fix, fastfetch logo in letters ([#99](https://github.com/maxxxbond/pentad/issues/99)) ([30b673d](https://github.com/maxxxbond/pentad/commit/30b673d9c5b9f5cfc15645c7ad0b2e18e9895d3a))


### Fixes

* **bar:** the island's panel cards take the same continuous corners as the player ([3952c49](https://github.com/maxxxbond/pentad/commit/3952c49eceb30825b3adee42bc77e26db22b7c1d))
* **center:** notch closes on its lit item, grows out of the bar, quiet island under it ([93726da](https://github.com/maxxxbond/pentad/commit/93726da8eb5af77c18e35aa00c68756a0c4226ff))
* **channel:** a notification can no longer crash pentad update ([8a85eda](https://github.com/maxxxbond/pentad/commit/8a85eda00ed183e5b343cce537694942aa608688))
* **combobox:** keep the list inside the window ([956eec6](https://github.com/maxxxbond/pentad/commit/956eec6e1268f5e1256016094d9c90bca6ccdde2))
* **notifications:** stack sheets sink behind the card, solid read badge, shorter folded stacks ([9b7f47b](https://github.com/maxxxbond/pentad/commit/9b7f47b68837217f4053308f8d475932332cf888))
* **packaging:** say when the graphics card is too old for Hyprland ([c989213](https://github.com/maxxxbond/pentad/commit/c989213e96219aee01d3f571b5773fb3e5d4b2b4))
* **packaging:** show why the live session ended ([a9a3fad](https://github.com/maxxxbond/pentad/commit/a9a3fadc4947733ce71a3d0741ac4247c7fefdd2))
* **player:** the cover's corner follows the card's corner ([b3c3b6e](https://github.com/maxxxbond/pentad/commit/b3c3b6e70225d2dbb1673a98c44856d2d05f7373))
* **player:** the island's player keeps one size, its song text fades at the edges ([17c9ca7](https://github.com/maxxxbond/pentad/commit/17c9ca72addcb1d774f5d8fda08a509fb8553afe))
* **plugins:** restore the real PluginHost, the shell starts again ([9e95098](https://github.com/maxxxbond/pentad/commit/9e950987266374bb35c1aeac9a2bb80270f7adb1))
* **settings:** Default apps boxes share one width ([c835178](https://github.com/maxxxbond/pentad/commit/c8351788f58c4d2ff8c28631e30ee6b73e3bc68b))
* **shell:** Settings and other work windows stop holding the keyboard ([387b2fa](https://github.com/maxxxbond/pentad/commit/387b2fa87a264a5e27ebbffae115fc226983a975))
* **sidebar:** the drawer is three cards, the tools follow the Stash, no Send to row ([5199fc2](https://github.com/maxxxbond/pentad/commit/5199fc2baba59bf8859693e70af74ba5e8ecc959))
* **sidebar:** the Stash card stays on top while something is dragged, the drop plan follows it ([b38676c](https://github.com/maxxxbond/pentad/commit/b38676c2ad00491adc4e7d9d66a7e4f9f4430b76))
* **stash:** the Stash's drop zone says Keep in Stash instead of Drop here ([a94d7c4](https://github.com/maxxxbond/pentad/commit/a94d7c4fda0c871bbab3accd6ac86f1abc9cebc5))


### Chores

* release 0.3.2 ([cfee8f2](https://github.com/maxxxbond/pentad/commit/cfee8f2eb7929adb2a873ccba54739faf87b9c56))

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
