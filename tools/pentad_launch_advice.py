#!/usr/bin/env python3
"""How a Steam game starts on this computer, for the game hub's game page.

  pentad_launch_advice.py APPID [--offline]

Prints one JSON object:
  {"tool": "proton_9" | "" , "toolDefault": "proton_experimental" | "", "options": "-novid" | "",
   "rating": {"tier": "platinum", "trending": "gold", "total": 1234} | null}

`tool` is the compatibility tool Steam is set to use for this game (Properties → Compatibility),
`toolDefault` the one set for every game (Steam Play), both as Steam names them; `options` are the
game's launch options without Pentad's own part. `rating` is the game's summary on ProtonDB
(protondb.com), the reports of people who played it through Proton: only the app id is sent, the
answer is kept for a week in ~/.cache/pentad/protondb, and an old answer is used when the site cannot
be reached. --offline only reads that cache.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from pentad_sources import HOME, STEAM_ROOTS, vdf  # noqa: E402

APPID = re.compile(r'^\d{1,12}$')
TIERS = ('platinum', 'gold', 'silver', 'bronze', 'borked', 'native', 'pending')
SUMMARY = 'https://www.protondb.com/api/v1/reports/summaries/{appid}.json'
CACHE_SECONDS = 7 * 24 * 3600
TIMEOUT = 5


def steam_roots() -> list[Path]:
    roots, seen = [], set()
    for name in STEAM_ROOTS:
        try:
            real = (HOME / name).resolve(strict=True)
        except OSError:
            continue
        if real not in seen:
            seen.add(real)
            roots.append(real)
    return roots


def child(tree, *names):
    """tree[name][name]…, matching names without regard to case; None when a step is missing."""
    for name in names:
        if not isinstance(tree, dict):
            return None
        found = None
        for key, value in tree.items():
            if key.lower() == name.lower():
                found = value
                break
        tree = found
    return tree


def read_vdf(path: Path) -> dict:
    try:
        return vdf(path.read_text(errors='replace'))
    except OSError:
        return {}


def tools(appid: str, roots: list[Path]) -> tuple[str, str]:
    for root in roots:
        mapping = child(read_vdf(root / 'config' / 'config.vdf'), 'InstallConfigStore', 'Software', 'Valve', 'Steam', 'CompatToolMapping')
        if not isinstance(mapping, dict):
            continue
        own = child(mapping, appid, 'name')
        default = child(mapping, '0', 'name')
        return (own if isinstance(own, str) else ''), (default if isinstance(default, str) else '')
    return '', ''


def launch_options(appid: str, roots: list[Path]) -> str:
    from pentad_play import without_hook
    for root in roots:
        for config in sorted((root / 'userdata').glob('*/config/localconfig.vdf')):
            options = child(read_vdf(config), 'UserLocalConfigStore', 'Software', 'Valve', 'Steam', 'apps', appid, 'LaunchOptions')
            if isinstance(options, str) and options.strip():
                return ' '.join(without_hook(options.replace('\\"', '"')).split())[:300]
    return ''


def cache_dir() -> Path:
    cache = os.environ.get('XDG_CACHE_HOME') or str(HOME / '.cache')
    return Path(cache) / 'pentad' / 'protondb'


def clean_rating(data) -> dict | None:
    if not isinstance(data, dict) or data.get('tier') not in TIERS:
        return None
    total = data.get('total')
    trending = data.get('trendingTier')
    return {'tier': data['tier'], 'trending': trending if trending in TIERS else '',
            'total': total if isinstance(total, int) and not isinstance(total, bool) and total >= 0 else 0}


def rating(appid: str, offline: bool = False, fetch=None, folder: Path | None = None, now: float | None = None) -> dict | None:
    folder = folder or cache_dir()
    path = folder / f'{appid}.json'
    now = time.time() if now is None else now
    cached = None
    try:
        cached = json.loads(path.read_text(encoding='utf-8'))
        fresh = now - path.stat().st_mtime < CACHE_SECONDS
    except (OSError, ValueError):
        fresh = False
    if cached is not None and (fresh or offline):
        return clean_rating(cached)
    if offline:
        return None
    try:
        data = (fetch or download)(SUMMARY.format(appid=appid))
    except Exception:  # the site is down or offline: an old answer is better than none
        return clean_rating(cached)
    if clean_rating(data) is None:
        data = {'tier': 'pending', 'total': 0}
    try:
        folder.mkdir(parents=True, exist_ok=True)
        partial = path.with_name(path.name + '.part')
        partial.write_text(json.dumps(data), encoding='utf-8')
        os.replace(partial, path)
    except OSError:
        pass
    return clean_rating(data)


def download(url: str) -> dict:
    request = urllib.request.Request(url, headers={'User-Agent': 'Pentad', 'Accept': 'application/json'})
    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT) as answer:
            return json.loads(answer.read(65536).decode('utf-8', 'replace'))
    except urllib.error.HTTPError as error:
        if error.code == 404:  # no reports yet
            return {}
        raise


def advice(appid: str, offline: bool = False, roots: list[Path] | None = None) -> dict:
    roots = steam_roots() if roots is None else roots
    tool, default = tools(appid, roots)
    return {'tool': tool, 'toolDefault': default, 'options': launch_options(appid, roots), 'rating': rating(appid, offline)}


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog='pentad_launch_advice.py')
    parser.add_argument('appid')
    parser.add_argument('--offline', action='store_true')
    args = parser.parse_args(argv)
    if not APPID.match(args.appid):
        print(json.dumps({'ok': False, 'reason': 'bad-appid'}))
        return 2
    print(json.dumps(advice(args.appid, args.offline)))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
