"""Small bounded client of the documented OpenRGB SDK protocol, versions 1–4.

Only controller discovery/data and LED/mode updates. No plugin/profile queries,
subprocess, rescans, or server. Data codecs use the published openrgb.utils API.
See https://gitlab.com/CalcProgrammer1/OpenRGB/-/blob/master/Documentation/OpenRGBSDK.md
"""
from __future__ import annotations

import select
import socket
import struct
import time


class WireError(Exception):
    pass


class ControllerLayout:
    """Preflight the documented controller data layout before handing it to the SDK codec.

    The codec accepts trailing data and constructs matrix rows from untrusted dimensions.
    Walk the bounded packet by offset, verify dimensions *before* any row allocation,
    and reject the entire inventory if its layout is unknown or not fully consumed.
    """

    MAX_LEDS = 4096
    MAX_MODES = 256
    MAX_ZONES = 256
    MAX_SEGMENTS = 4096
    MAX_NAME = 4096
    MAX_MATRIX_CELLS = (65535 - 8) // 4  # wire matrix byte length is uint16

    def __init__(self, body):
        self.body = body
        self.offset = 0

    def take(self, length):
        end = self.offset + length
        if length < 0 or end > len(self.body):
            raise WireError("unreadable")
        result = self.body[self.offset:end]
        self.offset = end
        return result

    def uint16(self):
        return struct.unpack("<H", self.take(2))[0]

    def count(self, limit):
        number = self.uint16()
        if number > limit:
            raise WireError("unreadable")
        return number

    def string(self):
        size = self.count(self.MAX_NAME)
        if not size:
            raise WireError("unreadable")
        raw = self.take(size)
        if raw[-1:] != b"\0" or b"\0" in raw[:-1]:
            raise WireError("unreadable")
        try:
            raw[:-1].decode("utf-8")
        except UnicodeDecodeError as exc:
            raise WireError("unreadable") from exc

    def colors(self):
        self.take(4 * self.count(self.MAX_LEDS))

    def mode(self, version):
        self.string()
        # Value, flags, speeds, color range, direction and color selector; three brightness
        # fields were added in protocol 3. All fields are fixed-size even when unsupported.
        self.take(48 if version >= 3 else 36)
        self.colors()

    def zone(self, version):
        self.string()
        _, _, _, leds = struct.unpack("<IIII", self.take(16))
        if leds > self.MAX_LEDS:
            raise WireError("unreadable")
        matrix_length = self.uint16()
        if matrix_length:
            # First bound the declared block against the available bytes, then read the
            # fixed-size dimensions. No list, nested list, or loop depends on those values.
            if matrix_length < 8 or matrix_length > len(self.body) - self.offset:
                raise WireError("unreadable")
            height, width = struct.unpack("<II", self.take(8))
            cells = height * width
            if (not height or not width or max(height, width) > self.MAX_LEDS
                    or cells > self.MAX_MATRIX_CELLS or matrix_length != 8 + 4*cells):
                raise WireError("unreadable")
            self.take(matrix_length - 8)
        if version >= 4:
            for _ in range(self.count(self.MAX_SEGMENTS)):
                self.string()
                self.take(12)  # segment type, start and count

    def verify(self, version):
        if version not in (1, 2, 3, 4):
            raise WireError("unsupported")
        declared, _ = struct.unpack("<II", self.take(8))
        if declared != len(self.body):
            raise WireError("unreadable")
        # Controller name, vendor, description, firmware version, serial and location.
        for _ in range(6):
            self.string()
        modes = self.count(self.MAX_MODES)
        self.take(4)  # active mode
        for _ in range(modes):
            self.mode(version)
        for _ in range(self.count(self.MAX_ZONES)):
            self.zone(version)
        for _ in range(self.count(self.MAX_LEDS)):
            self.string()
            self.take(4)  # hardware LED value
        self.colors()
        if self.offset != len(self.body):
            raise WireError("unreadable")


