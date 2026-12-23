#!/usr/bin/env python3
"""Long screenshot: frames of one screen area while it scrolls, stitched into one tall picture.

    python3 -I pentad_long_capture.py --geometry "X,Y WxH"

The area is in compositor (logical) coordinates, as grim's -g takes it. The helper takes a frame
every INTERVAL seconds and keeps only what is new: the rows that scrolled in at the bottom, matched
against the frame before. Rows that stay put in every frame (a sticky header, a toolbar, a status
line) are kept once, from the first frame at the top and from the last one at the bottom.

It stops by itself once the area has not changed for IDLE_SECONDS after it scrolled, when the picture
reaches its size limit, or after MAX_SECONDS. SIGUSR1 finishes early with what was taken; SIGTERM or
SIGINT cancel and write nothing. Every new frame prints one JSON line {"event": "frame", ...}; the
last line is the result: {"ok": true, "event": "done", "session", "path", "width", "height",
"frames", "misses"} with the picture as source.png of a new screenshot session (pentad_screenshot.py),
or {"ok": false, "error"}.
"""

from __future__ import annotations

import json
import os
import re
import secrets
import shutil
import signal
import subprocess
import sys
import time

_HERE = os.path.dirname(os.path.abspath(__file__))
if _HERE not in sys.path:
    sys.path.append(_HERE)

INTERVAL = 0.15
IDLE_SECONDS = 4.0
# Before the first scroll the user may still be moving the pointer into place.
START_SECONDS = 20.0
MAX_SECONDS = 180.0
# The editor and its helper open pictures up to 16384 pixels a side (pentad_screenshot.py MAX_DIMENSION).
MAX_HEIGHT = 16384
MAX_PIXELS = 64 * 1024 * 1024
GRAB_TIMEOUT = 5
# Rows a match needs in common with the frame before, and how many of the telling rows must agree.
MIN_VOTES = 6
MIN_AGREEMENT = 0.75
# A row that repeats this often in a frame (an empty line of a page) tells nothing about the shift.
COMMON_ROW = 4
GEOMETRY = re.compile(r"^(-?\d{1,6}),(-?\d{1,6}) (\d{1,5})x(\d{1,5})$")


class CaptureError(RuntimeError):
    pass


def parse_geometry(text: str) -> tuple[int, int, int, int]:
    match = GEOMETRY.match(text or "")
    if not match:
        raise CaptureError("invalid geometry")
    x, y, width, height = (int(value) for value in match.groups())
    if width < 16 or height < 16:
        raise CaptureError("the area is too small")
    return x, y, width, height


def parse_ppm(data: bytes) -> tuple[int, int, bytes]:
    """(width, height, RGB bytes) of a binary PPM as grim writes it."""
    fields: list[bytes] = []
    index = 0
    while len(fields) < 4:
        while index < len(data) and data[index:index + 1].isspace():
            index += 1
        if data[index:index + 1] == b"#":
            index = data.find(b"\n", index)
            if index < 0:
                raise CaptureError("broken frame")
            continue
        start = index
        while index < len(data) and not data[index:index + 1].isspace():
            index += 1
        if start == index:
            raise CaptureError("broken frame")
        fields.append(data[start:index])
    if fields[0] != b"P6" or fields[3] != b"255":
        raise CaptureError("unexpected frame format")
    width, height = int(fields[1]), int(fields[2])
    pixels = data[index + 1:]
    if width <= 0 or height <= 0 or len(pixels) < width * height * 3:
        raise CaptureError("broken frame")
    return width, height, pixels[:width * height * 3]


