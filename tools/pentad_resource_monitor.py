#!/usr/bin/env python3
"""Read-only sampler for the on-demand Pentad resource inspector.

One bounded JSON record per second until the reader closes or Qt stops this
process. No daemon, cache on disk, command lines, environment, commands, or
privileged interfaces. CPU percentages refer to the capacity of ALL logical
CPUs (not to one core). Process memory is resident bytes (RSS, shared pages
may appear in multiple processes); system memory is total minus MemAvailable.
Network data is interface-local and not added together (virtual/physical
interfaces may carry the same traffic).
"""

import hashlib
import json
import os
import re
import socket
import sys
import time
from dataclasses import dataclass
from pathlib import Path


MAX_PID_ENTRIES = 8192
MAX_SCAN_SECONDS = .30
MAX_SCOPE_CACHE_ENTRIES = 256
MAX_SCOPE_CACHE_CHARS = 2048
MAX_PIDS = 4096
MAX_GROUPS = 16
MAX_GROUP_ROWS = 24
MAX_RAM_ROWS = 80
MAX_INTERFACES = 64
MAX_NAME = 64
MAX_FILE_BYTES = 64 * 1024
MAX_LINE_BYTES = 256 * 1024
SAMPLE_PERIOD = 1.0


def _read(path):
    with open(path, 'r', encoding='utf-8', errors='replace') as handle:
        text = handle.read(MAX_FILE_BYTES + 1)
    if len(text) > MAX_FILE_BYTES:
        raise ValueError('oversized proc record')
    return text


def _label(value):
    # Includes potentially user-controlled process names. Keep them data and
    # discard invisible/control/bidi characters; the UI uses PlainText.
    return ''.join(ch if ch.isprintable() else ' ' for ch in value).strip()[:MAX_NAME] or '?'


def _opaque_id(kind, value):
    # Never publish the local executable or cgroup path; it can contain a user name.
    return kind + ':' + hashlib.sha256(os.fsencode(value)).hexdigest()[:32]


def read_cpu(root):
    # First line is the machine-wide aggregate. The trailing guest fields are
    # already included in user/nice; do not count them again.
    with open(root / 'stat', 'rt', encoding='ascii', errors='replace') as handle:
        fields = handle.readline(4096).split()
    if len(fields) < 9 or fields[0] != 'cpu':
        raise ValueError('missing CPU totals')
    ticks = tuple(map(int, fields[1:9]))
    if any(n < 0 for n in ticks):
        raise ValueError('invalid CPU counters')
    return ticks


def _process_stat(text):
    left, right = text.index('('), text.rindex(')')
    fields = text[right + 2:].split()
    # Field 3 starts at index 0. utime, stime, starttime, rss are 14,15,22,24.
    used, start, rss = int(fields[11]) + int(fields[12]), int(fields[19]), int(fields[21])
    if used < 0 or start < 0:
        raise ValueError('invalid process counters')
    return _label(text[left + 1:right]), used, start, max(0, rss)


# Systemd units are the unit of association, not fuzzy matches on comm names.
# Limit the scope pattern to app units, ignoring broad user/session scopes.
_APP_UNIT = re.compile(r'^app-[A-Za-z0-9_\\.\-]+\.(?:scope|service)$')


def _scope_from_text(text):
    # Unified cgroup v2 and the legacy systemd cgroup hierarchy only.
    for line in text.splitlines():
        parts = line.split(':', 2)
        if len(parts) != 3 or not (parts[0] == '0' and not parts[1] or parts[1] == 'name=systemd'):
            continue
        segments = parts[2].split('/')
        for i in range(len(segments) - 1, -1, -1):
            unit = segments[i]
            if not _APP_UNIT.fullmatch(unit):
                continue
            # Use the exact unit path; never merge unrelated scopes by a label.
            label = unit.removeprefix('app-').rsplit('.', 1)[0]
            # Typical systemd scope suffix is an instance ID. Keep the identity
            # exact even when the presentation drops a launcher prefix/instance.
            label = re.sub(r'^(?:gnome|kde|flatpak|systemd|dbus)-', '', label)
            if unit.endswith('.scope'):
                label = re.sub(r'-[0-9a-f]{4,}$', '', label)
            label = re.sub(r'\\x([0-9a-fA-F]{2})', lambda m: chr(int(m.group(1), 16)), label)
            return _opaque_id('scope', '/'.join(segments[:i + 1])), _label(label), 'scope'
    return None


