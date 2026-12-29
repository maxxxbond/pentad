"""Private per-desktop-entry rules. Re-read the store at launch, even after an external edit."""
import ipaddress
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlsplit

from pentad_files import read_document, write_document
import pentad_launch_context as Context

TAILSCALE_LAUNCHER = '/usr/local/libexec/pentad-tailscale-launch'


def tailscale_ready():
    return bool(shutil.which('sudo') and trusted_launcher()
                and TAILSCALE_NAMESPACE.exists()
                and TAILSCALE_SOCKET.is_socket())


TAILSCALE_NAMESPACE = Path('/run/netns/pentad-tailscale')
TAILSCALE_SOCKET = Path('/run/pentad-tailscale/tailscaled.sock')


def trusted_launcher():
    """Only recognize an executable, root-owned launcher through protected directories."""
    try:
        path = Path(TAILSCALE_LAUNCHER)
        for part in (path, *path.parents):
            info = part.lstat()
            if info.st_uid != 0 or info.st_mode & 0o022 or stat.S_ISLNK(info.st_mode):
                return False
        return path.is_file() and os.access(path, os.X_OK)
    except OSError:
        return False


def tailscale_diagnostics():
    """Non-interactive read-only readiness; never contact the ordinary daemon."""
    needed = ('tailscale', 'tailscaled', 'ip', 'nft', 'sudo')
    missing = [name for name in needed if not shutil.which(name)]
    if missing:
        return dict(reason='tailscale-dependencies', missing=missing)
    if not trusted_launcher():
        return dict(reason='tailscale-launcher')
    if not TAILSCALE_NAMESPACE.exists() or not TAILSCALE_SOCKET.is_socket():
        return dict(reason='tailscale-service')
    try:
        if os.path.samefile('/proc/self/ns/net', TAILSCALE_NAMESPACE):
            return dict(reason='tailscale-service')
    except OSError:
        return dict(reason='tailscale-service')
    # Listing authority does not invoke the launcher or prompt for a password.
    try:
        check = subprocess.run(['sudo', '-n', '-l', '--', TAILSCALE_LAUNCHER],
                               stdin=subprocess.DEVNULL, capture_output=True, timeout=2, check=False)
        if check.returncode:
            return dict(reason='tailscale-permission')
    except (OSError, subprocess.SubprocessError):
        return dict(reason='tailscale-permission')
    # A separate daemon may not permit a non-root status query. Its root
    # launcher still validates the configured exit node and kill switch at launch.
    try:
        check = subprocess.run(['tailscale', f'--socket={TAILSCALE_SOCKET}', 'status', '--json'],
                               stdin=subprocess.DEVNULL, capture_output=True, timeout=2, check=False)
        if check.returncode:
            return dict(reason='', exitVerified=False)
        status = json.loads(check.stdout)
        if status.get('BackendState') in ('NeedsLogin', 'NeedsMachineAuth'):
            return dict(reason='tailscale-enrollment')
        if status.get('BackendState') != 'Running':
            return dict(reason='tailscale-service')
        node = status.get('ExitNodeStatus') or {}
        if node.get('Online') is not True:
            return dict(reason='tailscale-exit-node')
        ips = sorted({str(ipaddress.ip_interface(ip).ip) for ip in node.get('TailscaleIPs', [])})
        if not ips:
            return dict(reason='tailscale-exit-node')
        return dict(reason='', exitVerified=True, exitIps=ips)
    except (OSError, ValueError, TypeError, AttributeError, subprocess.SubprocessError):
        return dict(reason='', exitVerified=False)





def validate_app(app):
    if not isinstance(app, str) or not re.fullmatch(r'[^/\x00-\x1f]+\.desktop', app) or len(app) > 512:
        raise ValueError


