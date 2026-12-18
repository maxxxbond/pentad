# Channels: testing changes from main

Work lands on `main`, and releases are cut from there (see [releasing](releasing.md)). Choose the stable package or test changes from `main` using the `dev` channel. The old `dev` branch remains a mirror for earlier installed packages.

| Channel | What runs | Updates |
| --- | --- | --- |
| `stable` (default) | the installed package (`pentad` or `pentad-git` from pacman) | with the system, `pacman -Syu` |
| `dev` | a build of the `main` branch in the user's data folder | `pentad update`, or by itself every 10 minutes |

## Commands

```sh
pentad channel                 # which channel runs and, on dev, which commit
pentad channel dev             # build main, switch to it, turn on automatic updates
pentad channel dev --manual    # the same without automatic updates
pentad update                  # dev: fetch, rebuild if the branch moved, restart the shell
pentad update --force          # rebuild even if it did not move
pentad channel stable          # back to the installed package
```

Nothing needs root. The dev build needs `git` and `nodejs`; with `cargo` it also builds Spotlight's file index.

## How it works

- `pentad channel dev` clones the branch into `~/.local/share/pentad/channels/dev/src`, builds it and installs it with `packaging/install.sh --prefix ~/.local/share/pentad/channels/dev/prefix`. A build that fails leaves the current shell and channel as they were; the output is in `~/.local/state/pentad/channel-update.log`.
- The choice is the file `~/.local/state/pentad/channel`. The installed launcher reads it and hands every command to the dev launcher, so `pentad start` in the Hyprland config and the key bindings follow the channel without edits. Commands with `--path` or `--development`, and `pentad channel` and `pentad update` themselves, always run from the installed package, so switching back works even when a dev build is broken.
- Switching or updating stops the shell of either channel and starts the chosen one through Hyprland (`hyprctl dispatch`), so it keeps the session's environment and does not depend on the terminal that asked.
- Automatic updates are the systemd user timer `pentad-dev-update.timer`. A run skips while a game runs or quiet mode is on (`~/.cache/pentad-focus`) and tries again ten minutes later. After an update a notification names the newest change; a commit that does not build is reported once.
- Both channels read the same settings in `~/.config/pentad`. A dev build may migrate a setting that the stable package then reads in its new form.

`PENTAD_DEV_REPO` and `PENTAD_DEV_BRANCH` point the channel at another clone or branch, for example a fork.
