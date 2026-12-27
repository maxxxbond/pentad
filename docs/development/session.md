# Session actions and lock

The session actions live in the control center header: the lock button is one click away, and log out, restart and power off sit behind the power button, each with a confirmation. Locking asks systemd-logind to lock the active session (`loginctl lock-session`). Hypridle handles that signal and runs its `lock_cmd`, which for Pentad is `pentad lock`. When no hypridle runs, nothing would answer logind, so Pentad starts `pentad lock` itself; a missing `XDG_SESSION_ID` does not stop the lock either.

## The lock screen

`pentad lock` starts `quickshell/lock.qml`, a second Quickshell entry point next to `shell.qml`. It runs as its own process, so stopping, restarting or crashing the main shell never ends a lock, and the lock never reloads when files in the runtime change. It reads `theme.json`, `interface.json` and `wallpaper.json` from `$XDG_CONFIG_HOME/pentad` and writes nothing.

Each screen shows the wallpaper Pentad uses for that output (blurred and dimmed), the time and date, the user's initial or `~/.face`, and the password field. It shows nothing from the session behind it: no notifications, media, window titles or clipboard. Caps Lock and the active keyboard layout are shown when Hyprland and the keyboard LEDs report them. Hyprland keeps a layout per keyboard device, and one physical keyboard is often several devices, so a layout toggle (Caps Lock with `grp:caps_toggle`, say) can leave them disagreeing; the label then named one layout while keys typed another. The label follows the keyboard named by the latest `activelayout` event and is re-read on every key press, and whenever the keyboards that share a layout list disagree, the lock moves them all to the label's layout (`hyprctl switchxkblayout all N`). Tab and Shift+Tab move between the password field, its reveal and unlock buttons, and the available session actions. Space activates the focused button; Enter in the password field still submits it. The eye shows typed text only until the password is sent or cleared, or focus leaves the password field and its buttons. Sleep, restart and power off appear only when logind allows them without asking (`CanSuspend`/`CanReboot`/`CanPowerOff` answer `yes`). Each opens a separate confirmation with Cancel focused and no time limit. Escape or a click outside cancels, as does leaving the focused lock surface. The action runs only on explicit confirmation and never asks polkit, because its dialog would open under the lock.

The views are in `quickshell/features/lock/`; the rules for the PAM conversation and the power actions are in `quickshell/logic/lock-screen.mjs`, tested by `tests/quickshell/lock-screen.test.mjs`. The fixture `lock-screen` draws the surface in a plain window with a scripted stand-in for PAM; `lock-entrypoint` loads the real entry in the isolated compositor.

### Security rules

