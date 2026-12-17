#!/usr/bin/env python3
"""Why a game crashed or stuttered (quickshell/services/GameDiagnostics.qml).

  pentad_game_diag.py watch --pid PID --since SECONDS [--interval 2]
        Runs while the game is open. Every interval it writes one line to
        $XDG_STATE_HOME/pentad/diagnostics/samples-SINCE.jsonl: how busy the processor is, what the
        game's own processes use, the busiest other programs (processor and disk), free memory and
        swapping, the kernel's pressure numbers, the graphics card (load, video memory, temperature)
        and the error lines the game printed since the last look. A line on stdin such as
        {"event": "clip-saved", "label": "Clip saved"} is kept with its time. Ends on SIGTERM or
        when stdin closes.

  pentad_game_diag.py report --since SECONDS [--key KEY] [--title TITLE]
        After the game closed. Prints {ok, played, crash, lag, errors, reportPath}:
        `crash` when the game did not end by itself, with the likeliest cause and the last lines of
        its log; `lag` with each stutter MangoHud's frame log shows and what the computer was doing
        at that moment. Writes a text file a person can paste into a bug report, and the stutters,
        errors and the crash as marks for the replay timeline ($XDG_STATE_HOME/pentad/timeline/).

`pentad play` (tools/pentad_play.py) uses launch_environment(), open_log() and write_run(): the
game's output goes to a file here and its exit status is kept. Nothing leaves the computer; files
older than a week are deleted. Everything read from a game or a process name is untrusted text and
is only ever stored and shown, never run.
"""
import argparse
import json
import os
import re
import select
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

HOME = Path.home()
STATE = Path(os.environ.get('XDG_STATE_HOME') or HOME / '.local/state') / 'pentad'
ROOT = STATE / 'diagnostics'
FRAMES = STATE / 'frames'
TIMELINE = STATE / 'timeline'
PROC = Path('/proc')
DRM = Path('/sys/class/drm')
HWMON = Path('/sys/class/hwmon')
KEEP_SECONDS = 7 * 24 * 3600
MAX_LOG_BYTES = 64 * 1024 * 1024
MAX_FRAME_LOG_BYTES = 256 * 1024 * 1024
TAIL_LINES = 40
EXIT_FILE = 'game-exit.json'
LAUNCH_LEAD = 900
CLOCK_TICKS = os.sysconf('SC_CLK_TCK') if hasattr(os, 'sysconf') else 100
PAGE = os.sysconf('SC_PAGE_SIZE') if hasattr(os, 'sysconf') else 4096

# Processes that start games: the game's family is everything under the nearest of them.
LAUNCHERS = frozenset({'steam', 'steamwebhelper', 'heroic', 'lutris', 'lutris-wrapper', 'systemd', 'init', 'Hyprland',
                       'hyprland', 'bash', 'zsh', 'fish', 'sh', 'qs', 'quickshell', 'electron', 'bottles'})
# Steam's shader processing, which runs beside a game and can use every core.
SHADER_NAMES = ('fossilize_repla', 'fossilize-repla')


def read(path):
    try:
        return Path(path).read_text(errors='replace')
    except OSError:
        return ''


def number(text, default=0):
    try:
        return int(str(text).strip())
    except ValueError:
        return default


# ---- what `pentad play` adds to a game --------------------------------------------------------------

def launch_environment(env):
    """Variables that make a Proton game say why it failed, without the cost of a full Proton log.
    Proton sets WINEDEBUG=-all and the Direct3D libraries' logs to none unless they are set already;
    errors only, and DXVK told to keep its log out of the game's folder. A person's own values stay."""
    extra = {}
    if env.get('PROTON_LOG'):
        return extra
    for name, value in (('WINEDEBUG', 'fixme-all'), ('DXVK_LOG_LEVEL', 'warn'), ('DXVK_LOG_PATH', 'none'),
                        ('VKD3D_DEBUG', 'warn'), ('VKD3D_SHADER_DEBUG', 'none')):
        if not env.get(name):
            extra[name] = value
    return extra


def safe_name(text):
    return re.sub(r'[^A-Za-z0-9._-]+', '-', str(text or 'game'))[:80] or 'game'


def open_log(key, started, root=ROOT):
    """The file a game's output goes to, opened for appending (so it can be cut while the game writes)."""
    folder = Path(root) / 'logs'
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / f'{int(started)}-{safe_name(key)}.log'
    return path, os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)


def write_run(record, root=ROOT):
    """One launch through `pentad play`: {key, pid, started, log, command, proton} and, once it ended,
    {ended, code, signal}. A game's window shows up well after its launch (Steam's own steps come
    first), so a run belongs to a session that began up to LAUNCH_LEAD seconds later."""
    folder = Path(root) / 'runs'
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / f"{int(record['started'])}-{int(record['pid'])}.json"
    temporary = path.with_suffix('.tmp')
    temporary.write_text(json.dumps(record))
    os.replace(temporary, path)
    if 'ended' in record:
        # The shell watches this one file, to learn of a game that ended before it ever had a window.
        # Written in place: a watch on a file does not follow a replacement.
        (Path(root).parent / EXIT_FILE).write_text(json.dumps(record))
    return path


