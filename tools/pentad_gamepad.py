#!/usr/bin/env python3
"""Report gamepad buttons to the shell as JSON lines, without taking them from anyone.

The shell (services/Gamepad.qml) starts this helper while "Control the shell with a gamepad" is on.
It reads the evdev nodes of gamepads (/dev/input/event*) with plain reads: no grab, so games, Steam
and every other reader still get every event. Only the buttons the shell uses are reported:

  {"event": "devices", "count": 1, "names": ["Xbox Wireless Controller"], "denied": 0}
  {"event": "press", "button": "a", "locked": false}
  {"event": "press", "button": "guide", "locked": false, "steam": true}
  {"event": "release", "button": "a"}

Buttons: a, b, lb, rb, view, menu, guide, up, down, left, right. The d-pad arrives as buttons or as
the hat axes, the left stick as a direction past three fifths of its travel (released below a third).
"locked" is true while the screen is locked (Pentad's lock state file, or a known locker running),
so nothing behind a lock screen reacts. "steam" says whether Steam runs, which owns the guide button.

Devices are found again every two seconds, so a pad switched on later is picked up. Nodes created by
programs (/sys/devices/virtual, such as Steam's virtual pads) are skipped: they copy a real pad. Pads
behind uhid (/sys/devices/virtual/misc/uhid) are real: BlueZ connects Bluetooth pads that way.
Python's standard library only; the nodes of a gamepad are readable by the person at the seat on a
systemd system (the uaccess tag). A pad that cannot be opened counts in "denied".
"""
import errno
import fcntl
import json
import os
import select
import struct
import sys
import time

EV_KEY = 0x01
EV_ABS = 0x03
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

    def __init__(self, fd, name):
        self.fd = fd
        self.name = name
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
    def __init__(self, dev_root='/dev/input', sys_root='/sys', proc_root='/proc', runtime_dir=None, write=None):
        self.dev_root = dev_root
        self.sys_root = sys_root
        self.proc_root = proc_root
        self.runtime_dir = runtime_dir if runtime_dir is not None else os.environ.get('XDG_RUNTIME_DIR', '')
        self.write = write or emit
        self.pads = {}
        self.denied = set()
        self.reported = None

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
            self.pads[node] = Pad(fd, device_name(self.sys_root, node))
        for node in [node for node in self.pads if node not in nodes]:
            self.drop(node)
        self.denied = denied
        self.report()

    def report(self):
        names = [self.pads[node].name for node in sorted(self.pads)]
        state = (tuple(names), len(self.denied))
        if state != self.reported:
            self.reported = state
            self.write({'event': 'devices', 'count': len(names), 'names': names, 'denied': len(self.denied)})

    def drop(self, node):
        pad = self.pads.pop(node, None)
        if not pad:
            return
        for button, sources in pad.held.items():
            if sources:
                self.write({'event': 'release', 'button': button})
        try:
            os.close(pad.fd)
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
                message = {'event': 'press', 'button': button, 'locked': screen_locked(self.runtime_dir, names)}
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

    def run(self):
        self.scan()
        scanned = time.monotonic()
        while True:
            fds = {pad.fd: node for node, pad in self.pads.items()}
            wait = max(0.0, scanned + RESCAN_SECONDS - time.monotonic())
            try:
                ready, _, _ = select.select(list(fds), [], [], wait)
            except InterruptedError:
                continue
            for fd in ready:
                if fds[fd] in self.pads:
                    self.read(fds[fd])
            if time.monotonic() - scanned >= RESCAN_SECONDS:
                self.scan()
                scanned = time.monotonic()


def emit(message):
    sys.stdout.write(json.dumps(message, separators=(',', ':')) + '\n')
    sys.stdout.flush()


def main():
    try:
        Reader().run()
    except (BrokenPipeError, KeyboardInterrupt):
        return 0
    return 0


if __name__ == '__main__':
    sys.exit(main())
