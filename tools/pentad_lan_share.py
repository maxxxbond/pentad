#!/usr/bin/env python3
"""Lend one file to a phone on the same network, for the clip editor's phone link.

  pentad_lan_share.py serve PATH [--minutes N]

Serves PATH over plain HTTP on this computer's own network address (TCP port 47610-47619), at a link with a random secret
part (http://<address>:<port>/<secret>/<name>); nothing else is served, and a wrong secret gets 404.
The first stdout line is JSON: {"ok": true, "url", "until": <unix ms>} or {"ok": false, "reason"}
(missing, no-network, failed). Then it serves until the time is up (10 minutes by default, at most 60)
or until it is killed. Byte ranges are answered, so a phone's player can seek.
The link is not encrypted: anyone on the network who sees it can fetch the file until it stops.
"""

from __future__ import annotations

import argparse
import http.server
import json
import os
import re
import secrets
import socket
import sys
import threading
import time
import urllib.parse
from pathlib import Path

CHUNK = 1 << 16
TYPES = {'.mp4': 'video/mp4', '.mkv': 'video/x-matroska', '.webm': 'video/webm', '.mov': 'video/quicktime',
         '.gif': 'image/gif', '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp'}
# The first free port of a small fixed range, so one firewall rule (TCP 47610-47619) lets phones in;
# any free port when all ten are taken.
PORTS = tuple(range(47610, 47620)) + (0,)
RANGE = re.compile(r'^bytes=(\d*)-(\d*)$')


def say(value: dict) -> None:
    sys.stdout.write(json.dumps(value) + '\n')
    sys.stdout.flush()


def own_address() -> str:
    """The address other devices on the network reach this computer at; no packet is sent."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        try:
            probe.connect(('192.0.2.1', 9))
            address = probe.getsockname()[0]
        except OSError:
            return ''
    return '' if address.startswith('127.') or address == '0.0.0.0' else address


def byte_range(header: str | None, size: int) -> tuple[int, int] | None:
    """(first, last) for a Range header, None for the whole file; raises ValueError when unsatisfiable."""
    if not header:
        return None
    match = RANGE.match(header.strip())
    if not match or (match.group(1) == '' and match.group(2) == ''):
        return None
    if match.group(1) == '':
        length = int(match.group(2))
        if length <= 0:
            raise ValueError('empty')
        return max(0, size - length), size - 1
    first = int(match.group(1))
    last = int(match.group(2)) if match.group(2) else size - 1
    if first >= size or last < first:
        raise ValueError('outside')
    return first, min(last, size - 1)


def handler_for(path: Path, route: str):
    kind = TYPES.get(path.suffix.lower(), 'application/octet-stream')

    class Handler(http.server.BaseHTTPRequestHandler):
        server_version = 'Pentad'
        sys_version = ''

        def log_message(self, *args) -> None:  # noqa: D401 - quiet
            return

        def do_HEAD(self) -> None:  # noqa: N802
            self.answer(body=False)

        def do_GET(self) -> None:  # noqa: N802
            self.answer(body=True)

        def answer(self, body: bool) -> None:
            if urllib.parse.urlsplit(self.path).path != route:
                self.send_error(404)
                return
            try:
                size = path.stat().st_size
                span = byte_range(self.headers.get('Range'), size)
            except ValueError:
                self.send_response(416)
                self.send_header('Content-Range', f'bytes */{size}')
                self.end_headers()
                return
            except OSError:
                self.send_error(404)
                return
            first, last = span if span else (0, size - 1)
            self.send_response(206 if span else 200)
            self.send_header('Content-Type', kind)
            self.send_header('Accept-Ranges', 'bytes')
            self.send_header('Content-Length', str(max(0, last - first + 1)))
            if span:
                self.send_header('Content-Range', f'bytes {first}-{last}/{size}')
            self.send_header('Content-Disposition', "inline; filename*=UTF-8''" + urllib.parse.quote(path.name))
            self.send_header('Cache-Control', 'no-store')
            self.end_headers()
            if not body or size == 0:
                return
            try:
                with path.open('rb') as source:
                    source.seek(first)
                    left = last - first + 1
                    while left > 0:
                        chunk = source.read(min(CHUNK, left))
                        if not chunk:
                            break
                        self.wfile.write(chunk)
                        left -= len(chunk)
            except (OSError, ConnectionError):
                return

    return Handler


def serve(path: Path, minutes: int) -> int:
    if not path.is_absolute() or not path.is_file() or not os.access(path, os.R_OK):
        say({'ok': False, 'reason': 'missing'})
        return 2
    address = own_address()
    if not address:
        say({'ok': False, 'reason': 'no-network'})
        return 3
    secret = secrets.token_urlsafe(18)
    route = '/' + secret + '/' + urllib.parse.quote(path.name)
    server = None
    for port in PORTS:
        try:
            server = http.server.ThreadingHTTPServer((address, port), handler_for(path, route))
            break
        except OSError:
            continue
    if server is None:
        say({'ok': False, 'reason': 'failed'})
        return 4
    server.daemon_threads = True
    until = time.time() + minutes * 60
    say({'ok': True, 'url': f'http://{address}:{server.server_address[1]}{route}', 'until': int(until * 1000)})
    threading.Thread(target=server.serve_forever, daemon=True).start()

    try:
        while time.time() < until:
            time.sleep(1)
    except KeyboardInterrupt:
        pass
    server.shutdown()
    server.server_close()
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog='pentad_lan_share.py')
    commands = parser.add_subparsers(dest='command', required=True)
    serve_command = commands.add_parser('serve')
    serve_command.add_argument('path')
    serve_command.add_argument('--minutes', type=int, default=10)
    args = parser.parse_args(argv)
    return serve(Path(args.path), max(1, min(60, args.minutes)))


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
