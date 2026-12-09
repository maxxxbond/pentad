# Roadmap

Pentad is built in the open, and every task below is open for help. Each one is an issue with what to do, where to start and when it is done. Comment on the issue before you start so nobody does the same work twice, and read [CONTRIBUTING](../CONTRIBUTING.md) first.

Sizes: **S** a few evenings, **M** a week or two, **L** best split into smaller pieces. ⭐ marks a [good first issue](https://github.com/maxxxbond/pentad/labels/good%20first%20issue). Every task carries the [`roadmap`](https://github.com/maxxxbond/pentad/labels/roadmap) label and its version's [milestone](https://github.com/maxxxbond/pentad/milestones).

## 0.3 — The bar and control

The first steps on the bar's edges, released as 0.3.0.

- [Bar: app menu on the window title](https://github.com/maxxxbond/pentad/issues/56) **M**
- [Bar: show any control center tile in the bar](https://github.com/maxxxbond/pentad/issues/57) **M**

## 0.3.x — The bar and control, continued

The bar's edges get more useful, and the whole shell works from the touchpad and the keyboard.

**Bar**
- [Bar: privacy indicator for camera, microphone and screen](https://github.com/maxxxbond/pentad/issues/58) **M**
- [Bar: tray drawer for extra tray icons](https://github.com/maxxxbond/pentad/issues/59) **M**
- [Bar: next meeting chip](https://github.com/maxxxbond/pentad/issues/60) **S** ⭐
- [Bar: transparent bar option](https://github.com/maxxxbond/pentad/issues/61) **S** ⭐
- [Bar: auto-hide outside games](https://github.com/maxxxbond/pentad/issues/62) **S**

**Touchpad**
- [Touchpad: Board follows a three-finger swipe](https://github.com/maxxxbond/pentad/issues/63) **M**
- [Touchpad: workspaces follow a horizontal swipe](https://github.com/maxxxbond/pentad/issues/64) **M**
- [Touchpad: list gestures in Settings → Input](https://github.com/maxxxbond/pentad/issues/65) **S**

**Keyboard**
- [Keyboard: focus the bar from the keyboard](https://github.com/maxxxbond/pentad/issues/66) **M**
- [Keyboard: arrow keys on the island and its card](https://github.com/maxxxbond/pentad/issues/67) **S** ⭐
- [Keyboard: audit every surface without a mouse](https://github.com/maxxxbond/pentad/issues/68) **M**

## 0.4 — Reliability and first run

Everything that exists works on real machines, starts fast, uses less memory and installs in one go.

**On real hardware**
- [Check unverified features on real hardware](https://github.com/maxxxbond/pentad/issues/69) **M**
- [Test on laptops and on two-monitor setups](https://github.com/maxxxbond/pentad/issues/70) **M**

**Performance**
- [Performance: measure and publish a baseline](https://github.com/maxxxbond/pentad/issues/71) **S** ⭐
- [Performance: scale the wallpaper before reading its colours](https://github.com/maxxxbond/pentad/issues/72) **S** ⭐
- [Performance: fold Shelf and Activities into the batched startup read](https://github.com/maxxxbond/pentad/issues/73) **S** ⭐
- [Performance: build rarely used services on first use](https://github.com/maxxxbond/pentad/issues/74) **M**
- [Performance: no work while idle or locked](https://github.com/maxxxbond/pentad/issues/75) **M**
- [Performance: startup time budget in CI](https://github.com/maxxxbond/pentad/issues/76) **M**
- [Split the island into smaller components](https://github.com/maxxxbond/pentad/issues/77) **M**

**First run**
- [First run: recommended apps step](https://github.com/maxxxbond/pentad/issues/78) **M**
- [Undo an update with a snapshot](https://github.com/maxxxbond/pentad/issues/79) **M**
- [Move Pentad to a new computer](https://github.com/maxxxbond/pentad/issues/80) **M**

## 0.5 — Your desktop

- [Quick Look: preview a file with Space](https://github.com/maxxxbond/pentad/issues/81) **M**
- [Modes: Work, Play, Study](https://github.com/maxxxbond/pentad/issues/82) **M**
- [Picture in picture for any window](https://github.com/maxxxbond/pentad/issues/83) **M**
- [Text snippets](https://github.com/maxxxbond/pentad/issues/84) **M**
- [Bar on any screen edge](https://github.com/maxxxbond/pentad/issues/85) **M**
- [App theming: more apps](https://github.com/maxxxbond/pentad/issues/86) **S** ⭐

**Sound**

For people who care how music sounds: start with bit-perfect playback and the signal path.

- [Sound: bit-perfect playback and the real format on the island](https://github.com/maxxxbond/pentad/issues/91) **M**
- [Sound: signal path in the control center](https://github.com/maxxxbond/pentad/issues/92) **M**
- [Sound: equalizer with headphone presets](https://github.com/maxxxbond/pentad/issues/93) **M**
- [Sound: exclusive mode for a DAC](https://github.com/maxxxbond/pentad/issues/94) **M**
- [Sound: Music, Games and Calls profiles](https://github.com/maxxxbond/pentad/issues/95) **M**

## 0.6 — Ecosystem

- [Catalog in Settings for widgets, adapters, themes and translations](https://github.com/maxxxbond/pentad/issues/87) **L**
- [Nothing-inspired theme](https://github.com/maxxxbond/pentad/issues/88) **M**
- [Dot-matrix wallpaper](https://github.com/maxxxbond/pentad/issues/89) **S** ⭐
- [Run on Niri](https://github.com/maxxxbond/pentad/issues/90) **L**

## Always welcome

- Translations: add your language ([how](development/translations.md)). ⭐
- Widgets ([how to write one](development/create-a-widget.md)). ⭐
- Game adapters for more games ([how](../packages/game-adapters/v1/README.md)). ⭐
- Bug reports with steps and your Hyprland version, through the issue templates.

Plans change as we learn; the issues are the current state.
