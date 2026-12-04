#!/usr/bin/env python3
"""Read the Discord voice call through Discord's local RPC socket, for the Live Island.

Discord's desktop client listens on `$XDG_RUNTIME_DIR/discord-ipc-N` (also inside the Flatpak and
Snap runtime folders). This helper connects there with the user's own Discord application: voice
RPC (`rpc`, `rpc.voice.read`, `rpc.voice.write`) is granted by Discord only to the owner of an
application and the testers the owner adds, so every user registers their own application and
enters its client id in Settings. The Discord client is never modified and nothing is sent to
Discord's servers except the OAuth2 token exchange and refresh.

The helper runs while the shell wants voice state and talks JSON lines:

stdout, one event per line:
    {"event": "status", "status": "...", "reason": "..."}
        status is no-discord, connecting, needs-authorization, authorizing, ready or error;
        reason (for error) is invalid-client, denied, token, keyring or protocol.
    {"event": "user", "id": "..."}                     the signed-in Discord user
    {"event": "channel", "channel": {...} | null}      the voice channel joined, with its members
    {"event": "member", "op": "upsert" | "remove", "member": {...}}
    {"event": "speaking", "id": "...", "speaking": true | false}
    {"event": "settings", "mute": bool, "deaf": bool}

stdin, one command per line:
    {"cmd": "authorize"}                        ask Discord for permission (Discord shows a prompt)
    {"cmd": "store-secret", "value": "..."}     keep the application's client secret in the keyring
    {"cmd": "toggle-mute"} / {"cmd": "toggle-deaf"}
    {"cmd": "forget"}                           drop the saved token and client secret

The client secret and the tokens live in the desktop keyring (`pentad_secrets`, libsecret) and never
appear on stdout, in an argument list or in an error message.
"""
import argparse
import json
import os
import selectors
import socket
import struct
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

_HERE = os.path.dirname(os.path.abspath(__file__))
if _HERE not in sys.path:
    sys.path.append(_HERE)

try:
    import pentad_secrets as secrets
except ImportError:  # pragma: no cover - the helper ships next to pentad_secrets.py
    secrets = None

SECRET_REF = 'secret://pentad/discord/client-secret'
TOKEN_REF = 'secret://pentad/discord/token'
TOKEN_URL = 'https://discord.com/api/oauth2/token'
REDIRECT_URI = 'http://localhost'
SCOPES = ['rpc', 'rpc.voice.read', 'rpc.voice.write']
RETRY_SECONDS = 5
# Frame opcodes of the local RPC protocol.
OP_HANDSHAKE, OP_FRAME, OP_CLOSE, OP_PING, OP_PONG = 0, 1, 2, 3, 4
CHANNEL_EVENTS = ('VOICE_STATE_CREATE', 'VOICE_STATE_UPDATE', 'VOICE_STATE_DELETE', 'SPEAKING_START', 'SPEAKING_STOP')
# RPC error codes: 4006 not authenticated, 4009 invalid token, 5000 OAuth2 error (user cancelled).
TOKEN_ERRORS = (4006, 4009)


def socket_candidates(env=None):
    """Every place a Discord client may listen, most common first."""
    env = os.environ if env is None else env
    base = env.get('XDG_RUNTIME_DIR') or f'/run/user/{os.getuid()}'
    folders = [base, os.path.join(base, 'app/com.discordapp.Discord'), os.path.join(base, 'app/com.discordapp.DiscordCanary'),
               os.path.join(base, 'snap.discord'), os.path.join(base, 'snap.discord-canary'),
               os.path.join(base, '.flatpak/dev.vencord.Vesktop/xdg-run'), env.get('TMPDIR') or '/tmp']
    return [os.path.join(folder, f'discord-ipc-{n}') for folder in folders for n in range(10)]


def encode(op, payload):
    data = json.dumps(payload, separators=(',', ':')).encode('utf-8')
    return struct.pack('<II', op, len(data)) + data


class FrameReader:
    """Collects bytes from the socket and yields whole (op, payload) frames."""

    def __init__(self):
        self.buffer = b''

    def feed(self, data):
        self.buffer += data
        frames = []
        while len(self.buffer) >= 8:
            op, length = struct.unpack('<II', self.buffer[:8])
            if length > 4 * 1024 * 1024:
                raise ValueError('frame too large')
            if len(self.buffer) < 8 + length:
                break
            body = self.buffer[8:8 + length]
            self.buffer = self.buffer[8 + length:]
            try:
                payload = json.loads(body.decode('utf-8'))
            except ValueError:
                payload = None
            frames.append((op, payload))
        return frames


