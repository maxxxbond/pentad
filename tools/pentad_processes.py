#!/usr/bin/env python3
"""What the computer is busy with, for the assistant: a short system status, the person's own
processes that use the most CPU and memory, and asking one of them to close.

Reads one JSON request on stdin and prints one JSON reply:

- `{"op": "status"}` -> `{ok, memory: {totalMiB, availableMiB}, swap: {totalMiB, usedMiB},
  zram: {totalMiB, usedMiB} | null, load: [1, 5, 15], cpus, uptimeSeconds}`.
- `{"op": "top", "limit"?: n}` -> `{ok, processes: [{pid, start, name, cpu, memMiB, protected}]}`:
  processes of the calling user only, CPU measured over a short sample, busiest first.
- `{"op": "stop", "pid", "start", "name", "force"?}` -> `{ok, exited}`. Only a process of the
  calling user whose start time and name still match what `top` listed (so a reused pid is never
  hit), and never one the desktop needs (compositor, shell, session bus, sound, keyring, login
  shells). SIGTERM asks it to close; `force` sends SIGKILL. Waits up to three seconds.

Everything here comes from /proc; nothing runs a program. Process names are untrusted text: they
are returned as data and capped at 15 characters, as the kernel keeps them.
"""
import json
import os
import signal
import sys
import time

PROC = '/proc'
SAMPLE_SECONDS = 0.4
MAX_LIMIT = 20
# Names the desktop session cannot lose. Matched against the kernel's process name (comm).
PROTECTED = frozenset({
    'systemd', 'init', 'dbus-daemon', 'dbus-broker', 'dbus-broker-lau', 'Hyprland', 'hyprland', 'Xwayland',
    'qs', 'quickshell', 'pentad', 'pipewire', 'pipewire-pulse', 'wireplumber', 'xdg-desktop-por',
    'xdg-document-po', 'xdg-permission-', 'gnome-keyring-d', 'polkitd', 'polkit-agent-he', 'ssh-agent',
    'gpg-agent', 'sshd', 'login', 'agetty', 'sddm', 'gdm', 'greetd', 'hyprlock', 'hypridle',
    'swaylock', 'bash', 'zsh', 'fish', 'sh', 'dash', 'nu',
})


def _read(path):
    with open(path, 'r', encoding='utf-8', errors='replace') as handle:
        return handle.read()


def _clean_name(name):
    text = ''.join(ch if ch.isprintable() else ' ' for ch in str(name)).strip()
    return text[:15]


def _stat(pid, root=PROC):
    """(name, ticks used, start time) from /proc/<pid>/stat; the name may hold spaces and ')'."""
    text = _read(os.path.join(root, str(pid), 'stat'))
    left = text.index('(')
    right = text.rindex(')')
    name = text[left + 1:right]
    fields = text[right + 2:].split()
    # fields[0] is field 3 (state); utime and stime are fields 14 and 15, starttime field 22.
    return name, int(fields[11]) + int(fields[12]), int(fields[19])


def _uid(pid, root=PROC):
    for line in _read(os.path.join(root, str(pid), 'status')).splitlines():
        if line.startswith('Uid:'):
            return int(line.split()[1])
    return -1


def _rss_mib(pid, root=PROC):
    pages = int(_read(os.path.join(root, str(pid), 'statm')).split()[1])
    return round(pages * os.sysconf('SC_PAGE_SIZE') / (1024 * 1024), 1)


def _own_pids(uid, root=PROC):
    out = []
    for entry in os.listdir(root):
        if not entry.isdigit():
            continue
        try:
            if _uid(entry, root) == uid:
                out.append(int(entry))
        except (OSError, ValueError, IndexError):
            continue
    return out


def protected(name, pid):
    return name in PROTECTED or pid in (1, os.getpid(), os.getppid())


def top(limit=8, root=PROC, uid=None, sleep=time.sleep, clock=time.monotonic):
    me = os.getuid() if uid is None else uid
    ticks = os.sysconf('SC_CLK_TCK')
    first = {}
    for pid in _own_pids(me, root):
        try:
            first[pid] = _stat(pid, root)
        except (OSError, ValueError, IndexError):
            continue
    began = clock()
    sleep(SAMPLE_SECONDS)
    elapsed = max(clock() - began, 0.05)
    rows = []
    for pid, (name, used, start) in first.items():
        try:
            name2, used2, start2 = _stat(pid, root)
            if start2 != start:
                continue
            memory = _rss_mib(pid, root)
        except (OSError, ValueError, IndexError):
            continue
        cpu = round(max(0, used2 - used) / ticks / elapsed * 100, 1)
        clean = _clean_name(name2)
        rows.append({'pid': pid, 'start': start, 'name': clean, 'cpu': cpu, 'memMiB': memory,
                     'protected': protected(name2, pid)})
    rows.sort(key=lambda row: (row['cpu'], row['memMiB']), reverse=True)
    busiest = rows[:limit]
    # The biggest memory users count too, even when idle.
    for row in sorted(rows, key=lambda row: row['memMiB'], reverse=True)[:3]:
        if row not in busiest:
            busiest.append(row)
    return {'ok': True, 'processes': busiest}


