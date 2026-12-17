#!/usr/bin/env python3
"""Private networks and a connection check for the control centre's network pages.

Reads one JSON request on stdin and prints one JSON reply.

- ``{"operation": "status"}``: Tailscale (this computer, its devices, exit nodes), Mullvad, NetBird and
  Cloudflare WARP. A provider whose program is not installed is ``null``; every one is optional.
- ``{"operation": "action", "provider": "tailscale", "action": "on" | "off" | "exit-node", "node": "<ip>"}``:
  switches a provider, or picks a Tailscale exit node (``""`` turns it off). A node must be one the
  status lists as an exit node.
- ``{"operation": "check"}``: the steps from the link to the internet, each with a state and a measure.
  It contacts only the router and the host NetworkManager already uses for its connectivity check.

Every program gets an argument array; nothing from a request reaches a shell.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

TAILSCALE_STATES = {'Running': 'running', 'Stopped': 'stopped', 'Starting': 'starting',
                    'NeedsLogin': 'needs-login', 'NeedsMachineAuth': 'needs-login'}
MAX_PEERS = 64
ZERO_TIME = '0001-01-01T00:00:00Z'
IP = re.compile(r'^[0-9a-fA-F:.]{2,45}$')
DENIED = re.compile(r'access denied|permission denied|not permitted|operator', re.I)
LOGIN = re.compile(r'https://login\.tailscale\.com|needs ?login|to authenticate, visit', re.I)
NM = ['nmcli', '-t', '-e', 'yes']


class Refuse(Exception):
    """A request this helper turns down; carries the reply's reason."""


def run(argv, timeout=8):
    # C locale: nmcli and the VPN clients translate their states otherwise.
    return subprocess.run(argv, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=timeout,
                          check=True, env=dict(os.environ, LC_ALL='C')).stdout


def have(program):
    return shutil.which(program) is not None


def text(value, limit=120):
    return value[:limit] if isinstance(value, str) else ''


# --- Tailscale -------------------------------------------------------------------------------------------

def peer_name(peer):
    host = text(peer.get('HostName'), 64)
    dns = text(peer.get('DNSName'), 255).split('.')[0]
    # Phones report "localhost" as their host name; the MagicDNS label is what the admin console shows.
    return dns if (not host or host == 'localhost') and dns else host or dns


def tailscale_from(data):
    if not isinstance(data, dict) or not isinstance(data.get('BackendState'), str):
        return None
    state = TAILSCALE_STATES.get(data['BackendState'], 'unknown')
    me = data.get('Self') if isinstance(data.get('Self'), dict) else {}
    tailnet = data.get('CurrentTailnet') if isinstance(data.get('CurrentTailnet'), dict) else {}
    peers, exit_node = [], ''
    for peer in (data.get('Peer') or {}).values() if isinstance(data.get('Peer'), dict) else []:
        if not isinstance(peer, dict):
            continue
        ips = [ip for ip in peer.get('TailscaleIPs') or [] if isinstance(ip, str) and IP.match(ip)]
        ipv4 = next((ip for ip in ips if '.' in ip), ips[0] if ips else '')
        seen = text(peer.get('LastSeen'), 40)
        item = dict(id=text(peer.get('ID'), 64) or peer_name(peer), name=peer_name(peer), os=text(peer.get('OS'), 24),
                    ip=ipv4, online=peer.get('Online') is True, direct=bool(text(peer.get('CurAddr'), 64)),
                    relay=text(peer.get('Relay'), 16), exitNode=peer.get('ExitNode') is True,
                    exitOption=peer.get('ExitNodeOption') is True, lastSeen='' if seen == ZERO_TIME else seen)
        if item['exitNode']:
            exit_node = ipv4
        peers.append(item)
    peers.sort(key=lambda item: (not item['online'], item['name'].lower()))
    ips = [ip for ip in me.get('TailscaleIPs') or [] if isinstance(ip, str) and IP.match(ip)]
    return dict(state=state, active=state == 'running', tailnet=text(tailnet.get('Name'), 120),
                name=peer_name(me), ip=next((ip for ip in ips if '.' in ip), ips[0] if ips else ''),
                exitNode=exit_node, peerCount=len(peers), online=sum(1 for item in peers if item['online']),
                peers=peers[:MAX_PEERS])


