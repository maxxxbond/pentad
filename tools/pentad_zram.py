#!/usr/bin/env python3
"""Read and change compressed memory (zram swap) for Settings → System → Memory.

  status   {"operation": "status"}
  set      {"operation": "set", "size": "quarter" | "half" | "full"}
  off      {"operation": "off"}

One JSON request line on stdin, one JSON reply line on stdout.

zram keeps memory that apps rarely touch compressed in RAM, so a full memory slows the computer down
far less than swapping to disk. Pentad sets it up through zram-generator, the systemd generator most
distributions use: it writes one drop-in, ZRAM_DROPIN, which overrides what the distribution ships
(CachyOS and Fedora turn zram on in /usr/lib/systemd/zram-generator.conf), then lets systemd apply it.
Disk swap is left alone; zram gets the higher priority (zram-generator's default, 100), so the disk is
only used once zram is full.

`status` reads /proc and /sys only and never asks for a password. It replies {"ok": true, "generator",
"pacman", "active", "source": "pentad" | "system" | "other" | "", "size": "quarter" | "half" | "full" |
"", "ram", "disksize", "stored", "used", "algorithm", "diskSwap"}; byte counts are integers.

A change runs one fixed root script through pkexec, so Pentad's polkit dialog asks for the password
once: install zram-generator with pacman when it is missing, write the drop-in, reload systemd and
restart the zram device. The size reaches that script as one of three fixed expressions; nothing the
request carries is passed through.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys

TIMEOUT = 8
# A change may wait on the password dialog, a package download and a swapoff that moves pages back.
WRITE_TIMEOUT = 170
ZRAM_DROPIN = '/etc/systemd/zram-generator.conf.d/90-pentad.conf'
GENERATORS = ('/usr/lib/systemd/system-generators/zram-generator',
              '/lib/systemd/system-generators/zram-generator')
SIZES = {'quarter': 'ram / 4', 'half': 'ram / 2', 'full': 'ram'}
FRACTIONS = {'quarter': 0.25, 'half': 0.5, 'full': 1.0}
DEVICE = 'zram0'
SETUP_UNIT = 'systemd-zram-setup@zram0.service'
SWAP_UNIT = 'dev-zram0.swap'
# Exit codes of SCRIPT beyond the shell's own.
EXIT_BUSY = 3
EXIT_INSTALL = 4
EXIT_START = 5
# Runs as root. $1 is the zram-size expression (or 0 to turn zram off), $2 is 1 to install
# zram-generator first. The case statement refuses anything else, whoever calls it.
SCRIPT = r"""set -u
size=$1
install=$2
case "$size" in 'ram / 4'|'ram / 2'|ram|0) ;; *) exit 64 ;; esac
if [ "$install" = 1 ]; then
  pacman -S --needed --noconfirm zram-generator || exit 4
fi
if systemctl is-active --quiet dev-zram0.swap; then
  systemctl stop dev-zram0.swap || exit 3
fi
if systemctl is-active --quiet systemd-zram-setup@zram0.service; then
  systemctl stop systemd-zram-setup@zram0.service || exit 3
fi
dir=/etc/systemd/zram-generator.conf.d
mkdir -p "$dir" || exit 1
if [ "$size" = 0 ]; then
  printf '# Written by Pentad: Settings > System > Memory. Compressed memory is off.\n[zram0]\nzram-size = 0\n' > "$dir/90-pentad.conf.new" || exit 1
else
  printf '# Written by Pentad: Settings > System > Memory.\n[zram0]\nhost-memory-limit = none\nzram-size = %s\ncompression-algorithm = zstd\nswap-priority = 100\n' "$size" > "$dir/90-pentad.conf.new" || exit 1
fi
chmod 0644 "$dir/90-pentad.conf.new" && mv -f "$dir/90-pentad.conf.new" "$dir/90-pentad.conf" || exit 1
systemctl daemon-reload || exit 1
if [ "$size" != 0 ]; then
  systemctl start systemd-zram-setup@zram0.service dev-zram0.swap || exit 5
fi
exit 0
"""


class ZramError(Exception):
    def __init__(self, reason: str, message: str = ''):
        super().__init__(reason)
        self.reason = reason
        self.message = message


def run(argv: list[str], timeout: int = TIMEOUT) -> subprocess.CompletedProcess:
    try:
        return subprocess.run(argv, capture_output=True, text=True, timeout=timeout, check=False)
    except FileNotFoundError as error:
        raise ZramError('unavailable') from error
    except subprocess.TimeoutExpired as error:
        raise ZramError('timeout') from error


def read(path: str) -> str:
    try:
        with open(path, encoding='utf-8', errors='replace') as handle:
            return handle.read()
    except OSError:
        return ''


def number(text: str) -> int:
    try:
        return max(0, int(text.strip()))
    except ValueError:
        return 0


def mem_total() -> int:
    """MemTotal in bytes, 0 when unknown."""
    match = re.search(r'^MemTotal:\s+(\d+)\s*kB', read('/proc/meminfo'), re.MULTILINE)
    return int(match.group(1)) * 1024 if match else 0


def swaps() -> list[str]:
    """The devices and files in use as swap."""
    lines = read('/proc/swaps').splitlines()[1:]
    return [line.split()[0] for line in lines if line.split()]


def algorithm(text: str) -> str:
    """The selected algorithm from comp_algorithm ("lzo-rle lzo [zstd] lz4"), '' when none is marked."""
    match = re.search(r'\[([A-Za-z0-9_-]+)\]', text)
    return match.group(1) if match else ''


def dropin_size() -> str | None:
    """The size Pentad's drop-in sets: a SIZES key, 'off', or None without the drop-in."""
    text = read(ZRAM_DROPIN)
    if not text:
        return None
    match = re.search(r'^\s*zram-size\s*=\s*(.+?)\s*$', text, re.MULTILINE)
    value = match.group(1) if match else ''
    if value == '0':
        return 'off'
    for key, expression in SIZES.items():
        if value == expression:
            return key
    return ''


