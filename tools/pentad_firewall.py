#!/usr/bin/env python3
"""Read and change firewalld for Settings → Network → Firewall and the cards it blocks.

  status        {"operation": "status"}
  service       {"operation": "service", "service": "kdeconnect", "enabled": true}
  ports         {"operation": "ports", "ports": ["53317/tcp", "53317/udp"], "enabled": true}
  zone          {"operation": "zone", "zone": "home" | "public"}
  running       {"operation": "running", "enabled": true}
  reveal        {"operation": "reveal"}

One JSON request line on stdin, one JSON reply line on stdout.

Reads go through firewalld's D-Bus methods that need no password (busctl), `nmcli`, `ip` and
`systemctl` as the user, never through firewall-cmd (see `bus`). Changes need an
administrator, so firewalld and systemd ask polkit, and the desktop's polkit agent (Pentad's own
password dialog) asks for the password; nothing here runs sudo. A rule is changed both for now and
permanently, in the zone of the connection that carries the default route, so it survives a reboot
and applies at once. Rule changes use firewalld's own Python client (installed with firewalld) in
this one process, so polkit asks once for the whole change instead of once per firewall-cmd run;
without it they fall back to firewall-cmd.

`status` replies {"ok": true, "installed", "running", "enabled", "zone", "interface", "connection",
"rules": true, "services": [...], "ports": ["53317/tcp", ...], "available": [...]}; without firewalld it
replies {"ok": true, "installed": false}.

A read never asks for a password. firewalld's stock polkit policy (the "server" choice most
distributions keep) wants an administrator even to list a zone's services and ports, and a poll that
asked every 30 seconds would bury the desktop in password dialogs. So `status` first asks polkit,
without any dialog, whether it may read the rules; when not, it replies "rules": false and leaves the
lists out. `reveal` installs a polkit rule (RULE, the same file the packages ship) that lets the
active local user read the firewall's rules, as firewalld's own "desktop" policy does; changing them
still asks for the password.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

TIMEOUT = 8
# A write may wait on the polkit password dialog.
WRITE_TIMEOUT = 65
SERVICE = re.compile(r'^[a-z0-9][a-z0-9_.-]{0,63}$')
PORT = re.compile(r'^(\d{1,5})(?:-(\d{1,5}))?/(tcp|udp)$')
DEVICE = re.compile(r'^[A-Za-z0-9_.:@-]{1,32}$')
UUID = re.compile(r'^[0-9a-fA-F-]{8,64}$')
ZONES = ('home', 'public')
MAX_PORTS = 16
READ_ACTION = 'org.fedoraproject.FirewallD1.config.info'
RULE_PATH = '/etc/polkit-1/rules.d/49-pentad-firewall.rules'
# Keep equal to packaging/polkit/49-pentad-firewall.rules (a test checks).
RULE = """// Pentad: the signed-in user may read the firewall's rules (not change them), as firewalld's
// own desktop policy allows. Settings -> Network -> Firewall shows what is let in from this.
polkit.addRule(function(action, subject) {
    if (action.id == "org.fedoraproject.FirewallD1.config.info" && subject.local && subject.active) {
        return polkit.Result.YES;
    }
});
"""


class FirewallError(Exception):
    def __init__(self, reason: str, message: str = ''):
        super().__init__(reason)
        self.reason = reason
        self.message = message


def run(argv: list[str], timeout: int = TIMEOUT) -> subprocess.CompletedProcess:
    try:
        return subprocess.run(argv, capture_output=True, text=True, timeout=timeout, check=False)
    except FileNotFoundError as error:
        raise FirewallError('unavailable') from error
    except subprocess.TimeoutExpired as error:
        raise FirewallError('timeout') from error


def failure(done: subprocess.CompletedProcess) -> FirewallError:
    text = (done.stderr or done.stdout or '').strip()
    lowered = text.lower()
    if 'authoriz' in lowered or 'not_authorized' in lowered or 'access denied' in lowered or 'dismissed' in lowered:
        return FirewallError('denied')
    if 'not running' in lowered:
        return FirewallError('not-running')
    return FirewallError('failed', text.splitlines()[-1][:200] if text else '')


def firewall(*args: str, timeout: int = TIMEOUT) -> str:
    done = run(['firewall-cmd', *args], timeout)
    if done.returncode != 0:
        raise failure(done)
    return done.stdout.strip()


def words(text: str) -> list[str]:
    return [word for word in text.split() if word]


def split_terse(line: str) -> list[str]:
    """nmcli -g output: fields split by ':' with '\\:' kept inside a field."""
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


def default_device() -> str:
    """The interface of the default route, or '' when there is none."""
    done = run(['ip', '-j', 'route', 'show', 'default'])
    if done.returncode != 0:
        return ''
    try:
        routes = json.loads(done.stdout or '[]')
    except json.JSONDecodeError:
        return ''
    for route in routes if isinstance(routes, list) else []:
        device = route.get('dev') if isinstance(route, dict) else None
        if isinstance(device, str) and DEVICE.match(device):
            return device
    return ''


def connection_of(device: str) -> dict | None:
    """NetworkManager's active connection on the device: {"uuid", "name"}, or None without nmcli."""
    if not device or shutil.which('nmcli') is None:
        return None
    try:
        done = run(['nmcli', '-g', 'UUID,NAME,DEVICE', 'connection', 'show', '--active'])
    except FirewallError:
        return None
    if done.returncode != 0:
        return None
    for line in done.stdout.splitlines():
        fields = split_terse(line)
        if len(fields) >= 3 and fields[2] == device and UUID.match(fields[0]):
            return {'uuid': fields[0], 'name': fields[1]}
    return None


