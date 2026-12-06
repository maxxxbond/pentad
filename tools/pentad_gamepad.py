#!/usr/bin/env python3
"""Report gamepad buttons to the shell as JSON lines, without taking them from anyone.

The shell (services/Gamepad.qml) starts this helper while "Control the shell with a gamepad" is on.
It reads the evdev nodes of gamepads (/dev/input/event*) with plain reads: no grab, so games, Steam
and every other reader still get every event. Only the buttons the shell uses are reported:

  {"event": "devices", "count": 1, "names": ["Xbox Wireless Controller"], "denied": 0,
   "pads": [{"id": "event23", "name": "Xbox Wireless Controller", "family": "xbox", "bus": "usb", "battery": null,
             "charging": false, "rumble": true}]}
  {"event": "press", "button": "a", "locked": false, "family": "xbox", "pad": "event23"}
  {"event": "press", "button": "guide", "locked": false, "steam": true, "family": "playstation", "pad": "event30"}
  {"event": "release", "button": "a"}

Buttons: a, b, lb, rb, view, menu, guide, up, down, left, right. The d-pad arrives as buttons or as
the hat axes, the left stick as a direction past three fifths of its travel (released below a third).
"locked" is true while the screen is locked (Pentad's lock state file, or a known locker running),
so nothing behind a lock screen reacts. "steam" says whether Steam runs, which owns the guide button.

Devices are found again every two seconds, so a pad switched on later is picked up. Nodes created by
programs (/sys/devices/virtual, such as Steam's virtual pads) are skipped: they copy a real pad. Pads
behind uhid (/sys/devices/virtual/misc/uhid) are real: BlueZ connects Bluetooth pads that way.
Each pad says its family (xbox, playstation, nintendo or other, from its USB vendor), how it is
connected (usb or bluetooth), its battery when the kernel reports one, and whether it can rumble.
A line on stdin asks for a short rumble on every pad that can ({"rumble": "tick"} or "confirm"), or
sets the light bar of every DualSense ({"lightbar": "#4f8cff"}, or null to leave it alone). The light
bar is written as a HID output report on the pad's hidraw node, which the seat may write (uaccess).

Python's standard library only; the nodes of a gamepad are readable by the person at the seat on a
systemd system (the uaccess tag). A pad that cannot be opened counts in "denied".
"""
import errno
import fcntl
import zlib
import json
import os
import select
import struct
import sys
import time

EV_KEY = 0x01
EV_ABS = 0x03
EV_FF = 0x15
FF_RUMBLE = 0x50
BUS_USB = 0x03
BUS_BLUETOOTH = 0x05
FAMILIES = {0x045e: 'xbox', 0x054c: 'playstation', 0x057e: 'nintendo'}
# How strong (0..65535) and how long (ms) each rumble the shell asks for is.
# A DualSense's motors need about a tenth of a second and some strength to be felt at all.
# Each rumble is one or more pulses: (strong motor, weak motor, length ms, delay ms). The weak (high,
# light) motor carries them, so they feel like a tap rather than a buzz: a tick is one short tap, a
# confirm a soft tap and a firmer one after it. A pulse under about 60 ms is not felt on a DualSense.
RUMBLES = {
    'tick': ((0x1800, 0xa000, 70, 0),),
    'confirm': ((0x1800, 0x8000, 60, 0), (0x5000, 0xffff, 110, 120)),
}
FF_EFFECT = struct.Struct('HhHHHHH2xHH28x')
DUALSENSE = frozenset((0x0ce6, 0x0df2))
ABS_X = 0x00
ABS_Y = 0x01
ABS_HAT0X = 0x10
ABS_HAT0Y = 0x11
BTN_SOUTH = 0x130
BUTTONS = {
    0x130: 'a',       # BTN_SOUTH
    0x131: 'b',       # BTN_EAST
    0x133: 'x',       # BTN_X (BTN_NORTH), the X of an Xbox pad
    0x134: 'y',       # BTN_Y (BTN_WEST)
    0x136: 'lb',      # BTN_TL
    0x137: 'rb',      # BTN_TR
    0x13a: 'view',    # BTN_SELECT
    0x13b: 'menu',    # BTN_START
    0x13c: 'guide',   # BTN_MODE
    0x220: 'up',      # BTN_DPAD_UP
    0x221: 'down',    # BTN_DPAD_DOWN
    0x222: 'left',    # BTN_DPAD_LEFT
    0x223: 'right',   # BTN_DPAD_RIGHT
}
EVENT = struct.Struct('llHHi')
ABSINFO = struct.Struct('iiiiii')
LOCKERS = frozenset(('hyprlock', 'swaylock', 'gtklock', 'waylock'))
RESCAN_SECONDS = 2.0
PRESS_AT = 0.6
RELEASE_AT = 0.35