def member_from(state):
    """A VOICE_STATE_* payload or a channel's voice_states entry as a plain member record."""
    if not isinstance(state, dict):
        return None
    user = state.get('user') if isinstance(state.get('user'), dict) else {}
    voice = state.get('voice_state') if isinstance(state.get('voice_state'), dict) else {}
    user_id = str(user.get('id') or '')
    if not user_id:
        return None
    name = state.get('nick') or user.get('global_name') or user.get('username') or ''
    return {'id': user_id, 'name': str(name),
            'mute': bool(voice.get('mute') or voice.get('self_mute') or voice.get('suppress')),
            'deaf': bool(voice.get('deaf') or voice.get('self_deaf'))}


def channel_from(data):
    if not isinstance(data, dict) or not data.get('id'):
        return None
    members = [m for m in (member_from(s) for s in data.get('voice_states') or []) if m]
    return {'id': str(data['id']), 'name': str(data.get('name') or ''), 'guildId': str(data.get('guild_id') or ''),
            'members': members}


def exchange_token(fields, opener=urllib.request.urlopen):
    """POST to Discord's token endpoint; return the token record or raise ValueError."""
    body = urllib.parse.urlencode(fields).encode('ascii')
    request = urllib.request.Request(TOKEN_URL, data=body, method='POST', headers={
        'Content-Type': 'application/x-www-form-urlencoded', 'User-Agent': 'Pentad (Linux desktop shell)'})
    try:
        with opener(request, timeout=20) as response:
            reply = json.loads(response.read().decode('utf-8'))
    except urllib.error.HTTPError as error:
        raise ValueError('invalid-client' if error.code in (400, 401) else 'token') from None
    except (urllib.error.URLError, OSError, ValueError):
        raise ValueError('token') from None
    if not isinstance(reply, dict) or not reply.get('access_token'):
        raise ValueError('token')
    return {'access_token': reply['access_token'], 'refresh_token': reply.get('refresh_token', ''),
            'expires_at': int(time.time()) + int(reply.get('expires_in') or 0)}


class Keyring:
    """The client secret and token in libsecret; every failure is a quiet `None`."""

    def get(self, ref):
        if secrets is None:
            return None
        try:
            return secrets.lookup(ref)
        except secrets.SecretError:
            return None

    def put(self, ref, value):
        if secrets is None:
            return False
        try:
            secrets.store(ref, value)
            return True
        except secrets.SecretError:
            return False

    def drop(self, ref):
        if secrets is None:
            return
        try:
            secrets.clear(ref)
        except secrets.SecretError:
            pass