FIREWALLD = 'org.fedoraproject.FirewallD1'
ZONE_INTERFACE = FIREWALLD + '.zone'


def bus(interface: str, method: str, signature: str = '', *args: str):
    """One call to firewalld over D-Bus; the reply's values. Only methods firewalld's policy allows
    without a password are read this way: firewall-cmd itself reads a D-Bus property on start, which
    firewalld 2.5 guards with the "change the configuration" action, so every firewall-cmd run would
    open a password dialog."""
    argv = ['busctl', '--system', '--json=short', '--allow-interactive-authorization=no', 'call',
            FIREWALLD, '/org/fedoraproject/FirewallD1', interface, method]
    if signature:
        argv += [signature, *args]
    done = run(argv)
    if done.returncode != 0:
        text = (done.stderr or '').strip()
        if 'NotAuthorized' in text or 'Access denied' in text or 'Interactive authentication' in text:
            raise FirewallError('denied')
        raise FirewallError('failed', text.splitlines()[-1][:200] if text else '')
    try:
        return json.loads(done.stdout).get('data', [])
    except (ValueError, AttributeError) as error:
        raise FirewallError('failed') from error


def first(values, default=None):
    return values[0] if isinstance(values, list) and values else default


def is_running() -> bool:
    try:
        return run(['systemctl', 'is-active', 'firewalld.service']).stdout.strip() == 'active'
    except FirewallError:
        return False


def zone_of(device: str) -> str:
    if device:
        zone = first(bus(ZONE_INTERFACE, 'getZoneOfInterface', 's', device), '')
        if isinstance(zone, str) and SERVICE.match(zone):
            return zone
    zone = first(bus(FIREWALLD, 'getDefaultZone'), '')
    return zone if isinstance(zone, str) else ''


def available_services() -> list[str]:
    return [item for item in first(bus(FIREWALLD, 'listServices'), []) if isinstance(item, str)]


def enabled_at_boot() -> bool:
    try:
        done = run(['systemctl', 'is-enabled', 'firewalld.service'])
    except FirewallError:
        return False
    return done.stdout.strip() == 'enabled'


def can_read_rules() -> bool:
    """Whether firewalld would list a zone's rules for us without a password dialog."""
    if shutil.which('pkcheck') is None:
        return False
    try:
        done = run(['pkcheck', '--action-id', READ_ACTION, '--process', str(os.getpid())])
    except FirewallError:
        return False
    return done.returncode == 0