def eviocsff():
    """_IOW('E', 0x80, struct ff_effect)."""
    return (1 << 30) | (FF_EFFECT.size << 16) | (ord('E') << 8) | 0x80


def eviocgabs(axis):
    """_IOR('E', 0x40 + axis, struct input_absinfo)."""
    return (2 << 30) | (ABSINFO.size << 16) | (ord('E') << 8) | (0x40 + axis)


def has_key(bitmap, code):
    """Whether a sysfs capability bitmap ("1f0000 0 0 ...", most significant word first) holds code."""
    words = bitmap.split()
    if not words:
        return False
    bits = struct.calcsize('l') * 8
    index = code // bits
    if index >= len(words):
        return False
    try:
        word = int(words[len(words) - 1 - index], 16)
    except ValueError:
        return False
    return bool(word >> (code % bits) & 1)


def is_gamepad(sys_root, node):
    """A real (not virtual) input device with the south face button."""
    base = os.path.join(sys_root, 'class', 'input', node)
    try:
        device = os.path.realpath(os.path.join(base, 'device'))
        if '/devices/virtual/' in device + '/' and '/devices/virtual/misc/uhid/' not in device + '/':
            return False
        with open(os.path.join(base, 'device', 'capabilities', 'key'), encoding='ascii') as handle:
            return has_key(handle.read(), BTN_SOUTH)
    except OSError:
        return False


def device_name(sys_root, node):
    try:
        with open(os.path.join(sys_root, 'class', 'input', node, 'device', 'name'), encoding='utf-8', errors='replace') as handle:
            return handle.read().strip()[:80]
    except OSError:
        return ''


def read_text(path):
    try:
        with open(path, encoding='ascii', errors='replace') as handle:
            return handle.read().strip()
    except OSError:
        return ''


def pad_info(sys_root, node, name=''):
    """What the shell shows of a pad: family, connection, battery and whether it can rumble."""
    device = os.path.join(sys_root, 'class', 'input', node, 'device')
    try:
        vendor = int(read_text(os.path.join(device, 'id', 'vendor')) or '0', 16)
        product = int(read_text(os.path.join(device, 'id', 'product')) or '0', 16)
        bus = int(read_text(os.path.join(device, 'id', 'bustype')) or '0', 16)
    except ValueError:
        vendor, product, bus = 0, 0, 0
    info = {'id': node, 'name': name or device_name(sys_root, node), 'family': FAMILIES.get(vendor, 'other'),
            'bus': 'bluetooth' if bus == BUS_BLUETOOTH else 'usb' if bus == BUS_USB else 'other',
            'battery': None, 'charging': False, 'rumble': read_text(os.path.join(device, 'capabilities', 'ff')).strip('0 ') != ''}
    # The battery belongs to the HID device the input device hangs from (…/0005:054C:0CE6.000E/input/input53).
    hid = os.path.dirname(os.path.dirname(os.path.realpath(device)))
    try:
        hidraw = sorted(name for name in os.listdir(os.path.join(hid, 'hidraw')) if name.startswith('hidraw'))
    except OSError:
        hidraw = []
    info['lightbar'] = vendor == 0x054c and product in DUALSENSE and bool(hidraw)
    info['_hidraw'] = hidraw[0] if info['lightbar'] else ''
    supplies = os.path.join(hid, 'power_supply')
    try:
        names = sorted(os.listdir(supplies))
    except OSError:
        names = []
    for supply in names:
        capacity = read_text(os.path.join(supplies, supply, 'capacity'))
        if capacity.isdigit():
            info['battery'] = max(0, min(100, int(capacity)))
            info['charging'] = read_text(os.path.join(supplies, supply, 'status')) in ('Charging', 'Full')
            break
    return info


