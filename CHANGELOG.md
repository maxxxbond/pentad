# Changelog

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
