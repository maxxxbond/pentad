#!/usr/bin/env python3
"""Expands text snippets as they are typed: a keyword such as ;mail becomes its saved text.

It registers as the seat's input method (zwp_input_method_v2, spoken directly over the Wayland
socket) without grabbing the keyboard. Keys therefore never pass through here. The focused app says
which text surrounds the cursor and what kind of field it is, and the helper answers with "delete the
keyword, insert the text". A field that is a password, a PIN, hidden, sensitive or a terminal, or that
does not say what it is, is never touched.

stdin: one JSON line per change, {"snippets": [{"keyword", "text"}]}; the end of stdin ends the helper.
stdout: one JSON line per state, {"status": "ready" | "busy" | "unsupported" | "failed"}. What is typed
is neither printed nor stored.
"""
import json
import os
import selectors
import shutil
import socket
import struct
import sys
import time

MAX_INPUT = 2 * 1024 * 1024
MAX_TEXT_BYTES = 4000  # The protocol's limit for one string.
MAX_SNIPPETS = 200
# After an expansion, what the app reports back is its result, not typing.
SETTLE_SECONDS = 0.4
# How long an installed but not yet started input method gets to come up at login.
RIVAL_WAIT_SECONDS = 15

HINT_HIDDEN = 0x40
HINT_SENSITIVE = 0x80
# text-input-v3 numbers: normal, alpha, url, email and name. Everything else (digits, number, phone,
# password, pin, dates, terminal) has no use for a snippet. Browsers on text-input-v1 have the same
# numbers up to password.
ALLOWED_PURPOSES = frozenset((0, 1, 5, 6, 7))

RIVALS = frozenset(('fcitx5', 'fcitx', 'ibus-daemon', 'ibus-wayland', 'kime', 'nimf', 'hime', 'uim-wayland',
                    'maliit-keyboard', 'wvkbd-mobintl', 'squeekboard'))


class Field:
    """What the focused app has said about its text field since it was entered."""

    def __init__(self, active=False):
        self.active = active
        self.text = None
        self.cursor = 0
        self.anchor = 0
        self.hint = 0
        self.purpose = None

    def copy(self):
        other = Field(self.active)
        other.__dict__.update(self.__dict__)
        return other

    def safe(self):
        """True only for a field that says it is ordinary text."""
        return (self.active and self.purpose in ALLOWED_PURPOSES
                and not self.hint & (HINT_HIDDEN | HINT_SENSITIVE))

    def around(self):
        """The text before and after the cursor, or None while something is selected or unknown."""
        if self.text is None or self.cursor != self.anchor:
            return None
        data = self.text.encode('utf-8', 'surrogateescape')
        if self.cursor > len(data):
            return None
        return (data[:self.cursor].decode('utf-8', 'replace'), data[self.cursor:].decode('utf-8', 'replace'))


class Expander:
    """Decides when a keyword was typed. Holds the last text only to tell typing from moving the cursor."""

    def __init__(self, clock=time.monotonic):
        self.clock = clock
        self.snippets = {}
        self.previous = None
        self.quiet_until = 0

    def load(self, items):
        snippets = {}
        for item in items[:MAX_SNIPPETS] if isinstance(items, list) else []:
            if not isinstance(item, dict):
                continue
            keyword, text = item.get('keyword'), item.get('text')
            if (not isinstance(keyword, str) or not isinstance(text, str) or not 2 <= len(keyword) <= 32 or not text
                    or keyword[0].isalnum() or any(c.isspace() or ord(c) < 32 for c in keyword) or '\0' in text):
                continue
            try:
                if len(text.encode('utf-8')) <= MAX_TEXT_BYTES:
                    snippets[keyword] = text
            except UnicodeEncodeError:
                continue
        self.snippets = snippets

    def entered(self):
        self.previous = None

    def update(self, field):
        """The (keyword, text) to expand now, or None."""
        around = field.around() if field.safe() else None
        previous, self.previous = self.previous, around
        if around is None or previous is None or self.clock() < self.quiet_until:
            return None
        before, after = around
        for keyword, text in self.snippets.items():
            if before.endswith(keyword) and self.typed(previous, before, after, keyword):
                self.quiet_until = self.clock() + SETTLE_SECONDS
                self.previous = None
                return keyword, text
        return None

    @staticmethod
    def typed(previous, before, after, keyword):
        # The keyword stands on its own: not in the middle of a word, not after its own sign (;;mail).
        ahead = before[:-len(keyword)][-1:]
        if ahead and (ahead.isalnum() or ahead == '_' or ahead == keyword[0]):
            return False
        if previous[1][:64] != after[:64]:
            return False
        # Its last letters were just added. Apps report a window of the text, so only the tail is compared.
        return any(previous[0][-64:] == before[:-count][-64:] for count in range(1, len(keyword) + 1))


