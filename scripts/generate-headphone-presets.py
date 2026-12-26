#!/usr/bin/env python3
"""Build quickshell/assets/sound/headphones.tsv from an AutoEq checkout.

    git clone --depth 1 https://github.com/jaakkopasanen/AutoEq /tmp/autoeq
    python3 scripts/generate-headphone-presets.py /tmp/autoeq

Takes the results AutoEq recommends (results/README.md: one per headphone, the most accurate
measurement). Each line is the headphone, its kind, who measured it, the preamp in dB and the
filters as "type freq gain q", joined with ";". License: docs/third-party/autoeq.md.
"""

import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote

OUTPUT = Path(__file__).resolve().parent.parent / 'quickshell' / 'assets' / 'sound' / 'headphones.tsv'
ENTRY = re.compile(r'^- \[(.+)\]\(\./(.+)\)$')
FILTER = re.compile(r'^Filter \d+: ON (PK|LSC|HSC) Fc (\S+) Hz Gain (\S+) dB Q (\S+)$')
KINDS = {'over-ear': 'over-ear', 'in-ear': 'in-ear', 'earbud': 'earbud'}


def short(value):
    return f'{float(value):g}'


def preset(folder):
    files = list(folder.glob('*ParametricEQ.txt'))
    if len(files) != 1:
        return None
    lines = files[0].read_text(encoding='utf-8').splitlines()
    preamp = re.match(r'^Preamp: (\S+) dB$', lines[0])
    filters = [match for match in map(FILTER.match, lines[1:]) if match]
    if not preamp or not filters:
        return None
    return short(preamp[1]), ';'.join(f'{m[1]} {short(m[2])} {short(m[3])} {short(m[4])}' for m in filters if float(m[3]))


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    results = Path(sys.argv[1]) / 'results'
    commit = subprocess.run(['git', '-C', sys.argv[1], 'rev-parse', 'HEAD'], capture_output=True, text=True, check=True).stdout.strip()
    rows, skipped = {}, 0
    for line in (results / 'README.md').read_text(encoding='utf-8').splitlines():
        entry = ENTRY.match(line)
        if not entry:
            continue
        name, path = ' '.join(entry[1].split()), unquote(entry[2])
        found = preset(results / path)
        if not found or not found[1] or '\t' in name:
            skipped += 1
            continue
        rows.setdefault(name, '\t'.join((name, KINDS[path.split('/')[1].split(' ')[-1]], path.split('/')[0], *found)))
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    head = f'# AutoEq {commit}, MIT, docs/third-party/autoeq.md\n'
    OUTPUT.write_text(head + '\n'.join(rows[name] for name in sorted(rows, key=str.lower)) + '\n', encoding='utf-8')
    print(f'{len(rows)} headphones, {skipped} skipped, {OUTPUT.stat().st_size} bytes')


if __name__ == '__main__':
    main()
