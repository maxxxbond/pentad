#!/usr/bin/env python3
"""Sound filters and the equalizer: everything around PipeWire that the shell cannot do itself.

  probe       {"operation": "probe", "first": true}
  headphones  {"operation": "headphones", "query": "hd 600", "limit": 20}
  plugins     {"operation": "plugins"}
  run         {"operation": "run", "name": "mic", "config": {...}}
  listen      {"operation": "listen"}
  sample      {"operation": "sample", "quiet": 3, "speech": 8}
  play        {"operation": "play", "filters": true}
  forget      {"operation": "forget"}
  path        {"operation": "path"}
  follow      {"operation": "follow", "on": true, "before": [48000]}

One JSON request line on stdin. Every operation but `run`, `listen` and `play` prints one JSON
reply line.

`probe` reports whether PipeWire can run filters here and which LADSPA plugins the built-in modules
use are installed; the `first` one also removes a sample an earlier shell left.
`headphones` searches the bundled AutoEq presets. `plugins` lists the installed
LADSPA effects a chain can hold, with their controls; each library is opened in a child process, so
a broken one cannot take the reply down.

`run` writes the filter chain's PipeWire config to the runtime directory and becomes the `pipewire`
process that runs it, so the shell owns one process per chain and stopping it removes the filter.
The kernel stops it too when the shell dies, and sound then goes straight to the device again.
Nothing under ~/.config/pipewire is read or written. `listen` becomes `pw-loopback` in the same way: it
plays the default microphone, filters included, on the default output.

`sample` records the microphone, first the quiet room and then speech, and measures both. The recording
stays in the runtime directory, which is memory, until `forget` removes it. `play` becomes `pw-play` with
it: as it was recorded, or into the sample chain the shell runs for the comparison.

`path` reads what plays now, in which format, and what reaches the device. `follow` lets PipeWire run
at the sample rate of what plays, through its settings metadata, or puts the rates in `before` back.
"""

from __future__ import annotations

import array
import cmath
import ctypes
import json
import math
import os
import re
import shutil
import signal
import subprocess
import sys
import time
import wave

NAME = re.compile(r'^[a-z0-9][a-z0-9-]{0,63}$')
# The LADSPA libraries the built-in modules use.
LIBRARIES = {'rnnoise': 'librnnoise_ladspa', 'sc4': 'sc4_1882', 'sc4m': 'sc4m_1916', 'gate': 'gate_1410',
             'deepfilter': 'libdeep_filter_ladspa', 'lsp': 'lsp-plugins-ladspa'}
PRESETS = ('assets', 'sound', 'headphones.tsv')
MAX_CONFIG = 256 * 1024
MAX_CONTROLS = 24
SCAN_TIMEOUT = 5

# The sample rates music comes in.
RATES = (44100, 48000, 88200, 96000, 176400, 192000)

SAMPLE_RATE_HZ = 48000
SAMPLE_FILE = 'sample.wav'
SAMPLE_NODE = 'pentad.fx.sample'
# How much of the quiet room stays before the voice when the sample is played, in seconds.
LEAD_IN = 0.7
# Samples per measured frame (21 ms).
FRAME = 1024

# ladspa.h
PORT_INPUT, PORT_OUTPUT, PORT_CONTROL, PORT_AUDIO = 1, 2, 4, 8
BOUNDED_BELOW, BOUNDED_ABOVE, TOGGLED, SAMPLE_RATE, LOGARITHMIC, INTEGER = 1, 2, 4, 8, 16, 32
DEFAULT_MASK = 0x3C0
DEFAULTS = {0x40: 'min', 0x80: 'low', 0xC0: 'middle', 0x100: 'high', 0x140: 'max',
            0x200: 0.0, 0x240: 1.0, 0x280: 100.0, 0x2C0: 440.0}
NOMINAL_RATE = 48000


class RangeHint(ctypes.Structure):
    _fields_ = [('descriptor', ctypes.c_int), ('lower', ctypes.c_float), ('upper', ctypes.c_float)]