def _scope(directory, cache=None):
    try:
        text = _read(directory / 'cgroup')
    except (OSError, ValueError):
        return None
    # Cache only identical text within this scan, never the PID-to-group association.
    # Every process still supplies a fresh cgroup read and a second stat identity check.
    if cache is None or len(text) > MAX_SCOPE_CACHE_CHARS:
        return _scope_from_text(text)
    if text in cache:
        return cache[text]
    result = _scope_from_text(text)
    if len(cache) < MAX_SCOPE_CACHE_ENTRIES:
        cache[text] = result
    return result


def _association(directory, process_id, name, scope_cache=None):
    scope = _scope(directory, scope_cache)
    if scope:
        return scope
    try:
        path = os.readlink(directory / 'exe')
        executable = os.stat(directory / 'exe')
        if os.readlink(directory / 'exe') != path:
            raise ValueError('executable changed during sample')
        # Device/inode, not the basename, distinguish same-named executables.
        if executable.st_ino <= 0:
            raise ValueError('missing executable identity')
        return _opaque_id('exe', f'{executable.st_dev}:{executable.st_ino}'), _label(os.path.basename(path)), 'executable'
    except (OSError, ValueError):
        # Different PIDs with the same truncated comm do not prove app identity.
        return 'pid:' + process_id, name, 'process'


@dataclass(frozen=True)
class Process:
    id: str
    pid: int
    name: str
    ticks: int
    rss: int
    group: str
    group_name: str
    group_kind: str


def read_processes(root, page_size, clock=time.monotonic):
    processes = {}
    scope_cache = {}
    complete = True
    entries = 0
    deadline = clock() + MAX_SCAN_SECONDS
    try:
        with os.scandir(root) as iterator:
            for entry in iterator:
                entries += 1
                if entries > MAX_PID_ENTRIES or len(processes) >= MAX_PIDS or clock() >= deadline:
                    complete = False
                    break
                if not entry.name.isascii() or not entry.name.isdecimal():
                    continue
                directory = root / entry.name
                try:
                    name, used, start, pages = _process_stat(_read(directory / 'stat'))
                    identity = f'{entry.name}:{start}'
                    group, group_name, group_kind = _association(directory, identity, name, scope_cache)
                    # Confirm the PID wasn't reused between stat and association.
                    # Take the second counters to avoid mixing process lifetimes.
                    name2, used2, start2, pages2 = _process_stat(_read(directory / 'stat'))
                    if start != start2 or used > used2 or name != name2:
                        complete = False
                        continue
                    processes[identity] = Process(identity, int(entry.name), name2, used2,
                                                  pages2 * page_size, group, group_name, group_kind)
                except (OSError, ValueError, IndexError, OverflowError):
                    complete = False  # exited, hidden, or malformed record
    except OSError:
        complete = False
    return processes, complete


def read_memory(root):
    values = {}
    for line in _read(root / 'meminfo').splitlines():
        key, sep, body = line.partition(':')
        if sep and key in ('MemTotal', 'MemAvailable'):
            fields = body.split()
            if len(fields) != 2 or fields[1] != 'kB':
                raise ValueError('unknown memory units')
            values[key] = int(fields[0]) * 1024
    total, available = values['MemTotal'], values['MemAvailable']
    if not 0 <= available <= total or total <= 0:
        raise ValueError('invalid memory total')
    return total, available