def parse_color(value):
    """(r, g, b) from "#rrggbb", or None."""
    text = str(value or '')
    if len(text) != 7 or text[0] != '#':
        return None
    try:
        number = int(text[1:], 16)
    except ValueError:
        return None
    return (number >> 16 & 255, number >> 8 & 255, number & 255)


def dualsense_lightbar(color, bluetooth, sequence=0):
    """The DualSense output report that sets only the light bar (hid-playstation's layout)."""
    common = bytearray(47)
    common[1] = 0x04                     # valid_flag1: light bar control
    common[44:47] = bytes(color)         # lightbar red, green, blue
    if not bluetooth:
        return bytes([0x02]) + bytes(common) + bytes(15)
    report = bytearray([0x31, (sequence & 15) << 4, 0x10]) + common + bytearray(24)
    crc = zlib.crc32(bytes([0xa2]) + bytes(report))
    return bytes(report) + struct.pack('<I', crc)


def axis_direction(value, low, high, previous, negative, positive):
    """The stick's direction on one axis with hysteresis: negative, positive or ''."""
    if high <= low:
        return ''
    middle = (low + high) / 2
    span = (high - low) / 2
    position = (value - middle) / span
    if previous == negative and position < -RELEASE_AT:
        return negative
    if previous == positive and position > RELEASE_AT:
        return positive
    if position <= -PRESS_AT:
        return negative
    if position >= PRESS_AT:
        return positive
    return ''


class Pad:
    """One open gamepad and which of its inputs hold each reported button down."""

    def __init__(self, fd, name, info=None):
        self.fd = fd
        self.name = name
        self.info = info or {'name': name}
        self.ff_fd = -1
        self.effects = {}
        self.held = {}
        self.ranges = {}
        self.stick = {ABS_X: '', ABS_Y: ''}
        for axis in (ABS_X, ABS_Y):
            try:
                info = ABSINFO.unpack(fcntl.ioctl(fd, eviocgabs(axis), bytes(ABSINFO.size)))
                self.ranges[axis] = (info[1], info[2])
            except (OSError, ValueError):
                pass

    def hold(self, source, button, down):
        """Every button a source pressed or let go: [(button, pressed)] when the button changes."""
        sources = self.held.setdefault(button, set())
        was = bool(sources)
        if down:
            sources.add(source)
        else:
            sources.discard(source)
        return [(button, bool(sources))] if was != bool(sources) else []

    def feed(self, kind, code, value):
        """The button changes one evdev event makes."""
        if kind == EV_KEY and code in BUTTONS and value in (0, 1):
            return self.hold(code, BUTTONS[code], value == 1)
        if kind != EV_ABS:
            return []
        if code in (ABS_HAT0X, ABS_HAT0Y):
            negative, positive = ('left', 'right') if code == ABS_HAT0X else ('up', 'down')
            return self.hold(code, negative, value < 0) + self.hold(code, positive, value > 0)
        if code in self.stick and code in self.ranges:
            negative, positive = ('left', 'right') if code == ABS_X else ('up', 'down')
            low, high = self.ranges[code]
            direction = axis_direction(value, low, high, self.stick[code], negative, positive)
            self.stick[code] = direction
            source = ('stick', code)
            return self.hold(source, negative, direction == negative) + self.hold(source, positive, direction == positive)
        return []