class WireDevice:
    """Adapters consume the original ControllerData, including raw LED identities."""

    def __init__(self, client, index, data):
        self.client, self.index, self.data = client, index, data
        self.name = data.name
        self.type = data.device_type
        self.metadata = data.metadata
        self.modes = data.modes
        self.active_mode = data.active_mode
        self.colors = list(data.colors)
        self.leds, self.zones = data.leds, data.zones

    def show(self):
        # One complete SDK LED update. No individual writes, no persistent save.
        payload = struct.pack("<IH", 6 + len(self.colors)*4, len(self.colors))
        payload += b"".join(bytes((c.red,c.green,c.blue,0)) for c in self.colors)
        self.client.write(self, 1050, payload)

    def set_mode(self, mode, save=False, force=False):
        if save or not force or mode.id != self.active_mode:
            raise WireError("changed")
        self.client.write(self, 1101, mode.pack(self.client.version))


class WireClient:
    VERSION = 4
    HEADER = struct.Struct("<4sIII")
    MAX_PACKET = 2_000_000

    def __init__(self, codec, *, connect=None, budget=6.5):
        self.codec = codec
        self.devices = []
        self.end = time.monotonic() + budget
        self.socket = (connect or socket.create_connection)(("127.0.0.1", 6742), timeout=self.remaining())
        try:
            # Protocol 1+ allows the client to advertise its maximum supported version.
            payload = self.query(40, payload=struct.pack("<I", self.VERSION))
            if len(payload) != 4:
                raise WireError("unreadable")
            self.version = min(struct.unpack("<I", payload)[0], self.VERSION)
            if not self.version:
                raise WireError("unsupported")
            self.send(50, payload=b"Pentad Lighting\0")
        except BaseException:
            self.disconnect()
            raise

    def remaining(self):
        left = self.end - time.monotonic()
        if left <= 0:
            raise WireError("timeout")
        return min(left, 1.5)

    def disconnect(self):
        self.socket.close()

    def send(self, code, index=0, payload=b""):
        self.socket.settimeout(self.remaining())
        self.socket.sendall(self.HEADER.pack(b"ORGB", index, code, len(payload)) + payload)

    def read_exact(self, size):
        data = bytearray()
        while len(data) < size:
            self.socket.settimeout(self.remaining())
            chunk = self.socket.recv(size - len(data))
            if not chunk:
                raise WireError("unavailable")
            data.extend(chunk)
        return bytes(data)

    def receive(self):
        magic, index, code, size = self.HEADER.unpack(self.read_exact(self.HEADER.size))
        if magic != b"ORGB" or size > self.MAX_PACKET:
            raise WireError("unreadable")
        if code == 100:
            # With protocol <=4 indices may be invalid after this event. Never continue in
            # this transaction; a new explicit Connect/Refresh must fetch a fresh inventory.
            raise WireError("changed")
        return index, code, self.read_exact(size)

    def query(self, code, index=0, payload=b""):
        self.send(code, index, payload)
        actual_index, actual_code, body = self.receive()
        if actual_index != index or actual_code != code:
            raise WireError("unreadable")
        return body

    def update(self):
        payload = self.query(0)
        if len(payload) != 4:
            raise WireError("unreadable")
        count, = struct.unpack("<I", payload)
        if count > 128:
            raise WireError("unreadable")
        devices = []
        for i in range(count):
            body = self.query(1, i, struct.pack("<I", self.version))
            ControllerLayout(body).verify(self.version)
            devices.append(WireDevice(self, i, self.codec.unpack(body, self.version)))
        self.devices = devices

    def write(self, device, code, payload):
        if not (0 <= device.index < len(self.devices)) or self.devices[device.index] is not device:
            raise WireError("changed")
        # A queued topology or unexpected protocol message invalidates this transaction.
        if select.select([self.socket], [], [], 0)[0]:
            raise WireError("changed")
        if code not in (1050,1101):
            raise WireError("unsupported")
        self.send(code, device.index, payload)