def read_network(root):
    records = {}
    truncated = False
    for line in _read(root / 'net/dev').splitlines()[2:]:
        # /proc/net/dev has name: <RX fields> <TX fields>; names may contain colons.
        name, sep, body = line.rpartition(':')
        if not sep or not name.strip():
            continue
        if len(records) >= MAX_INTERFACES:
            truncated = True
            break
        fields = body.split()
        if len(fields) != 16:
            truncated = True
            continue
        try:
            received, sent = int(fields[0]), int(fields[8])
            if min(received, sent) < 0:
                raise ValueError('invalid counter')
        except ValueError:
            truncated = True
            continue
        records[name.strip()] = received, sent
    return records, truncated


class Sampler:
    def __init__(self, root='/proc', page_size=None, monotonic=time.monotonic, wall=time.time, ifindex=None):
        self.root = Path(root)
        self.page_size = os.sysconf('SC_PAGE_SIZE') if page_size is None else page_size
        self.monotonic, self.wall = monotonic, wall
        self.ifindex = ifindex if ifindex is not None else (socket.if_nametoindex if self.root == Path('/proc') else None)
        self.prev_cpu = None
        self.prev_processes = {}
        self.prev_network = None

    def _cpu(self, counters, processes, complete):
        out = {'status': 'warming' if counters is not None else 'unavailable',
               'used': None, 'idle': None, 'unattributed': None, 'groups': [],
               'truncated': not complete}
        before = self.prev_cpu
        previous_processes = self.prev_processes
        self.prev_cpu, self.prev_processes = counters, processes
        if counters is None or before is None:
            return out
        deltas = [new - old for new, old in zip(counters, before)]
        total_ticks = sum(deltas)
        if total_ticks <= 0 or any(delta < 0 for delta in deltas):
            # Hotplug/counter discontinuity. Never invent zero utilization.
            return out
        idle_ticks = deltas[3] + deltas[4]  # idle, including IO wait (not CPU work)
        used_ticks = total_ticks - idle_ticks
        used, idle = 100.0 * used_ticks / total_ticks, 100.0 * idle_ticks / total_ticks
        groups = {}
        accounted = 0
        for identity, current in processes.items():
            previous = previous_processes.get(identity)
            if previous is None or current.ticks < previous.ticks:
                continue
            delta = current.ticks - previous.ticks
            if not delta:
                continue
            # A process can exec or move cgroups while retaining PID/start.
            # A reassigned delta cannot be attributed to either exact app.
            if current.group != previous.group:
                continue
            accounted += delta
            row = {'id': identity, 'pid': current.pid, 'name': current.name,
                   'cpu': 100.0 * delta / total_ticks, 'rssBytes': current.rss}
            group = groups.setdefault(current.group, {'id': current.group, 'name': current.group_name,
                                                        'kind': current.group_kind, 'ticks': 0, 'processes': []})
            group['ticks'] += delta
            group['processes'].append(row)
        # /proc is not atomic; process scans straddle the aggregate sample.
        # If skew or inconsistent counters makes accounting impossible, show
        # honest overall CPU only, not a rescaled/fabricated process chart.
        out.update(status='ready', used=used, idle=idle, unattributed=used)
        if accounted > used_ticks:
            out.update(truncated=True, attributionStatus='inconsistent-sample')
            return out
        selected = sorted(groups.values(), key=lambda row: (-row['ticks'], row['id']))[:MAX_GROUPS]
        if len(groups) > len(selected):
            out['truncated'] = True
        reported_ticks = 0
        published = []
        for group in selected:
            ticks = group.pop('ticks')
            reported_ticks += ticks
            all_rows = sorted(group['processes'], key=lambda row: (-row['cpu'], row['id']))
            group.update(cpu=100.0 * ticks / total_ticks, count=len(all_rows), processes=all_rows[:MAX_GROUP_ROWS])
            if len(all_rows) > MAX_GROUP_ROWS:
                out['truncated'] = True
            published.append(group)
        out.update(groups=published, unattributed=100.0 * (used_ticks - reported_ticks) / total_ticks,
                   attributionStatus='partial' if not complete or out['truncated'] or used_ticks > reported_ticks else 'complete')
        return out

    def _ram(self, processes, complete):
        try:
            total, available = read_memory(self.root)
            status = 'ready'
        except (OSError, ValueError, KeyError, IndexError):
            total, available, status = None, None, 'unavailable'
        ranked = sorted(processes.values(), key=lambda proc: (-proc.rss, proc.id))
        rows = [{'id': proc.id, 'pid': proc.pid, 'name': proc.name, 'rssBytes': proc.rss,
                 'groupId': proc.group, 'groupName': proc.group_name} for proc in ranked[:MAX_RAM_ROWS]]
        return {'status': status, 'totalBytes': total, 'availableBytes': available,
                'processes': rows, 'truncated': not complete or len(ranked) > len(rows)}

    def _network(self):
        def identity(name):
            try:
                return self.ifindex(name) if self.ifindex is not None else name
            except OSError:
                return None  # disappeared or identity unavailable

        try:
            # Pin the interface identity around the counters, not merely after
            # reading; a same-name re-created device must never inherit bytes.
            names, _ = read_network(self.root)
            before = {name: identity(name) for name in names}
            raw, truncated = read_network(self.root)
            counters = {}
            for name, rates in raw.items():
                index = identity(name)
                if index is None or before.get(name) != index:
                    index = None
                    truncated = True
                counters[name] = (index, *rates)
            now = self.monotonic()
        except (OSError, ValueError):
            self.prev_network = None
            return {'status': 'unavailable', 'interfaces': [], 'truncated': False}
        previous = self.prev_network
        self.prev_network = now, counters
        elapsed = now - previous[0] if previous else 0
        rows = []
        for name, (index, rx, tx) in sorted(counters.items()):
            before = previous[1].get(name) if previous and elapsed > 0 else None
            valid = (before is not None and index is not None and index == before[0]
                     and rx >= before[1] and tx >= before[2])
            rows.append({'id': _opaque_id('if', name + ':' + str(index)), 'name': _label(name),
                         'rxBytesPerSecond': (rx - before[1]) / elapsed if valid else None,
                         'txBytesPerSecond': (tx - before[2]) / elapsed if valid else None})
        return {'status': 'ready' if previous and elapsed > 0 else 'warming',
                'interfaces': rows, 'truncated': truncated}

    def sample(self):
        try:
            counters = read_cpu(self.root)
        except (OSError, ValueError):
            counters = None
        processes, complete = read_processes(self.root, self.page_size)
        return {'version': 1, 'time': int(self.wall() * 1000),
                'cpu': self._cpu(counters, processes, complete),
                'ram': self._ram(processes, complete), 'network': self._network()}