def validate(app, rule):
    validate_app(app)
    target = rule['target']
    if not isinstance(target, str) or len(target) > 4096:
        raise ValueError
    if not target or target != target.strip() or any(ord(c) < 32 for c in target):
        raise ValueError
    if rule['kind'] == 'wireguard':
        if not Path(target).is_absolute() or not target.endswith('.conf'):
            raise ValueError
    elif rule['kind'] == 'proxy':
        url = urlsplit(target)
        if (url.scheme not in ('http', 'socks5', 'socks5h') or not url.hostname or not url.port
                or url.username is not None or url.path or url.fragment or url.query
                or any(c.isspace() or c in '\\?#' for c in target)):
            raise ValueError
    elif rule['kind'] == 'tailscale':
        if not re.fullmatch(r'[0-9a-fA-F:.]+', target):
            raise ValueError
        ipaddress.ip_address(target)
    else:
        raise ValueError


def spawn(argv, cwd, env):
    return subprocess.Popen(argv, cwd=cwd or None, env=env, stdin=subprocess.DEVNULL,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


def isolated(target, argv, cwd, env, *, strict=False, app_env=None):
    if not (Path(target).is_file() and Path('/run/vopono.sock').is_socket()
            and shutil.which('vopono') and shutil.which('ip')):
        return False
    # vopono takes one command string. Only a generated path goes there. Desktop file
    # arguments travel as JSON in a private directory and never through a shell.
    with tempfile.TemporaryDirectory(prefix='pentad-wg-', dir='/tmp') as tmp:
        base = Path(tmp)
        (base / 'run.py').symlink_to(Path(__file__).with_name('pentad_tunnel.py').resolve())
        request = dict(argv=argv, cwd=cwd, uid=os.getuid(),
                       namespace=os.readlink('/proc/self/ns/net'), strict=strict)
        if app_env is not None:
            request['env'] = app_env
        (base / 'request').write_text(json.dumps(request))
        child = spawn(['vopono', 'exec', '--custom', target, '--protocol', 'wireguard',
                       f'python3 -I {base}/run.py'], None, env)
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            if (base / 'started').exists():
                return True
            if child.poll() is not None:
                return False
            time.sleep(.05)
        child.terminate()
        try:
            child.wait(timeout=1)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()
        return False


def profile_id(value):
    if not isinstance(value, str) or not re.fullmatch(r'[A-Za-z0-9_-]{1,64}', value) or value in ('__proto__', 'constructor', 'prototype'):
        raise ValueError
    return value


def validate_profile(key, profile):
    profile_id(key)
    if not isinstance(profile, dict) or set(profile) != {'name', 'kind', 'target'}:
        raise ValueError
    name = profile['name']
    if (not isinstance(name, str) or not 1 <= len(name) <= 80 or name.strip() != name
            or any(ord(c) < 32 or ord(c) == 127 for c in name)):
        raise ValueError
    kind, target = profile['kind'], profile['target']
    if kind == 'sandbox':
        if target != '':
            raise ValueError
    elif kind == 'vm':
        if not isinstance(target, str) or not re.fullmatch(r'[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}', target):
            raise ValueError
    else:
        validate('profile.desktop', profile)


def wireguard_ready():
    return bool(shutil.which('vopono') and shutil.which('ip') and Path('/run/vopono.sock').is_socket())


def profile_status(profile, vpn_ready, tail_ready, sandbox_ready, running_vms):
    kind, target = profile['kind'], profile['target']
    if kind == 'proxy':
        return dict(ready=True, reason='proxy')
    if kind == 'wireguard':
        ready = vpn_ready and Path(target).is_file()
        return dict(ready=ready, reason='' if ready else 'tunnel')
    if kind == 'tailscale':
        # The root launcher checks the actual active exit node at launch, without changing it.
        reason = tail_ready.get('reason') or ''
        if not reason and tail_ready.get('exitVerified') and str(ipaddress.ip_address(target)) not in tail_ready.get('exitIps', []):
            reason = 'tailscale-exit-node-mismatch'
        return dict(ready=not reason, reason=reason, exitVerified=tail_ready.get('exitVerified') is True)
    if kind == 'sandbox':
        return dict(ready=sandbox_ready, reason='' if sandbox_ready else 'sandbox-unavailable')
    ready = running_vms is not None and target in running_vms
    return dict(ready=ready, reason='' if ready else 'vm-unavailable' if running_vms is None else 'vm-not-running')


def profile_selection(req, doc, revision):
    if not doc['experimental']:
        return None, 'experimental-disabled'
    key = profile_id(req['profileId'])
    if key not in doc['profiles']:
        return None, 'profile-missing'
    if 'profileRevision' not in req or revision != req['profileRevision']:
        return None, 'profile-stale'
    return doc['profiles'][key], ''


def launch(req, rules, override=None):
    app = req['app']
    validate_app(app)
    if override is None and app not in rules:
        if 'separateBrowser' in req:
            return {'ok': False, 'reason': 'unsupported'}
        return {'ok': True, 'standard': True}
    argv = req.get('argv')
    if not argv or not isinstance(argv, list) or not all(isinstance(s, str) for s in argv) or req.get('terminal'):
        return {'ok': False, 'reason': 'unsupported'}
    rule = override if override is not None else rules[app]
    separate = req.get('separateBrowser', False)
    if not isinstance(separate, bool):
        return {'ok': False, 'reason': 'unsupported'}
    browser = None
    if override is not None:
        if rule['kind'] == 'vm':
            return {'ok': False, 'reason': 'unsupported'}
        if separate:
            # This exception to the running-app guard is allowed only for a
            # positively recognized native browser with a new explicit profile.
            if rule['kind'] not in ('wireguard', 'tailscale'):
                return {'ok': False, 'reason': 'unsupported'}
            browser = Context.browser_for(app, argv, req.get('cwd'))
            if not browser:
                return {'ok': False, 'reason': 'browser-unavailable'}
        else:
            try:
                argv = Context.native_command(argv, req.get('cwd'))
            except (ValueError, OSError):
                return {'ok': False, 'reason': 'unsupported'}
            problem = Context.process_state(app, argv)
            if problem:
                return {'ok': False, 'reason': problem}
    elif separate:
        return {'ok': False, 'reason': 'unsupported'}
    target = rule['target']
    env = os.environ.copy()
    for key in list(env):
        if key.lower() in ('http_proxy', 'https_proxy', 'all_proxy', 'no_proxy', 'ftp_proxy'):
            del env[key]
    cwd = req.get('cwd')
    control_env = env
    if browser is not None:
        if not Context.wayland_socket(env):
            return {'ok': False, 'reason': 'browser-unavailable'}
        if rule['kind'] == 'wireguard' and not (wireguard_ready() and Path(target).is_file()):
            return {'ok': False, 'reason': 'tunnel'}
        if rule['kind'] == 'tailscale' and not tailscale_ready():
            return {'ok': False, 'reason': 'tailscale-profile'}
        try:
            argv, cwd, env = Context.browser_instance(browser, env)
        except OSError:
            return {'ok': False, 'reason': 'browser-unavailable'}
    if rule['kind'] == 'sandbox':
        if not Context.sandbox_ready(env):
            return {'ok': False, 'reason': 'sandbox-unavailable'}
        if not (Path(argv[0]).is_relative_to('/usr') or Path(argv[0]).is_relative_to('/opt')):
            return {'ok': False, 'reason': 'unsupported'}
        return {'ok': Context.launch_sandbox(argv, env), 'reason': 'sandbox'}
    if override is not None and rule['kind'] in ('wireguard', 'tailscale'):
        env = Context.tunnel_environment(env)
    if rule['kind'] == 'wireguard':
        try:
            if browser is not None:
                # The vopono control process needs the user's configured HOME.
                # Apply the fresh browser HOME only after entering the tunnel.
                ok = isolated(target, argv, cwd, Context.tunnel_environment(control_env),
                              strict=True, app_env=env)
            else:
                ok = isolated(target, argv, cwd, env, strict=override is not None)
            return {'ok': ok, 'reason': 'tunnel'}
        except (OSError, ValueError, subprocess.SubprocessError):
            return {'ok': False, 'reason': 'tunnel'}
    if rule['kind'] == 'tailscale':
        if not tailscale_ready():
            return {'ok': False, 'reason': 'tailscale-profile'}
        try:
            result = subprocess.run(['sudo', '-n', '--', TAILSCALE_LAUNCHER], text=True,
                                    input=json.dumps(dict(target=target, argv=argv, cwd=cwd, env=env)),
                                    capture_output=True, timeout=15, check=True)
            if result.stdout.strip() == 'started':
                return {'ok': True}
            if result.stdout.strip() == 'exit-node':
                return {'ok': False, 'reason': 'tailscale-exit-node'}
        except (OSError, subprocess.SubprocessError):
            pass
        return {'ok': False, 'reason': 'tailscale-profile'}
    for key in ('http_proxy', 'https_proxy', 'all_proxy'):
        env[key] = env[key.upper()] = target
    try:
        spawn(argv, cwd, env)
        return {'ok': True}
    except OSError:
        return {'ok': False, 'reason': 'proxy'}


def handle(req):
    root = req['root']
    record = read_document(root, 'app-routes')
    doc = json.loads(record['text']) if 'text' in record else {'version': 1, 'tray': False, 'rules': {}}
    if doc['version'] != 1 or not isinstance(doc['tray'], bool):
        raise ValueError
    rules = doc['rules']
    doc.setdefault('experimental', False)
    doc.setdefault('profiles', {})
    profiles = doc['profiles']
    if not isinstance(doc['experimental'], bool) or not isinstance(profiles, dict) or len(profiles) > 64:
        raise ValueError
    for key, profile in profiles.items():
        validate_profile(key, profile)
    for app, rule in rules.items():
        validate(app, rule)
    op = req['operation']
    if op == 'launch':
        if 'profileId' not in req:
            return launch(req, rules)
        profile, reason = profile_selection(req, doc, record['revision'])
        return {'ok': False, 'reason': reason} if reason else launch(req, rules, override=profile)
    if op == 'launch-vm':
        profile, reason = profile_selection(req, doc, record['revision'])
        if reason:
            return {'ok': False, 'reason': reason}
        if profile['kind'] != 'vm':
            return {'ok': False, 'reason': 'unsupported'}
        return Context.launch_vm(profile['target'], spawn)
    if op == 'save':
        if 'experimental' in req:
            if not isinstance(req['experimental'], bool):
                raise ValueError
            doc['experimental'] = req['experimental']
        elif 'profileId' in req:
            key = profile_id(req['profileId'])
            if req['profile'] is None:
                profiles.pop(key, None)
            else:
                validate_profile(key, req['profile'])
                if key not in profiles and len(profiles) >= 64:
                    raise ValueError
                profiles[key] = req['profile']
        elif 'tray' in req:
            if not isinstance(req['tray'], bool):
                raise ValueError
            doc['tray'] = req['tray']
        elif req.get('rule') is None:
            rules.pop(req['app'], None)
        else:
            validate(req['app'], req['rule'])
            rules[req['app']] = req['rule']
        record = write_document(root, 'app-routes', json.dumps(doc, indent=2) + '\n', req['revision'])
    elif op != 'read':
        raise ValueError
    tail_ready = tailscale_diagnostics()
    vpn_ready = wireguard_ready()
    sandbox_ready = Context.sandbox_ready(os.environ)
    vm_ready = Context.vm_ready()
    running_vms = Context.running_vms() if vm_ready and any(p['kind'] == 'vm' for p in profiles.values()) else None
    return dict(ok=True, revision=record['revision'], rules=rules, tray=doc['tray'],
                experimental=doc['experimental'], profiles=profiles,
                profileStatus={key: profile_status(profile, vpn_ready, tail_ready, sandbox_ready, running_vms)
                               for key, profile in profiles.items()},
                tailscaleReady=not tail_ready.get("reason"), tailscaleSetup=tail_ready, vpnReady=vpn_ready, sandboxReady=sandbox_ready, vmReady=vm_ready,
                browserSupport=Context.browser_support() if doc['experimental'] and Context.wayland_socket(os.environ) else {})


if __name__ == '__main__':
    try:
        print(json.dumps(handle(json.load(sys.stdin))))
    except Exception:
        print('{"ok":false,"reason":"route"}')
