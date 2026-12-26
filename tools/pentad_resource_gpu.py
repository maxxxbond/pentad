#!/usr/bin/env python3
"""Read-only per-DRM-client accounting for a *single* selected Pentad GPU.

Linux ABI: https://docs.kernel.org/gpu/drm-usage-stats.html . Busy is the time
reported by DRM for a named engine, in ms per elapsed second (not percent of
the entire GPU). Resident VRAM is the client's reported resident buffers; it
may overlap buffers belonging to another client. Never sum it into device
memory. A client is counted once even when its fd is duplicated or shared.

Only observed holders are listed. Access-denied, racing, unsupported and
bounded/omitted data is flagged as partial, never inferred. No GPU runtime is
queried except the kernel's read-only fdinfo counters. No device is opened.
"""
import json
import os
import re
import stat
import sys
import time
from dataclasses import dataclass
from pathlib import Path

CARD = re.compile(r'card[0-9]{1,6}\Z')
RENDER = re.compile(r'renderD[0-9]{1,6}\Z')
PCI = re.compile(r'[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7]\Z')
KEY = re.compile(r'[A-Za-z0-9_.-]{1,48}\Z')
UINT64 = (1 << 64) - 1
MAX_EXACT = (1 << 53) - 1
MAX_SCAN_SECONDS = .30
MAX_PIDS = 2048
MAX_FDS = 16384
MAX_CLIENTS = 512
MAX_ENGINES = 16
MAX_HOLDERS = 8
MAX_ROWS = 32
MAX_FILE_BYTES = 32768
MAX_LINE_BYTES = 256 * 1024


def read_text(path):
    with open(path, encoding='utf-8', errors='replace') as handle:
        text = handle.read(MAX_FILE_BYTES + 1)
    if len(text) > MAX_FILE_BYTES:
        raise ValueError('oversize')
    return text


def uint(text):
    if not re.fullmatch(r'[0-9]{1,20}', text):
        raise ValueError('invalid integer')
    value = int(text)
    if value > UINT64:
        raise ValueError('counter out of range')
    return value


def safe_name(name):
    return ''.join(ch if ch.isprintable() else ' ' for ch in name)[:80].strip() or '?'


@dataclass(frozen=True)
class CardIdentity:
    pci: str
    path: str
    inode: int
    device: int
    nodes: frozenset


def card_identity(card, sysfs=Path('/sys/class/drm')):
    """Pin PCI slot, canonical device path/inode and primary/render devnos.

    Reject unknown, non-PCI, and malformed mappings. The card's index alone
    says nothing about which PCI device fdinfo belongs to.
    """
    if not CARD.fullmatch(card):
        return None
    try:
        card_path = (sysfs / card).resolve(strict=True)
        if card_path.name != card:
            return None
        device_path = (card_path / 'device').resolve(strict=True)
        pci = device_path.name.lower()
        if not PCI.fullmatch(pci) or (device_path / 'subsystem').resolve(strict=True).name != 'pci':
            return None
        st = device_path.stat()
        entries = [card_path]
        # Only render nodes of the very same PCI device, not card index guesses.
        for entry in (device_path / 'drm').iterdir():
            if RENDER.fullmatch(entry.name) and (entry / 'device').resolve(strict=True) == device_path:
                entries.append(entry)
        devnos = set()
        for entry in entries:
            major, minor = read_text(entry / 'dev').strip().split(':')
            devnos.add(os.makedev(uint(major), uint(minor)))
        if not devnos:
            return None
        return CardIdentity(pci, str(device_path), st.st_ino, st.st_dev, frozenset(devnos))
    except (OSError, ValueError, OverflowError, RuntimeError):
        return None


def proc_identity(pid, path):
    text = read_text(path / 'stat')
    left, right = text.index('('), text.rindex(')')
    if int(text[:left].strip()) != pid:
        raise ValueError('pid mismatch')
    fields = text[right + 1:].split()
    return (pid, str(uint(fields[19]))), safe_name(text[left + 1:right])


def memory_bytes(value):
    match = re.fullmatch(r'([0-9]{1,20})(?:\s+(KiB|MiB))?', value)
    if not match:
        raise ValueError('unsupported memory unit')
    n = uint(match[1]) * {None: 1, 'KiB': 1024, 'MiB': 1048576}[match[2]]
    if n > MAX_EXACT:
        raise ValueError('memory out of range')
    return n