def stop(pid, start, name, force=False, root=PROC, uid=None, kill=os.kill, sleep=time.sleep):
    me = os.getuid() if uid is None else uid
    if not isinstance(pid, int) or isinstance(pid, bool) or pid <= 1:
        return {'ok': False, 'reason': 'invalid-input'}
    if not isinstance(start, int) or isinstance(start, bool) or not isinstance(name, str):
        return {'ok': False, 'reason': 'invalid-input'}
    try:
        real_name, _, real_start = _stat(pid, root)
        owner = _uid(pid, root)
    except (OSError, ValueError, IndexError):
        return {'ok': True, 'exited': True}
    if owner != me:
        return {'ok': False, 'reason': 'denied', 'message': 'not your process'}
    if real_start != start or _clean_name(real_name) != name:
        return {'ok': False, 'reason': 'changed', 'message': 'the process is no longer the one listed'}
    if protected(real_name, pid):
        return {'ok': False, 'reason': 'denied', 'message': 'the desktop needs this process'}
    try:
        kill(pid, signal.SIGKILL if force else signal.SIGTERM)
    except ProcessLookupError:
        return {'ok': True, 'exited': True}
    except PermissionError:
        return {'ok': False, 'reason': 'denied'}
    for _ in range(30):
        try:
            _, _, again = _stat(pid, root)
            if again != start:
                return {'ok': True, 'exited': True}
        except (OSError, ValueError, IndexError):
            return {'ok': True, 'exited': True}
        sleep(0.1)
    return {'ok': True, 'exited': False}


def _meminfo(root=PROC):
    values = {}
    for line in _read(os.path.join(root, 'meminfo')).splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1].isdigit():
            values[parts[0].rstrip(':')] = int(parts[1])
    return values


def status(root=PROC, sys_root='/sys'):
    info = _meminfo(root)
    mib = lambda kib: round(kib / 1024)
    result = {
        'ok': True,
        'memory': {'totalMiB': mib(info.get('MemTotal', 0)), 'availableMiB': mib(info.get('MemAvailable', 0))},
        'swap': {'totalMiB': mib(info.get('SwapTotal', 0)), 'usedMiB': mib(info.get('SwapTotal', 0) - info.get('SwapFree', 0))},
        'zram': None,
        'cpus': os.cpu_count() or 1,
    }
    try:
        result['load'] = [float(value) for value in _read(os.path.join(root, 'loadavg')).split()[:3]]
    except (OSError, ValueError):
        result['load'] = []
    try:
        result['uptimeSeconds'] = int(float(_read(os.path.join(root, 'uptime')).split()[0]))
    except (OSError, ValueError, IndexError):
        pass
    try:
        swaps = _read(os.path.join(root, 'swaps')).splitlines()[1:]
        for line in swaps:
            parts = line.split()
            if parts and parts[0].startswith('/dev/zram') and len(parts) >= 4:
                result['zram'] = {'totalMiB': round(int(parts[2]) / 1024), 'usedMiB': round(int(parts[3]) / 1024)}
                break
    except (OSError, ValueError):
        pass
    return result


def handle(request):
    if not isinstance(request, dict):
        return {'ok': False, 'reason': 'invalid-input'}
    op = request.get('op')
    if op == 'status':
        return status()
    if op == 'top':
        limit = request.get('limit', 8)
        if not isinstance(limit, int) or isinstance(limit, bool):
            limit = 8
        return top(max(1, min(MAX_LIMIT, limit)))
    if op == 'stop':
        return stop(request.get('pid'), request.get('start'), request.get('name'), request.get('force') is True)
    return {'ok': False, 'reason': 'invalid-input'}


def main():
    try:
        request = json.loads(sys.stdin.readline() or 'null')
    except ValueError:
        request = None
    try:
        result = handle(request)
    except OSError as error:
        result = {'ok': False, 'reason': 'io', 'message': error.strerror or 'io'}
    sys.stdout.write(json.dumps(result, separators=(',', ':')) + '\n')
    return 0


if __name__ == '__main__':
    sys.exit(main())