class Bridge:
    """One connection to the Discord client and the state of the call it reports."""

    def __init__(self, client_id, emit, keyring=None, exchange=exchange_token):
        self.client_id = client_id
        self.emit = emit
        self.keyring = keyring or Keyring()
        self.exchange = exchange
        self.sock = None
        self.reader = FrameReader()
        self.pending = {}
        self.channel_id = ''
        self.settings = {'mute': False, 'deaf': False}
        self.status = ''

    # -- output ----------------------------------------------------------------------------------
    def set_status(self, status, reason=''):
        if (status, reason) == self.status:
            return
        self.status = (status, reason)
        event = {'event': 'status', 'status': status}
        if reason:
            event['reason'] = reason
        self.emit(event)

    # -- socket ----------------------------------------------------------------------------------
    def connect(self, candidates=None):
        # A refused client id stays refused until the shell restarts the helper with another one.
        if self.status == ('error', 'invalid-client'):
            return False
        for path in candidates or socket_candidates():
            if not os.path.exists(path):
                continue
            sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                sock.connect(path)
            except OSError:
                sock.close()
                continue
            self.sock = sock
            self.reader = FrameReader()
            self.set_status('connecting')
            self.write(OP_HANDSHAKE, {'v': 1, 'client_id': self.client_id})
            return True
        self.set_status('no-discord')
        return False

    def disconnect(self):
        if self.sock is not None:
            try:
                self.sock.close()
            except OSError:
                pass
        self.sock = None
        self.pending = {}
        if self.channel_id:
            self.channel_id = ''
            self.emit({'event': 'channel', 'channel': None})

    def write(self, op, payload):
        if self.sock is None:
            return
        try:
            self.sock.sendall(encode(op, payload))
        except OSError:
            self.disconnect()
            self.set_status('no-discord')

    def command(self, cmd, args=None, evt=None, tag=''):
        nonce = str(uuid.uuid4())
        frame = {'cmd': cmd, 'nonce': nonce, 'args': args or {}}
        if evt:
            frame['evt'] = evt
        self.pending[nonce] = tag or cmd
        self.write(OP_FRAME, frame)

    def receive(self, data):
        for op, payload in self.reader.feed(data):
            if op == OP_PING:
                self.write(OP_PONG, payload)
            elif op == OP_CLOSE:
                code = payload.get('code') if isinstance(payload, dict) else 0
                self.disconnect()
                self.set_status('error', 'invalid-client' if code == 4000 else 'protocol')
            elif op == OP_FRAME and isinstance(payload, dict):
                self.frame(payload)

    # -- protocol --------------------------------------------------------------------------------
    def frame(self, frame):
        cmd, evt, data = frame.get('cmd'), frame.get('evt'), frame.get('data')
        tag = self.pending.pop(frame.get('nonce'), '') if frame.get('nonce') else ''
        if evt == 'ERROR':
            self.failed(tag or cmd, data if isinstance(data, dict) else {})
        elif cmd == 'DISPATCH':
            self.dispatch(evt, data if isinstance(data, dict) else {})
        elif cmd == 'AUTHORIZE':
            self.authorized(data if isinstance(data, dict) else {})
        elif cmd == 'AUTHENTICATE':
            self.authenticated(data if isinstance(data, dict) else {})
        elif cmd == 'GET_SELECTED_VOICE_CHANNEL':
            self.joined(data)
        elif cmd in ('GET_VOICE_SETTINGS', 'SET_VOICE_SETTINGS'):
            self.voice_settings(data if isinstance(data, dict) else {})

    def failed(self, cmd, data):
        code = data.get('code')
        if cmd == 'AUTHORIZE':
            self.set_status('needs-authorization' if code == 5000 else 'error', '' if code == 5000 else 'denied')
        elif cmd == 'AUTHENTICATE' or code in TOKEN_ERRORS:
            self.keyring.drop(TOKEN_REF)
            self.set_status('needs-authorization')
        elif cmd == 'TOKEN':
            self.set_status('error', 'token')

    def dispatch(self, evt, data):
        if evt == 'READY':
            self.start_session()
        elif evt == 'VOICE_CHANNEL_SELECT':
            if data.get('channel_id'):
                self.command('GET_SELECTED_VOICE_CHANNEL')
            else:
                self.joined(None)
        elif evt == 'VOICE_SETTINGS_UPDATE':
            self.voice_settings(data)
        elif evt in ('VOICE_STATE_CREATE', 'VOICE_STATE_UPDATE'):
            member = member_from(data)
            if member:
                self.emit({'event': 'member', 'op': 'upsert', 'member': member})
        elif evt == 'VOICE_STATE_DELETE':
            member = member_from(data)
            if member:
                self.emit({'event': 'member', 'op': 'remove', 'member': member})
        elif evt in ('SPEAKING_START', 'SPEAKING_STOP'):
            user_id = str(data.get('user_id') or '')
            if user_id:
                self.emit({'event': 'speaking', 'id': user_id, 'speaking': evt == 'SPEAKING_START'})

    def load_token(self):
        raw = self.keyring.get(TOKEN_REF)
        try:
            token = json.loads(raw) if raw else None
        except ValueError:
            token = None
        return token if isinstance(token, dict) and token.get('access_token') else None

    def start_session(self):
        token = self.load_token()
        if token and token.get('expires_at', 0) < time.time() + 60 and token.get('refresh_token'):
            token = self.refresh(token)
        if token:
            self.command('AUTHENTICATE', {'access_token': token['access_token']})
        else:
            self.set_status('needs-authorization')

    def token_fields(self, extra):
        fields = {'client_id': self.client_id, 'redirect_uri': REDIRECT_URI}
        secret = self.keyring.get(SECRET_REF)
        if secret:
            fields['client_secret'] = secret
        fields.update(extra)
        return fields

    def save(self, token):
        if not self.keyring.put(TOKEN_REF, json.dumps(token)):
            self.set_status('error', 'keyring')
            return False
        return True

    def refresh(self, token):
        try:
            fresh = self.exchange(self.token_fields({'grant_type': 'refresh_token', 'refresh_token': token['refresh_token']}))
        except ValueError:
            self.keyring.drop(TOKEN_REF)
            return None
        return fresh if self.save(fresh) else None

    def authorize(self):
        if self.sock is None:
            return
        self.set_status('authorizing')
        self.command('AUTHORIZE', {'client_id': self.client_id, 'scopes': SCOPES})

    def authorized(self, data):
        code = data.get('code')
        if not code:
            self.set_status('error', 'denied')
            return
        try:
            token = self.exchange(self.token_fields({'grant_type': 'authorization_code', 'code': code}))
        except ValueError as error:
            self.set_status('error', str(error) or 'token')
            return
        if self.save(token):
            self.command('AUTHENTICATE', {'access_token': token['access_token']})

    def authenticated(self, data):
        user = data.get('user') if isinstance(data.get('user'), dict) else {}
        if user.get('id'):
            self.emit({'event': 'user', 'id': str(user['id'])})
        self.set_status('ready')
        for evt in ('VOICE_CHANNEL_SELECT', 'VOICE_SETTINGS_UPDATE'):
            self.command('SUBSCRIBE', {}, evt=evt, tag='SUBSCRIBE')
        self.command('GET_VOICE_SETTINGS')
        self.command('GET_SELECTED_VOICE_CHANNEL')

    def joined(self, data):
        channel = channel_from(data)
        next_id = channel['id'] if channel else ''
        if self.channel_id and self.channel_id != next_id:
            for evt in CHANNEL_EVENTS:
                self.command('UNSUBSCRIBE', {'channel_id': self.channel_id}, evt=evt, tag='SUBSCRIBE')
        if next_id and next_id != self.channel_id:
            for evt in CHANNEL_EVENTS:
                self.command('SUBSCRIBE', {'channel_id': next_id}, evt=evt, tag='SUBSCRIBE')
        self.channel_id = next_id
        self.emit({'event': 'channel', 'channel': channel})

    def voice_settings(self, data):
        if 'mute' not in data and 'deaf' not in data:
            return
        self.settings = {'mute': bool(data.get('mute')), 'deaf': bool(data.get('deaf'))}
        self.emit({'event': 'settings', 'mute': self.settings['mute'], 'deaf': self.settings['deaf']})

    # -- commands from the shell -----------------------------------------------------------------
    def handle(self, line):
        try:
            message = json.loads(line)
        except ValueError:
            return
        if not isinstance(message, dict):
            return
        cmd = message.get('cmd')
        if cmd == 'authorize':
            self.authorize()
        elif cmd == 'store-secret':
            value = message.get('value')
            if isinstance(value, str) and value.strip() and not self.keyring.put(SECRET_REF, value.strip()):
                self.set_status('error', 'keyring')
        elif cmd == 'forget':
            self.keyring.drop(TOKEN_REF)
            self.keyring.drop(SECRET_REF)
            self.disconnect()
            self.status = ''
        elif cmd in ('toggle-mute', 'toggle-deaf') and self.status == ('ready', ''):
            key = 'mute' if cmd == 'toggle-mute' else 'deaf'
            self.command('SET_VOICE_SETTINGS', {key: not self.settings[key]})


