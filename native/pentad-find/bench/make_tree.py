#!/usr/bin/env python3
"""Creates a synthetic home-like tree of empty files for benchmarking pentad-find.

    make_tree.py DIR [--files N] [--seed S]

The shape is fixed by the seed: projects with nested source folders, documents and media with
spaces and non-ASCII names, and one flat folder holding 5% of the files (a cache or a photo dump).
"""
import argparse
import os
import random

WORDS = ('report invoice notes draft final budget plan summary photo scan holiday backup config index main utils '
         'test module widget theme shell panel island spotlight readme license changelog screenshot recording '
         'meeting project client design logo banner track album lecture chapter thesis receipt contract '
         'звіт фото документ проєкт нотатки рахунок').split()
EXTENSIONS = ('txt md pdf png jpg rs py js mjs qml json toml yaml html css c h cpp go lua sh svg mp3 mp4 odt docx zip').split()
TOP = ('Documents', 'Downloads', 'Pictures', 'Music', 'Videos', 'Projects', 'Desktop', 'Archive')


def name(rng):
    style = rng.random()
    words = [rng.choice(WORDS) for _ in range(rng.randint(1, 3))]
    if style < 0.35:
        stem = '_'.join(words)
    elif style < 0.6:
        stem = '-'.join(words)
    elif style < 0.8:
        stem = ' '.join(word.capitalize() for word in words)
    else:
        stem = words[0] + ''.join(word.capitalize() for word in words[1:])
    if rng.random() < 0.5:
        stem += f'{rng.choice(("-", "_", " ", ""))}{rng.randint(1, 2030)}'
    return stem


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('root')
    parser.add_argument('--files', type=int, default=1_000_000)
    parser.add_argument('--seed', type=int, default=5)
    args = parser.parse_args()
    rng = random.Random(args.seed)
    root = os.path.abspath(args.root)
    os.makedirs(root, exist_ok=True)

    flat = args.files // 20
    flat_dir = os.path.join(root, 'Pictures', 'camera-roll')
    os.makedirs(flat_dir, exist_ok=True)
    for number in range(flat):
        open(os.path.join(flat_dir, f'IMG_{number:06d}.jpg'), 'w').close()

    folders = [os.path.join(root, top) for top in TOP]
    for folder in folders:
        os.makedirs(folder, exist_ok=True)
    made = flat
    count_dirs = len(folders)
    while made < args.files:
        parent = rng.choice(folders)
        # About one folder per ten files, at most nine levels below the root.
        if rng.random() < 0.1 and parent[len(root):].count('/') < 9:
            child = os.path.join(parent, name(rng))
            try:
                os.mkdir(child)
            except FileExistsError:
                continue
            folders.append(child)
            count_dirs += 1
            continue
        path = os.path.join(parent, f'{name(rng)}.{rng.choice(EXTENSIONS)}')
        try:
            os.close(os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o644))
        except FileExistsError:
            continue
        made += 1
    # A few names the benchmark asks for by exact text.
    for path in ('Projects/pentad/README.md', 'Documents/Taxes/Tax return 2026.pdf', 'Projects/pentad/quickshell/shell.qml'):
        full = os.path.join(root, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        open(full, 'w').close()
    print(f'{made} files in {count_dirs} folders under {root}')


if __name__ == '__main__':
    main()
