#!/usr/bin/env python3
"""Keeps background services from taking the processor away from a game.

  pentad_game_limits.py hold PID SHARE   while this runs, every background service of the person's own
                                         systemd gets at most SHARE percent of the processor (never less
                                         than a fifth of one thread); PID is the game's process, or 0
                                         when it is not known.

Services start on their own (timers, bots, sync, local models), so they are looked for again every few
seconds. The limit is systemd's CPUQuota, set with --runtime: nothing is written to the person's units,
and a new login starts without it. It holds for everything a service starts, such as a hidden browser.

Left alone: apps the person opened (scopes and app-*/dbus-* units), the session's own services
(session.slice: sound, portals, the compositor), the game's and Pentad's own unit, services a game may
need (KEEP), and any service that already has a CPUQuota, so a service with a quota of its own, however
high, opts out. System services need root and are out of reach.

The limits go when this process ends in any way: a child of it, in a session of its own, notices and
puts back each limit that is still the one it set. Without systemd nothing happens.
"""
import fcntl
import json
import os
import re
import select
import shutil
import signal
import subprocess
import sys
from pathlib import Path

INTERVAL = 10
# Sound, streaming a game to another screen, VR and what a launcher runs in.
KEEP = re.compile(r'^(?:pipewire|wireplumber|pulseaudio|jack|easyeffects|gamemoded|gamescope|steam|sunshine|wivrn|monado|'
                  r'gpu-screen-recorder|pentad|quickshell)(?:[-@._].*)?\.service$')
APPS = ('app-', 'dbus-')
PROPERTIES = 'Id,ActiveState,Slice,ControlGroup,CPUQuotaPerSecUSec'


def quota(threads, share):
    """The CPUQuota of one background service in percent of one thread."""
    return max(20, threads * share)


def parse_units(text):
    """`systemctl show` prints one block of Name=value lines per unit."""
    units = []
    for block in text.split('\n\n'):
        unit = dict(line.split('=', 1) for line in block.splitlines() if '=' in line)
        if unit.get('Id'):
            units.append(unit)
    return units


def cgroup_of(pid, proc='/proc'):
    try:
        for line in Path(proc, str(pid), 'cgroup').read_text().splitlines():
            if line.startswith('0::'):
                return line[3:]
    except OSError:
        pass
    return ''


def background(units, own=()):
    """The names of running services to limit; `own` holds the cgroups of the game and of Pentad."""
    names = []
    for unit in units:
        name, group, slice_name = unit['Id'], unit.get('ControlGroup', ''), unit.get('Slice', '')
        if not name.endswith('.service') or name.startswith(APPS) or KEEP.match(name):
            continue
        # A timer's one-shot job counts as "activating" for as long as it works.
        if unit.get('ActiveState') not in ('active', 'activating', 'reloading') or not group:
            continue
        if slice_name not in ('app.slice', 'background.slice') and not slice_name.startswith(('app-', 'background-')):
            continue
        if unit.get('CPUQuotaPerSecUSec') != 'infinity':
            continue
        if any(path == group or path.startswith(group + '/') for path in own):
            continue
        names.append(name)
    return names


def systemctl(*arguments, run=subprocess.run):
    try:
        result = run(['systemctl', '--user', *arguments], capture_output=True, text=True, timeout=10,
                     env={**os.environ, 'LC_ALL': 'C'})
    except (OSError, subprocess.SubprocessError):
        return None
    return result.stdout if result.returncode == 0 else None


class Limits:
    """The limits set now, {unit: CPUQuotaPerSecUSec as systemd reads it back}, kept in `record` as well."""

    def __init__(self, record, percent, call=systemctl):
        self.record, self.percent, self.call = record, percent, call
        try:
            saved = json.loads(record.read())
        except ValueError:
            saved = {}
        self.units = {str(name): str(value) for name, value in saved.items()} if isinstance(saved, dict) else {}

    def save(self):
        self.record.seek(0)
        self.record.truncate()
        self.record.write(json.dumps(self.units))
        self.record.flush()

    def current(self, name):
        shown = parse_units(self.call('show', '-p', PROPERTIES, '--', name) or '')
        return shown[0].get('CPUQuotaPerSecUSec', '') if shown else ''

    def apply(self, own=()):
        for name in background(parse_units(self.call('show', '*.service', '-p', PROPERTIES) or ''), own):
            # Noted before it is set, so a limit is never left without a trace.
            self.units[name] = ''
            self.save()
            if self.call('set-property', '--runtime', '--', name, f'CPUQuota={self.percent}%') is None:
                del self.units[name]
            else:
                self.units[name] = self.current(name)
            self.save()

    def restore(self):
        for name, value in list(self.units.items()):
            # A quota changed meanwhile is the person's own.
            if not value or self.current(name) == value:
                self.call('set-property', '--runtime', '--', name, 'CPUQuota=')
            del self.units[name]
            self.save()


def keep(gone, record, percent, own, interval=INTERVAL, call=systemctl):
    """Holds the limits until `gone` (the read end of the parent's pipe) reports its end."""
    ended = lambda seconds: bool(select.select([gone], [], [], seconds)[0])
    # A previous holder may still be putting its limits back.
    while True:
        try:
            fcntl.flock(record, fcntl.LOCK_EX | fcntl.LOCK_NB)
            break
        except OSError:
            if ended(0.2):
                return
    record.seek(0)
    limits = Limits(record, percent, call)
    limits.restore()  # what a holder that was killed left behind
    try:
        while not ended(0):
            limits.apply(own)
            if ended(interval):
                break
    finally:
        limits.restore()


def hold(pid, share):
    runtime = os.environ.get('XDG_RUNTIME_DIR')
    if runtime and shutil.which('systemctl'):
        gone, alive = os.pipe()
        own = [group for group in (cgroup_of(pid) if pid > 1 else '', cgroup_of('self')) if group]
        if os.fork() == 0:
            os.close(alive)
            os.setsid()
            quiet = os.open(os.devnull, os.O_RDWR)
            for stream in (0, 1, 2):
                os.dup2(quiet, stream)
            with open(Path(runtime, 'pentad-game-limits.json'), 'a+', encoding='utf-8') as record:
                keep(gone, record, quota(os.cpu_count() or 1, share), own)
            os._exit(0)
        os.close(gone)
    while True:
        signal.pause()


def main(arguments):
    if len(arguments) != 3 or arguments[0] != 'hold' or not all(value.isdigit() for value in arguments[1:]) \
            or not 1 <= int(arguments[2]) <= 100:
        print(__doc__, file=sys.stderr)
        return 2
    hold(int(arguments[1]), int(arguments[2]))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