def tailscale():
    if not have('tailscale'):
        return None
    try:
        return tailscale_from(json.loads(run(['tailscale', 'status', '--json'])))
    except subprocess.CalledProcessError as error:
        # A stopped daemon still answers with JSON on stdout and a non-zero code on some versions.
        try:
            return tailscale_from(json.loads(error.stdout or ''))
        except ValueError:
            return dict(state='unavailable', active=False, tailnet='', name='', ip='', exitNode='', peerCount=0,
                        online=0, peers=[])
    except (ValueError, subprocess.TimeoutExpired, OSError):
        return None


# --- Mullvad, NetBird, Cloudflare WARP -----------------------------------------------------------------

def mullvad_from(raw):
    try:
        data = json.loads(raw)
    except ValueError:
        data = None
    if isinstance(data, dict) and isinstance(data.get('state'), str):
        details = data.get('details') if isinstance(data.get('details'), dict) else {}
        location = details.get('location') if isinstance(details.get('location'), dict) else {}
        state = data['state'].lower()
        return dict(state=state if state in ('connected', 'connecting', 'disconnected', 'disconnecting', 'error')
                    else 'unknown', active=state == 'connected', country=text(location.get('country'), 60),
                    city=text(location.get('city'), 60))
    first = raw.strip().splitlines()[0].strip().lower() if raw.strip() else ''
    state = next((word for word in ('disconnected', 'disconnecting', 'connecting', 'connected', 'blocked')
                  if first.startswith(word)), 'unknown')
    return dict(state=state, active=state == 'connected', country='', city='')


def mullvad():
    if not have('mullvad'):
        return None
    try:
        return mullvad_from(run(['mullvad', 'status', '--json']))
    except subprocess.CalledProcessError:
        try:
            return mullvad_from(run(['mullvad', 'status']))
        except (subprocess.SubprocessError, OSError):
            return dict(state='unavailable', active=False, country='', city='')
    except (subprocess.SubprocessError, OSError):
        return None


def netbird_from(raw):
    fields = {}
    for line in raw.splitlines():
        key, _, value = line.partition(':')
        if value:
            fields[key.strip().lower()] = value.strip()
    daemon = fields.get('daemon status', '').lower()
    management = fields.get('management', '').lower()
    if 'needslogin' in daemon.replace(' ', '') or 'needslogin' in raw.lower().replace(' ', ''):
        state = 'needs-login'
    elif management.startswith('connected'):
        state = 'connected'
    elif management or daemon:
        state = 'disconnected'
    else:
        state = 'unknown'
    peers = re.match(r'^(\d+)/(\d+)', fields.get('peers count', ''))
    return dict(state=state, active=state == 'connected', ip=fields.get('netbird ip', '').split('/')[0][:45],
                online=int(peers.group(1)) if peers else 0, peerCount=int(peers.group(2)) if peers else 0)


def netbird():
    if not have('netbird'):
        return None
    try:
        return netbird_from(run(['netbird', 'status']))
    except subprocess.CalledProcessError as error:
        return netbird_from((error.stdout or '') + '\n' + (error.stderr or ''))
    except (subprocess.SubprocessError, OSError):
        return None


def warp_from(raw):
    match = re.search(r'status update:\s*(\w+)', raw, re.I)
    word = match.group(1).lower() if match else ''
    state = word if word in ('connected', 'connecting', 'disconnected') else 'unknown'
    return dict(state=state, active=state == 'connected')


def warp():
    if not have('warp-cli'):
        return None
    for argv in (['warp-cli', '--accept-tos', 'status'], ['warp-cli', 'status']):
        try:
            return warp_from(run(argv))
        except subprocess.CalledProcessError:
            continue
        except (subprocess.SubprocessError, OSError):
            return None
    return dict(state='unavailable', active=False)


def status():
    return dict(ok=True, tailscale=tailscale(), mullvad=mullvad(), netbird=netbird(), warp=warp())