def process_names(proc_root):
    names = set()
    try:
        entries = os.listdir(proc_root)
    except OSError:
        return names
    for entry in entries:
        if not entry.isdigit():
            continue
        try:
            with open(os.path.join(proc_root, entry, 'comm'), encoding='utf-8', errors='replace') as handle:
                names.add(handle.read().strip())
        except OSError:
            continue
    return names


def screen_locked(runtime_dir, names):
    if runtime_dir:
        try:
            with open(os.path.join(runtime_dir, 'pentad-lock.state'), encoding='ascii', errors='replace') as handle:
                if handle.read().strip() == 'locked':
                    return True
        except OSError:
            pass
    return bool(names & LOCKERS)


class Reader:
    def __init__(self, dev_root='/dev/input', sys_root='/sys', proc_root='/proc', runtime_dir=None, write=None, hidraw_root='/dev'):
        self.dev_root = dev_root
        self.sys_root = sys_root
        self.proc_root = proc_root
        self.runtime_dir = runtime_dir if runtime_dir is not None else os.environ.get('XDG_RUNTIME_DIR', '')
        self.write = write or emit
        self.hidraw_root = hidraw_root
        self.pads = {}
        self.denied = set()
        self.reported = None
        self.lightbar = None
        self.sequence = 0

    def scan(self):
        try:
            nodes = sorted(name for name in os.listdir(self.dev_root) if name.startswith('event'))
        except OSError:
            nodes = []
        denied = set()
        for node in nodes:
            if node in self.pads or not is_gamepad(self.sys_root, node):
                continue
            try:
                fd = os.open(os.path.join(self.dev_root, node), os.O_RDONLY | os.O_NONBLOCK | os.O_CLOEXEC)
            except OSError as error:
                if error.errno in (errno.EACCES, errno.EPERM):
                    denied.add(node)
                continue
            name = device_name(self.sys_root, node)
            self.pads[node] = Pad(fd, name, pad_info(self.sys_root, node, name))
            if self.lightbar:
                self.paint(self.pads[node])
        for node in [node for node in self.pads if node not in nodes]:
            self.drop(node)
        for node, pad in self.pads.items():
            pad.info = pad_info(self.sys_root, node, pad.name)
        self.denied = denied
        self.report()

    def report(self):
        names = [self.pads[node].name for node in sorted(self.pads)]
        pads = [{key: value for key, value in self.pads[node].info.items() if not key.startswith('_')} for node in sorted(self.pads)]
        state = json.dumps([names, len(self.denied), pads], sort_keys=True)
        if state != self.reported:
            self.reported = state
            self.write({'event': 'devices', 'count': len(names), 'names': names, 'denied': len(self.denied), 'pads': pads})

    def command(self, line):
        """One request from the shell: {"rumble": "tick", "pad": "event23"} (no pad: every pad) or
        {"lightbar": "#rrggbb" | null}."""
        try:
            request = json.loads(line)
        except ValueError:
            return
        if not isinstance(request, dict):
            return
        if request.get('rumble') in RUMBLES:
            target = request.get('pad')
            for node in sorted(self.pads):
                if not target or node == target:
                    self.rumble(node, request['rumble'])
        if 'lightbar' in request:
            self.lightbar = parse_color(request['lightbar'])
            if self.lightbar:
                for pad in self.pads.values():
                    self.paint(pad)

    def rumble(self, node, kind):
        pad = self.pads[node]
        if not pad.info.get('rumble'):
            return
        try:
            if pad.ff_fd < 0:
                pad.ff_fd = os.open(os.path.join(self.dev_root, node), os.O_RDWR | os.O_NONBLOCK | os.O_CLOEXEC)
            # Every pulse is its own uploaded effect, started at once; the kernel holds each back by its delay.
            for index, (strong, weak, length, delay) in enumerate(RUMBLES[kind]):
                key = (kind, index)
                effect = bytearray(FF_EFFECT.pack(FF_RUMBLE, pad.effects.get(key, -1), 0, 0, 0, length, delay, strong, weak))
                fcntl.ioctl(pad.ff_fd, eviocsff(), effect)
                pad.effects[key] = FF_EFFECT.unpack(bytes(effect))[1]
                os.write(pad.ff_fd, EVENT.pack(0, 0, EV_FF, pad.effects[key], 1))
        except OSError:
            pad.info['rumble'] = False

    def paint(self, pad):
        if not pad.info.get('lightbar') or not self.lightbar:
            return
        self.sequence = (self.sequence + 1) & 15
        report = dualsense_lightbar(self.lightbar, pad.info.get('bus') == 'bluetooth', self.sequence)
        try:
            fd = os.open(os.path.join(self.hidraw_root, pad.info['_hidraw']), os.O_WRONLY | os.O_NONBLOCK | os.O_CLOEXEC)
        except OSError:
            return
        try:
            os.write(fd, report)
        except OSError:
            pass
        finally:
            os.close(fd)

    def drop(self, node):
        pad = self.pads.pop(node, None)
        if not pad:
            return
        for button, sources in pad.held.items():
            if sources:
                self.write({'event': 'release', 'button': button})
        for fd in (pad.fd, pad.ff_fd):
            try:
                if fd >= 0:
                    os.close(fd)
            except OSError:
                pass

    def changes(self, node, data):
        pad = self.pads[node]
        size = EVENT.size
        for offset in range(0, len(data) - len(data) % size, size):
            _sec, _usec, kind, code, value = EVENT.unpack_from(data, offset)
            for button, down in pad.feed(kind, code, value):
                if not down:
                    self.write({'event': 'release', 'button': button})
                    continue
                names = process_names(self.proc_root)
                message = {'event': 'press', 'button': button, 'locked': screen_locked(self.runtime_dir, names),
                           'family': pad.info.get('family', 'other'), 'pad': node}
                if button == 'guide':
                    message['steam'] = 'steam' in names
                self.write(message)

    def read(self, node):
        try:
            data = os.read(self.pads[node].fd, EVENT.size * 64)
        except BlockingIOError:
            return
        except OSError:
            self.drop(node)
            self.report()
            return
        if not data:
            self.drop(node)
            self.report()
            return
        self.changes(node, data)

    def run(self, commands=None):
        self.scan()
        scanned = time.monotonic()
        pending = b''
        while True:
            fds = {pad.fd: node for node, pad in self.pads.items()}
            wait = max(0.0, scanned + RESCAN_SECONDS - time.monotonic())
            watched = list(fds) + ([commands] if commands is not None else [])
            try:
                ready, _, _ = select.select(watched, [], [], wait)
            except InterruptedError:
                continue
            for fd in ready:
                if fd == commands:
                    try:
                        data = os.read(commands, 4096)
                    except OSError:
                        data = b''
                    if not data:
                        commands = None
                        continue
                    pending += data
                    while b'\n' in pending:
                        line, pending = pending.split(b'\n', 1)
                        self.command(line.decode('utf-8', 'replace'))
                elif fds[fd] in self.pads:
                    self.read(fds[fd])
            if time.monotonic() - scanned >= RESCAN_SECONDS:
                self.scan()
                scanned = time.monotonic()


def emit(message):
    sys.stdout.write(json.dumps(message, separators=(',', ':')) + '\n')
    sys.stdout.flush()


def main():
    try:
        Reader().run(sys.stdin.fileno())
    except (BrokenPipeError, KeyboardInterrupt):
        return 0
    return 0


if __name__ == '__main__':
    sys.exit(main())
