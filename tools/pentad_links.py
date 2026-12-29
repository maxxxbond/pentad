"""On-demand Tailscale CLI and local Syncthing REST adapter."""
import http.client
import ipaddress
import json
import os
import pwd
import re
import shutil
import stat
from pathlib import Path
import subprocess
import sys
from urllib.parse import quote, urlsplit
import xml.etree.ElementTree as ET


# This panel controls the ordinary host daemon, never the isolated launch-profile service.
TAIL_ACTIONS = {"up", "down", "exit", "start-service", "grant-operator"}
PERMISSION = re.compile(r"access denied|permission denied|not permitted|not authorized|operator", re.I)
LOGIN = re.compile(r"needs ?login|to authenticate|login required|https://login\.tailscale\.com/", re.I)
DAEMON = re.compile(r"failed to (?:connect|communicate).*tailscaled|tailscaled.*(?:not running|not found|connection refused)|(?:connect|dial).*tailscale.*no such file", re.I)


def as_text(value):
    return value.decode("utf-8", errors="replace") if isinstance(value, bytes) else value if isinstance(value, str) else ""


def call(argv, timeout=4):
    return subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                          timeout=timeout, check=False, env=dict(os.environ, LC_ALL="C"))


def trusted_program(name):
    """Fixed root-owned system executables only, not PATH overrides or writable parents."""
    for directory in ("/usr/bin", "/bin", "/usr/sbin", "/sbin"):
        try:
            path = (Path(directory) / name).resolve(strict=True)
            mode = path.stat()
            if not stat.S_ISREG(mode.st_mode) or not mode.st_mode & 0o111:
                continue
            if all(p.stat().st_uid == 0 and not p.stat().st_mode & 0o022 for p in (path, *path.parents)):
                return str(path)
        except OSError:
            continue
    return ""


def service_state():
    systemctl = trusted_program("systemctl")
    if not systemctl:
        return ""
    try:
        # Distinguish an installed inactive service from an absent/unsupported unit.
        result = call([systemctl, "show", "tailscaled.service", "--property=LoadState,ActiveState"], 3)
        fields = dict(line.split("=", 1) for line in as_text(result.stdout).splitlines() if "=" in line)
        if fields.get("LoadState") == "loaded":
            return fields.get("ActiveState", "")
    except (OSError, subprocess.SubprocessError):
        pass
    return ""


def auth_url(value):
    if not isinstance(value, str) or len(value) > 1024:
        return ""
    try:
        url = urlsplit(value)
        if (url.scheme == "https" and url.netloc == "login.tailscale.com" and
                url.path.startswith("/a/") and not url.fragment and not url.query and
                re.fullmatch(r"/a/[A-Za-z0-9._~-]+", url.path)):
            return value
    except ValueError:
        pass
    return ""


def preferred_ip(values):
    ips = []
    for value in values if isinstance(values, list) else []:
        try:
            if isinstance(value, str):
                ips.append(ipaddress.ip_address(value))
        except ValueError:
            pass
    return str(next((ip for ip in ips if ip.version == 4), ips[0] if ips else ""))


def status_from(raw):
    try:
        status = json.loads(raw)
    except (TypeError, ValueError):
        return None
    if not isinstance(status, dict) or not isinstance(status.get("BackendState"), str):
        return None
    peers = []
    for peer in (status.get("Peer") or {}).values() if isinstance(status.get("Peer"), dict) else []:
        if not isinstance(peer, dict):
            continue
        ip = preferred_ip(peer.get("TailscaleIPs"))
        if ip:
            name = peer.get("HostName")
            peers.append(dict(name=name[:120] if isinstance(name, str) and name else ip, ip=ip,
                              online=peer.get("Online") is True, exit=peer.get("ExitNodeOption") is True,
                              selected=peer.get("ExitNode") is True))
    me = status.get("Self") if isinstance(status.get("Self"), dict) else {}
    return dict(ok=True, state=status["BackendState"],
                ip=preferred_ip(status.get("TailscaleIPs")) or preferred_ip(me.get("TailscaleIPs")),
                peers=peers, authUrl=auth_url(status.get("AuthURL")))


def classify(result):
    msg = "\n".join((as_text(result.stderr), as_text(result.stdout)))
    if PERMISSION.search(msg):
        return "needs-operator"
    if LOGIN.search(msg):
        return "login-required"
    if DAEMON.search(msg):
        return "daemon-unavailable"
    return "failed"


def tail_status():
    if not shutil.which("tailscale"):
        return dict(ok=False, reason="not-installed")
    try:
        result = call(["tailscale", "status", "--json"])
    except subprocess.TimeoutExpired:
        return dict(ok=False, reason="timeout")
    except OSError:
        return dict(ok=False, reason="unavailable")
    # Important: stopped / logged-out daemons can emit complete JSON with a non-zero
    # status. The previous adapter used check=True and lost the whole panel.
    parsed = status_from(as_text(result.stdout))
    if parsed is not None:
        return parsed
    reason = classify(result)
    if reason in ("failed", "daemon-unavailable"):
        if service_state() in ("inactive", "failed"):
            return dict(ok=False, reason="daemon-stopped",
                        canStart=bool(trusted_program("pkexec") and trusted_program("systemctl")))
        if reason == "failed":
            reason = "invalid-status" if result.returncode == 0 else "daemon-unavailable"
    return dict(ok=False, reason=reason)


def operator_available():
    return bool(os.getuid() and trusted_program("pkexec") and trusted_program("tailscale"))