class Descriptor(ctypes.Structure):
    _fields_ = [('unique_id', ctypes.c_ulong), ('label', ctypes.c_char_p), ('properties', ctypes.c_int),
                ('name', ctypes.c_char_p), ('maker', ctypes.c_char_p), ('copyright', ctypes.c_char_p),
                ('port_count', ctypes.c_ulong), ('ports', ctypes.POINTER(ctypes.c_int)),
                ('port_names', ctypes.POINTER(ctypes.c_char_p)), ('hints', ctypes.POINTER(RangeHint))]


def ladspa_dirs(environ=os.environ):
    """Where LADSPA plugins live: $LADSPA_PATH when set, or the usual places."""
    listed = [item for item in environ.get('LADSPA_PATH', '').split(':') if item]
    home = environ.get('HOME', '')
    usual = ['/usr/lib/ladspa', '/usr/lib64/ladspa', '/usr/local/lib/ladspa'] + ([home + '/.ladspa'] if home else [])
    found = []
    for path in listed or usual:
        if os.path.isabs(path) and os.path.isdir(path) and path not in found:
            found.append(path)
    return found


def find_library(name, dirs):
    return any(os.path.isfile(os.path.join(path, name + '.so')) for path in dirs)


def pipewire_version():
    """PipeWire's version as [major, minor], or None without the program."""
    program = shutil.which('pipewire')
    if not program:
        return None
    try:
        reply = subprocess.run([program, '--version'], capture_output=True, text=True, timeout=5, check=False)
    except (OSError, subprocess.SubprocessError):
        return None
    match = re.search(r'(?:Linked with|Compiled with) libpipewire (\d+)\.(\d+)', reply.stdout + reply.stderr)
    return [int(match.group(1)), int(match.group(2))] if match else [0, 0]


def probe():
    dirs = ladspa_dirs()
    version = pipewire_version()
    return {'ok': True, 'pipewire': version is not None, 'version': version or [0, 0],
            'live': shutil.which('pw-cli') is not None, 'listen': shutil.which('pw-loopback') is not None,
            'sample': shutil.which('pw-record') is not None and shutil.which('pw-play') is not None,
            'pacman': shutil.which('pacman') is not None,
            'libraries': {key: find_library(name, dirs) for key, name in LIBRARIES.items()}}


def presets_path():
    here = os.path.dirname(os.path.realpath(__file__))
    # Next to the helpers in a build, under quickshell/ in a checkout.
    for root in (os.path.dirname(here), os.path.join(os.path.dirname(here), 'quickshell')):
        path = os.path.join(root, *PRESETS)
        if os.path.isfile(path):
            return path
    return ''


def fold(text):
    return ' '.join(re.sub(r'[^a-z0-9]+', ' ', text.lower()).split())


def parse_preset(line):
    """One line of headphones.tsv: name, kind, source, preamp, "type freq gain q;…"."""
    parts = line.rstrip('\n').split('\t')
    if len(parts) != 5:
        return None
    try:
        bands = []
        for item in parts[4].split(';'):
            kind, freq, gain, quality = item.split(' ')
            bands.append({'type': kind, 'freq': float(freq), 'gain': float(gain), 'q': float(quality)})
        return {'name': parts[0], 'kind': parts[1], 'source': parts[2], 'preamp': float(parts[3]), 'bands': bands}
    except ValueError:
        return None


def headphones(query, limit):
    path = presets_path()
    if not path:
        return {'ok': False, 'reason': 'missing'}
    words = fold(query).split()
    limit = max(1, min(50, limit))
    if not words:
        return {'ok': True, 'presets': []}
    joined = ''.join(words)
    ranked = []
    with open(path, encoding='utf-8') as source:
        for order, line in enumerate(source):
            if line.startswith('#'):
                continue
            name = fold(line.split('\t', 1)[0])
            tight = name.replace(' ', '')
            # "wh1000xm4" finds "WH-1000XM4", and "sony xm4" finds it by parts.
            if joined not in tight and not all(word in tight for word in words):
                continue
            rank = 0 if tight == joined else 1 if f' {name} '.find(f' {" ".join(words)} ') >= 0 else 2 if joined in tight else 3
            ranked.append((rank, len(name), order, line))
    ranked.sort()
    found = [parse_preset(item[3]) for item in ranked[:limit]]
    return {'ok': True, 'presets': [item for item in found if item]}


