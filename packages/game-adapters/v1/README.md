# Game adapters, version 1

A game adapter teaches Pentad about one game: where the game's data comes from, which moments
are worth a clip and which numbers are worth showing. It is a git repository with a `manifest.json` and sample data, and **no code**.
Pentad does every read, write and listen itself and runs the adapter's rules; the adapter cannot
run programs, reach the network or open any file its manifest does not name.

Pentad keeps no game in its own code. Counter-Strike 2 and Minecraft are adapters like anyone
else's: [maxxxbond/pentad-cs2](https://github.com/maxxxbond/pentad-cs2) and
[maxxxbond/pentad-minecraft](https://github.com/maxxxbond/pentad-minecraft) are good places to start.

- [What a moment is](#moments)
- [Your numbers on the game card](#stats)
- [The manifest](#the-manifest)
- [Sources](#sources)
- [Conditions](#conditions)
- [Permissions and updates](#permissions-and-updates)
- [Limits](#limits)
- [Samples and testing](#samples-and-testing)

## Moments

An adapter's rules turn the game's data into moments:

```json
{ "rule": "ace", "kind": "ace", "label": "Ace", "weight": 1.0, "seconds": 14 }
```

- `kind` is one of `multikill`, `ace`, `mvp`, `clutch`, `boss`, `win`, `death`, `achievement`, `round`, `custom`.
- `label` is what the island says ("Ace saved"), plain text, at most 40 characters.
- `weight` from 0 to 1 says how big the moment is. In Settings → Games the person picks Every moment
  (0.25 and up), Big moments (0.6, the default) or Only the best (0.9).
- `seconds` is how far back the clip reaches.

Pentad saves the clip from instant replay, shows it on the island and counts it in the summary after
the game.

A `death` moment is also the killcam: for 90 seconds after it, the overlay's Now tab (Alt+Z) offers
Watch it, which saves the seconds before the death from instant replay and plays them from just
before it. Give it a low weight so it does not save a clip on its own.

A `round` moment says a round or a match just ended. It saves no clip and leaves no mark: a break
reminder that comes due mid-round waits for it, for up to five minutes, so the reminder never lands
in the middle of a fight. Give it weight 0.

## Stats

`stats` are up to 6 numbers Pentad keeps while the game runs, from the same data the rules read:

```json
"stats": [
  { "id": "kills", "label": "Kills", "labels": { "uk": "Вбивства" }, "value": "player.match_stats.kills" },
  { "id": "deaths", "label": "Deaths", "labels": { "uk": "Смерті" }, "value": "player.match_stats.deaths" },
  { "id": "best", "label": "Best round", "value": "player.state.round_kills", "keep": "max" },
  { "id": "aces", "label": "Aces", "when": "rises(player.state.round_kills) && player.state.round_kills == 5", "keep": "count" }
],
"card": ["kills", "deaths", "aces"]
```

- `label` is plain text, at most 24 characters. `labels` gives it in other languages by code (`uk`,
  `de`, `pt_BR`); Pentad shows the one for the interface language, then the language without its
  region, then `label`.
- `value` is a condition that gives a number. `keep` says what to do with it: `last` (the default,
  for numbers the game already adds up, like match stats), `max`, `min` or `sum`. `count` takes no
  `value`: it counts the payloads that match `when`, `match` or both, like log lines.
- `source`, `match` and `when` work as in rules, and only data about the person playing counts
  (`own`). What was already in a log when Pentad started listening counts for nothing.
- `card` names up to 3 stats, in order, for the island: the card of a game left in the background
  shows them in one line ("Kills 23 · Deaths 11 · Aces 1"), and so does the summary after the game.
  Without `card` the first three are shown. All stats show in the overlay's Now tab (Alt+Z).

Numbers start again with every game session and stay until the next one, so the summary still has
them after the game closes. Stats ask for no permission of their own: they read only what the
sources already give. They came in Pentad 0.5, so an adapter with them sets `"minPentad": "0.5"`;
an older Pentad refuses the unknown keys.

## The manifest

```json
{
  "$schema": "https://raw.githubusercontent.com/maxxxbond/pentad/main/packages/game-adapters/v1/manifest.schema.json",
  "adapterApi": 1,
  "id": "maxxxbond.cs2",
  "name": "Counter-Strike 2 highlights",
  "description": "Saves multi-kills, aces, MVP rounds and won matches.",
  "version": "1.0.0",
  "minPentad": "0.2",
  "games": ["steam/730"],
  "docs": "https://developer.valvesoftware.com/wiki/Counter-Strike:_Global_Offensive_Game_State_Integration",
  "sources": [
    { "id": "gsi", "type": "valve-gsi", "folder": "game/csgo/cfg",
      "data": ["provider", "map", "round", "player_id", "player_state", "player_match_stats"] }
  ],
  "own": "provider.steamid == player.steamid",
  "scopes": {
    "round": { "key": "map.round", "start": "player.state.round_kills > 0",
               "ends": "round.phase == 'over' || player.state.health == 0", "quietSeconds": 6 }
  },
  "rules": [
    { "id": "ace", "scope": "round", "when": "player.state.round_kills >= 5",
      "emit": { "kind": "ace", "label": "Ace", "weight": 1.0 } },
    { "id": "3k", "scope": "round", "when": "player.state.round_kills >= 3",
      "emit": { "kind": "multikill", "label": "3 kills", "weight": 0.6 } }
  ]
}
```

| Key | What it says |
| --- | --- |
| `adapterApi` | `1`. A Pentad that reads a newer version says so instead of guessing. |
| `id` | `<owner>.<name>`, lower case. Use your GitHub name as the owner. |
| `name`, `description`, `author`, `version` | Shown in Settings. `version` is `x.y.z`. |
| `minPentad` | The oldest Pentad the adapter works with. |
| `games` | 1 to 8 of `steam/<app id>`, `heroic/<legendary\|gog\|nile>/<app>` and `window/<class beginning>` (lower case; Minecraft's window class carries its version, so `window/minecraft`). A `window/` entry also makes game mode treat those windows as a game. |
| `docs` | A link to the game's own description of the interface you read. Undocumented interfaces, memory reading and screen reading are never accepted. |
| `sources` | Where the data comes from, below. |
| `own` | A condition that is true for data about the person playing. Payloads where it is false (spectating someone) count for nothing. |
| `remember` | Values to keep between payloads, like the player's name from a log: `{ "match": "Setting user: (?P<name>\\w+)$", "set": { "player": "m.name" } }`, then `vars.player` in conditions. |
| `scopes` | What a round or a match is: `key` (a new value starts a new one), `start` (when the clip should begin; else the first matching rule), `ends`, and `quietSeconds` (a scope with a moment ends after this long without a bigger one). |
| `rules` | `id`, `source` (default the first), `scope` (optional), `match` (log sources: a pattern; its named groups are `m.<name>`), `when` (a condition), `emit` (the moment). |
| `stats`, `card` | The numbers the game card shows, [above](#stats). |
| `fixtures` | The folder with samples (default `fixtures`). |

Inside a scope only the weightiest moment is kept, and only once: three kills, then four, then five
in one round give one clip of the ace that starts at the first kill. Without a scope a payload is one
moment: of the rules it matches, the weightiest counts, and its clip reaches `emit.seconds` back
(default 15).

Unknown keys are refused, so a typo or a key from a later version never goes unnoticed.

## Sources

| `type` | Keys | What Pentad does |
| --- | --- | --- |
| `valve-gsi` | `folder` (the cfg folder inside the game, like `game/csgo/cfg`), `data` (the Game State Integration blocks) | Writes `gamestate_integration_pentad_<id>.cfg` into that folder of every Steam library that has the game, with a port and a token it picks, and listens on `127.0.0.1` while the game is open. Only posts with the token count. The adapter never supplies the file's text: a Source engine config can run commands and bind keys. The file is written while the game is closed (the game reads it when it starts) and removed when the adapter is turned off or removed. Works for Counter-Strike 2 and Dota 2. |
| `log` | `path` (one, or up to 4 where the newest file counts), `encoding` (`utf-8`, `utf-16` for Windows games under Proton, `latin-1`) | Follows new lines, one payload each (`line`). Existing lines only seed `remember` and `rises()`. Once the adapter reports `listening`, new lines count, including the first line of a file created, replaced or truncated after startup. Lines are cut at 4096 characters. |
| `json-file` | `path` | Reads the file again whenever it changes (up to 1 MB); its object is the payload. |

Paths start with `${install}` (the game's folder, Steam games), `${prefix}` (the Windows user folder
of a Proton game, `drive_c/users/steamuser`), `${home}`, `${data}` (`~/.local/share`) or `${state}`
(`~/.local/state`). A `*` stands for one folder or part of a name. Only `.log`, `.txt`, `.json` and
`.jsonl` files can be read; `..`, absolute paths, links that lead outside the folder and private
folders (`.ssh`, `.gnupg`, keyrings, browser profiles, Pentad's own) are refused.

The next sources are planned in this order: a local HTTP API polled while the game runs (League of
Legends), a local WebSocket (Rocket League), and binary UDP telemetry described by a structure
(racing games) or decoded in WebAssembly.

## Conditions

`own`, `when`, scope `key`, `start` and `ends`, and the values in `remember.set` are written in a
small subset of [CEL](https://cel.dev):

- field paths `map.round`, `allplayers['7656…'].state`, list items `list[0]`;
- numbers, `'strings'` or `"strings"`, `true`, `false`, `null`;
- `==` `!=` `<` `<=` `>` `>=`, `&&` `||` `!`, `+` `-` `*` `/` `%`, parentheses;
- `has(x)` (the field is there), `int(x)`, `string(x)`, `size(x)`;
- `rises(x)`: the number went up since the previous payload. The first payload after Pentad starts
  only sets where it starts from, so a restart in the middle of a match never fires;
- `changed(x)`: the value differs from the previous payload's;
- `text.contains('a')`, `text.startsWith('a')`, `text.endsWith('a')`.

A missing field is `null`. `null` and values of different kinds are never smaller or larger than
anything, so `player.state.round_kills >= 3` is simply false when the field is missing. There are no
loops, no other functions and no way to call out. A condition has at most 500 characters.

Patterns for `match` are Python regular expressions without back-references, look-around, atomic
groups or a repeat inside a repeat like `(a+)+`, at most 300 characters, so a strange line can
never keep Pentad busy.

## Permissions and updates

The person never reads a list of permissions the author wrote: Pentad works them out from the
sources, so they cannot drift from what the adapter does.

| From | The person reads |
| --- | --- |
| `valve-gsi` | Receives what the game sends to this computer · Adds a settings file to the game's folder |
| `log`, `json-file` | Reads `<path>` |
| always | Can save clips from instant replay · No network, no other files and no programs |

Installing: Settings → Games → Game adapters → Install from a link. Pentad downloads the repository
(https only, no submodules, hooks or links, at most 5 MB), checks the manifest and shows the lines
above. Install installs exactly the commit that was shown and only if its permissions are the ones
the person saw.

Updating happens only when the person presses Update. A new version with the same permissions is
installed and the one before is kept: Back to `<version>` returns to it. A version that wants more
lists only what is new and waits for Allow and update; until then the old one keeps working.

Every installed file is hashed. An adapter whose files changed after installing does not run until
it is installed again. A folder an author puts into `~/.local/share/pentad/adapters/<id>/` by hand is
marked as added by hand and runs without these checks, which is how you develop one. Every install,
update, rollback, switch and removal is written to `~/.local/state/pentad/adapters.log`.

## Limits

- One adapter runs per game: with two for the same game, the first by id runs.
- A clip at most every 20 seconds and 20 an hour from one adapter; the same kind of moment from two
  adapters within 10 seconds counts once.
- An adapter that reports more than 30 moments a minute is stopped until the game is started again.
- Up to 4 sources, 60 rules, 4 scopes, 10 `remember` entries, 6 stats and 3 on the card.

## Samples and testing

Put recorded data in `fixtures/<name>.jsonl`, one payload per line, and the moments it must give in
`fixtures/<name>.expected.json`:

```json
{"t": 0, "source": "gsi", "data": {"map": {"phase": "live", "round": 3}, "player": {"…": "…"}}}
{"t": 10.5, "source": "log", "line": "[CHAT] Steve has made the advancement [Stone Age]"}
{"t": 0, "source": "log", "line": "Setting user: Steve", "catchUp": true}
```

```json
[{ "rule": "3k", "kind": "multikill", "label": "3 kills", "seconds": 18 }]
```

`t` is seconds since the start; `catchUp` marks what was already in the log when Pentad started
listening. `seconds` in the expected moments is compared only where you give it.

A sample can also say what the stats are at its end, in `fixtures/<name>.stats.json`:

```json
{ "kills": 12, "deaths": 4, "best": 3 }
```

```sh
pentad adapter check .          # is the manifest valid, and what may it do
pentad adapter test .           # replay every sample and compare
pentad adapter run <id> --record fixtures/new.jsonl   # record a real session (installed adapter)
```

Record a sample after every game update that changes the data, and keep the samples in the
repository: they are how the next person knows your rules still work. The adapters in
`maxxxbond/pentad-cs2` run `pentad adapter test` in GitHub Actions on every push.