- **The lock fails closed.** It uses the `ext-session-lock-v1` protocol: if the process dies, the compositor keeps the session locked. The only way to unlock is a PAM conversation that ends in exactly `PamResult.Success`; every other result, an error and a timeout keep it locked.
- **No bypass switch.** The entry has no debug, preview or environment switch that turns the lock into a plain window. Development uses the fixtures.
- **PAM checks the account that owns the process**, never one named by `$USER`. The service is `login` from `/etc/pam.d`. Quickshell reads every include from the directory it is given, so a vendor-only copy in `/usr/lib/pam.d` would skip the administrator's policy; without `/etc/pam.d/login` the lock is not taken and hyprlock locks instead.
- **The typed password answers only the first hidden PAM prompt.** A visible prompt or a second secret prompt (a one-time code, an expired password) is shown to the user, who types the answer; Escape abandons it. The field is cleared when the check starts and the password is dropped as soon as PAM has it.
- **No clipboard.** Paste, copy and cut are ignored in the field, so a password left on the clipboard cannot be pasted by someone else, and a visible answer is never copied out.
- **PAM text is plain text.** Messages such as pam_faillock's "account locked" are shown as one line without markup, so the user learns why a correct password failed.
- **A faillock ban closes the field.** When the PAM files of the `login` service use pam_faillock, the lock reads the same records (`faillock --user $USER`, readable by the user) and settings (`/etc/security/faillock.conf`, then the module's arguments) at start and after each failure. Two or fewer tries before a ban are named under the field. During a ban PAM would still ask for the password and then reject even the right one, so the field takes no input, nothing reaches PAM, and a countdown says when logins open again.
- **A stalled PAM module** (a fingerprint reader, a network login) is aborted after 30 seconds.
- **The launcher trusts only a confirmed lock.** Once the compositor confirms the lock, `lock.qml` writes `locked` to `$XDG_RUNTIME_DIR/pentad-lock.state`, and clears it when an unlock begins. `pentad lock` waits up to five seconds for it; a `qs` that never confirms (for example one that failed to load the entry and kept running without it) is killed. A later `pentad lock` keeps a running instance only while the file says `locked`, and replaces one that is unlocking or stuck.
- **A crash ends the process.** The lock runs without Quickshell's crash handler, which would otherwise relaunch it in place, possibly in a loop. A non-zero exit, a missing `lock.qml`, a lock that never confirms and an unknown argument in `lock_cmd` all make `pentad lock` start `hyprlock` when it is installed.

## First-time setup

Merge `quickshell/defaults/hypridle-pentad.conf` into your own `~/.config/hypr/hypridle.conf`: it sets `lock_cmd = pentad lock`, locks before sleep and uses `inhibit_sleep = 3`. Do not replace your existing listeners with it. With a development checkout, use `lock_cmd = /path/to/pentad/scripts/pentad lock --development`.

Settings → Power → Screen and sleep edits the display-off and suspend inactivity timers in that
file (respecting `XDG_CONFIG_HOME`). Locking alone does not turn off the displays: a separate DPMS
listener does that and wakes them on activity. The settings keep the lock timer and existing sleep
command intact; “Never” disables only the chosen listener. Restart hypridle or sign in again after
saving. Missing hypridle/configuration and unsupported rules are shown without changing the session.

Pentad's key bindings (`quickshell/defaults/hyprland-quickshell.lua`, included by `pentad setup`) set `misc:allow_session_lock_restore`, so that after a crash of the lock screen `pentad lock` can start hyprlock on the locked session instead of leaving only a TTY as the way back. Keep that option if you copy the bindings by hand.

hyprlock is the fallback. To give it Pentad's look, copy `quickshell/defaults/hyprlock-basic.conf` to `~/.config/hypr/hyprlock.conf`: an opaque background, PAM, time, date and keyboard layout.

Check by hand after setting it up: lock with Super+L or from the control center, unlock with a wrong and then a correct password, lock with two monitors, sleep and wake up.

`~/.config/pentad/session.json` (`quickshell/defaults/session.json`) holds options for the lock screen, such as `showMediaOnLock` and `showWeatherOnLock`. The lock screen does not read them yet; media and weather stay off it.

## Overnight mode

Overnight mode keeps the PC running through the night, quiet and dark, and puts everything back in the morning. It is a bar toggle ("Нічний режим" / "Overnight mode", off in the bar by default; switch it on under Settings → Bar → Bar tools) and a control-center button the grid editor can add. A click starts it until the configured end; the right-click menu picks 07:00, 08:00, 09:00 or no end and remembers the choice.

Starting it:

1. Saves the current power profile, output mute, Do not disturb and the brightness of every openrazer device to `$XDG_STATE_HOME/pentad/overnight.json` (or `~/.local/state/pentad/overnight.json`) before anything changes.
2. Blocks sleep with `systemd-inhibit --what=sleep --mode=block` until the end time, and waits until logind has granted it. This is the one guarantee: if logind refuses, nothing else happens and a notification says why; if the block is lost later, the night is undone. With `setpriv` (util-linux) the block also ends if Pentad crashes.
3. Locks the screen with `loginctl lock-session`, the same path as the session menu's Lock: logind hands it to the session's locker (hypridle's `lock_cmd`, normally `pentad lock`). Without hypridle running, Pentad starts `pentad lock` itself.
4. Switches to the power saver profile, mutes the default output, turns on Do not disturb, applies one configured lighting adapter (an OpenRGB profile, or an applicable OpenRazer device) and runs your start command. Each step is optional: a missing program or a failure is skipped and named in the summary notification.
5. Turns the displays off about a second after the click, unless the lock failed: then they stay on and the summary names "screen not locked". Input wakes them only when Hyprland's `misc:mouse_move_enables_dpms` or `misc:key_press_enables_dpms` is on (both are off by default), and what it shows is the lock screen. Some DisplayPort monitors drop their hotplug line once DPMS puts them to sleep and reconnect a few seconds later, which Hyprland lights as a new output; while the displays are dark, an output named in a `monitoradded` event is powered off over DDC/CI instead (`ddcutil --bus N setvcp D6 4`, found through `ddcutil detect`), which keeps its link so it stays dark. Input after at least 10 s of quiet (an `IdleMonitor`) powers those monitors on again (`D6 1`) and ends the mode, as a click would; a stop for any other reason powers them on too. A Pentad restart forgets which monitors it powered off, so after one such a monitor needs its power button. Hypridle can still blank the screen; its suspend is refused because of the block.

At the end (the timer, a click, or a Pentad start that finds the end already passed) the steps that applied are undone in reverse: end command (when the start command succeeded), OpenRGB end profile, openrazer brightness, Do not disturb, mute, power profile. The lock and Hyprland's DPMS are left as they are; only DDC-powered-off monitors are switched back on. A setting is restored only while it still holds the value the mode set, so a change you made during the night stays. Then the sleep block is released and the state file is cleared. A restarted Pentad holds the block for the time that is left; a state file it cannot read is renamed to `overnight.json.broken`.

Options live in `layout.json` under `barTools.overnight`:

| Key | Default | Meaning |
| --- | --- | --- |
| `end` | `"08:00"` | `"07:00"`, `"08:00"`, `"09:00"` or `"none"` (until turned off) |
| `lighting.provider` | `"auto"` | Select one adapter: `auto`, `openrgb`, `razer`, or `none`. Auto uses a configured profile pair or an applicable Razer capability; unconfigured machines need not set up lighting. |
| `openrgb.start`, `openrgb.end` | `"Night"`, `"Day"` | OpenRGB profiles applied with `openrgb --profile`; save them in OpenRGB yourself (letters, digits, spaces, `.`, `_`, `-`, up to 64 characters) |
| `commands.start`, `commands.end` | `""` | Shell commands run with `sh -c` and a 10 second timeout, for example to quiet the fans with your fan control tool and to hand them back in the morning |

OpenRGB, openrazer (`python3` with `openrazer.client`) and the commands are all optional. When lighting is skipped, Pentad shows one actionable Night lighting incomplete notification. Set up lighting opens the provider recovery card. Installation uses the package manager only after confirming device compatibility; Skip next night disables the selected optional provider, without changing any saved restoration for the current night.

## Administrator password prompts

When an app or a Pentad setting asks polkit for an administrator action (a time zone change, a mount, a system service, a network secret), polkit sends the question to the authentication agent of the session. Pentad is that agent: `shell/PolkitAgentHost.qml` loads `shell/PolkitAgentSurface.qml`, which registers Quickshell's `PolkitAgent` and shows a modal card on the focused output with what the app asks for, an account chooser when several accounts may confirm, and the field for the answer PAM wants. Enter confirms, Escape and Cancel decline, a wrong password shakes the card and polkit starts a new attempt by itself. The typed text is cleared as soon as it is sent. The card is `features/polkit/PolkitDialog.qml`; the rules that turn a request into what it shows are in `logic/polkit-agent.mjs`, tested by `tests/quickshell/polkit-agent.test.mjs`.

- **One agent per session.** Polkit accepts the first agent that registers. If another agent (hyprpolkitagent, polkit-gnome) already serves the session, Pentad's stays idle and changes nothing.
- **Optional support.** Quickshell builds polkit support only with `-DSERVICE_POLKIT=ON` (the default). The agent is loaded by URL, so without it only this feature is off: the log says so and another agent has to answer.
- **Off switch.** Settings → Session → Administrator rights (`interface.polkitAgent`, on by default). Turning it off unregisters the agent at once; turning it on registers it again if no other agent took the session meanwhile. A preview never registers.
- **Doctor.** While the agent is registered, the shell writes `registered <pid>` to `$XDG_RUNTIME_DIR/pentad-polkit.state` and clears it when it stops. `pentad doctor` counts Pentad as the session's agent only while that process is alive.
- **Not on the lock screen.** The lock screen is a separate process with its own PAM conversation; a polkit request that arrives while the session is locked waits under it.

## Diagnostics

- `pentad doctor` names a missing `hypridle` or `hyprlock`, a missing `/etc/pam.d/login`, and a `hypridle.conf` without `lock_cmd`.
- If Super+L does nothing while hypridle runs, check that its `lock_cmd` is `pentad lock` (`pentad doctor` says so). Without hypridle Pentad locks by itself, as long as `pentad` is on `PATH`. Settings → Shortcuts shows whether another bind holds Super+L. `pentad lock` reports why it fell back on standard error.
- If a correct password keeps failing, check the layout in the dock first, then the message under the field: pam_faillock locks the account for a few minutes after repeated failures (`faillock --user $USER` lists them; `faillock --user $USER --reset` as root ends a ban).
- Restart and power off in the control center are offered only when logind reports `CanReboot` and `CanPowerOff`. Pentad has no suspend or hibernate action there; sleep goes through hypridle and logind.

If the lock screen fails and the screen stays a solid colour, switch to a TTY (Ctrl+Alt+F3), log in as the same user and start hyprlock on the Wayland display of the session, for example `WAYLAND_DISPLAY=wayland-1 hyprlock` (the socket name is in `$XDG_RUNTIME_DIR`); with `misc:allow_session_lock_restore` it takes over the lock. Do not kill a running locker at random: killing it too early can leave the compositor's session lock unusable.