def status() -> dict:
    if shutil.which('firewall-cmd') is None:
        return {'ok': True, 'installed': False}
    if not is_running():
        return {'ok': True, 'installed': True, 'running': False, 'enabled': enabled_at_boot()}
    device = default_device()
    try:
        zone = zone_of(device)
    except FirewallError:
        # systemd says active but firewalld is not answering yet (starting or stopping).
        return {'ok': True, 'installed': True, 'running': False, 'enabled': enabled_at_boot()}
    connection = connection_of(device)
    reply = {
        'ok': True, 'installed': True, 'running': True, 'enabled': enabled_at_boot(),
        'zone': zone, 'interface': device,
        'connection': connection['name'] if connection else '',
        'available': available_services(),
        'rules': can_read_rules(),
    }
    if reply['rules'] and zone:
        reply['services'] = [item for item in first(bus(ZONE_INTERFACE, 'getServices', 's', zone), []) if isinstance(item, str)]
        pairs = first(bus(ZONE_INTERFACE, 'getPorts', 's', zone), [])
        ports = [f'{pair[0]}/{pair[1]}' for pair in pairs if isinstance(pair, list) and len(pair) == 2]
        reply['ports'] = [port for port in ports if PORT.match(port)]
    else:
        reply['rules'] = False
    return reply


def current_zone() -> str:
    if not is_running():
        raise FirewallError('not-running')
    return zone_of(default_device())


# Asking for the state a rule already has is not an error.
SETTLED = ('ALREADY_ENABLED', 'NOT_ENABLED')


def client():
    """firewalld's Python client, or None where it cannot be loaded."""
    try:
        from firewall.client import FirewallClient  # pylint: disable=import-outside-toplevel
        return FirewallClient()
    except Exception:  # noqa: BLE001 - any failure to load or connect means "use firewall-cmd"
        return None


def dbus_call(call) -> None:
    try:
        call()
    except Exception as error:  # noqa: BLE001 - dbus.DBusException without importing dbus here
        text = str(error)
        if any(word in text for word in SETTLED):
            return
        name = getattr(error, 'get_dbus_name', lambda: '')() or ''
        if 'NotAuthorized' in name or 'NotAuthorized' in text or 'AccessDenied' in name:
            raise FirewallError('denied') from error
        if 'NoReply' in name or 'Timeout' in name:
            raise FirewallError('timeout') from error
        raise FirewallError('failed', text.splitlines()[-1][:200] if text else '') from error


def change(zone: str, verb: str, flag: str, value: str, fw=None) -> None:
    """One rule for now and for good. firewall-cmd answers ALREADY_ENABLED/NOT_ENABLED with a warning
    and exit 0; the client raises them, and they are let through the same way."""
    if fw is not None:
        method = ('add' if verb == 'add' else 'remove') + ('Service' if flag == 'service' else 'Port')
        args = (value,) if flag == 'service' else tuple(value.split('/', 1))
        dbus_call(lambda: getattr(fw, method)(zone, *args))
        dbus_call(lambda: getattr(fw.config().getZoneByName(zone), method)(*args))
        return
    option = f'--{verb}-{flag}={value}'
    firewall(f'--zone={zone}', option, timeout=WRITE_TIMEOUT)
    firewall('--permanent', f'--zone={zone}', option, timeout=WRITE_TIMEOUT)


def valid_port(port: object) -> bool:
    if not isinstance(port, str):
        return False
    match = PORT.match(port)
    if not match:
        return False
    low = int(match.group(1))
    high = int(match.group(2) or low)
    return 1 <= low <= high <= 65535


def set_service(request: dict) -> dict:
    service = request.get('service')
    if not isinstance(service, str) or not SERVICE.match(service):
        raise FirewallError('invalid-service')
    zone = current_zone()
    if service not in available_services():
        raise FirewallError('unknown-service')
    change(zone, 'add' if request.get('enabled') is True else 'remove', 'service', service, client())
    return {'ok': True, 'zone': zone}


