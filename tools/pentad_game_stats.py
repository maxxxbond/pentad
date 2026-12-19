#!/usr/bin/env python3
"""Numbers for the summary after a game (quickshell/services/GameHub.qml).

  pentad_game_stats.py temperature      the graphics card's temperature in °C, as one JSON number
                                        (0 when it cannot be read): the edge sensor of the card with
                                        the most video memory, or nvidia-smi on NVIDIA.
  pentad_game_stats.py frames SINCE     the frame rate of the game played since SINCE (seconds since
                                        the epoch) from MangoHud's hidden log, which `pentad play` asks
                                        for: {"fps": 240, "low1": 151, "samples": 81234}, or {} without
                                        a log. Logs older than a week are deleted.
  pentad_game_stats.py sensors          the files quickshell/services/ResourceWatch.qml reads for its
                                        warnings, as JSON: {"vramUsed", "vramTotal", "gpuTemp",
                                        "cpuTemp"}, each a sysfs path or "" when the computer has none.

The 1 % low is the frame rate of the 99th percentile frame time: the slowest frames, the ones felt
as stutter. Nothing is changed outside Pentad's own frame log folder.
"""
import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

HOME = Path.home()
STATE = Path(os.environ.get('XDG_STATE_HOME') or HOME / '.local/state')
FRAMES = STATE / 'pentad' / 'frames'
DRM = Path('/sys/class/drm')
HWMON = Path('/sys/class/hwmon')
# CPU temperature drivers and the label of their package sensor, in order of preference.
CPU_SENSORS = (('k10temp', ('tctl', 'tdie')), ('zenpower', ('tdie', 'tctl')), ('coretemp', ('package id 0',)),
               ('cpu_thermal', ()), ('acpitz', ()))
KEEP_SECONDS = 7 * 24 * 3600
MAX_LOG_BYTES = 256 * 1024 * 1024


def read(path):
    try:
        return Path(path).read_text(errors='replace').strip()
    except OSError:
        return ''


def number(text):
    try:
        return int(text)
    except ValueError:
        return 0


def card_sensors(drm=DRM):
    """(video memory, temperature file) for each graphics card with a hwmon sensor, biggest first."""
    found = []
    try:
        cards = sorted(path for path in drm.iterdir() if path.name.startswith('card') and path.name[4:].isdigit())
    except OSError:
        return []
    for card in cards:
        device = card / 'device'
        try:
            monitors = sorted((device / 'hwmon').iterdir())
        except OSError:
            continue
        for monitor in monitors:
            inputs = sorted(monitor.glob('temp*_input'))
            edge = next((path for path in inputs if read(path.with_name(path.name.replace('_input', '_label'))).lower() == 'edge'), None)
            chosen = edge or (inputs[0] if inputs else None)
            if chosen:
                found.append((number(read(device / 'mem_info_vram_total')), chosen))
                break
    return sorted(found, key=lambda item: -item[0])


def cpu_sensor(hwmon=HWMON):
    """The temperature input of the processor's package sensor, or None."""
    try:
        monitors = sorted(hwmon.iterdir())
    except OSError:
        return None
    by_name = {}
    for monitor in monitors:
        by_name.setdefault(read(monitor / 'name').lower(), monitor)
    for name, labels in CPU_SENSORS:
        monitor = by_name.get(name)
        if monitor is None:
            continue
        inputs = sorted(monitor.glob('temp*_input'))
        labelled = next((path for label in labels for path in inputs
                         if read(path.with_name(path.name.replace('_input', '_label'))).lower() == label), None)
        chosen = labelled or (inputs[0] if inputs else None)
        if chosen:
            return chosen
    return None


def sensors(drm=DRM, hwmon=HWMON):
    found = {'vramUsed': '', 'vramTotal': '', 'gpuTemp': '', 'cpuTemp': ''}
    cards = card_sensors(drm)
    if cards:
        sensor = cards[0][1]
        device = sensor.parent.parent.parent
        found['gpuTemp'] = str(sensor)
        if cards[0][0] > 0 and (device / 'mem_info_vram_used').exists():
            found['vramUsed'] = str(device / 'mem_info_vram_used')
            found['vramTotal'] = str(device / 'mem_info_vram_total')
    cpu = cpu_sensor(hwmon)
    if cpu:
        found['cpuTemp'] = str(cpu)
    return found


def temperature(drm=DRM, run=subprocess.run):
    for _, sensor in card_sensors(drm):
        value = number(read(sensor))
        if 1000 < value < 150000:
            return round(value / 1000)
    if shutil.which('nvidia-smi'):
        try:
            out = run(['nvidia-smi', '--query-gpu=temperature.gpu', '--format=csv,noheader,nounits'],
                      capture_output=True, text=True, timeout=5).stdout
            values = [number(line.strip()) for line in out.splitlines() if line.strip()]
            values = [value for value in values if 0 < value < 150]
            if values:
                return max(values)
        except (OSError, subprocess.SubprocessError):
            pass
    return 0


def frame_times(text):
    """The frame times (ms) in one MangoHud CSV log."""
    lines = text.splitlines()
    header = next((index for index, line in enumerate(lines) if line.strip().startswith('fps,frametime')), None)
    if header is None:
        return []
    columns = lines[header].strip().split(',')
    at, width = columns.index('frametime'), len(columns)
    times = []
    for line in lines[header + 1:]:
        cells = line.split(',')
        if len(cells) < width:
            continue
        try:
            value = float(cells[at])
        except ValueError:
            continue
        if 0 < value < 2000:
            times.append(value)
    return times


def stats(times):
    if len(times) < 10:
        return {}
    mean = sum(times) / len(times)
    slow = sorted(times)[min(len(times) - 1, int(len(times) * 0.99))]
    return dict(fps=round(1000 / mean), low1=round(1000 / slow), samples=len(times))


def frames(since, folder=FRAMES, now=None):
    now = time.time() if now is None else now
    times = []
    try:
        logs = sorted(folder.glob('*.csv'))
    except OSError:
        return {}
    for log in logs:
        try:
            info = log.stat()
            if info.st_mtime < now - KEEP_SECONDS:
                log.unlink()
                continue
            if info.st_mtime >= since and info.st_size <= MAX_LOG_BYTES:
                times += frame_times(log.read_text(errors='replace'))
        except OSError:
            continue
    return stats(times)


def main(argv):
    if argv == ['temperature']:
        print(json.dumps(temperature()))
        return 0
    if argv == ['sensors']:
        print(json.dumps(sensors()))
        return 0
    if len(argv) == 2 and argv[0] == 'frames':
        try:
            since = float(argv[1])
        except ValueError:
            since = 0.0
        print(json.dumps(frames(since)))
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