def proton_of(command):
    """The Proton build a launch command names ('Proton 9.0-4', 'GE-Proton9-20'), or ''."""
    for part in command:
        path = Path(str(part))
        if path.name == 'proton' and path.parent.name:
            version = read(path.parent / 'version').split()
            return (version[-1] if version else path.parent.name)[:80]
    return ''


# ---- sampling ---------------------------------------------------------------------------------------

def process_table(proc=PROC):
    """pid → (name, parent, cpu ticks, resident pages) for every process."""
    table = {}
    try:
        entries = [entry for entry in os.listdir(proc) if entry.isdigit()]
    except OSError:
        return table
    for entry in entries:
        text = read(Path(proc) / entry / 'stat')
        close = text.rfind(')')
        if close < 0:
            continue
        fields = text[close + 2:].split()
        if len(fields) < 22:
            continue
        table[int(entry)] = (text[text.find('(') + 1:close], number(fields[1]), number(fields[11]) + number(fields[12]),
                             number(fields[21]))
    return table


def family_of(pid, table):
    """The pids of the game: everything under its topmost ancestor that is not a launcher (Steam's
    `reaper` when there is one), so Wine's helper processes count as the game."""
    top, seen = pid, set()
    while top in table and top not in seen:
        seen.add(top)
        name, parent = table[top][0], table[top][1]
        if name == 'reaper':
            break
        if parent not in table or parent <= 1 or table[parent][0] in LAUNCHERS:
            break
        top = parent
    children = {}
    for child, (_, parent, _, _) in table.items():
        children.setdefault(parent, []).append(child)
    family, queue = set(), [top]
    while queue:
        current = queue.pop()
        if current in family:
            continue
        family.add(current)
        queue.extend(children.get(current, []))
    return family


def io_bytes(pid, proc=PROC):
    """Bytes a process read from and wrote to disks so far, or None when it is not ours to read."""
    total, found = 0, False
    for line in read(Path(proc) / str(pid) / 'io').splitlines():
        if line.startswith(('read_bytes:', 'write_bytes:')):
            total += number(line.split(':', 1)[1])
            found = True
    return total if found else None


def meminfo(proc=PROC):
    values = {}
    for line in read(Path(proc) / 'meminfo').splitlines():
        name, _, rest = line.partition(':')
        values[name] = number(rest.split()[0]) if rest.split() else 0
    return values


def vmstat(proc=PROC):
    values = {}
    for line in read(Path(proc) / 'vmstat').splitlines():
        name, _, value = line.partition(' ')
        if name in ('pswpin', 'pswpout', 'pgmajfault'):
            values[name] = number(value)
    return values


def pressure(kind, proc=PROC):
    """The kernel's `some avg10` for cpu, io or memory: the share of the last ten seconds in which
    something waited for it."""
    match = re.search(r'some avg10=([\d.]+)', read(Path(proc) / 'pressure' / kind))
    return round(float(match.group(1)), 1) if match else 0


def cpu_times(proc=PROC):
    """(busy, total) ticks of all processors together."""
    fields = read(Path(proc) / 'stat').split('\n', 1)[0].split()[1:]
    values = [number(field) for field in fields]
    if len(values) < 5:
        return 0, 0
    idle = values[3] + values[4]
    return sum(values[:8]) - idle, sum(values[:8])


def graphics_card(drm=DRM):
    """The card with the most video memory: {busy, vram: [used, total] MiB, temp} from sysfs (AMD and
    Intel). An NVIDIA card has none of these files; nvidia_card() asks its tool instead."""
    best = None
    try:
        cards = sorted(path for path in Path(drm).iterdir() if path.name.startswith('card') and path.name[4:].isdigit())
    except OSError:
        return {}
    for card in cards:
        device = card / 'device'
        total = number(read(device / 'mem_info_vram_total'))
        if best is None or total > best[0]:
            best = (total, device)
    if not best or not best[0]:
        return {}
    total, device = best
    info = {'vram': [round(number(read(device / 'mem_info_vram_used')) / 1048576), round(total / 1048576)]}
    busy = read(device / 'gpu_busy_percent').strip()
    if busy.isdigit():
        info['busy'] = int(busy)
    try:
        for monitor in sorted((device / 'hwmon').iterdir()):
            value = number(read(monitor / 'temp1_input'))
            if 1000 < value < 150000:
                info['temp'] = round(value / 1000)
                break
    except OSError:
        pass
    return info


def nvidia_card(run=subprocess.run):
    if not shutil.which('nvidia-smi'):
        return {}
    try:
        out = run(['nvidia-smi', '--query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu',
                   '--format=csv,noheader,nounits'], capture_output=True, text=True, timeout=4).stdout
    except (OSError, subprocess.SubprocessError):
        return {}
    cells = [cell.strip() for cell in out.splitlines()[0].split(',')] if out.strip() else []
    if len(cells) < 4 or not all(cell.isdigit() for cell in cells):
        return {}
    return {'busy': int(cells[0]), 'vram': [int(cells[1]), int(cells[2])], 'temp': int(cells[3])}


