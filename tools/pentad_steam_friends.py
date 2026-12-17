#!/usr/bin/env python3
"""Which Steam friends are in a game now, for the island (Settings → Games → Friends playing).

  pentad_steam_friends.py

Prints one JSON object:
  {"ok": true, "playing": [{"id": "7656…", "name": "Andriy", "game": "Counter-Strike 2", "appid": "730"}]}
  {"ok": false, "problem": "no-key" | "no-account" | "offline" | "denied"}

Steam's Web API answers with the friends of the account last signed in to Steam on this computer
(config/loginusers.vdf) and what each one plays. It needs the person's own Web API key, from
steamcommunity.com/dev/apikey, in ~/.config/pentad/steam-api-key; the key and the account id are
the only things sent, to api.steampowered.com. Friends whose profile is private show as not playing.
"""

from __future__ import annotations

import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from pentad_launch_advice import child, read_vdf, steam_roots  # noqa: E402
from pentad_sources import HOME  # noqa: E402

KEY = re.compile(r'^[0-9A-Fa-f]{32}$')
STEAM_ID = re.compile(r'^7656\d{13}$')
API = 'https://api.steampowered.com'
TIMEOUT = 8
# GetPlayerSummaries takes at most 100 ids at a time.
BATCH = 100
MOST_FRIENDS = 600


def key_path() -> Path:
    config = os.environ.get('XDG_CONFIG_HOME') or str(HOME / '.config')
    return Path(config) / 'pentad' / 'steam-api-key'


def read_key(path: Path | None = None) -> str:
    try:
        text = (path or key_path()).read_text(encoding='utf-8', errors='replace').strip()
    except OSError:
        return ''
    return text if KEY.match(text) else ''


def account(roots: list[Path] | None = None) -> str:
    """The Steam id of the account signed in last (MostRecent), else the newest one."""
    best, newest = '', -1
    for root in steam_roots() if roots is None else roots:
        users = child(read_vdf(root / 'config' / 'loginusers.vdf'), 'users')
        if not isinstance(users, dict):
            continue
        for steam_id, user in users.items():
            if not STEAM_ID.match(steam_id) or not isinstance(user, dict):
                continue
            if str(child(user, 'MostRecent') or '') == '1':
                return steam_id
            try:
                stamp = int(child(user, 'Timestamp') or 0)
            except ValueError:
                stamp = 0
            if stamp > newest:
                best, newest = steam_id, stamp
    return best


def download(url: str) -> dict:
    request = urllib.request.Request(url, headers={'User-Agent': 'Pentad', 'Accept': 'application/json'})
    with urllib.request.urlopen(request, timeout=TIMEOUT) as answer:
        return json.loads(answer.read(2 * 1024 * 1024).decode('utf-8', 'replace'))


def clean(text, limit: int) -> str:
    return re.sub(r'[\x00-\x1f\x7f]', '', str(text or '')).strip()[:limit]


def playing(key: str, steam_id: str, fetch=None) -> list[dict]:
    fetch = fetch or download
    query = urllib.parse.urlencode({'key': key, 'steamid': steam_id, 'relationship': 'friend'})
    listing = fetch(f'{API}/ISteamUser/GetFriendList/v1/?{query}')
    friends = child(listing, 'friendslist', 'friends')
    ids = [str(item.get('steamid')) for item in friends if isinstance(item, dict)] if isinstance(friends, list) else []
    ids = [value for value in ids if STEAM_ID.match(value)][:MOST_FRIENDS]
    result = []
    for start in range(0, len(ids), BATCH):
        query = urllib.parse.urlencode({'key': key, 'steamids': ','.join(ids[start:start + BATCH])})
        players = child(fetch(f'{API}/ISteamUser/GetPlayerSummaries/v2/?{query}'), 'response', 'players')
        for player in players if isinstance(players, list) else []:
            if not isinstance(player, dict):
                continue
            game, appid = clean(player.get('gameextrainfo'), 120), clean(player.get('gameid'), 20)
            if not game or not re.match(r'^\d{1,20}$', appid):
                continue
            friend = clean(player.get('steamid'), 17)
            if STEAM_ID.match(friend):
                result.append({'id': friend, 'name': clean(player.get('personaname'), 64) or friend,
                               'game': game, 'appid': appid})
    result.sort(key=lambda item: (item['name'].lower(), item['id']))
    return result


def poll(fetch=None, key: str | None = None, steam_id: str | None = None) -> dict:
    key = read_key() if key is None else key
    if not key:
        return {'ok': False, 'problem': 'no-key'}
    steam_id = account() if steam_id is None else steam_id
    if not steam_id:
        return {'ok': False, 'problem': 'no-account'}
    try:
        return {'ok': True, 'playing': playing(key, steam_id, fetch)}
    except urllib.error.HTTPError as error:
        return {'ok': False, 'problem': 'denied' if error.code in (401, 403) else 'offline'}
    except (OSError, ValueError):
        return {'ok': False, 'problem': 'offline'}


def main(argv: list[str]) -> int:
    if argv:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    print(json.dumps(poll()))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