def hint_value(hint, lower, upper):
    default = DEFAULTS.get(hint.descriptor & DEFAULT_MASK)
    if isinstance(default, float):
        value = default
    elif default is None:
        value = lower if lower > 0 or upper < 0 else 0.0
    else:
        share = {'min': 0.0, 'low': 0.25, 'middle': 0.5, 'high': 0.75, 'max': 1.0}[default]
        if hint.descriptor & LOGARITHMIC and lower > 0 and upper > 0:
            value = math.exp(math.log(lower) * (1 - share) + math.log(upper) * share)
        else:
            value = lower * (1 - share) + upper * share
    return max(lower, min(upper, value))


def text(value):
    return value.decode('utf-8', 'replace').strip() if value else ''


def describe(item, library):
    """One LADSPA effect as a filter module, or None when a chain cannot hold it."""
    sides = {'in': [], 'out': []}
    controls = []
    for index in range(item.port_count):
        kind, name, hint = item.ports[index], text(item.port_names[index]), item.hints[index]
        if kind & PORT_AUDIO:
            sides['in' if kind & PORT_INPUT else 'out'].append(name)
        # A name used twice cannot be addressed: only the first one is a control.
        elif kind & PORT_INPUT and not any(control['name'] == name for control in controls):
            scale = NOMINAL_RATE if hint.descriptor & SAMPLE_RATE else 1
            lower = hint.lower * scale if hint.descriptor & BOUNDED_BELOW else None
            upper = hint.upper * scale if hint.descriptor & BOUNDED_ABOVE else None
            if hint.descriptor & TOGGLED:
                lower, upper = 0.0, 1.0
            if lower is None:
                lower = min(0.0, (upper or 1.0) - 1.0)
            if upper is None:
                upper = max(1.0, lower + 1.0)
            if not (math.isfinite(lower) and math.isfinite(upper)) or upper <= lower:
                return None
            controls.append({'name': name, 'min': lower, 'max': upper, 'default': hint_value(hint, lower, upper),
                             'toggle': bool(hint.descriptor & TOGGLED), 'integer': bool(hint.descriptor & INTEGER)})
    # A chain passes one or two channels through: a mono effect runs once per channel.
    if len(sides['in']) != len(sides['out']) or len(sides['in']) not in (1, 2) or len(controls) > MAX_CONTROLS:
        return None
    return {'library': library, 'label': text(item.label), 'name': text(item.name) or text(item.label),
            'maker': text(item.maker), 'inputs': sides['in'], 'outputs': sides['out'], 'controls': controls}


def scan_library(path):
    entry = ctypes.CDLL(path).ladspa_descriptor
    entry.argtypes = [ctypes.c_ulong]
    entry.restype = ctypes.POINTER(Descriptor)
    library = os.path.basename(path)[:-3]
    found = []
    for index in range(256):
        item = entry(index)
        if not item:
            break
        effect = describe(item.contents, library)
        if effect:
            found.append(effect)
    return found


def scan(paths):
    """The child of `plugins`: one JSON line per library, so a crash loses only what follows it."""
    for path in paths:
        try:
            effects = scan_library(path)
        except (OSError, AttributeError, ValueError):
            effects = []
        print(json.dumps({'path': path, 'effects': effects}), flush=True)