def nearest_size(disksize: int, ram: int) -> str:
    """The SIZES key within 15 % of the device's share of RAM, '' when none is close."""
    if disksize <= 0 or ram <= 0:
        return ''
    share = disksize / ram
    for key, fraction in FRACTIONS.items():
        if abs(share - fraction) <= 0.15 * fraction:
            return key
    return ''


def generator_installed() -> bool:
    return any(os.path.exists(path) for path in GENERATORS)


def unit_active(unit: str) -> bool:
    try:
        return run(['systemctl', 'is-active', unit]).stdout.strip() == 'active'
    except ZramError:
        return False


def status() -> dict:
    used_as_swap = swaps()
    active = f'/dev/{DEVICE}' in used_as_swap
    base = f'/sys/block/{DEVICE}'
    disksize = number(read(f'{base}/disksize')) if active else 0
    fields = read(f'{base}/mm_stat').split() if active else []
    ram = mem_total()
    ours = dropin_size()
    generator = generator_installed()
    if active:
        managed = generator and unit_active(SETUP_UNIT)
        source = ('pentad' if ours not in (None, 'off') else 'system') if managed else 'other'
    else:
        source = 'pentad' if ours is not None else ''
    size = ours if ours in SIZES else ''
    if active and not size:
        size = nearest_size(disksize, ram)
    return {
        'ok': True,
        'generator': generator,
        'pacman': shutil.which('pacman') is not None,
        'active': active,
        'source': source,
        'size': size,
        'ram': ram,
        'disksize': disksize,
        # mm_stat: orig_data_size compr_data_size mem_used_total ...
        'stored': number(fields[0]) if len(fields) > 2 else 0,
        'used': number(fields[2]) if len(fields) > 2 else 0,
        'algorithm': algorithm(read(f'{base}/comp_algorithm')) if active else '',
        'diskSwap': any(not name.startswith('/dev/zram') for name in used_as_swap),
    }


def apply(size: str) -> dict:
    """Runs SCRIPT as root with the zram-size expression, or '0' to turn zram off."""
    if shutil.which('pkexec') is None:
        raise ZramError('unavailable')
    install = '0'
    if size != '0' and not generator_installed():
        if shutil.which('pacman') is None:
            raise ZramError('no-generator')
        install = '1'
    done = run(['pkexec', 'sh', '-c', SCRIPT, 'pentad-zram', size, install], WRITE_TIMEOUT)
    if done.returncode in (126, 127):
        raise ZramError('denied')
    if done.returncode == EXIT_BUSY:
        raise ZramError('busy')
    if done.returncode == EXIT_INSTALL:
        raise ZramError('install-failed')
    if done.returncode != 0:
        text = (done.stderr or done.stdout or '').strip()
        raise ZramError('failed', text.splitlines()[-1][:200] if text else '')
    return {'ok': True}


def set_size(request: dict) -> dict:
    size = request.get('size')
    if not isinstance(size, str) or size not in SIZES:
        raise ZramError('invalid-size')
    current = status()
    if current['active'] and current['source'] == 'other':
        raise ZramError('not-ours')
    return apply(SIZES[size])


def turn_off(_request: dict) -> dict:
    current = status()
    if current['active'] and current['source'] == 'other':
        raise ZramError('not-ours')
    return apply('0')


OPERATIONS = {'status': lambda _request: status(), 'set': set_size, 'off': turn_off}


def handle(request: dict) -> dict:
    operation = OPERATIONS.get(request.get('operation') if isinstance(request, dict) else None)
    if operation is None:
        return {'ok': False, 'reason': 'unknown-operation'}
    try:
        return operation(request)
    except ZramError as error:
        reply = {'ok': False, 'reason': error.reason}
        if error.message:
            reply['message'] = error.message
        return reply


def main(argv: list[str]) -> int:
    line = argv[1] if len(argv) > 1 else sys.stdin.readline()
    try:
        request = json.loads(line or '{}')
    except json.JSONDecodeError:
        request = None
    print(json.dumps(handle(request) if isinstance(request, dict) else {'ok': False, 'reason': 'invalid-request'}))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