def text_argument(value):
    data = value.encode('utf-8') + b'\0'
    return struct.pack('=I', len(data)) + data + b'\0' * (-len(data) % 4)


class Arguments:
    def __init__(self, data):
        self.data = data
        self.at = 0

    def uint(self):
        value, = struct.unpack_from('=I', self.data, self.at)
        self.at += 4
        return value

    def text(self):
        size = self.uint()
        value = self.data[self.at:self.at + max(0, size - 1)]
        self.at += size + -size % 4
        return value.decode('utf-8', 'surrogateescape')


class Unavailable(Exception):
    def __init__(self, status):
        super().__init__(status)
        self.status = status


class InputMethod:
    """The few Wayland messages an input method without a keyboard grab needs."""
    DISPLAY, REGISTRY, SYNC, SEAT, MANAGER, METHOD = 1, 2, 3, 4, 5, 6

    def __init__(self, connection, expander):
        self.connection = connection
        self.expander = expander
        self.buffer = b''
        self.globals = {}
        self.bound = False
        self.pending = Field()
        self.current = Field()
        self.entering = False
        self.serial = 0
        self.send(self.DISPLAY, 1, struct.pack('=I', self.REGISTRY))
        self.send(self.DISPLAY, 0, struct.pack('=I', self.SYNC))

    def send(self, target, opcode, body=b''):
        self.connection.sendall(struct.pack('=II', target, (8 + len(body)) << 16 | opcode) + body)

    def bind(self, interface, target):
        name = self.globals[interface]
        self.send(self.REGISTRY, 0, struct.pack('=I', name) + text_argument(interface) + struct.pack('=II', 1, target))

    def read(self):
        data = self.connection.recv(65536)
        if not data:
            raise Unavailable('failed')
        self.buffer += data
        while len(self.buffer) >= 8:
            target, word = struct.unpack_from('=II', self.buffer)
            size = word >> 16
            if size < 8:
                raise Unavailable('failed')
            if len(self.buffer) < size:
                return
            body, self.buffer = self.buffer[8:size], self.buffer[size:]
            self.event(target, word & 0xffff, Arguments(body))

    def event(self, target, opcode, arguments):
        if target == self.DISPLAY and opcode == 0:
            raise Unavailable('failed')
        if target == self.REGISTRY and opcode == 0:
            name = arguments.uint()
            self.globals.setdefault(arguments.text(), name)
        elif target == self.SYNC and not self.bound:
            if 'wl_seat' not in self.globals or 'zwp_input_method_manager_v2' not in self.globals:
                raise Unavailable('unsupported')
            self.bind('wl_seat', self.SEAT)
            self.bind('zwp_input_method_manager_v2', self.MANAGER)
            self.send(self.MANAGER, 0, struct.pack('=II', self.SEAT, self.METHOD))
            self.bound = True
        elif target == self.METHOD:
            self.method_event(opcode, arguments)

    def method_event(self, opcode, arguments):
        if opcode == 0:
            self.pending = Field(active=True)
            self.entering = True
        elif opcode == 1:
            self.pending = Field()
            self.entering = True
        elif opcode == 2:
            self.pending.text = arguments.text()
            self.pending.cursor, self.pending.anchor = arguments.uint(), arguments.uint()
        elif opcode == 4:
            self.pending.hint, self.pending.purpose = arguments.uint(), arguments.uint()
        elif opcode == 5:
            self.serial = (self.serial + 1) & 0xffffffff
            self.current = self.pending.copy()
            if self.entering:
                self.expander.entered()
                self.entering = False
            found = self.expander.update(self.current)
            if found:
                self.replace(*found)
        elif opcode == 6:
            raise Unavailable('busy')

    def replace(self, keyword, text):
        # Two steps, because Hyprland hands apps on the older text-input-v1 the inserted text before
        # the deletion when both arrive together.
        self.send(self.METHOD, 2, struct.pack('=II', len(keyword.encode('utf-8')), 0))
        self.send(self.METHOD, 3, struct.pack('=I', self.serial))
        self.send(self.METHOD, 0, text_argument(text))
        self.send(self.METHOD, 3, struct.pack('=I', self.serial))