def parse_fdinfo(text, pci):
    """Require exact PCI and driver ABI identifiers. Reject duplicate keys.

    Unknown vendor-specific memory regions and raw total allocations are
    deliberately not turned into resident VRAM. Only time-based counters
    in nanoseconds have the units needed for an engine-time rate.
    """
    data = {}
    for line in text.splitlines():
        key, sep, value = line.partition(':')
        if not sep or not key.startswith('drm-'):
            continue
        if key in data:
            return None
        data[key] = value.strip()
    driver = data.get('drm-driver', '')
    if not KEY.fullmatch(driver) or data.get('drm-pdev', '').lower() != pci:
        return None
    try:
        client = str(uint(data.get('drm-client-id', '')))
        resident = None
        # amdgpu's legacy drm-memory-vram is a documented alias. Prefer the
        # canonical resident key and never add the two forms together.
        key = 'drm-resident-vram' if 'drm-resident-vram' in data else ('drm-memory-vram' if driver == 'amdgpu' else '')
        if key in data:
            resident = memory_bytes(data[key])
        busy = {}
        for key, value in data.items():
            if not key.startswith('drm-engine-') or key.startswith('drm-engine-capacity-'):
                continue
            engine = key[len('drm-engine-'):]
            match = re.fullmatch(r'([0-9]{1,20})\s+ns', value)
            if not KEY.fullmatch(engine) or not match or len(busy) >= MAX_ENGINES:
                raise ValueError('invalid engine counter')
            capacity = uint(data.get('drm-engine-capacity-' + engine, '1'))
            if not 0 < capacity <= 1024:
                raise ValueError('invalid engine capacity')
            busy[engine] = (uint(match[1]), capacity)
    except ValueError:
        return None
    if resident is None and not busy:
        return None
    return {'id': driver + ':' + pci + ':' + client, 'resident': resident, 'engines': busy}


def empty_report(card, reason, partial=True, now=None):
    return {'version': 1, 'deviceId': card, 'time': int(time.time() * 1000) if now is None else now,
            'status': 'unavailable', 'reason': reason, 'partial': partial, 'rows': []}


def discover(identity, proc=Path('/proc'), clock=time.monotonic_ns):
    """Bound the walk, avoid reading non-GPU fdinfo, verify process identity.

    First collect a PID's candidates locally; only publish them when its
    start time still matches. Pin both ends of each FD read to the verified
    DRM char device. Sharing is determined across all *observed* holders.
    """
    until = clock() + int(MAX_SCAN_SECONDS * 1e9)
    clients = {}
    partial = False
    pids = fds = 0
    try:
        with os.scandir(proc) as processes:
            for entry in processes:
                if clock() >= until or pids >= MAX_PIDS or fds >= MAX_FDS:
                    partial = True
                    break
                if not entry.name.isascii() or not entry.name.isdigit():
                    continue
                pids += 1
                pid = int(entry.name)
                folder = Path(entry.path)
                collected = {}
                try:
                    holder, name = proc_identity(pid, folder)
                    with os.scandir(folder / 'fd') as descriptors:
                        for fd in descriptors:
                            if clock() >= until or fds >= MAX_FDS or len(collected) >= MAX_CLIENTS:
                                partial = True
                                break
                            if not fd.name.isascii() or not fd.name.isdigit():
                                continue
                            fds += 1
                            try:
                                before = os.stat(fd.path)
                                if not stat.S_ISCHR(before.st_mode) or before.st_rdev not in identity.nodes:
                                    continue
                                stamp = clock()
                                value = parse_fdinfo(read_text(folder / 'fdinfo' / fd.name), identity.pci)
                                after = os.stat(fd.path)
                                if (not stat.S_ISCHR(after.st_mode) or
                                        (before.st_dev, before.st_ino, before.st_rdev) !=
                                        (after.st_dev, after.st_ino, after.st_rdev) or value is None):
                                    partial = True
                                    continue
                                # A second matching identifier rules out races reusing a descriptor
                                # for another client on the same char device during this read.
                                again = parse_fdinfo(read_text(folder / 'fdinfo' / fd.name), identity.pci)
                                final = os.stat(fd.path)
                                if (again is None or again['id'] != value['id'] or
                                        not stat.S_ISCHR(final.st_mode) or
                                        (before.st_dev, before.st_ino, before.st_rdev) !=
                                        (final.st_dev, final.st_ino, final.st_rdev)):
                                    partial = True
                                    continue
                                value['stamp'] = stamp
                                collected.setdefault(value['id'], value)
                            except (OSError, ValueError):
                                partial = True
                    checked, _ = proc_identity(pid, folder)
                    if checked != holder:
                        partial = True
                        continue
                except (OSError, ValueError, IndexError):
                    partial = True
                    continue
                for client_id, value in collected.items():
                    if client_id not in clients:
                        if len(clients) >= MAX_CLIENTS:
                            partial = True
                            continue
                        value['holders'] = {}
                        value['shared'] = False
                        clients[client_id] = value
                    item = clients[client_id]
                    holders = item['holders']
                    if holder not in holders:
                        if holders:
                            item['shared'] = True
                        if len(holders) >= MAX_HOLDERS:
                            partial = True
                        else:
                            holders[holder] = name
    except OSError:
        partial = True
    return clients, partial


