<div align="center">

<h1>
<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/assets/brand/lockup.svg">
<img src="docs/assets/brand/lockup-on-light.svg" alt="Pentad" height="80">
</picture>
</h1>

**The Hyprland shell that gives you time back.**

A universal everyday tool for real work, and for play after it.<br>
You pick the pieces; Pentad keeps them consistent and pleasant to use.

[![License: GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-869677)](LICENSE)
[![Hyprland](https://img.shields.io/badge/Hyprland-shell-869677)](https://hypr.land)
[![Quickshell 0.3.2+](https://img.shields.io/badge/Quickshell-0.3.2%2B-869677)](https://github.com/quickshell-mirror/quickshell)
[![UI: English · translatable](https://img.shields.io/badge/UI-English%20%C2%B7%20translatable-869677)](#languages)

![Pentad on Hyprland: the bar on an emerald wallpaper, Crawling by Linkin Park on the live island, the control center open on the right](docs/assets/readme/control-center.png)

```sh
curl -fsSL https://maxxxbond.github.io/pentad/install.sh | sh
```

<sub>Arch Linux and Arch-based distributions. The installer shows its plan and waits for your yes. [Details](#install) · [Try it from a USB stick](https://github.com/maxxxbond/pentad/releases/latest)</sub>

If Pentad gives you some time back, a ⭐ helps other people find it.

[Highlights](#highlights) · [Principles](#five-principles) · [Features](#capture-transform-route) · [Install](#install) · [First steps](#first-steps) · [Widgets](#widgets) · [Contributing](#contributing)

</div>

<h3 align="center">Technology should give us time back, not take it.</h3>

<p align="center">A notification that pulls you out of work, an app you open for a five-second job, a setting that needs a forum thread: each takes a few minutes, many times a day. Pentad is built to hand those minutes back.</p>

Pentad replaces the pieces a bare Hyprland session is missing with one consistent shell: the bar, launcher, control center, notifications, wallpaper, on-screen displays, the administrator password dialog and a screenshot editor. It never changes your Hyprland configuration unless you run `pentad setup` and confirm the changes it shows, and every program it calls is optional, so a missing one only turns off the feature that uses it. Pentad is early in development; expect changes, especially in the widget API.

## Highlights

<p align="center"><img src="docs/assets/readme/island.gif" alt="The live island in the middle of the bar changing between a playing song, a screen recording with its timer, a tool compressing a video and a game left open" width="880"></p>

**One island for everything live.** The song, a recording and its timer, a tool at work, the game you left open. It sits in the middle of the bar, and one click takes you back to whatever it shows.

<table>
<tr>
<td width="50%"><img src="docs/assets/readme/capture.png" alt="The Capture overlay over a code window with the mode strip and the scanner reading the text"><br><b>Select first, decide after.</b> One Capture button. The area you draw becomes a screenshot, a recording, copied text or a color, and the island shows the result.</td>
<td width="50%"><img src="docs/assets/readme/board.png" alt="The Board: a card for each workspace in use and a Play column with a game"><br><b>Games get their own space.</b> A fullscreen game moves to a Play space, popups wait, the screen stays awake. Close it and everything goes back.</td>
</tr>
</table>

<p align="center"><img src="docs/assets/readme/palette.gif" alt="The same desktop with three wallpapers, the shell's panels and accent recolored to match each one" width="880"></p>

**Your wallpaper paints the shell.** Panels, text and accent take the colors of the image, and every color keeps the contrast of the built-in palette.

**Drop a file, get it back finished.** Compress a video, shrink a PDF, read the text out of a picture. Each run is a job you can walk away from; the island tells you when it is done.

**A key for everything.** Any feature, capture mode, tool or text action can have its own shortcut, set in Settings. No config to edit.

## Five principles

<p align="center">
<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/assets/readme/principles.svg">
<img src="docs/assets/readme/principles-on-light.svg" alt="The Pentad mark with each of its five facets labelled with one of the five principles below" width="880">
</picture>
</p>

1. **Time back, not taken.** Minimum distraction. Nothing calls for you while you work; when you reach for the shell, every action is a keystroke or a drag away.
2. **You choose the pieces.** You decide which widgets and buttons you use and where they go. Pentad gives only the design standard that makes them fit together.
3. **Anyone can add their own.** Your widgets use the same manifest as the built-in ones, and so is a translation of the interface into your language.
4. **Automate and tune everything.** As much automation and as many settings as we can offer, so the shell adapts to you, not you to it.
5. **Pleasant first.** The look and the feel of use come first: one shape for one kind of thing, motion that explains, nothing that looks bolted on.

## Why "Pentad"

The shell has five sections. The left menu holds the AI chat, the tools and the Stash; your widgets go in the other four. The logo is cut the same way: five pieces around a core, and the core is your work.

<p align="center">
<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/assets/readme/sections.svg">
<img src="docs/assets/readme/sections-on-light.svg" alt="The five sections: the left menu with content tools, the left bar section with statistics, the center with statuses and the shelf, the right section with quick tools for the screen, and the right menu with the control center" width="880">
</picture>
</p>

## Capture, transform, route

Most of a working day is moving something from where it is to where it needs to be, and sometimes changing it on the way: a screenshot into a comment, a clip into an editor, a file to a teammate. Pentad lets you do it in one step.

<p align="center">
<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/assets/readme/flow.svg">
<img src="docs/assets/readme/flow-on-light.svg" alt="Capture a screenshot, a dropped file, the clipboard or a link; transform it by recognising text, cropping, converting or translating; route it by copying, opening, sending, asking an AI or parking it in the Stash" width="880">
</picture>
</p>

<table>
<tr>
<td width="50%"><img src="docs/assets/readme/rest.png" alt="Pentad at rest: only the bar over the wallpaper"><br><b>At rest.</b> Only the bar, nothing asking for attention.</td>
<td width="50%"><img src="docs/assets/readme/media.png" alt="The music menu under the live island with Crawling by Linkin Park"><br><b>Live island.</b> What is playing, one click from the bar.</td>
</tr>
<tr>
<td><img src="docs/assets/readme/tools.png" alt="The left menu with the catalogue of content tools"><br><b>Tools.</b> PDF, images, video and audio, converters and a translator.</td>
<td><img src="docs/assets/readme/screenshot-editor.png" alt="The screenshot editor with a box, an arrow and a redacted token"><br><b>Screenshots.</b> Capture, annotate, redact, copy or save.</td>
</tr>
<tr>
<td><img src="docs/assets/readme/spotlight.png" alt="Spotlight with results for apps, files and web search"><br><b>Spotlight.</b> Apps, files, a calculator, emoji, clipboard and the web.</td>
<td><img src="docs/assets/readme/control-center.png" alt="The control center with quick settings, sliders and notifications"><br><b>Control center.</b> Quick settings, mixer, calendar and notifications.</td>
</tr>
<tr>
<td><img src="docs/assets/readme/board.png" alt="The Board: a card for each workspace in use with its windows, and a Play column with a game"><br><b>Board.</b> Super+Tab shows the workspaces you use, with games in a column of their own.</td>
<td><img src="docs/assets/readme/switcher.png" alt="The window switcher: a row of window previews, each in its own proportions"><br><b>Alt+Tab.</b> Windows as previews in their own proportions.</td>
</tr>
<tr>
<td><img src="docs/assets/readme/settings.png" alt="The Sound page of Settings: a large volume card above the microphone and output cards"><br><b>Settings.</b> Every page starts with the control you came for.</td>
<td><img src="docs/assets/readme/welcome.png" alt="The welcome tour on the step that chooses widgets for the bar and the right menu"><br><b>First start.</b> A short tour where you pick your widgets.</td>
</tr>
</table>

<details>
<summary><b>All features</b></summary>

- **Bar.** Statistics on the left, statuses and the shelf in the centre with the live island for what is playing, quick tools for what is on screen, status and the clock on the right. Scroll over its left half for brightness and its right half for volume.
- **Side menus.** Click the left half of the bar for about twenty content tools: PDF, images, video and audio, text recognition, archives, converters. Each run is a job in the left panel's Activity feed, with its progress while it works and its result when it is done. Click the right half for the control center.
- **Ask Pentad.** Type a question in the left panel and Pentad answers with the model you chose in Settings → Models, or with a local Ollama it finds on the computer. It can find and change settings, show what uses memory and suggest stopping an app, but only through a fixed list of actions: every change can be undone, and stopping an app or restarting waits for your click. Every settings change, from any place, lands in the Activity feed with Undo. Settings → Widgets → Left panel turns the chat off and leaves only the tools.
- **Ring and shelf at the pointer.** Hold Super+` for a round menu of your own actions around the pointer, move towards one and let go; Super+Shift+B opens the Stash as a small card at the pointer that takes a drop and hands everything back as one stack.
- **Control center.** An editable grid of quick settings (Wi-Fi, Bluetooth, VPN, power profile, do not disturb, night light and more), brightness and volume sliders, a per-app mixer, a calendar with tasks and the notification history.
- **Tailscale and Syncthing.** Open their shared control center panel to see peers, choose a system-wide exit node, check sync progress or pause individual folders. Enable the optional tray shortcut under **Settings → Network → Applications**. Tailscale uses the local CLI and its existing permissions. Syncthing needs its local HTTP API on loopback and a readable user configuration.
- **Application routes.** Choose an app in **Settings → Network → Applications** and save an HTTP or SOCKS5 proxy, a trusted WireGuard profile, or the IP of a Tailscale exit node. WireGuard requires iproute2 and vopono. Tailscale requires a separate Linux profile with Tailscale, iproute2, nftables and sudo. Close existing instances first. See the [launch scope](docs/development/quickshell.md#application-routes) and [Tailscale setup](docs/development/quickshell.md#isolated-tailscale-setup).
- **Live island and karaoke.** The current track in the middle of the bar, lyrics synced word by word, an audio visualizer and quick switching between players. The island also shows what needs your eye right now: a screen recording with its time (click to stop), a capture tool at work, screen sharing, the timer, running file tasks and a game waiting in the background, and for a moment a charger or a Bluetooth device connecting or the result of a capture tool.
- **Spotlight.** Tap Super for apps, a calculator, offline emoji search in 28 languages, clipboard history and web search. With Google's 3D Noto emoji installed (`noto-fonts-emoji-3d` and `python-fonttools`), Pentad converts them so Qt can draw them, and the 3D set shows everywhere.
- **Board and window switcher.** Super+Tab opens the Board: a card for each workspace you use with its windows, and a Play column for games. Type to find a window, drag windows between workspaces or onto the plus for a new one. To bring a window from another monitor to the Board’s current workspace, find it or right-click its preview, then choose **Move here** (Ctrl+Shift+M). Alt+Tab shows every window as a preview in its own proportions, Alt+` the windows of one app.
- **Island panel.** A click on the island opens one panel of cards on a grid of square cells: the Stash in the middle, the full player with lyrics, focus, send and sound mix cards on the left, the month, the weather and the next event on the right. A card with nothing to show takes no room, and the panel narrows with it.
- **Game mode.** While a game has the screen, Pentad gives it a Play space of its own, holds notification popups, keeps the screen awake, turns night light off and picks the performance power profile. Each effect has a switch in Settings → Games and is undone when the game loses the screen. Leave the game open in the background and the island leads back to it; when the session ends, one notification says how many are waiting. A fullscreen window alone is never taken for a game.
- **Instant replay.** Turn it on in Settings → Games and Pentad keeps the last 15 seconds to 20 minutes of the screen, encoded on the GPU in memory (long buffers move to disk), while a game is open or always. Alt+F10 saves them as a clip in Videos/Clips; game sound and the microphone can go on separate tracks. Alt+F9 records the whole game session, Alt+F1 takes a game screenshot, and Alt+Z opens the game hub: what runs now with quick saves, the game library, replays by game and the week's play time; a gamepad opens it with the guide button. A clip opens in a small editor that trims it, makes a GIF, a vertical video or a 10 MB copy for chat, or copies it; the marks on vertical videos (game logo, moment, date, caption, your own words) go where you drag them in Tools → Video and audio. Moments sit on the clip's timeline: game highlights, your own marks (Alt+F8), voice notes (Alt+F7), screenshots, stutters from the game diagnostics and, if you turn it on, loud moments on the microphone; jump between them and cut the clip around one. Clips can sort into a folder per game, keep the folder under a size limit, record the game's sound alone, and a mark in the bar shows while the buffer runs. Needs `gpu-screen-recorder`; screenshots need `grim`, the editor `ffmpeg`.
- **Game hub.** Game adapters tell Pentad about the moments in a game, and a big one saves itself as a clip: a 3K or an ace in Counter-Strike 2, the Ender Dragon in Minecraft. Adapters are small manifests without code that anyone can write for any game; Pentad shows what one may do before installing it and asks again when an update wants more ([how to write one](packages/game-adapters/v1/README.md)). When a game closes, the island sums it up: time played, average FPS and 1% lows (with MangoHud), GPU temperature and the clips you made. Each game can have its own replay length and quality (or not be recorded at all), refresh rate and voice and music levels; calls still get through while popups wait; Steam downloads and shader compiles show on the island; Spotlight shows how long you played today and this week; one button joins the day's clips into a highlights video; and notifications or a password dialog caught in a clip are blurred.
- **Shortcut cheatsheet.** Super+/ shows your Hyprland key bindings as keycaps, grouped by the `Group: text` descriptions in your config, with a search over keys and actions.
- **Displays.** Drag displays into place and set resolution, refresh rate, scale, rotation and adaptive sync. A change asks to be kept and goes back by itself if the picture is wrong, and each set of displays (the laptop alone, the laptop at the desk) keeps its own layout without touching your Hyprland config.
- **Tiled or floating windows.** Settings → Windows chooses whether new windows tile side by side, as Hyprland does, or open floating over each other, the way most other desktops place them. Pentad applies it while it runs, without touching your Hyprland config.
- **Keyboard, mouse and touchpad.** Layouts and the shortcut that switches them, key repeat, pointer speed and acceleration, natural scrolling and tap to click, set in Settings and applied live on top of your Hyprland config.
- **Calendars.** Subscribe to ICS links and CalDAV accounts (Nextcloud, Fastmail, iCloud and others) in Settings; their events appear in the control center calendar, with a notification before each event starts. Passwords stay in the keyring.
- **Administrator prompts.** Pentad's own polkit agent asks for your password when an app or a setting needs administrator rights, in the same card style as the rest of the shell.
- **Notifications.** Pentad's own notification server: popups with actions and inline reply, history grouped by app, per-app rules (quiet or off) and do not disturb that turns on by itself in fullscreen, while sharing the screen or on a schedule.
- **Capture.** One Capture button in the bar opens the overlay, where a strip chooses what the area becomes: a screenshot, a recording, copied text or a color. Right-click Capture or the separate Record button to record an area or a whole display, choose no audio, system audio, a microphone, or both, and select the microphone. Audio selection needs `pactl` (`libpulse`); combining system audio and a microphone also needs FFmpeg. Recordings save as MP4. A screenshot of a region, window or display opens in the editor: arrows, shapes, text, highlight and redaction, crop, then copy or save; a small properties card next to the tool changes color, width, line caps and dashes, also for an annotation you already drew. The button's menu starts translation, search by image and the other tools directly; a translation is copied and also shown over the area it was read from. No tool ends in silence: a scanner sweeps the area while it is read, and the button and the island show the result.
- **Phone.** With KDE Connect and a paired phone in reach, the island's panel shows the phone on its send card: its battery, find my phone, send the clipboard, and files or links dropped on it go straight to the phone (or to LocalSend, as Settings → Network → Sending files chooses). Phone notifications arrive through Pentad's notification server.
- **Updates.** A bar icon appears when official, AUR or Flatpak updates are waiting, and turns amber while Arch news published since your last upgrade is unread. Its list shows the news first, then the packages, and opens the upgrade in your terminal. Pentad checks every three hours and never upgrades on its own.
- **Bar privacy and meetings.** Coloured dots on the bar while the camera, the microphone or screen sharing is in use, with who uses them in the tooltip. Fifteen minutes before a meeting from your calendars, a small chip beside the clock counts down, and two minutes before the start it moves to the island; its menu joins the call when the event has a link.
- **Bar behaviour.** Settings → Bar puts the bar at the top, the bottom, the left or the right, and can hide it until the pointer reaches that edge or Super is held, and Super+F2 moves through the bar from the keyboard.
- **Equalizer and sound filters.** Settings → Sound gives every output device its own equalizer and a correction for over 6,000 headphone models (AutoEq), and cleans up the microphone for all apps at once: it listens to your voice for a few seconds, sets itself up and lets you compare before and after. Noise suppression (RNNoise, or DeepFilterNet if you choose it), automatic loudness, de-esser, gate, compressor, limiter, gain and any LADSPA effect are there to fine-tune. Profiles for music, games and calls switch the output, volume and equalizer by themselves. Music can play at its own sample rate and keep a device to itself, and the control center shows what happens to the sound on its way.
- **Firewall and memory.** Settings → Network → Firewall shows and changes firewalld, and Settings → System → Memory turns on compressed memory (zram); both ask for the administrator password in Pentad's own prompt.
- **Battery care.** Warnings at 20%, 10% and 5% on battery, a shorter screen-off delay that applies only on battery, and UPower's charge limit (stop at 80%) in Settings → Power when the laptop supports it.
- **Session restore.** Pentad remembers which apps were open on which workspace. After the next login it asks (or, if you choose, just goes ahead) and starts them again, putting each window back on its workspace.
- **Focus sessions and screen time.** Start a 15 to 90 minute session from the Focus tab under the calendar: Do not disturb stays on until it ends, the island counts down, and a short break follows. The same tab shows how long each app had your attention today. Screen time stays on your computer.
- **Stash.** A place to park files, links, images, notes and clipboard content: drag them onto the bar or paste them, find them by day or type, and drag them out where you need them. Open it with a shortcut as an overlay or as a normal window.
- **Light and dark.** A dark and a light theme in the same palette, or automatic switching by time of day. GTK, libadwaita, Qt and browser apps switch with it.
- **Wallpaper.** A gallery picker with fit modes, per-monitor choices and animated transitions, and it can rotate through your folder on a schedule. Pentad can take its accent color, or the whole shell palette, from the wallpaper, and keeps text contrast when it does. Videos and GIFs work as live wallpapers: they play muted, pause under a fullscreen window and during a game, and stay still with reduced motion; a video's colors come from a frame taken with `ffmpeg`, and playing it needs the Qt Multimedia module.
- **Keyboard.** Panels and Settings work from the keyboard with a visible focus ring, down to arranging displays and the capture history; Escape closes every surface, and reduced motion calms every animation.
- **Drag motion (experimental).** A dragged file leans and trails the pointer with its speed. Over Pentad's own surfaces it always does; Settings → System → Experimental turns it on in every app through a small Hyprland plugin.
- **Widgets.** Built-in widgets use the same manifest format your own widgets use.

</details>

## Install

[Latest release](https://github.com/maxxxbond/pentad/releases/latest) · [Try from a live USB (ISO and SHA-256)](https://github.com/maxxxbond/pentad/releases/latest)

**Requirements:** a 64-bit (x86_64) PC with 4 GB of RAM or more, and graphics with OpenGL ES 3.0, which Hyprland draws with: Intel HD Graphics 2000, NVIDIA GeForce 8 or AMD Radeon HD 2000 and newer. Older graphics, such as Intel GMA, cannot run Hyprland. `pentad doctor` and the installer warn when they find such a card.

[System Recovery](native/pentad-recovery/README.md) is an experimental, separate package for disposable Arch test systems. It is disabled by default.

Pentad needs Hyprland, Quickshell 0.3.2 or newer with the Qt 5 Compatibility and Qt SVG modules, and Python 3. Everything else is optional: a missing program only turns off the feature that uses it. The Geist typeface and three wallpapers ship with Pentad. The styled QR widget, QR/barcode reading and portable file operations require a compatible [Pentad Tools](https://github.com/maxxxbond/pentad-tools) installation with QR/barcode protocol 1 and Python host protocol 1. Install the reviewed package into the Python environment that runs Shell (not only a separate CLI environment); see [packaging dependencies](packaging/README.md#dependencies).

### Works on

Pentad is a shell for Hyprland on Arch Linux and distributions built on it. They all install it the same way, from the signed `[pentad]` pacman repository below.

- **Arch Linux**: the main target.
- **EndeavourOS**: the live USB image is built on it, and there is a [step-by-step install guide](https://pentad.mbxnd.com/install/endeavouros/).
- **CachyOS**: there is a [step-by-step install guide](https://pentad.mbxnd.com/install/cachyos/). CachyOS's Hyprland edition comes with the Noctalia shell; `pentad setup` turns it off, and `pentad setup --undo` brings it back.
- **Other Arch-based distributions** are expected to work with the same steps, but nobody has tried them yet. Reports are welcome in the issues.
- **Omarchy is not supported yet.** It starts its own Quickshell shell from files `pentad setup` cannot change, and its updates start that shell again.

Pentad replaces other shells, such as Noctalia, illogical-impulse, DankMaterialShell, Caelestia or Waybar, rather than running next to them: two shells would both draw a bar and fight over notifications and the wallpaper. `pentad setup` takes the other shell out of autostart for you (see [First steps](#first-steps)).

**Experimental login screen:** [Pentad Greeter](https://github.com/maxxxbond/pentad-greeter)
is developed in its own repository, independently of the shell. The normal
Pentad installer neither installs it nor alters the existing display
manager/greeter (such as Noctalia Greeter). If the separate Greeter client is
installed, Pentad Settings can offer an administrator-authorized appearance
snapshot. Follow the Greeter repository's isolated VM instructions; do not
replace a working login until real authentication and recovery have been
verified.

### Watch it first

Each video starts from a USB stick with the installer and ends on a working Pentad desktop, with every step on screen. The written guides with every command are on [pentad.mbxnd.com](https://pentad.mbxnd.com/install/).

| Arch Linux · 5:27 | EndeavourOS · 3:54 | CachyOS · 4:23 |
| :---: | :---: | :---: |
| [![Install Arch Linux + Pentad desktop, step by step](https://i.ytimg.com/vi/2jT5EWfsgKo/mqdefault.jpg)](https://youtu.be/2jT5EWfsgKo) | [![EndeavourOS + Pentad: a beautiful Hyprland desktop in minutes](https://i.ytimg.com/vi/wQq2hhNYdG4/mqdefault.jpg)](https://youtu.be/wQq2hhNYdG4) | [![CachyOS + Pentad: install a polished Hyprland desktop](https://i.ytimg.com/vi/NEpkprJBHDc/mqdefault.jpg)](https://youtu.be/NEpkprJBHDc) |
| Step by step | Graphical installer | Tuned for speed |

### Quick start on Arch Linux

The installer shows its plan and waits for confirmation. If you proceed, it adds Pentad's signed repository to `/etc/pacman.conf`, runs a full system update with `pacman -Syu`, and replaces Arch's stock `quickshell` with `pentad-quickshell` if installed. Pentad then updates alongside the rest of your system.

```sh
curl -fsSL https://maxxxbond.github.io/pentad/install.sh | sh
```

The installer checks the signing key fingerprint (`BAA6670DFC93673A500A22139E24C4499A8B4410`) before trusting it. On a system with nothing but `base`, it also installs Hyprland, eza for file icons in the terminal and `noto-fonts` (a bare system has no fonts for applications; Pentad itself brings Geist). `pentad` itself brings kitty (the terminal Hyprland's first config opens with Super+Q), fish, starship and JetBrains Mono Nerd Font for Pentad's terminal look. Running it again changes nothing.

The same command works on EndeavourOS and CachyOS, which are built on Arch.

`pentad-quickshell` is Quickshell rebuilt for every Qt release in Arch, usually within an hour or two of it. Quickshell uses private parts of Qt, so a build made for the previous Qt can crash the shell after a Qt update, and Arch's own `quickshell` package is rebuilt only some time later. `pentad-quickshell` replaces that package. Should Qt and Quickshell ever disagree anyway, pacman says so right after the update and tells you what to run.

Then start Hyprland from the TTY:

```sh
start-hyprland
```

The first start writes Hyprland's own config to `~/.config/hypr/hyprland.lua` and shows a yellow warning about it. Open a terminal with Super+Q and run:

```sh
pentad setup
pentad doctor --install
```

`pentad setup` shows the edits it is about to make and applies them after your yes: Pentad starts with Hyprland, its key bindings are loaded, and the warning goes because the config is now yours. Answer yes to "Switch to Pentad now" and the bar appears at once. `pentad doctor --install` offers to install missing startup requirements. Choose optional programs in **Settings → Setup check**.

<details>
<summary>The same steps by hand</summary>

Trust the signing key once. Since 0.5.0, Pentad uses a new package-signing key. Existing users should verify the new fingerprint against this official GitHub repository, then rerun the updated installer once; it imports the new key and removes the retired Pentad key only after confirmation and successful verification. Do not disable pacman's signature checks or trust the new key based on the retired key's signature.

For manual setup, download the public key and compare its full fingerprint with the one below before importing it:

```sh
curl -fsSL https://maxxxbond.github.io/pentad/pentad.asc -o /tmp/pentad-public.asc
gpg --show-keys --with-fingerprint /tmp/pentad-public.asc
# Only proceed if the full fingerprint matches the one below.
sudo pacman-key --add /tmp/pentad-public.asc
sudo pacman-key --lsign-key BAA6670DFC93673A500A22139E24C4499A8B4410
```

If the retired key is installed, remove it only after the new key was trusted: `sudo pacman-key --delete 17F12EB62F7BC091FE25022500326A8AA7050737`.


Add these two lines at the end of `/etc/pacman.conf`:

```ini
[pentad]
Server = https://maxxxbond.github.io/pentad/$arch
```

Then install, and answer yes when pacman offers to replace `quickshell`:

```sh
sudo pacman -Syu --needed pentad pentad-quickshell hyprland eza noto-fonts
```

The repository has `x86_64` packages of each release.

</details>

### Other ways

- **Try it from a USB stick** without installing: every release has `pentad-live-<version>.iso` ([SourceForge mirror](https://sourceforge.net/projects/pentad/files/)), EndeavourOS with Hyprland and Pentad that starts straight into Pentad ([details](packaging/live/README.md)). Same requirements as above; NVIDIA cards run on the open Nouveau driver there.
- **Arch Linux** with your own Hyprland config: the same command; it leaves Hyprland alone when it is already installed. Then run `pentad setup` inside Hyprland (see [First steps](#first-steps)).
- **Arch Linux, newest commit:** `git clone https://github.com/maxxxbond/pentad.git`, then `cd pentad/packaging/arch && makepkg -si` builds the `pentad-git` package from `main` (it needs `git` and `base-devel`, and replaces `pentad`). Update it by pulling and running `makepkg -si` again.
- **Release tarball**, with no build tools: unpack `pentad-<version>.tar.gz`, enter the directory and run `packaging/install.sh`.
- **From source** on any distribution: run `packaging/install.sh` in a clone. It needs Node.js while installing, but not pnpm.

`packaging/install.sh` installs into `~/.local` without sudo; with `sudo` it installs into `/usr/local`, and `--prefix DIR` picks another place. If `~/.local/bin` is not in your `PATH`, the installer tells you how to add it. On Arch, if something Pentad cannot start without is missing, such as Quickshell, the installer offers to install it with `pacman` and waits for your yes; elsewhere it names what to install.

Check what Pentad finds on your system at any time:

```console
$ pentad doctor
Pentad doctor

Required
  ok       Pentad files
  ok       Quickshell 0.3.2
  ok       Hyprland
  …
```

On Arch, `pentad doctor --install` asks before installing missing required packages. For a separate, read-only report of optional features, run `pentad doctor --features`. Missing optional programs do not affect the exit status. Manage them in **Settings → Setup check**.

### Updates

From the pacman repository, Pentad updates with the rest of the system: `sudo pacman -Syu`. The updates icon in the bar shows a new Pentad release like any other package update, and its "Update in terminal" runs the same upgrade. Restart Pentad afterwards with `pentad stop` and `pentad start`, or log out and back in.

Installed with `packaging/install.sh`, run `pentad stop`, install the new version the same way, then `pentad start`.

To remove Pentad, run `sudo pacman -R pentad` (or `pentad-git`), or `packaging/install.sh --uninstall` with the same prefix. Your settings stay in `~/.config/pentad`.

Packagers: see [packaging](packaging/README.md) for the install layout and the full dependency list.

## First steps

1. **Switch the session to Pentad.** Inside Hyprland, run `pentad setup`. It writes Pentad's own `~/.config/hypr/pentad.lua` (or `pentad.conf`) and adds one line to your config that loads it, so your own file stays yours. If another shell, notification daemon or wallpaper program runs (Waybar, AGS, illogical-impulse, Noctalia, mako, dunst, hyprpaper, swaybg and the like), setup takes it out of autostart. It shows the exact edits first, rolls them back on its own if Hyprland reports new errors, and `pentad setup --undo` restores everything. Details: [switching to Pentad](docs/development/setup.md).

   To do it by hand instead, add to `hyprland.lua`:

   ```lua
   hl.on("hyprland.start", function () hl.exec_cmd("pentad start") end)
   ```

   or to `hyprland.conf`: `exec-once = pentad start`.
2. **Key bindings.** On the config Hyprland generated, and when it replaces a shell that had its own, `pentad setup` loads Pentad's bindings. With a config of your own it leaves your keys alone and prints the line to add, `dofile("/usr/share/pentad/quickshell/defaults/hyprland-quickshell.lua")` (the path follows your install prefix), at the end of your bindings. The file unbinds the keys it takes first:

   | Keys | Action |
   | --- | --- |
   | Super (tap) or Super+Space | Spotlight |
   | Super+Tab | Board |
   | Alt+Tab, Alt+Shift+Tab | Next or previous window |
   | Alt+`, Alt+Shift+` | Next or previous window of the same app |
   | Super+V | Clipboard history |
   | Super+. | Emoji |
   | Super+/ | Shortcut cheatsheet |
   | Super+T | Tools panel |
   | Super+B | Stash |
   | Super+A | Control center |
   | Super+, | Settings |
   | Super+L | Lock |
   | Super+Shift+S, Super+Ctrl+S | Screenshot of a region to edit, or straight to the clipboard |
   | Print, Alt+Print | Screenshot of the display or the window |
   | Super+Alt+T | Translate the selected text |

   A default takes its key only when your config leaves it free. Settings → Shortcuts gives any feature, capture mode, text action or tool its own key and shows which bind holds a taken one; Pentad applies them while it runs, without editing your files.

3. **Welcome tour.** On a first start Pentad opens a short tour: the language, the look, your widgets for the bar and the right menu, keyboard layouts and the keys worth knowing. Skip leaves at any time, and Settings → About opens it again.
4. **Settings.** Click the clock to open the control center, then the gear for Settings: wallpaper, appearance, language, bar layout, control center tiles, widgets and games. Until you choose a wallpaper, Pentad draws one of its own (Emerald, or Mist in the light theme); put your pictures in `~/Pictures/Wallpapers`, or pick another folder in Settings → Wallpaper.

Settings are saved as JSON in `~/.config/pentad`, and history such as notifications and Spotlight pins in `~/.local/state/pentad`.

## Languages

The interface is written in English. It follows the system language when a translation for it exists, and the language can be switched in Settings → Language; text without a translation stays English. Adding a language takes one catalog file, and you can add it on your own computer without touching Pentad: put it in `~/.config/pentad/catalogs/` and choose it in Settings → Language. See [Translations](docs/development/translations.md).

## Widgets

Every part of the bar and the right menu is a widget described by a `manifest.json`. Your own widgets go in `~/.config/pentad/plugins/<id>/`, next to the QML file that draws them:

```json
{
  "id": "example.trim",
  "name": "Trim text",
  "version": "1.0.0",
  "apiVersion": 1,
  "entry": "View.qml",
  "allowedSlots": ["sidebar-right"]
}
```

A widget someone shares in a git repository installs from Settings → Widgets → From a link, which also updates and removes it. Widgets run with your user's rights, so install only from people you trust.

The [Developer SDK v1](packages/sdk/v1/README.md) provides local `pentad sdk init`, `validate`, `pack`, and `inspect` for widget source and data-only Studio cards. It never executes widget code during validation.

[Create a widget](docs/development/create-a-widget.md) walks through a first widget step by step, with a complete [example](packages/widget-api/v1/examples/greeting/) to copy. The [widget API reference](packages/widget-api/v1/README.md) covers the manifest, slots and the services a widget can use, and [widget design](docs/development/widgets.md) the visual rules. A widget can carry its own translations. The API is experimental and may still change.

## Troubleshooting

- Run `pentad doctor` first.
- Super or Super+Space does nothing: Pentad's key bindings are not loaded. Run `pentad setup`, or add the `dofile(…)` line from [First steps](#first-steps).
- Hyprland keeps showing "You're using an autogenerated config": the `autogenerated = true` line is still active. `pentad setup` comments it out; you can also delete it.
- In a virtual machine, the brightness, Wi-Fi, Bluetooth and sound tiles say "unavailable": there is no such device to control.
- `pentad status` and `pentad logs` show whether Pentad runs and what it reports.
- No notifications appear: another notification daemon owns the bus name. Remove it from autostart and restart your session.
- The wallpaper stays hidden: another wallpaper program draws over it.
- To check whether one of your own widgets is at fault, run `pentad restart --safe-mode`. It starts without external widgets and changes no system settings.

Bugs and ideas go to the issue tracker; include the output of `pentad doctor`.

## Contributing

Contributions are welcome; the [roadmap](docs/roadmap.md) lists open tasks by version, with good first issues marked, and [CONTRIBUTING](CONTRIBUTING.md) explains how, including the sign-off every commit needs. Building and testing need Node.js 24 and pnpm; neither is a runtime dependency. Install the tooling with `pnpm install --frozen-lockfile`, then follow [Quickshell development](docs/development/quickshell.md) for building, running with live reload and the test scenarios. [Controls](docs/development/controls.md) describes the shared UI components.

## References and inspiration

Pentad is an independent project. These designs and projects shaped its look and ideas:

- [Material Design 3](https://m3.material.io) for color roles, shape and motion principles
- [Nothing OS](https://nothing.tech) for its restrained, monochrome visual language
- macOS for the menu bar, Spotlight and overall interaction polish
- [Noctalia](https://docs.noctalia.dev) for declarative extension manifests and settings

A special word about [end-4/dots-hyprland](https://github.com/end-4/dots-hyprland) (illogical-impulse). It was the project that gave me hope that Linux could look truly beautiful. Its shortcomings are what made me decide to build my own shell, and that shell became Pentad. Some ideas, such as window selection in the screenshot tool and the grouped keybind cheatsheet, were inspired by it; no code was copied.

## License

Copyright (C) 2026 maxxxbond and Pentad contributors.

Pentad is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License, version 3 only. It is distributed without any warranty.

See [LICENSE](LICENSE) (GPL-3.0-only). Report vulnerabilities privately as described in [SECURITY](SECURITY.md). Third-party notices are in [LICENSES](LICENSES) and [docs/third-party](docs/third-party). The Pentad name and marks are covered by [TRADEMARK](TRADEMARK.md).