def set_ports(request: dict) -> dict:
    ports = request.get('ports')
    if not isinstance(ports, list) or not ports or len(ports) > MAX_PORTS or not all(valid_port(port) for port in ports):
        raise FirewallError('invalid-port')
    zone = current_zone()
    verb = 'add' if request.get('enabled') is True else 'remove'
    fw = client()
    for port in ports:
        change(zone, verb, 'port', port, fw)
    return {'ok': True, 'zone': zone}


def set_zone(request: dict) -> dict:
    zone = request.get('zone')
    if zone not in ZONES:
        raise FirewallError('invalid-zone')
    if not is_running():
        raise FirewallError('not-running')
    device = default_device()
    if not device:
        raise FirewallError('no-connection')
    connection = connection_of(device)
    # NetworkManager owns the zone of the interfaces it manages and hands it to firewalld whenever the
    # connection comes up; firewalld is told directly as well so the change applies now.
    if connection:
        done = run(['nmcli', 'connection', 'modify', connection['uuid'], 'connection.zone', zone], WRITE_TIMEOUT)
        if done.returncode != 0:
            raise failure(done)
    fw = client()
    if fw is not None:
        dbus_call(lambda: fw.changeZoneOfInterface(zone, device))
        if not connection:
            dbus_call(lambda: fw.config().getZoneByName(zone).addInterface(device))
        return {'ok': True, 'zone': zone}
    firewall(f'--zone={zone}', f'--change-interface={device}', timeout=WRITE_TIMEOUT)
    if not connection:
        firewall('--permanent', f'--zone={zone}', f'--change-interface={device}', timeout=WRITE_TIMEOUT)
    return {'ok': True, 'zone': zone}


def set_running(request: dict) -> dict:
    verb = 'enable' if request.get('enabled') is True else 'disable'
    # systemd asks polkit once per action (unit files, then the unit), so a plain systemctl would
    # show two password dialogs; one pkexec covers both.
    argv = ['systemctl', verb, '--now', 'firewalld.service']
    done = run((['pkexec'] if shutil.which('pkexec') else []) + argv, WRITE_TIMEOUT)
    if done.returncode in (126, 127) and shutil.which('pkexec'):
        raise FirewallError('denied')
    if done.returncode != 0:
        raise failure(done)
    return {'ok': True}


def reveal(_request: dict) -> dict:
    """Install RULE with one password, so reads stop needing one."""
    if shutil.which('pkexec') is None:
        raise FirewallError('unavailable')
    with tempfile.NamedTemporaryFile('w', suffix='.rules', delete=False) as handle:
        handle.write(RULE)
        source = handle.name
    try:
        os.chmod(source, 0o644)
        done = run(['pkexec', 'install', '-D', '-m', '0644', source, RULE_PATH], WRITE_TIMEOUT)
    finally:
        os.unlink(source)
    if done.returncode in (126, 127):
        raise FirewallError('denied')
    if done.returncode != 0:
        raise failure(done)
    return {'ok': True}


OPERATIONS = {'service': set_service, 'ports': set_ports, 'zone': set_zone, 'running': set_running, 'reveal': reveal}


def handle(request: dict) -> dict:
    operation = request.get('operation')
    if operation == 'status':
        return status()
    if operation not in OPERATIONS:
        raise FirewallError('unknown-operation')
    if shutil.which('firewall-cmd') is None:
        raise FirewallError('unavailable')
    return OPERATIONS[operation](request)


def main(argv: list[str]) -> int:
    try:
        line = sys.stdin.readline()
        request = json.loads(line) if line.strip() else {}
        if not isinstance(request, dict):
            raise FirewallError('invalid-request')
        if len(argv) > 1 and 'operation' not in request:
            request['operation'] = argv[1]
        reply = handle(request)
    except FirewallError as error:
        reply = {'ok': False, 'reason': error.reason}
        if error.message:
            reply['message'] = error.message
    except json.JSONDecodeError:
        reply = {'ok': False, 'reason': 'invalid-request'}
    sys.stdout.write(json.dumps(reply) + '\n')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