def cpu_temperature(hwmon=HWMON):
    try:
        monitors = sorted(Path(hwmon).iterdir())
    except OSError:
        return 0
    for monitor in monitors:
        if read(monitor / 'name').strip() in ('k10temp', 'coretemp', 'zenpower', 'cpu_thermal'):
            value = number(read(monitor / 'temp1_input'))
            if 1000 < value < 150000:
                return round(value / 1000)
    return 0


def cpu_megahertz(proc=PROC):
    values = [float(line.split(':')[1]) for line in read(Path(proc) / 'cpuinfo').splitlines()
              if line.startswith('cpu MHz') and ':' in line]
    return round(sum(values) / len(values)) if values else 0


# Lines of a game's output worth keeping: what Wine, the Direct3D libraries, drivers and engines
# print when something is wrong.
ERROR_LINE = re.compile(
    r'\berr:|\bwarn:|\berror\b|\bfatal\b|\bfailed\b|\bexception\b|\bcrash|assert|unhandled|segmentation|'
    r'VK_ERROR|DXGI_ERROR|out of memory|device lost|not found|cannot open|timed out', re.I)


def clean_line(line, home=None):
    """A log line without the person's home folder and name, cut to a sane length."""
    home = str(HOME if home is None else home)
    text = ''.join(char if char.isprintable() else ' ' for char in line).strip()
    if home and home != '/':
        text = text.replace(home, '~')
        user = os.path.basename(home)
        if len(user) > 2:
            text = re.sub(r'(?i)(\\users\\|/users/|/home/)' + re.escape(user) + r'(?![A-Za-z0-9_-])', r'\1user', text)
    return text[:400]


class LogTail:
    """Reads what a game appended to its log since the last look, and cuts a log that grew too big."""

    def __init__(self, path, limit=MAX_LOG_BYTES):
        self.path, self.limit, self.offset, self.rest = Path(path), limit, 0, ''

    def new_lines(self):
        try:
            size = self.path.stat().st_size
        except OSError:
            return []
        if size < self.offset:
            self.offset, self.rest = 0, ''
        if size == self.offset:
            return []
        try:
            with open(self.path, 'rb') as handle:
                handle.seek(self.offset)
                chunk = handle.read(1024 * 1024)
        except OSError:
            return []
        self.offset += len(chunk)
        lines = (self.rest + chunk.decode('utf-8', 'replace')).split('\n')
        self.rest = lines.pop()[-2000:]
        if size > self.limit:
            # The game holds the file open for appending, so it keeps writing at the new end.
            try:
                os.truncate(self.path, 0)
            except OSError:
                pass
            self.offset, self.rest = 0, ''
        return lines


def error_lines(lines, limit=6):
    found = [clean_line(line) for line in lines if ERROR_LINE.search(line)]
    return found[:limit], len(found)


def newest_log(since, key='', root=ROOT):
    """The log `pentad play` opened for the game that started around `since`, or None."""
    best = None
    for run in runs_between(since - LAUNCH_LEAD, since + 60, root):
        if key and run.get('key') and run['key'] != key:
            continue
        path = Path(str(run.get('log') or ''))
        if path.is_file() and (best is None or run['started'] > best[0]):
            best = (run['started'], path)
    return best[1] if best else None


def runs_between(start, end, root=ROOT):
    runs = []
    try:
        files = sorted((Path(root) / 'runs').glob('*.json'))
    except OSError:
        return runs
    for path in files:
        try:
            record = json.loads(path.read_text())
        except (OSError, ValueError):
            continue
        if isinstance(record, dict) and isinstance(record.get('started'), (int, float)) and start <= record['started'] <= end:
            runs.append(record)
    return runs


class Sampler:
    """One sample of the computer per call (sample()), as differences to the call before."""

    def __init__(self, pid, proc=PROC, drm=DRM, hwmon=HWMON, clock=time.time, nvidia=nvidia_card):
        self.pid, self.proc, self.drm, self.hwmon, self.clock, self.nvidia = pid, proc, drm, hwmon, clock, nvidia
        self.cpus = max(1, os.cpu_count() or 1)
        self.last = None
        self.count = 0
        self.card = {}

    def raw(self):
        table = process_table(self.proc)
        family = family_of(self.pid, table) if self.pid in table else set()
        io = {}
        for pid in table:
            value = io_bytes(pid, self.proc)
            if value is not None:
                io[pid] = value
        return dict(at=self.clock(), table=table, family=family, io=io, cpu=cpu_times(self.proc), vm=vmstat(self.proc))

    def sample(self):
        now = self.raw()
        before, self.last = self.last, now
        self.count += 1
        if before is None:
            return None
        seconds = max(0.2, now['at'] - before['at'])
        ticks = seconds * CLOCK_TICKS
        busy, total = now['cpu'][0] - before['cpu'][0], now['cpu'][1] - before['cpu'][1]
        used, game_cpu, game_rss, disk = {}, 0.0, 0, {}
        for pid, (name, _, cpu, rss) in now['table'].items():
            old = before['table'].get(pid)
            share = max(0, cpu - old[2]) / ticks * 100 if old and old[0] == name else 0
            moved = max(0, now['io'].get(pid, 0) - before['io'].get(pid, 0)) / seconds / 1048576 if pid in before['io'] else 0
            if pid in now['family']:
                game_cpu += share
                game_rss += rss
            else:
                used[name] = used.get(name, 0) + share
                disk[name] = disk.get(name, 0) + moved
        memory = meminfo(self.proc)
        line = {'t': round(now['at'], 1), 'cpu': round(100 * busy / total) if total > 0 else 0,
                'game': [round(game_cpu), round(game_rss * PAGE / 1048576)],
                'others': [[name, round(share)] for name, share in sorted(used.items(), key=lambda item: -item[1])[:3] if share >= 15],
                'mem': [round(memory.get('MemAvailable', 0) / 1024), round(memory.get('MemTotal', 0) / 1024)],
                'psi': [pressure('cpu', self.proc), pressure('io', self.proc), pressure('memory', self.proc)]}
        writers = [[name, round(rate)] for name, rate in sorted(disk.items(), key=lambda item: -item[1])[:2] if rate >= 10]
        if writers:
            line['disk'] = writers
        swapped = sum(now['vm'].get(name, 0) - before['vm'].get(name, 0) for name in ('pswpin', 'pswpout')) / seconds
        if swapped >= 1:
            line['swap'] = round(swapped)
        card = graphics_card(self.drm)
        if not card and self.count % 3 == 2:
            self.card = self.nvidia() or self.card
        card = card or self.card
        if card:
            line['gpu'] = card
        heat = cpu_temperature(self.hwmon)
        if heat:
            line['ct'] = heat
        speed = cpu_megahertz(self.proc)
        if speed:
            line['mhz'] = speed
        return line