def rival_configured(environment):
    """An input method the session is set up for; it needs the seat, so the helper leaves it alone."""
    values = [environment.get(name, '') for name in ('XMODIFIERS', 'GTK_IM_MODULE', 'QT_IM_MODULE', 'QT_IM_MODULES')]
    return any(name in value.lower() for value in values for name in ('fcitx', 'ibus', 'kime', 'nimf', 'hime', 'uim'))


def rival_running(proc='/proc'):
    try:
        entries = os.listdir(proc)
    except OSError:
        return False
    for entry in entries:
        if not entry.isdigit():
            continue
        try:
            with open(os.path.join(proc, entry, 'comm'), encoding='utf-8', errors='replace') as source:
                if source.read().strip() in RIVALS:
                    return True
        except OSError:
            continue
    return False


def socket_path(environment):
    name = environment.get('WAYLAND_DISPLAY') or 'wayland-0'
    return name if name.startswith('/') else os.path.join(environment.get('XDG_RUNTIME_DIR') or '', name)


def report(status):
    print(json.dumps({'status': status}), flush=True)


class Input:
    """Lines from the shell. Returns False once stdin has ended."""

    def __init__(self, expander):
        self.expander = expander
        self.buffer = b''

    def read(self):
        data = os.read(sys.stdin.fileno(), 65536)
        if not data:
            return False
        self.buffer += data
        while b'\n' in self.buffer:
            line, self.buffer = self.buffer.split(b'\n', 1)
            try:
                message = json.loads(line)
            except ValueError:
                continue
            if isinstance(message, dict) and 'snippets' in message:
                self.expander.load(message['snippets'])
        if len(self.buffer) > MAX_INPUT:
            raise ValueError('Input exceeds limit')
        return True


def wait(source, seconds):
    """Keeps reading the shell while waiting; False when the shell is gone."""
    deadline = time.monotonic() + seconds
    with selectors.DefaultSelector() as selector:
        selector.register(sys.stdin, selectors.EVENT_READ)
        while (left := deadline - time.monotonic()) > 0:
            if selector.select(left) and not source.read():
                return False
    return True


def serve(environment):
    expander = Expander()
    source = Input(expander)
    if rival_configured(environment) or rival_running():
        raise Unavailable('busy')
    if shutil.which('fcitx5') or shutil.which('fcitx'):
        if not wait(source, RIVAL_WAIT_SECONDS):
            return
        if rival_running():
            raise Unavailable('busy')
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection, selectors.DefaultSelector() as selector:
        connection.connect(socket_path(environment))
        method = InputMethod(connection, expander)
        selector.register(connection, selectors.EVENT_READ, 'wayland')
        selector.register(sys.stdin, selectors.EVENT_READ, 'shell')
        ready = False
        while True:
            # A refusal arrives right after the request; without one the seat is ours.
            events = selector.select(0.5 if method.bound and not ready else None)
            if not events:
                ready = True
                report('ready')
            for key, _ in events:
                if key.data == 'wayland':
                    method.read()
                elif not source.read():
                    return


def main():
    try:
        serve(os.environ)
    except Unavailable as reason:
        report(reason.status)
    except (OSError, ValueError, struct.error, IndexError):
        # No details: an error text could carry what was typed.
        report('failed')
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