class Frame:
    """One frame as rows of RGB bytes, with a signature per row. The scroll bar's strip at the right
    edge is left out of the signature: it moves while the page does."""

    def __init__(self, width: int, height: int, pixels: bytes):
        self.width = width
        self.height = height
        stride = width * 3
        self.rows = [pixels[y * stride:(y + 1) * stride] for y in range(height)]
        keep = max(1, width - min(24, width // 10)) * 3
        self.signatures = [hash(row[:keep]) for row in self.rows]


def static_bands(previous: list[int], current: list[int]) -> tuple[int, int]:
    """Rows at the top and at the bottom that are the same in both frames, each at most a third."""
    height = len(current)
    limit = height // 3
    top = 0
    while top < limit and previous[top] == current[top]:
        top += 1
    bottom = 0
    while bottom < limit and previous[height - 1 - bottom] == current[height - 1 - bottom]:
        bottom += 1
    return top, bottom


def scroll_shift(previous: list[int], current: list[int]) -> int | None:
    """How many rows the content moved up from `previous` to `current`, or None when the two do not
    overlap (a jump, a scroll up, new content)."""
    size = len(current)
    if size != len(previous) or size < 2:
        return None
    positions: dict[int, list[int]] = {}
    for index, signature in enumerate(previous):
        positions.setdefault(signature, []).append(index)
    telling = {signature for signature, places in positions.items() if len(places) < COMMON_ROW}
    votes: dict[int, int] = {}
    for index, signature in enumerate(current):
        if signature not in telling:
            continue
        for place in positions[signature]:
            shift = place - index
            if shift > 0:
                votes[shift] = votes.get(shift, 0) + 1
    if not votes:
        return None
    shift = max(votes, key=lambda key: (votes[key], -key))
    overlap = size - shift
    counted = agreed = 0
    for index in range(overlap):
        if current[index] in telling or previous[index + shift] in telling:
            counted += 1
            agreed += current[index] == previous[index + shift]
    if votes[shift] < min(MIN_VOTES, max(2, overlap // 2)) or counted == 0 or agreed / counted < MIN_AGREEMENT:
        return None
    return shift


class Stitcher:
    """Builds the tall picture frame by frame. `add` answers 'same', 'added' or 'missed'."""

    def __init__(self, first: Frame):
        self.first = first
        self.last = first
        self.top: int | None = None
        self.bottom = 0
        self.content: list[bytes] = []
        self.frames = 1
        self.misses = 0

    @property
    def height(self) -> int:
        if self.top is None:
            return self.first.height
        return self.top + len(self.content) + self.bottom

    def room(self) -> int:
        width = self.first.width
        return max(0, min(MAX_HEIGHT, MAX_PIXELS // max(1, width)) - self.height)

    def add(self, frame: Frame) -> str:
        if frame.width != self.first.width or frame.height != self.first.height:
            raise CaptureError("the area changed size")
        if frame.signatures == self.last.signatures:
            return "same"
        top, bottom = (self.top, self.bottom) if self.top is not None else static_bands(self.last.signatures, frame.signatures)
        end = frame.height - bottom
        shift = scroll_shift(self.last.signatures[top:end], frame.signatures[top:end])
        if shift is None:
            self.misses += 1
            return "missed"
        if self.top is None:
            self.top, self.bottom = top, bottom
            self.content = list(self.last.rows[top:end])
        new_rows = frame.rows[end - shift:end]
        room = self.room()
        self.content.extend(new_rows[:room])
        self.last = frame
        self.frames += 1
        return "added"

    def rows(self) -> list[bytes]:
        if self.top is None:
            return list(self.first.rows)
        footer = self.last.rows[self.last.height - self.bottom:] if self.bottom else []
        return list(self.first.rows[:self.top]) + self.content + list(footer)


def write_png(rows: list[bytes], width: int, path: str) -> None:
    import cairo

    height = len(rows)
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, width, height)
    stride = surface.get_stride()
    data = surface.get_data()
    for y, row in enumerate(rows):
        line = bytearray(stride)
        # RGB to cairo's native little-endian xRGB: blue, green, red, unused.
        line[0:width * 4:4] = row[2::3]
        line[1:width * 4:4] = row[1::3]
        line[2:width * 4:4] = row[0::3]
        data[y * stride:(y + 1) * stride] = line
    surface.mark_dirty()
    surface.write_to_png(path)
    surface.finish()
    os.chmod(path, 0o600)


def grab(geometry: str) -> Frame:
    result = subprocess.run(["grim", "-l", "0", "-t", "ppm", "-g", geometry, "-"], stdin=subprocess.DEVNULL,
                            capture_output=True, timeout=GRAB_TIMEOUT)
    if result.returncode:
        raise CaptureError((result.stderr.decode(errors="replace") or "screen capture failed").strip()[:300])
    return Frame(*parse_ppm(result.stdout))


def emit(message: dict) -> None:
    sys.stdout.write(json.dumps(message, separators=(",", ":")) + "\n")
    sys.stdout.flush()


class Stop:
    finish = False
    cancel = False


def run(geometry: str) -> int:
    parse_geometry(geometry)
    if not shutil.which("grim"):
        raise CaptureError("Long screenshots need grim")
    stop = Stop()
    signal.signal(signal.SIGUSR1, lambda *_: setattr(stop, "finish", True))
    signal.signal(signal.SIGTERM, lambda *_: setattr(stop, "cancel", True))
    signal.signal(signal.SIGINT, lambda *_: setattr(stop, "cancel", True))
    stitcher = Stitcher(grab(geometry))
    emit({"event": "frame", "frames": 1, "height": stitcher.height, "misses": 0})
    started = changed = time.monotonic()
    while not stop.cancel and not stop.finish:
        time.sleep(INTERVAL)
        if stop.cancel or stop.finish:
            break
        now = time.monotonic()
        if now - started > MAX_SECONDS:
            break
        if stitcher.top is not None and now - changed > IDLE_SECONDS:
            break
        if stitcher.top is None and now - started > START_SECONDS:
            break
        state = stitcher.add(grab(geometry))
        if state == "added":
            changed = now
            emit({"event": "frame", "frames": stitcher.frames, "height": stitcher.height, "misses": stitcher.misses})
            if stitcher.room() == 0:
                break
        elif state == "missed":
            emit({"event": "frame", "frames": stitcher.frames, "height": stitcher.height, "misses": stitcher.misses})
    if stop.cancel:
        emit({"ok": False, "error": "cancelled"})
        return 1
    from pentad_screenshot import _claim, _remove_session

    session = secrets.token_hex(16)
    directory = _claim(session, None)
    try:
        path = str(directory / "source.png")
        write_png(stitcher.rows(), stitcher.first.width, path)
    except BaseException:
        _remove_session(directory)
        raise
    emit({"ok": True, "event": "done", "session": session, "path": path, "width": stitcher.first.width,
          "height": stitcher.height, "frames": stitcher.frames, "misses": stitcher.misses})
    return 0


def main(argv: list[str]) -> int:
    if len(argv) != 3 or argv[1] != "--geometry":
        emit({"ok": False, "error": "usage: pentad_long_capture.py --geometry 'X,Y WxH'"})
        return 2
    try:
        return run(argv[2])
    except (CaptureError, OSError, subprocess.SubprocessError, ValueError) as error:
        emit({"ok": False, "error": str(error)[:500]})
        return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