def watch(pid, since, interval=2.0, root=ROOT, key=''):
    folder = Path(root)
    folder.mkdir(parents=True, exist_ok=True)
    prune(folder)
    stopping = []
    signal.signal(signal.SIGTERM, lambda *_: stopping.append(True))
    signal.signal(signal.SIGINT, lambda *_: stopping.append(True))
    sampler, tail, stdin_open = Sampler(pid), None, True
    with open(folder / f'samples-{int(since)}.jsonl', 'a', buffering=1) as out:
        while not stopping:
            line = sampler.sample()
            if tail is None:
                log = newest_log(since, key, folder)
                tail = LogTail(log) if log else None
            if line is not None:
                if tail is not None:
                    found, count = error_lines(tail.new_lines())
                    if count:
                        line['log'], line['logs'] = found, count
                out.write(json.dumps(line, separators=(',', ':')) + '\n')
            if not (PROC / str(pid)).exists():
                break
            deadline = time.time() + interval
            while not stopping and time.time() < deadline:
                wait = max(0.0, deadline - time.time())
                if not stdin_open:
                    time.sleep(min(wait, 0.5))
                    continue
                try:
                    ready, _, _ = select.select([sys.stdin], [], [], wait)
                except (OSError, ValueError, InterruptedError):
                    break
                if not ready:
                    continue
                text = sys.stdin.readline()
                if not text:
                    # The shell went away: nobody will ask for a report, so stop with it.
                    stdin_open = False
                    stopping.append(True)
                    break
                event = parse_event(text)
                if event:
                    event['t'] = round(time.time(), 1)
                    out.write(json.dumps(event, separators=(',', ':')) + '\n')
    return 0


def parse_event(text):
    try:
        value = json.loads(text)
    except ValueError:
        return None
    if not isinstance(value, dict) or not isinstance(value.get('event'), str) or not re.fullmatch(r'[a-z0-9-]{1,40}', value['event']):
        return None
    return {'event': value['event'], 'label': clean_line(str(value.get('label') or ''))[:120]}


def prune(root=ROOT, now=None, keep=KEEP_SECONDS):
    now = time.time() if now is None else now
    for pattern in ('samples-*.jsonl', 'runs/*.json', 'logs/*.log', 'reports/*'):
        try:
            files = list(Path(root).glob(pattern))
        except OSError:
            continue
        for path in files:
            try:
                if path.stat().st_mtime < now - keep:
                    path.unlink()
            except OSError:
                continue


# ---- frame times ------------------------------------------------------------------------------------

def frame_series(text, ended):
    """One MangoHud log → [(seconds since the epoch, frame time in ms, video memory in GB)]. The log
    gives each row's time since it started; `ended` (the file's last change) places the last row."""
    lines = text.splitlines()
    header = next((index for index, line in enumerate(lines) if line.strip().startswith('fps,frametime')), None)
    if header is None:
        return [], {}
    columns = lines[header].strip().split(',')
    if 'elapsed' not in columns:
        return [], {}
    at, clock, width = columns.index('frametime'), columns.index('elapsed'), len(columns)
    vram = columns.index('gpu_vram_used') if 'gpu_vram_used' in columns else -1
    rows = []
    for line in lines[header + 1:]:
        cells = line.split(',')
        if len(cells) < width:
            continue
        try:
            value, elapsed = float(cells[at]), float(cells[clock]) / 1e9
            memory = float(cells[vram]) if vram >= 0 else 0.0
        except ValueError:
            continue
        if 0 < value < 5000:
            rows.append((elapsed, value, memory))
    if not rows:
        return [], {}
    start = ended - rows[-1][0]
    system = {}
    names = next((index for index, line in enumerate(lines[:header]) if line.startswith('os,cpu,gpu')), None)
    if names is not None and names + 1 < header:
        system = dict(zip(lines[names].split(','), lines[names + 1].split(',')))
    return [(start + elapsed, value, memory) for elapsed, value, memory in rows], system