def serve(client_id, stdin=sys.stdin, stdout=sys.stdout):
    def emit(event):
        stdout.write(json.dumps(event, separators=(',', ':')) + '\n')
        stdout.flush()

    bridge = Bridge(client_id, emit)
    selector = selectors.DefaultSelector()
    selector.register(stdin, selectors.EVENT_READ, 'stdin')
    registered = None
    next_try = 0.0
    while True:
        if bridge.sock is None and time.monotonic() >= next_try:
            bridge.connect()
            next_try = time.monotonic() + RETRY_SECONDS
        if bridge.sock is not registered:
            if registered is not None:
                try:
                    selector.unregister(registered)
                except (KeyError, ValueError):
                    pass
            if bridge.sock is not None:
                selector.register(bridge.sock, selectors.EVENT_READ, 'discord')
            registered = bridge.sock
        for key, _ in selector.select(timeout=1.0):
            if key.data == 'stdin':
                line = stdin.readline()
                if not line:
                    bridge.disconnect()
                    return 0
                bridge.handle(line)
            else:
                try:
                    data = bridge.sock.recv(65536) if bridge.sock else b''
                except OSError:
                    data = b''
                if not data:
                    bridge.disconnect()
                    bridge.set_status('no-discord')
                    next_try = time.monotonic() + RETRY_SECONDS
                    continue
                try:
                    bridge.receive(data)
                except ValueError:
                    bridge.disconnect()
                    bridge.set_status('error', 'protocol')


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--client-id', required=True)
    args = parser.parse_args(argv)
    if not args.client_id.isdigit():
        print(json.dumps({'event': 'status', 'status': 'error', 'reason': 'invalid-client'}), flush=True)
        return 2
    return serve(args.client_id)


if __name__ == '__main__':
    sys.exit(main())