def tail_action(action, target):
    if action == "start-service":
        # Re-check the precise local unit immediately before requesting elevation.
        if service_state() not in ("inactive", "failed"):
            return "service-state-changed", ""
        pkexec, systemctl = trusted_program("pkexec"), trusted_program("systemctl")
        if not pkexec or not systemctl:
            return "no-polkit", ""
        argv = [pkexec, systemctl, "start", "tailscaled.service"]
    elif action == "grant-operator":
        # The button says this replaces the previous operator. No sudoers mutation,
        # no supplied user, no automatic elevation and no host/isolated route change.
        pkexec, tailscale_cmd = trusted_program("pkexec"), trusted_program("tailscale")
        if not pkexec or not tailscale_cmd or not os.getuid():
            return "no-polkit", ""
        try:
            user = pwd.getpwuid(os.getuid()).pw_name
        except KeyError:
            return "failed", ""
        argv = [pkexec, tailscale_cmd, "set", "--operator=" + user]
    elif action in ("up", "down"):
        argv = ["tailscale", action, "--timeout=10s"] if action == "up" else ["tailscale", action]
    elif action == "exit":
        if not isinstance(target, str):
            return "invalid-request", ""
        if target:
            try:
                target = str(ipaddress.ip_address(target))
            except ValueError:
                return "invalid-request", ""
            current = tail_status()
            if not current.get("ok") or current.get("state") != "Running" or not any(
                    peer["ip"] == target and (peer["exit"] or peer["selected"]) and
                    (peer["online"] or peer["selected"]) for peer in current.get("peers", [])):
                return "unknown-node", ""
        argv = ["tailscale", "set", "--exit-node=" + target]
    else:
        return "", ""
    privileged = action in ("start-service", "grant-operator")
    try:
        result = call(argv, 90 if privileged else 15 if action == "up" else 8)
    except subprocess.TimeoutExpired:
        return "timeout", ""
    except OSError:
        return "unavailable", ""
    if privileged and result.returncode in (126, 127):
        return "authorization-denied", ""
    reason = classify(result) if result.returncode else ""
    # No raw stderr or arbitrary URLs from CLI enter the shell state.
    url = ""
    if action == "up":
        match = re.search(r"https://login\.tailscale\.com/a/[A-Za-z0-9._~-]+(?=\s|$)",
                          "\n".join((as_text(result.stdout), as_text(result.stderr))))
        url = auth_url(match.group(0)) if match else ""
        if url:
            reason = "login-required"
    return reason, url


def tailscale(action, target):
    error, url = "", ""
    if action in TAIL_ACTIONS:
        error, url = tail_action(action, target)
    status = tail_status()
    # Read status even when a write failed, so a permission error does not turn a
    # healthy running tailnet into an empty panel.
    if url and status.get("state") == "NeedsLogin":
        status["authUrl"] = url
    if action == "up" and status.get("state") == "NeedsLogin" and not status.get("authUrl") and error in ("", "login-required", "timeout"):
        error = "login-link-unavailable"
    if error:
        status["actionError"] = error
    status["canGrant"] = bool(shutil.which("tailscale") and operator_available())
    return status


def config():
    custom = os.getenv('STCONFDIR') or os.getenv('STHOMEDIR')
    dirs = [Path(custom)] if custom else [
        Path(os.getenv('XDG_STATE_HOME') or Path.home() / '.local/state') / 'syncthing',
        Path(os.getenv('XDG_CONFIG_HOME') or Path.home() / '.config') / 'syncthing']
    path = next(p / 'config.xml' for p in dirs if (p / 'config.xml').is_file())
    gui = ET.parse(path).find('gui')
    url = urlsplit('http://' + gui.findtext('address'))
    if (url.hostname not in ('127.0.0.1', '::1', 'localhost') or not url.port
            or gui.get('tls') == 'true' or not gui.findtext('apikey')):
        raise ValueError
    return ('::1' if url.hostname == '::1' else '127.0.0.1', url.port, gui.findtext('apikey'))


def syncthing(action, target):
    host, port, key = config()

    def request(path, method='GET', body=None):
        # No proxy environment or redirects. The key stays in this process.
        client = http.client.HTTPConnection(host, port, timeout=2)
        try:
            client.request(method, '/rest/' + path, body, {'X-API-Key': key, 'Content-Type': 'application/json'})
            response = client.getresponse()
            if response.status not in (200, 204):
                raise ValueError
            data = response.read(4 * 1024 * 1024)
            return json.loads(data) if method == 'GET' else None
        finally:
            client.close()

    if action in ('pause', 'resume') and target:
        request('config/folders/' + quote(target, safe=''), 'PATCH', json.dumps({'paused': action == 'pause'}))
    connections = request('system/connections')['connections']
    devices = [dict(name=d.get('name') or d['deviceID'][:7], online=bool(connections[d['deviceID']].get('connected')))
               for d in request('config/devices') if d['deviceID'] in connections]
    folders = []
    for folder in request('config/folders'):
        identifier = folder['id']
        item = dict(id=identifier, name=folder.get('label') or identifier, paused=bool(folder.get('paused')))
        if not item['paused']:
            try:
                status = request('db/status?folder=' + quote(identifier, safe=''))
                total, need = status['globalBytes'], status['needBytes']
                item.update(error=bool(status.get('error') or status.get('pullErrors') or status['state'] == 'error'),
                            percent=max(0, min(100, int(100 * (total - need) / total))) if total else 100)
            except (OSError, ValueError, KeyError, http.client.HTTPException):
                item['error'] = True
        folders.append(item)
    return dict(ok=True, devices=devices, folders=folders)


def handle(req):
    reply = {}
    action = req.get('action', '')
    for name, read in [('tail', tailscale), ('sync', syncthing)]:
        try:
            reply[name] = read(action, req.get('target', ''))
        except Exception:
            reply[name] = {'ok': False}
    return reply


if __name__ == '__main__':
    print(json.dumps(handle(json.load(sys.stdin))))