def load_frames(since, until, folder=FRAMES):
    series, system = [], {}
    try:
        logs = sorted(Path(folder).glob('*.csv'))
    except OSError:
        return series, system
    for log in logs:
        try:
            info = log.stat()
            if info.st_mtime < since or info.st_size > MAX_FRAME_LOG_BYTES or log.name.endswith('_summary.csv'):
                continue
            rows, facts = frame_series(log.read_text(errors='replace'), min(info.st_mtime, until + 30))
        except OSError:
            continue
        series += [row for row in rows if since - 5 <= row[0] <= until + 30]
        system = facts or system
    series.sort()
    return series, system


def median(values):
    ordered = sorted(values)
    return ordered[len(ordered) // 2] if ordered else 0


def stutters(series, window=30.0, gap=1.5, limit=200):
    """The stretches where frames took far longer than around them. A frame counts when it is over
    2.5 times the usual frame of its half minute and at least 16 ms slower; frames less than `gap`
    apart are one stutter. Returns [{t, seconds, worst, usual}] (ms)."""
    if len(series) < 40:
        return []
    usual, bucket, bucket_start, medians = {}, [], series[0][0], []
    for at, value, _ in series:
        if at - bucket_start >= window and bucket:
            medians.append((bucket_start, median(bucket)))
            bucket, bucket_start = [], at
        bucket.append(value)
    medians.append((bucket_start, median(bucket)))
    index, found = 0, []
    for at, value, _ in series:
        while index + 1 < len(medians) and medians[index + 1][0] <= at:
            index += 1
        base = medians[index][1]
        if value > max(2.5 * base, base + 16):
            if found and at - (found[-1]['t'] + found[-1]['seconds']) <= gap:
                last = found[-1]
                last['seconds'] = round(at - last['t'], 2)
                last['worst'] = max(last['worst'], round(value))
            else:
                found.append({'t': round(at, 2), 'seconds': 0.0, 'worst': round(value), 'usual': round(base, 1)})
    return found[:limit]


# ---- what the computer was doing --------------------------------------------------------------------

def load_samples(since, root=ROOT):
    samples, events = [], []
    for line in read(Path(root) / f'samples-{int(since)}.jsonl').splitlines():
        try:
            value = json.loads(line)
        except ValueError:
            continue
        if not isinstance(value, dict) or not isinstance(value.get('t'), (int, float)):
            continue
        (events if 'event' in value else samples).append(value)
    return samples, events


def usual_load(samples):
    """What is normal for this session, to tell a spike from how the game always runs."""
    others = {}
    for sample in samples:
        for name, share in sample.get('others', []):
            others.setdefault(name, []).append(share)
    count = max(1, len(samples))
    return {
        # A program that was busy all session long is not what changed; one that shows up in a
        # few samples is.
        'others': {name: (median(values) if len(values) > count / 2 else 0) for name, values in others.items()},
        'game': median([sample['game'][0] for sample in samples if 'game' in sample]),
        'busy': median([sample['gpu']['busy'] for sample in samples if 'busy' in sample.get('gpu', {})]),
        'mhz': median([sample['mhz'] for sample in samples if sample.get('mhz')]),
    }


def is_shaders(name):
    return name.startswith(SHADER_NAMES)


def causes_at(start, end, samples, events, usual):
    """Why frames were slow between `start` and `end`: the samples from six seconds before to two
    after, most telling cause first. Each is {cause, name?, value?}."""
    near = [sample for sample in samples if start - 6 <= sample['t'] <= end + 2]
    found = []
    if not near:
        return found
    add = lambda cause, **more: found.append(dict(cause=cause, **more)) if not any(item['cause'] == cause for item in found) else None
    for sample in near:
        used, total = (sample.get('gpu', {}).get('vram') or [0, 0])[:2]
        if total > 0 and used / total >= 0.97:
            add('vram', value=round(100 * used / total))
    for sample in near:
        free, total = (sample.get('mem') or [0, 0])[:2]
        if total > 0 and (free < max(300, total * 0.04) or sample.get('swap', 0) >= 500 or sample['psi'][2] >= 10):
            add('memory', value=free)
    for sample in near:
        for name, share in sample.get('others', []):
            if share >= 50 and share >= 2 * usual['others'].get(name, 0) + 10:
                add('shaders' if is_shaders(name) else 'process', name=name, value=share)
    for sample in near:
        writers = sample.get('disk') or []
        if sample['psi'][1] >= 15 or any(rate >= 30 for _, rate in writers):
            add('disk', name=writers[0][0] if writers else '', value=writers[0][1] if writers else 0)
    for sample in near:
        hot = max(sample.get('gpu', {}).get('temp', 0), 0)
        if hot >= 92 or sample.get('ct', 0) >= 95:
            add('heat', value=max(hot, sample.get('ct', 0)))
        elif usual['mhz'] and sample.get('mhz') and sample['mhz'] < 0.6 * usual['mhz'] and sample['cpu'] >= 50:
            add('heat', value=sample.get('ct', 0))
    for sample in near:
        if sample['cpu'] >= 92:
            add('cpu', value=sample['cpu'])
    for sample in near:
        busy = sample.get('gpu', {}).get('busy')
        if busy is not None and usual['busy'] and busy <= usual['busy'] - 25 and sample['game'][0] >= usual['game'] + 40:
            add('loading')
    for sample in near:
        if sample.get('logs'):
            add('errors', name=(sample.get('log') or [''])[0], value=sample['logs'])
    before = [event for event in events if start - 6 <= event['t'] <= start + 0.5]
    if before:
        add('event', name=before[-1].get('label') or before[-1]['event'])
    return found


# ---- crashes ----------------------------------------------------------------------------------------

# What a log line says about why a game stopped, most specific first: (cause, pattern). The first
# group, when there is one, names the missing thing.
CRASH_SIGNS = (
    ('vram', re.compile(r'VK_ERROR_OUT_OF_DEVICE_MEMORY|DXGI_ERROR_OUT_OF_MEMORY|out of video memory|out of vram|'
                        r'failed to allocate (?:device|video) memory', re.I)),
    ('gpu-lost', re.compile(r'VK_ERROR_DEVICE_LOST|DXGI_ERROR_DEVICE_(?:REMOVED|HUNG|RESET)|device (?:was )?lost|'
                            r'GPU reset|ring \w+ timeout|NVRM: Xid', re.I)),
    ('memory', re.compile(r'Out of memory: Killed process|oom-kill|due to memory pressure|std::bad_alloc|'
                          r'E_OUTOFMEMORY|out of memory', re.I)),
    ('disk-full', re.compile(r'No space left on device|ENOSPC|disk (?:is )?full', re.I)),
    ('open-files', re.compile(r'Too many open files|EMFILE', re.I)),
    ('missing', re.compile(r'Library ([\w.+-]+\.dll)[^\n]*not found|error while loading shared libraries: ([\w.+-]+)|'
                           r'cannot open shared object file', re.I)),
    ('anticheat', re.compile(r'(?:EasyAntiCheat|EAC|BattlEye|BEService)[^\n]*(?:fail|error|not|kick|untrusted)', re.I)),
    ('graphics-start', re.compile(r'No adapters found|Failed to create Vulkan instance|vkCreateInstance failed|'
                                  r'Failed to initialize (?:DirectX|Direct3D|D3D|graphics)|no suitable (?:gpu|device)', re.I)),
    ('access', re.compile(r'Unhandled (?:page fault|exception)|EXCEPTION_ACCESS_VIOLATION|c0000005|Segmentation fault|'
                          r'SIGSEGV|segfault at', re.I)),
    ('fatal', re.compile(r'Fatal error|LowLevelFatalError|Assertion [^\n]*failed|Unreal Engine[^\n]*crash|'
                         r'has stopped working|terminate called|Aborted \(core dumped\)', re.I)),
)
# Signals that mean a program was stopped for an error of its own; a person quitting from the
# launcher sends SIGTERM or SIGKILL, which says nothing.
CRASH_SIGNALS = {signal.SIGSEGV: 'access', signal.SIGBUS: 'access', signal.SIGILL: 'fatal', signal.SIGABRT: 'fatal',
                 signal.SIGFPE: 'fatal'}
KERNEL_LINE = re.compile(r'Out of memory: Killed process|oom-kill|GPU reset|ring \w+ timeout|NVRM: Xid|segfault at|'
                         r'amdgpu[^\n]*(?:error|fail)|i915[^\n]*(?:reset|hang)', re.I)


def crash_sign(lines):
    """The most specific sign in `lines`: (cause, detail, line), or None."""
    for cause, pattern in CRASH_SIGNS:
        for line in reversed(lines):
            match = pattern.search(line)
            if match:
                detail = next((group for group in match.groups() if group), '') if match.groups() else ''
                return cause, detail, clean_line(line)
    return None


def kernel_lines(since, until, run=subprocess.run):
    """What the kernel said during the game that explains a crash; [] when the journal cannot be read."""
    if not shutil.which('journalctl'):
        return []
    try:
        out = run(['journalctl', '-k', '--no-pager', '-o', 'cat', '--since', f'@{int(since)}', '--until', f'@{int(until) + 5}'],
                  capture_output=True, text=True, timeout=8).stdout
    except (OSError, subprocess.SubprocessError):
        return []
    return [clean_line(line) for line in out.splitlines() if KERNEL_LINE.search(line)][-10:]


def find_crash(run_record, log_lines, kernel, played):
    """Whether the game stopped by an error, and the likeliest cause: None, or
    {cause, detail, evidence, signal, code, early}. A sign in the kernel's log or the end of the game's
    log decides; an exit code alone does not, because games return odd codes when they quit normally."""
    code = run_record.get('code') if run_record else None
    killer = run_record.get('signal') if run_record else None
    kernel_sign = crash_sign(kernel)
    log_sign = crash_sign(log_lines[-TAIL_LINES:])
    by_signal = CRASH_SIGNALS.get(killer)
    sign = kernel_sign or log_sign
    if not sign and not by_signal:
        return None
    # A game that ended with code 0 and no kernel trouble quit by itself, whatever it printed.
    if not kernel_sign and not by_signal and code == 0:
        return None
    cause, detail, evidence = sign if sign else (by_signal, '', '')
    return {'cause': cause, 'detail': detail[:120], 'evidence': evidence, 'signal': int(killer) if killer else 0,
            'code': int(code) if isinstance(code, int) else None, 'early': played < 45}


def repeated_errors(samples, limit=5):
    """The error lines the game printed most, with numbers and addresses folded so repeats match."""
    counts, first, shown = {}, {}, {}
    for sample in samples:
        for line in sample.get('log') or []:
            key = re.sub(r'0x[0-9a-f]+|\d+', '#', line.lower())[:160]
            counts[key] = counts.get(key, 0) + 1
            first.setdefault(key, sample['t'])
            shown.setdefault(key, line)
    ranked = sorted(counts, key=lambda key: -counts[key])[:limit]
    return [{'line': shown[key], 'count': counts[key], 't': first[key]} for key in ranked]


# ---- the report -------------------------------------------------------------------------------------

CAUSE_TEXT = {
    'vram': 'The graphics card ran out of video memory',
    'gpu-lost': 'The graphics driver stopped answering (GPU reset)',
    'memory': 'The system ran out of memory',
    'disk-full': 'The disk is full',
    'open-files': 'The game hit the limit of open files',
    'missing': 'A library the game needs is missing',
    'anticheat': 'The anti-cheat refused to run',
    'graphics-start': 'The game could not start the graphics API',
    'access': 'The game crashed on its own (memory access error)',
    'fatal': 'The game stopped with a fatal error',
    'shaders': 'Steam was processing shaders in the background',
    'process': 'Another program took the processor',
    'disk': 'The disk was busy',
    'heat': 'The hardware was too hot and slowed down',
    'cpu': 'The processor was at its limit',
    'loading': 'The game was loading or compiling shaders',
    'errors': 'The game started printing errors',
    'event': 'Right after',
    'unknown': 'No cause found in what was measured',
}


def cause_sentence(item):
    text = CAUSE_TEXT.get(item.get('cause'), CAUSE_TEXT['unknown'])
    name = str(item.get('name') or item.get('detail') or '')
    if item.get('cause') in ('process', 'disk', 'missing', 'event') and name:
        return f'{text}: {name}'
    return text


def system_facts(frames_system):
    release = dict(line.split('=', 1) for line in read('/etc/os-release').splitlines() if '=' in line)
    facts = {'os': release.get('PRETTY_NAME', '').strip('"'), 'kernel': os.uname().release}
    for name in ('cpu', 'gpu', 'driver'):
        if frames_system.get(name):
            facts[name] = clean_line(frames_system[name])[:120]
    return facts


def report_text(report, facts, samples):
    lines = [f"Game: {report['title'] or 'unknown'}" + (f" ({report['key']})" if report['key'] else ''),
             'Closed: ' + time.strftime('%Y-%m-%d %H:%M', time.localtime(report['ended'])) + f", after {report['played'] // 60} min"]
    crash = report.get('crash')
    if crash:
        lines.append('What happened: ' + cause_sentence(crash))
        if crash.get('evidence'):
            lines.append('Evidence: ' + crash['evidence'])
        if crash.get('signal') or crash.get('code') is not None:
            lines.append(f"Exit: code {crash.get('code')}, signal {crash.get('signal') or 'none'}")
    lag = report.get('lag')
    if lag:
        lines.append(f"Stutters: {lag['count']}, worst frame {lag['worstMs']} ms, usual frame {lag['usualMs']} ms")
        for item in lag['causes']:
            lines.append(f"  {item['count']}x {cause_sentence(item)}")
    lines.append('System: ' + ' | '.join(f'{name} {value}' for name, value in facts.items() if value))
    if report.get('proton'):
        lines.append('Proton: ' + report['proton'])
    if samples:
        last = samples[-1]
        parts = [f"processor {last['cpu']}%", f"memory free {last['mem'][0]} of {last['mem'][1]} MiB"]
        card = last.get('gpu', {})
        if card.get('vram'):
            parts.append(f"video memory {card['vram'][0]} of {card['vram'][1]} MiB")
        if card.get('temp'):
            parts.append(f"GPU {card['temp']} C")
        lines.append('Just before it closed: ' + ', '.join(parts))
    for error in report.get('errors') or []:
        lines.append(f"Repeated {error['count']}x: {error['line']}")
    if crash and crash.get('kernel'):
        lines += ['', 'Kernel:'] + crash['kernel']
    if crash and crash.get('tail'):
        lines += ['', 'Last lines of the game log:'] + crash['tail']
    return '\n'.join(lines) + '\n'


def timeline_lines(report):
    """The report as marks for the replay timeline: one JSON object per stutter, error and crash."""
    marks = []
    for episode in (report.get('lag') or {}).get('episodes', []):
        marks.append({'t': int(episode['t'] * 1000), 'kind': 'stutter', 'label': 'Stutter', 'source': 'diagnostics',
                      'detail': {'seconds': episode['seconds'], 'worstMs': episode['worstMs'], 'cause': episode['cause'],
                                 'text': episode['text']}})
    for error in report.get('errors') or []:
        marks.append({'t': int(error['t'] * 1000), 'kind': 'error', 'label': 'Game error', 'source': 'diagnostics',
                      'detail': {'text': error['line'], 'count': error['count']}})
    if report.get('crash'):
        marks.append({'t': int(report['ended'] * 1000), 'kind': 'crash', 'label': 'Crash', 'source': 'diagnostics',
                      'detail': {'cause': report['crash']['cause'], 'text': cause_sentence(report['crash'])}})
    return sorted(marks, key=lambda mark: mark['t'])


def last_run(since, ended, key, root):
    runs = [run for run in runs_between(since - LAUNCH_LEAD, ended, root) if not key or not run.get('key') or run['key'] == key]
    return runs[-1] if runs else {}


def build_report(since, key='', title='', ended=None, root=ROOT, frames=FRAMES, timeline=TIMELINE, kernel=kernel_lines,
                 wait=6.0, sleep=time.sleep):
    root = Path(root)
    samples, events = load_samples(since, root)
    ended = ended or (samples[-1]['t'] if samples else time.time())
    played = max(0, int(ended - since))
    run = last_run(since, ended, key, root)
    # The window closes a moment before the game's last process ends; its exit status is worth the wait.
    waited = 0.0
    while run and 'ended' not in run and waited < wait:
        sleep(0.5)
        waited += 0.5
        run = last_run(since, ended, key, root)
    log_path = Path(str(run.get('log') or '')) if run.get('log') else None
    log_lines = read(log_path).splitlines()[-400:] if log_path else []
    report = {'ok': True, 'since': int(since), 'ended': int(ended), 'played': played, 'key': key, 'title': title,
              'proton': str(run.get('proton') or ''), 'crash': None, 'lag': None, 'errors': repeated_errors(samples)}

    kernel_found = kernel(since, ended)
    crash = find_crash(run, log_lines, kernel_found, played)
    if crash:
        crash['tail'] = [clean_line(line) for line in log_lines[-TAIL_LINES:] if line.strip()]
        crash['kernel'] = kernel_found
        crash['log'] = str(log_path) if log_path else ''
        report['crash'] = crash

    series, frames_system = load_frames(since, ended, frames)
    found = stutters(series)
    if found:
        usual, tally, episodes = usual_load(samples), {}, []
        for item in found:
            why = causes_at(item['t'], item['t'] + item['seconds'], samples, events, usual)
            main = why[0] if why else {'cause': 'unknown'}
            entry = tally.setdefault((main['cause'], main.get('name', '') if main['cause'] in ('process', 'disk') else ''),
                                     dict(main, count=0))
            entry['count'] += 1
            episodes.append({'t': item['t'], 'seconds': item['seconds'], 'worstMs': item['worst'], 'cause': main['cause'],
                             'name': str(main.get('name') or ''), 'text': '; '.join(cause_sentence(cause) for cause in why[:3])
                             or CAUSE_TEXT['unknown']})
        report['lag'] = {'count': len(found), 'worstMs': max(item['worst'] for item in found),
                         'usualMs': round(median([row[1] for row in series]), 1),
                         'seconds': round(sum(max(item['seconds'], item['worst'] / 1000) for item in found), 1),
                         'causes': sorted(tally.values(), key=lambda item: -item['count'])[:4],
                         'episodes': episodes[:60], 'measured': bool(samples)}

    if report['crash'] or report['lag'] or report['errors']:
        try:
            (root / 'reports').mkdir(parents=True, exist_ok=True)
            path = root / 'reports' / f'{int(since)}.txt'
            path.write_text(report_text(report, system_facts(frames_system), samples))
            report['reportPath'] = str(path)
        except OSError:
            pass
        marks = timeline_lines(report)
        if marks:
            try:
                Path(timeline).mkdir(parents=True, exist_ok=True)
                (Path(timeline) / f'diagnostics-{int(since)}.jsonl').write_text(
                    ''.join(json.dumps(mark, separators=(',', ':')) + '\n' for mark in marks))
            except OSError:
                pass
    return report


def main(argv):
    parser = argparse.ArgumentParser(prog='pentad_game_diag.py', description=__doc__.split('\n')[0])
    commands = parser.add_subparsers(dest='command', required=True)
    watching = commands.add_parser('watch')
    watching.add_argument('--pid', type=int, required=True)
    watching.add_argument('--since', type=float, required=True)
    watching.add_argument('--interval', type=float, default=2.0)
    watching.add_argument('--key', default='')
    reporting = commands.add_parser('report')
    reporting.add_argument('--since', type=float, required=True)
    reporting.add_argument('--ended', type=float, default=0)
    reporting.add_argument('--key', default='')
    reporting.add_argument('--title', default='')
    try:
        options = parser.parse_args(argv)
    except SystemExit as error:
        return int(error.code or 0)
    if options.command == 'watch':
        if options.pid <= 1:
            return 2
        return watch(options.pid, options.since, max(0.5, min(30.0, options.interval)), key=options.key)
    try:
        print(json.dumps(build_report(options.since, options.key, clean_line(options.title)[:160], options.ended or None)))
    except Exception as error:  # the summary after a game must not fail because of this
        print(json.dumps({'ok': False, 'error': str(error)[:200]}))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
