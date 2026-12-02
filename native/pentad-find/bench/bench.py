#!/usr/bin/env python3
"""Measures pentad-find on a tree made by make_tree.py.

    bench.py BINARY TREE [--json FILE]

Reports the first walk, memory, search latency, the saved index, a restart from it, and how fast
changes on disk (one file, 20 000 files in one folder, a renamed folder, a removed folder) show up
in searches. It writes only inside TREE/bench-live and a temporary cache folder.
"""
import argparse
import json
import os
import shutil
import statistics
import subprocess
import tempfile
import time

QUERIES = ('report', 'invoice 2026', 'readme', 'img_0499', 'shell.qml', 'tax return', 'фото', 'zzzz-nothing',
           'spot', 'in', 'e', 'final budget plan', 'pentad readme', 'rprt', 'camera-roll', '.toml')


class Server:
    def __init__(self, binary, tree, cache):
        self.process = subprocess.Popen([binary, 'serve', '--root', tree, '--cache', cache],
                                        stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.next = 1

    def ask(self, **request):
        self.process.stdin.write((json.dumps({'id': self.next, 'request': request}) + '\n').encode())
        self.process.stdin.flush()
        self.next += 1
        return json.loads(self.process.stdout.readline())['result']

    def files(self, query):
        return self.ask(operation='files', query=query)

    def wait_complete(self, timeout=600):
        start = time.monotonic()
        while time.monotonic() - start < timeout:
            status = self.ask(operation='status')
            if status.get('complete'):
                return time.monotonic() - start, status
            time.sleep(0.02)
        raise TimeoutError('the index never completed')

    def memory(self):
        fields = {}
        with open(f'/proc/{self.process.pid}/status') as status:
            for line in status:
                key, _, value = line.partition(':')
                if key in ('VmRSS', 'VmHWM'):
                    fields[key] = int(value.split()[0]) / 1024
        return fields

    def cpu(self):
        with open(f'/proc/{self.process.pid}/stat') as stat:
            parts = stat.read().rsplit(')', 1)[1].split()
        return (int(parts[11]) + int(parts[12])) / os.sysconf('SC_CLK_TCK')

    def stop(self):
        start = time.monotonic()
        self.process.stdin.close()
        self.process.wait(timeout=120)
        return time.monotonic() - start


def until(server, query, wanted, timeout=120):
    """Seconds until `query` lists a path ending in `wanted` (or stops listing it when wanted is None)."""
    start = time.monotonic()
    while time.monotonic() - start < timeout:
        paths = [item['path'] for item in server.files(query).get('files', [])]
        if (wanted is None and not paths) or (wanted is not None and any(path.endswith(wanted) for path in paths)):
            return time.monotonic() - start
        time.sleep(0.002)
    return float('nan')


def latency(server, rounds=15):
    rows, every = [], []
    for query in QUERIES:
        times, count = [], 0
        for _ in range(rounds):
            start = time.perf_counter()
            reply = server.files(query)
            times.append((time.perf_counter() - start) * 1000)
            count = len(reply.get('files', []))
        every += times
        rows.append({'query': query, 'results': count, 'median_ms': round(statistics.median(times), 2),
                     'max_ms': round(max(times), 2)})
    every.sort()
    return {'median_ms': round(statistics.median(every), 2), 'p95_ms': round(every[int(len(every) * 0.95)], 2),
            'max_ms': round(every[-1], 2), 'queries': rows}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('binary')
    parser.add_argument('tree')
    parser.add_argument('--json')
    args = parser.parse_args()
    tree = os.path.abspath(args.tree)
    live = os.path.join(tree, 'bench-live')
    shutil.rmtree(live, ignore_errors=True)
    work = tempfile.mkdtemp(prefix='pentad-find-bench-')
    cache = os.path.join(work, 'file-index')
    report = {}
    try:
        server = Server(args.binary, tree, cache)
        seconds, status = server.wait_complete()
        report['first_walk'] = {'seconds': round(seconds, 2), 'entries': status.get('count'), 'live': status.get('live'),
                                'cpu_seconds': round(server.cpu(), 2), **server.memory()}
        report['search'] = latency(server)

        os.makedirs(live)
        open(os.path.join(live, 'needle-one-file.txt'), 'w').close()
        report['one_file_seen_ms'] = round(until(server, 'needle-one-file', 'needle-one-file.txt') * 1000, 1)

        burst = os.path.join(live, 'burst')
        os.makedirs(burst)
        time.sleep(0.2)
        before = server.cpu()
        start = time.monotonic()
        for number in range(20000):
            open(os.path.join(burst, f'burst-{number:05d}.dat'), 'w').close()
        created = time.monotonic() - start
        seen = until(server, 'burst-19999', 'burst-19999.dat')
        report['burst_20000'] = {'create_seconds': round(created, 2), 'seen_after_ms': round(seen * 1000, 1),
                                 'cpu_seconds': round(server.cpu() - before, 2)}

        before = server.cpu()
        os.rename(burst, os.path.join(live, 'moved'))
        seen = until(server, 'burst-19999', 'moved/burst-19999.dat')
        report['rename_folder_20000'] = {'seen_after_ms': round(seen * 1000, 1), 'cpu_seconds': round(server.cpu() - before, 2)}

        before = server.cpu()
        shutil.rmtree(os.path.join(live, 'moved'))
        gone = until(server, 'burst-19999', None)
        report['remove_folder_20000'] = {'gone_after_ms': round(gone * 1000, 1), 'cpu_seconds': round(server.cpu() - before, 2)}

        time.sleep(1)
        before = server.cpu()
        time.sleep(5)
        report['idle_cpu_percent'] = round((server.cpu() - before) / 5 * 100, 2)
        report['memory_after_changes'] = server.memory()
        report['stop_seconds'] = round(server.stop(), 2)
        report['snapshot_mb'] = round(os.path.getsize(cache) / 1e6, 1) if os.path.exists(cache) else None

        start = time.monotonic()
        server = Server(args.binary, tree, cache)
        first = server.files('readme')
        answered = time.monotonic() - start
        seconds, status = server.wait_complete()
        report['restart'] = {'first_answer_ms': round(answered * 1000, 1), 'first_answer_results': len(first.get('files', [])),
                             'refresh_seconds': round(seconds, 2), 'cpu_seconds': round(server.cpu(), 2), **server.memory()}
        server.stop()
    finally:
        shutil.rmtree(live, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
    text = json.dumps(report, indent=2, ensure_ascii=False)
    print(text)
    if args.json:
        with open(args.json, 'w') as out:
            out.write(text + '\n')


if __name__ == '__main__':
    main()
