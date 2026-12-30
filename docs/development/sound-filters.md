# Sound filters and the equalizer

Settings → Sound → Equalizer and → Microphone hold chains of filters that work for every app: what
plays on an output device passes that device's chain, and what the microphone picks up passes the
microphone's. Each output keeps its own chain. Everything is off at first, and with every chain off no
process runs.

- **Filters.** Noise suppression (RNNoise or DeepFilterNet), noise gate, equalizer (ten bands), headphone
  correction (AutoEq), automatic loudness, compressor, de-esser, limiter, gain, and any LADSPA effect installed on the computer with one or two channels.
  Sound passes them from top to bottom. Their types, limits and texts are `moduleTypes` in
  `logic/sound-filters.mjs`; a new one is an entry there and a case in `stages()`.
- **How it runs.** `services/SoundFilters.qml` keeps one `pipewire -c <config>` process per active chain,
  a PipeWire filter-chain started by `tools/pentad_sound.py run`. The config goes to
  `$XDG_RUNTIME_DIR/pentad/sound/`; nothing in `~/.config/pipewire` is read or written. The process ends
  with the shell, and sound then goes straight to the device.
- **Where it sits.** The nodes carry `filter.smart`, so WirePlumber (0.5 or newer) puts them between the
  apps and the device. The device stays the default one and keeps its volume. An output chain names its
  device in `filter.smart.target` and does not run while the device is away; the microphone's chain
  follows the default input. Recording what plays (a monitor source) takes the sound before the output's
  filters.
- **Changes.** A moved slider goes to the running chain through `pw-cli set-param`, one command at a time
  with only the newest values. Adding, removing, switching or reordering a filter starts the chain anew,
  with a moment of unfiltered sound. A chain that stops by itself is started again up to four times; then
  the page says so and offers "Try again".
- **Hidden nodes.** All nodes are called `pentad.fx.*`. `services/Audio.qml` lists them neither as
  devices nor as apps, and `deviceBehind()` reads a link to a filter as a link to its device.
- **Loudness.** On an output the equalizer first turns everything down by the highest point of its
  curve, so boosted bands do not clip.
- **Packages.** The equalizer, headphone correction and gain need PipeWire alone. Noise suppression needs
  `noise-suppression-for-voice`; the gate, compressor and limiter need `swh-plugins`; automatic loudness
  and the de-esser need `lsp-plugins-ladspa`; DeepFilterNet needs `deepfilternet-ladspa`. A filter whose
  package is missing is skipped and the rest of the chain works. PipeWire's own `noisegate` is not used:
  in PipeWire 1.6.12 as built by Nix it never opened.
- **Document.** `~/.config/pentad/sound.json`: `mic` and `outputs` (by PipeWire node name), each
  `{ on, modules }`, `profiles` and `quality`. A bad value falls back to its default alone. Backups carry it.
- **Headphone presets.** `assets/sound/headphones.tsv` is made by
  `scripts/generate-headphone-presets.py`; see [AutoEq](../third-party/autoeq.md). The search reads the
  file in the helper, so the shell never holds it.

## The microphone in plain words

Settings → Sound → Microphone has three cards: "Your voice" (the switch, tuning and the sample), "Fine
tuning" (five sliders) and "All filters", folded, with every number. `logic/voice.mjs` turns sliders into
filters and back.

- **Sliders.** They hold no values of their own: each reads and moves the filters of the microphone's
  chain, and adds one at its place in the order when it is missing. An equalizer curve the tone slider
  cannot make is named as the person's own.
- **Tune to my voice.** The microphone's chain stops for 11 seconds, `pentad_sound.py sample` records 3
  seconds of the room and 8 of speech with `pw-record` and measures both, and `tunedParts()` turns the
  levels into slider positions. Nothing leaves the computer and no model is involved.
- **The sample.** It stays in `$XDG_RUNTIME_DIR` while a sound page is open and is deleted after that.
  "After" plays it into `pentad.fx.sample`, a second run of the microphone's filters that plays on the
  default output, so moved sliders are heard at once.
- **DeepFilterNet.** It is off until the person switches it on, also after tuning, because it takes about
  half a processor core. RNNoise is used otherwise.

## Profiles

Settings → Sound → Profiles: Music, Games and Calls each set an output, an equalizer preset and a volume;
a part left at "Do not change" stays as it is. `logic/sound-profiles.mjs` decides and plans,
`services/SoundProfiles.qml` carries the plan out through `services/Audio.qml`.

- **Switching.** While "Switch by itself" is on, an open game (`services/GameMode.qml`, also behind other
  windows) starts Games, and a voice app or a browser at the microphone starts Calls. A call outweighs a
  game. Music starts only by hand. A profile chosen by hand holds until a game or a call starts after it,
  and returns when that ends. Changes count after 1 second, the end of a call or game after 4.
- **Putting back.** The end returns the output and volume from before. Whatever the person changed in the
  meantime stays. This is kept in memory only: a shell restarted during a game takes the game's sound as
  the starting point.
- **Equalizer.** The preset plays over the output's saved chain (`SoundFilters.overlay`) and never changes
  it. Headphone correction and the other filters stay on; on an output whose filters are off only the
  equalizer plays.

## What reaches the device

`services/SoundPath.qml` with `logic/signal-path.mjs`; the facts come from one `pw-dump` in
`tools/pentad_sound.py path`, read every 3 seconds while a view holds the service.

- **Signal path.** The control center's sound page shows playing streams linked to an output, directly
  or through Pentad's filters. It reads the format at each end and warns about a converted sample rate,
  fewer bits or Bluetooth compression. Filters, volume and mixing are named as steps. When a format is
  missing or PipeWire marks the output as virtual, the device's format may be unknown. Matching
  formats describe what PipeWire reports and cannot establish how the player decoded the track or
  whether the samples stayed identical.
- **Follow the sample rate.** Sets PipeWire's `clock.allowed-rates` through its settings metadata, and again
  after PipeWire restarts. The rates from before are kept in `sound.json` and put back when it is switched
  off. PipeWire changes the rate when a sound starts, and only while nothing else plays: a track that already
  plays keeps the old one until it is paused or restarted. While this is on, the island's player shows
  the device's reported format beside the time when there is a single stream with the same app or
  program name.
- **A device for music.** Music apps (`logic/sound-mix.mjs`) are sent to the chosen device and everything
  else away from it. The default output moves to another device once, when the mode starts or the device
  connects. The mode moves each stream at most once while that device stays connected. "None" makes the
  device the default again if it was before and sends the streams Pentad moved to the default output.
  A player in a browser does not count as a music app unless its stream is marked as music.

Preview edits a sample and runs nothing; safe mode runs no filters.

Tests: `tests/quickshell/sound-filters.test.mjs`, `tests/quickshell/voice.test.mjs`, `tests/quickshell/sound-profiles.test.mjs`,
`tests/quickshell/signal-path.test.mjs`, `tests/tools/test_pentad_sound.py`.