# --- actions --------------------------------------------------------------------------------------------

ACTIONS = {
    'tailscale': {'on': ['tailscale', 'up'], 'off': ['tailscale', 'down']},
    'mullvad': {'on': ['mullvad', 'connect'], 'off': ['mullvad', 'disconnect']},
    'netbird': {'on': ['netbird', 'up'], 'off': ['netbird', 'down']},
    'warp': {'on': ['warp-cli', '--accept-tos', 'connect'], 'off': ['warp-cli', '--accept-tos', 'disconnect']},
}


def failure(error):
    message = '\n'.join(part for part in (error.stderr, error.stdout) if part)
    if LOGIN.search(message):
        return 'login-required'
    if DENIED.search(message):
        return 'needs-operator'
    return 'failed'


def action(request):
    provider, verb = request.get('provider'), request.get('action')
    if provider not in ACTIONS or verb not in ('on', 'off', 'exit-node'):
        raise Refuse('invalid-request')
    if not have(ACTIONS[provider]['on'][0]):
        raise Refuse('unavailable')
    if verb == 'exit-node':
        node = request.get('node')
        if provider != 'tailscale' or not isinstance(node, str):
            raise Refuse('invalid-request')
        if node:
            current = tailscale() or {}
            if not any(peer['exitOption'] and peer['ip'] == node for peer in current.get('peers', [])):
                raise Refuse('unknown-node')
        argv = ['tailscale', 'set', '--exit-node=' + node]
    else:
        argv = ACTIONS[provider][verb]
    try:
        # `tailscale up` returns at once when the login is saved; with none it waits for a browser.
        run(argv, timeout=25)
    except subprocess.CalledProcessError as error:
        return dict(ok=False, reason=failure(error))
    except subprocess.TimeoutExpired:
        return dict(ok=False, reason='login-required' if provider == 'tailscale' and verb == 'on' else 'timeout')
    return dict(ok=True)


# --- check ----------------------------------------------------------------------------------------------

def split_terse(line):
    fields, current, escaped = [], '', False
    for char in line:
        if escaped:
            current += char
            escaped = False
        elif char == '\\':
            escaped = True
        elif char == ':':
            fields.append(current)
            current = ''
        else:
            current += char
    fields.append(current)
    return fields


def primary_device():
    """The connected Wi-Fi or Ethernet device that carries the default route, else the first connected one."""
    devices = [split_terse(line) for line in run(NM + ['-f', 'DEVICE,TYPE,STATE', 'device']).splitlines() if line]
    connected = [row[0] for row in devices if len(row) >= 3 and row[1] in ('wifi', 'ethernet')
                 and row[2].startswith('connected')]
    for name in connected:
        fields = device_fields(name)
        if fields.get('IP4.GATEWAY') or fields.get('IP6.GATEWAY'):
            return name, fields
    return (connected[0], device_fields(connected[0])) if connected else (None, {})


def device_fields(name):
    fields = {}
    for line in run(NM + ['-f', 'GENERAL.TYPE,IP4.GATEWAY,IP6.GATEWAY', 'device', 'show', name]).splitlines():
        key, _, value = line.partition(':')
        fields[key] = value.replace('\\:', ':')
    return fields


def ping_ms(address):
    try:
        output = run(['ping', '-n', '-c', '1', '-W', '1', address], timeout=4)
    except (subprocess.SubprocessError, OSError):
        return None
    match = re.search(r'time[=<]([0-9.]+)\s*ms', output)
    return round(float(match.group(1)), 1) if match else None


def check_host():
    """The host of NetworkManager's own connectivity check, or '' when that check is off."""
    try:
        output = run(['busctl', '--system', 'get-property', 'org.freedesktop.NetworkManager',
                      '/org/freedesktop/NetworkManager', 'org.freedesktop.NetworkManager', 'ConnectivityCheckUri'])
    except (subprocess.SubprocessError, OSError):
        return ''
    match = re.search(r'"[a-z]+://([A-Za-z0-9.-]{1,253})', output)
    return match.group(1) if match else ''