def plugins():
    pending, names = [], set()
    for folder in ladspa_dirs():
        for name in sorted(os.listdir(folder)):
            if name.endswith('.so') and name not in names:
                names.add(name)
                pending.append(os.path.join(folder, name))
    effects = []
    while pending:
        try:
            reply = subprocess.run([sys.executable, '-I', os.path.realpath(__file__), '--scan', *pending],
                                   stdin=subprocess.DEVNULL, capture_output=True, text=True,
                                   timeout=SCAN_TIMEOUT, check=False)
            output = reply.stdout
        except subprocess.TimeoutExpired as error:
            output = (error.stdout or b'').decode('utf-8', 'replace')
        except OSError:
            break
        done = 0
        for line in output.splitlines():
            try:
                effects.extend(json.loads(line)['effects'])
            except (ValueError, KeyError):
                break
            done += 1
        # What stopped the child is the library after the last line; go on behind it.
        pending = pending[done + 1:] if done < len(pending) else []
    effects.sort(key=lambda item: item['name'].lower())
    return {'ok': True, 'plugins': effects}


def runtime_dir():
    base = os.environ.get('XDG_RUNTIME_DIR', '')
    if not os.path.isabs(base) or not os.path.isdir(base):
        return ''
    path = os.path.join(base, 'pentad', 'sound')
    os.makedirs(path, mode=0o700, exist_ok=True)
    return path


def end_with_shell():
    """Has the kernel stop this process when the shell dies. False when the shell is already gone."""
    parent = os.getppid()
    ctypes.CDLL(None).prctl(1, signal.SIGTERM, 0, 0, 0)  # PR_SET_PDEATHSIG
    return os.getppid() == parent and parent != 1


def listen():
    program = shutil.which('pw-loopback')
    if not program:
        return {'ok': False, 'reason': 'missing-pipewire'}
    if not end_with_shell():
        return {'ok': False, 'reason': 'stopped'}
    os.execv(program, [program, '--latency', '20',
                       '--capture-props', '{"node.name":"pentad.fx.listen"}',
                       '--playback-props', '{"node.name":"pentad.fx.listen.out"}'])


def run(request):
    name, config = request.get('name'), request.get('config')
    if not isinstance(name, str) or not NAME.match(name) or not isinstance(config, dict):
        return {'ok': False, 'reason': 'invalid'}
    program = shutil.which('pipewire')
    if not program:
        return {'ok': False, 'reason': 'missing-pipewire'}
    folder = runtime_dir()
    # SPA-JSON, PipeWire's config format, accepts JSON. Its reader overwrites the character after an
    # object or array, so the text is indented: a bracket must never touch the next one.
    body = '\n'.join(f'{key} = {json.dumps(value, indent=1)}' for key, value in config.items()) + '\n'
    if not folder or len(body) > MAX_CONFIG or any(not re.match(r'^[a-z.-]+$', key) for key in config):
        return {'ok': False, 'reason': 'invalid'}
    path = os.path.join(folder, name + '.conf')
    with open(path + '.new', 'w', encoding='utf-8') as target:
        target.write(body)
    os.replace(path + '.new', path)
    if not end_with_shell():
        return {'ok': False, 'reason': 'stopped'}
    environ = dict(os.environ)
    dirs = ladspa_dirs(environ)
    if dirs:
        environ['LADSPA_PATH'] = ':'.join(dirs)
    os.execve(program, [program, '-c', path], environ)