def report(card, clients, previous, partial, now):
    rows = []
    retained = {}
    supported = False
    for client_id, client in clients.items():
        old = previous.get(client_id)
        engines = client['engines'].copy()
        busy = []
        # Compare only when a holder with the same PID and start stamp has
        # persisted. New/reused IDs cannot borrow a previous client's work.
        if old is not None and client['holders'].keys() & old['holders'].keys():
            elapsed = client['stamp'] - old['stamp']
            for engine, (value, capacity) in engines.items():
                prior = old['engines'].get(engine)
                if not prior or prior[1] != capacity or elapsed <= 0 or elapsed > 4_000_000_000:
                    partial = True
                    continue
                # The kernel ABI permits transient backwards counters; retain
                # their high-water mark until they catch up, never show negative.
                value = max(value, prior[0])
                engines[engine] = (value, capacity)
                rate = (value - prior[0]) * 1000 / elapsed
                # Delayed driver reports may burst beyond even grouped capacity.
                # Drop an implausible interval, not clamp it into a false result.
                if rate > capacity * 1000:
                    partial = True
                    continue
                busy.append({'engine': engine, 'msPerSecond': round(rate, 1)})
        elif client['engines'] and previous:
            partial = True
        retained[client_id] = dict(client, engines=engines)
        if busy or client['resident'] is not None:
            supported = True
        holders = [{'pid': holder[0], 'start': holder[1], 'name': name}
                   for holder, name in sorted(client['holders'].items())]
        if not holders:
            continue
        rows.append({'id': client_id, 'name': 'Shared DRM client' if client['shared'] else holders[0]['name'],
                     'holders': holders, 'shared': client['shared'],
                     'busy': sorted(busy, key=lambda e: (-e['msPerSecond'], e['engine'])),
                     'residentBytes': client['resident']})
    rows.sort(key=lambda r: (-max((e['msPerSecond'] for e in r['busy']), default=-1),
                            -(r['residentBytes'] if r['residentBytes'] is not None else -1), r['id']))
    if not rows:
        return empty_report(card, 'no-observable-clients', partial, now), retained
    result = {'version': 1, 'deviceId': card, 'time': now, 'status': 'ready' if supported else 'warming',
              'reason': '' if supported else 'awaiting-engine-sample',
              'partial': partial or len(rows) > MAX_ROWS, 'rows': rows[:MAX_ROWS]}
    return result, retained


class Sampler:
    def __init__(self, card, sysfs=Path('/sys/class/drm'), proc=Path('/proc')):
        self.card, self.sysfs, self.proc = card, sysfs, proc
        self.identity = card_identity(card, sysfs)
        self.invalid = self.identity is None
        self.previous = {}

    def sample(self):
        now = int(time.time() * 1000)
        if self.invalid:
            return empty_report(self.card, 'device-unavailable', now=now)
        if card_identity(self.card, self.sysfs) != self.identity:
            self.invalid = True
            return empty_report(self.card, 'device-changed', now=now)
        clients, partial = discover(self.identity, self.proc)
        if card_identity(self.card, self.sysfs) != self.identity:
            self.invalid = True
            return empty_report(self.card, 'device-changed', now=now)
        sample, self.previous = report(self.card, clients, self.previous, partial, now)
        return sample


def encode(sample):
    """Keep the read protocol bounded even with worst-case UTF-8 names."""
    def serialize(value):
        return json.dumps(value, separators=(',', ':'), allow_nan=False, ensure_ascii=False).encode('utf-8')
    encoded = serialize(sample)
    if len(encoded) > MAX_LINE_BYTES:
        kept = list(sample['rows'])
        while kept:
            kept = kept[:len(kept) // 2]
            if not kept:
                sample = empty_report(sample['deviceId'], 'oversized-sample', now=sample['time'])
                encoded = serialize(sample)
                break
            encoded = serialize(dict(sample, partial=True, rows=kept))
            if len(encoded) <= MAX_LINE_BYTES:
                break
    return encoded + b'\n'


def main(argv):
    if len(argv) != 2 or not CARD.fullmatch(argv[1]):
        return 2
    sampler = Sampler(argv[1])
    try:
        while True:
            started = time.monotonic()
            sample = sampler.sample()
            remaining = memoryview(encode(sample))
            while remaining:
                remaining = remaining[os.write(sys.stdout.fileno(), remaining):]
            # Missing/remapped card cannot be attached to a different device
            # later; reopening the inspector explicitly starts a new sampler.
            if sampler.invalid:
                return 0
            time.sleep(max(.1, 1 - (time.monotonic() - started)))
    except (BrokenPipeError, KeyboardInterrupt):
        return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