def encode(snapshot):
    encoded = json.dumps(snapshot, ensure_ascii=False, separators=(',', ':'), allow_nan=False).encode('utf-8')
    if len(encoded) > MAX_LINE_BYTES:
        # Absolute bound even with adversarial names/huge counters. Retain the
        # actual aggregate readings but do not claim hidden contributions.
        cpu, ram, network = snapshot['cpu'], snapshot['ram'], snapshot['network']
        cpu.update(groups=[], unattributed=cpu['used'], truncated=True, attributionStatus='oversized-sample')
        ram.update(processes=[], truncated=True)
        network.update(interfaces=[], truncated=True)
        encoded = json.dumps(snapshot, ensure_ascii=False, separators=(',', ':'), allow_nan=False).encode('utf-8')
    return encoded + b'\n'


def main():
    sampler = Sampler()
    try:
        while True:
            began = time.monotonic()
            # Raw write avoids buffered flush errors after a reader closes.
            remaining = memoryview(encode(sampler.sample()))
            while remaining:
                remaining = remaining[os.write(sys.stdout.fileno(), remaining):]
            time.sleep(max(0.1, SAMPLE_PERIOD - (time.monotonic() - began)))
    except (BrokenPipeError, KeyboardInterrupt):
        # Reader closed (including when Qt destroys the inspector).
        return 0


if __name__ == '__main__':
    raise SystemExit(main())
