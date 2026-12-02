# Updates indicator

A bar status icon for pending system updates and Arch Linux news. It needs `checkupdates` from
`pacman-contrib`; without it (another distribution, or the package missing) the indicator never shows.

- `tools/pentad_updates.py check` runs `checkupdates` (its own copy of the sync databases, so checking never
  changes the system), then `paru -Qua` or `yay -Qua` when one is installed and `flatpak remote-ls --updates`
  when Flatpak is installed. It reads the last "starting full system upgrade" line of `/var/log/pacman.log`
  and returns the items of `https://archlinux.org/feeds/news/` published after it (the last 30 days when the
  log has none). The feed is read with a 15 s timeout and a 512 KiB limit; a failed fetch leaves the package
  list intact.
- `tools/pentad_updates.py upgrade` opens a terminal (`$TERMINAL`, else `xdg-terminal-exec`, kitty, foot,
  Alacritty, Ghostty, WezTerm, Konsole, GNOME Terminal, Console, xterm) running the AUR helper or
  `sudo pacman -Syu`, and returns at once. The window waits for Enter at the end.
- `services/Updates.qml` (`services.updates`) checks 90 s after start-up and then every three hours, and again
  5 and 25 minutes after an upgrade was opened. A failed check keeps the last good list and marks it stale.
  Preview mode shows `logic/updates.mjs` `sampleState`.
- `features/bar/UpdatesIndicator.qml` sits before the status cluster. It is hidden with nothing to do, muted
  with updates only, and amber while news is waiting. The popup lists the news (each opens in the browser),
  up to eight packages with their version change, "Update in terminal" and "Check again".