def read_wav(path):
    """The samples of a 16-bit mono WAV file from -1 to 1, also when its writer never finished the header."""
    with open(path, 'rb') as source:
        data = source.read()
    at = data.find(b'data')
    if data[:4] != b'RIFF' or at < 0:
        return []
    body = data[at + 8:]
    samples = array.array('h')
    samples.frombytes(body[:len(body) // 2 * 2])
    if sys.byteorder == 'big':
        samples.byteswap()
    return [value / 32768 for value in samples]


def write_wav(path, samples):
    body = array.array('h', (int(max(-1, min(1, value)) * 32767) for value in samples))
    if sys.byteorder == 'big':
        body.byteswap()
    with wave.open(path, 'wb') as target:
        target.setnchannels(1)
        target.setsampwidth(2)
        target.setframerate(SAMPLE_RATE_HZ)
        target.writeframes(body.tobytes())


def spectrum(frame):
    """The power per frequency bin of one frame whose length is a power of two."""
    count = len(frame)
    values = [0j] * count
    bits = count.bit_length() - 1
    for index, value in enumerate(frame):
        values[int(format(index, f'0{bits}b')[::-1], 2)] = complex(value)
    size = 2
    while size <= count:
        half = size // 2
        turns = [cmath.exp(-2j * math.pi * step / size) for step in range(half)]
        for start in range(0, count, size):
            for step in range(half):
                odd = values[start + step + half] * turns[step]
                even = values[start + step]
                values[start + step] = even + odd
                values[start + step + half] = even - odd
        size *= 2
    return [abs(value) ** 2 for value in values[:count // 2]]


def loudness(power):
    return round(10 * math.log10(max(power, 1e-10)), 1)


def share(values, part):
    return sorted(values)[min(len(values) - 1, int(len(values) * part))] if values else 0.0


def measure(samples, quiet):
    """What the microphone picks up, in dB of full scale: `noise` in the quiet part, `speech` while the
    person talks, `soft` for their quietest words, `peak`, and how strong the `bright` (3 to 8 kHz) and
    `sharp` (5 to 11 kHz, at its strongest) parts of the voice are against the whole voice."""
    split = int(quiet * SAMPLE_RATE_HZ)
    # The first moments hold the click of the button and the device waking up.
    room, voice = samples[SAMPLE_RATE_HZ // 2:split], samples[split:]

    def frames(part):
        return [part[at:at + FRAME] for at in range(0, len(part) - FRAME + 1, FRAME)]

    def power(frame):
        middle = sum(frame) / FRAME
        return sum((value - middle) ** 2 for value in frame) / FRAME

    still = [power(frame) for frame in frames(room)]
    spoken = [(power(frame), frame) for frame in frames(voice)]
    if len(still) < 10 or len(spoken) < 50:
        return {'ok': False, 'reason': 'short'}
    # A cough or a bump in the quiet part does not count as the room's noise.
    noise = share(still, 0.7)
    top = share([item[0] for item in spoken], 0.95)
    # Words are louder than the room and not far below the loudest ones.
    words = [item for item in spoken if item[0] > max(noise * 4, top / 1000)]
    if len(words) < 25:
        return {'ok': False, 'reason': 'silent'}
    window = [0.5 - 0.5 * math.cos(2 * math.pi * index / FRAME) for index in range(FRAME)]
    step = SAMPLE_RATE_HZ / FRAME
    total = bright = 0.0
    sharp = []
    for _, frame in words[::max(1, len(words) // 150)]:
        bins = spectrum([value * factor for value, factor in zip(frame, window)])
        whole = sum(bins[int(100 / step):])
        total += whole
        bright += sum(bins[int(3000 / step):int(8000 / step)])
        sharp.append(sum(bins[int(5000 / step):int(11000 / step)]))
    average = total / len(sharp)
    if average <= 0:
        return {'ok': False, 'reason': 'silent'}
    levels = [item[0] for item in words]
    return {'ok': True, 'noise': loudness(noise), 'speech': loudness(sum(levels) / len(levels)), 'soft': loudness(share(levels, 0.1)),
            'peak': round(20 * math.log10(max(1e-5, max(map(abs, voice)))), 1),
            'bright': loudness(bright / total), 'sharp': loudness(share(sharp, 0.95) / average)}


def sample(quiet, speech):
    program, folder = shutil.which('pw-record'), runtime_dir()
    if not program or not folder:
        return {'ok': False, 'reason': 'missing-pipewire'}
    if not end_with_shell():
        return {'ok': False, 'reason': 'stopped'}
    path = os.path.join(folder, SAMPLE_FILE)
    forget()
    recorder = subprocess.Popen([program, '--rate', str(SAMPLE_RATE_HZ), '--channels', '1', '--format', 's16',
                                 '-P', '{"node.name":"pentad.fx.recorder"}', path],
                                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def stop(*_):
        recorder.kill()
        forget()
        os._exit(1)

    # Stopped by the shell: the recording ends too and nothing of it stays.
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    deadline = time.monotonic() + quiet + speech
    while time.monotonic() < deadline and recorder.poll() is None:
        time.sleep(0.05)
    if recorder.poll() is not None:
        forget()
        return {'ok': False, 'reason': 'io'}
    recorder.send_signal(signal.SIGINT)
    try:
        recorder.wait(3)
    except subprocess.TimeoutExpired:
        recorder.kill()
        recorder.wait()
    samples = read_wav(path)
    reply = measure(samples, quiet)
    if reply['ok']:
        write_wav(path, samples[int(max(0, quiet - LEAD_IN) * SAMPLE_RATE_HZ):])
    else:
        forget()
    return reply


def play(filters):
    program, folder = shutil.which('pw-play'), runtime_dir()
    path = os.path.join(folder, SAMPLE_FILE) if folder else ''
    if not program or not path or not os.path.isfile(path):
        return {'ok': False, 'reason': 'missing'}
    if not end_with_shell():
        return {'ok': False, 'reason': 'stopped'}
    os.execv(program, [program, '-P', '{"node.name":"pentad.fx.player"}'] + (['--target', SAMPLE_NODE] if filters else []) + [path])


def forget():
    folder = runtime_dir()
    if folder:
        try:
            os.unlink(os.path.join(folder, SAMPLE_FILE))
        except FileNotFoundError:
            pass
    return {'ok': True}


def dump():
    """PipeWire's objects from one pw-dump, or None when it does not answer."""
    program = shutil.which('pw-dump')
    if not program:
        return None
    try:
        reply = subprocess.run([program], capture_output=True, text=True, timeout=5, check=False)
        found = json.loads(reply.stdout)
    except (OSError, ValueError, subprocess.SubprocessError):
        return None
    return [item for item in found if isinstance(item, dict)] if isinstance(found, list) else None


def node_format(info):
    """[rate, bits, channels] a node runs at; bits is 0 for float and unknown samples."""
    found = ((info.get('params') or {}).get('Format') or [None])[0]
    if not isinstance(found, dict) or not isinstance(found.get('rate'), int):
        return [0, 0, 0]
    bits = re.match(r'[SU](\d+)', str(found.get('format', '')))
    return [found['rate'], int(bits.group(1)) if bits else 0, int(found.get('channels') or 0)]


def turned_down(info):
    """Whether PipeWire itself scales the samples of a node, unlike a volume the device applies."""
    found = ((info.get('params') or {}).get('Props') or [None])[0]
    volumes = found.get('softVolumes') if isinstance(found, dict) else None
    return any(abs(value - 1) > 0.0001 for value in volumes or [] if isinstance(value, (int, float)))


def sound_path():
    """Every sound playing now with the format it starts in, and the device it ends at."""
    objects = dump()
    if objects is None:
        return {'ok': False, 'reason': 'unavailable'}
    nodes, links = {}, {}
    for item in objects:
        info = item.get('info') or {}
        if str(item.get('type', '')).endswith(':Node'):
            nodes[item.get('id')] = info
        elif str(item.get('type', '')).endswith(':Link'):
            links.setdefault(info.get('output-node-id'), []).append(info.get('input-node-id'))
    names = {(info.get('props') or {}).get('node.name'): key for key, info in nodes.items()}

    def is_output(key):
        kind = str(((nodes.get(key) or {}).get('props') or {}).get('media.class', ''))
        return kind.startswith(('Audio/Sink', 'Audio/Duplex'))

    paths = []
    for key, info in nodes.items():
        props = info.get('props') or {}
        name = str(props.get('node.name', ''))
        if props.get('media.class') != 'Stream/Output/Audio' or info.get('state') != 'running' or name.startswith('pentad.fx.'):
            continue
        targets = links.get(key, [])
        # A filter chain takes the sound in at one node and hands it on at its ".stream".
        fx = next((((nodes.get(target) or {}).get('props') or {}).get('node.name', '') for target in targets
                   if str(((nodes.get(target) or {}).get('props') or {}).get('node.name', '')).startswith('pentad.fx.')), '')
        if fx:
            targets = links.get(names.get(fx + '.stream'), [])
        target = next((item for item in targets if is_output(item)), None)
        if target is None:
            continue
        sink, device = nodes[target], nodes[target].get('props') or {}
        paths.append({
            'app': str(props.get('application.name') or name)[:200], 'binary': str(props.get('application.process.binary', ''))[:200],
            'role': str(props.get('media.role', ''))[:40], 'format': node_format(info), 'filtered': bool(fx),
            'volume': turned_down(info) or turned_down(sink),
            'device': {'name': str(device.get('node.name', ''))[:300], 'format': node_format(sink),
                       'label': str(device.get('node.description') or device.get('node.nick') or device.get('node.name', ''))[:200],
                       'codec': str(device.get('api.bluez5.codec', ''))[:40], 'bluetooth': device.get('device.api') == 'bluez5',
                       'virtual': device.get('node.virtual') in (True, 'true')}})
    return {'ok': True, 'paths': paths[:32]}


def setting(objects, key):
    for item in objects:
        if (item.get('props') or {}).get('metadata.name') == 'settings':
            for entry in item.get('metadata') or []:
                if entry.get('key') == key:
                    return entry.get('value')
    return None


def follow(on, before):
    """Let PipeWire run at the rate of what plays, or go back to `before`. Lasts until PipeWire restarts."""
    objects, program = dump(), shutil.which('pw-metadata')
    if objects is None or not program:
        return {'ok': False, 'reason': 'unavailable'}
    allowed = [int(rate) for rate in re.findall(r'\d+', str(setting(objects, 'clock.allowed-rates') or ''))]
    rate = setting(objects, 'clock.rate')
    own = [int(rate)] if isinstance(rate, int) or str(rate).isdigit() else [48000]
    before = [value for value in before if isinstance(value, int) and 8000 <= value <= 768000][:32]
    if on:
        # A remembered list stays: after a restart of the shell the list in force is Pentad's.
        wanted, saved = sorted(set(allowed) | set(RATES)), before or allowed or own
    else:
        wanted, saved = before or own, []
    if wanted != allowed:
        done = subprocess.run([program, '-n', 'settings', '0', 'clock.allowed-rates', '[ ' + ' '.join(map(str, wanted)) + ' ]'],
                              capture_output=True, timeout=5, check=False)
        if done.returncode != 0:
            return {'ok': False, 'reason': 'io'}
    return {'ok': True, 'before': saved, 'rates': wanted}


def main():
    if len(sys.argv) > 1 and sys.argv[1] == '--scan':
        scan(sys.argv[2:])
        return
    try:
        request = json.loads(sys.stdin.readline())
        operation = request['operation']
        if operation == 'probe':
            if request.get('first') is True:
                forget()
            reply = probe()
        elif operation == 'headphones':
            reply = headphones(str(request.get('query', ''))[:200], int(request.get('limit', 20)))
        elif operation == 'plugins':
            reply = plugins()
        elif operation == 'run':
            reply = run(request)
        elif operation == 'listen':
            reply = listen()
        elif operation == 'sample':
            reply = sample(max(1.0, min(10.0, float(request['quiet']))), max(2.0, min(30.0, float(request['speech']))))
        elif operation == 'play':
            reply = play(request.get('filters') is True)
        elif operation == 'forget':
            reply = forget()
        elif operation == 'path':
            reply = sound_path()
        elif operation == 'follow':
            before = request.get('before')
            reply = follow(request['on'] is True, before if isinstance(before, list) else [])
        else:
            reply = {'ok': False, 'reason': 'unsupported'}
    except (ValueError, KeyError, TypeError):
        reply = {'ok': False, 'reason': 'invalid'}
    except (OSError, subprocess.SubprocessError):
        reply = {'ok': False, 'reason': 'io'}
    print(json.dumps(reply), flush=True)
    if not reply.get('ok'):
        sys.exit(1)


if __name__ == '__main__':
    main()