def link_step(name, kind, root):
    if kind == 'wifi':
        try:
            for line in run(NM + ['-f', 'IN-USE,SIGNAL,RATE', 'device', 'wifi', 'list', 'ifname', name,
                                  '--rescan', 'no']).splitlines():
                row = split_terse(line)
                if len(row) >= 3 and row[0] == '*':
                    rate = re.match(r'^(\d+)', row[2])
                    signal = int(row[1]) if row[1].isdigit() else None
                    return dict(id='link', kind='wifi', state='warn' if signal is not None and signal < 35 else 'ok',
                                rate=int(rate.group(1)) if rate else None, signal=signal)
        except (subprocess.SubprocessError, OSError):
            pass
        return dict(id='link', kind='wifi', state='ok', rate=None, signal=None)
    try:
        speed = int((Path(root) / 'sys/class/net' / name / 'speed').read_text().strip())
    except (OSError, ValueError):
        speed = None
    return dict(id='link', kind='ethernet', state='ok', rate=speed if speed and speed > 0 else None, signal=None)


def check(root='/'):
    steps = []
    try:
        name, fields = primary_device()
    except FileNotFoundError:
        raise Refuse('unavailable') from None
    if not name:
        return dict(ok=True, device='', steps=[dict(id='link', kind='', state='fail', rate=None, signal=None)])
    kind = 'wifi' if fields.get('GENERAL.TYPE') == 'wifi' else 'ethernet'
    steps.append(link_step(name, kind, root))
    gateway = fields.get('IP4.GATEWAY') or fields.get('IP6.GATEWAY') or ''
    if gateway and IP.match(gateway):
        ms = ping_ms(gateway)
        # Some routers drop ping; a missing answer is a warning, not a broken network.
        steps.append(dict(id='router', state='ok' if ms is not None else 'warn', ms=ms))
    else:
        steps.append(dict(id='router', state='fail', ms=None))
    host = check_host()
    if host:
        started = time.monotonic()
        try:
            run(['getent', 'ahosts', host], timeout=5)
            steps.append(dict(id='dns', state='ok', ms=round((time.monotonic() - started) * 1000)))
        except (subprocess.SubprocessError, OSError):
            steps.append(dict(id='dns', state='fail', ms=None))
    try:
        connectivity = run(['nmcli', 'networking', 'connectivity', 'check'], timeout=12).strip()
    except (subprocess.SubprocessError, OSError):
        connectivity = 'unknown'
    steps.append(dict(id='internet', connectivity=connectivity,
                      state={'full': 'ok', 'limited': 'warn', 'portal': 'warn'}.get(connectivity, 'fail')))
    current = tailscale()
    if current and current['active']:
        online = [peer for peer in current['peers'] if peer['online']]
        direct = sum(1 for peer in online if peer['direct'])
        steps.append(dict(id='tailscale', state='ok' if direct or not online else 'warn',
                          direct=direct, relayed=len(online) - direct))
    return dict(ok=True, device=name, steps=steps)


# --- entry ----------------------------------------------------------------------------------------------

def handle(request, root='/'):
    try:
        operation = request.get('operation')
        if operation == 'status':
            return status()
        if operation == 'action':
            return action(request)
        if operation == 'check':
            return check(root)
        raise Refuse('invalid-request')
    except Refuse as refusal:
        return dict(ok=False, reason=str(refusal))


def main(argv=None):
    argv = sys.argv if argv is None else argv
    root = argv[argv.index('--fs-root') + 1] if '--fs-root' in argv[:-1] else '/'
    try:
        raw = sys.stdin.buffer.read(16 * 1024 + 1)
        if len(raw) > 16 * 1024:
            raise ValueError('Request is too large')
        request = json.loads(raw)
        if not isinstance(request, dict):
            raise ValueError('Invalid request')
        result = handle(request, root)
    except subprocess.TimeoutExpired:
        result = dict(ok=False, reason='timeout')
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        result = dict(ok=False, reason='io', message=type(error).__name__)
    print(json.dumps(result, ensure_ascii=False))


if __name__ == '__main__':
    main()
