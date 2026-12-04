import importlib.util
import json
import os
import socket
import tempfile
import time
import unittest
from pathlib import Path

MODULE = Path(__file__).resolve().parents[2] / 'tools/pentad_discord.py'
SPEC = importlib.util.spec_from_file_location('pentad_discord', MODULE)
discord = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(discord)


class MemoryKeyring:
    def __init__(self, values=None):
        self.values = dict(values or {})

    def get(self, ref):
        return self.values.get(ref)

    def put(self, ref, value):
        self.values[ref] = value
        return True

    def drop(self, ref):
        self.values.pop(ref, None)


class FakeDiscord:
    """The Discord side of a socketpair: reads the helper's frames and answers like the client."""

    def __init__(self, sock):
        self.sock = sock
        self.reader = discord.FrameReader()
        self.sock.settimeout(1)

    def frames(self):
        out = []
        self.sock.setblocking(False)
        try:
            while True:
                data = self.sock.recv(65536)
                if not data:
                    break
                out.extend(self.reader.feed(data))
        except BlockingIOError:
            pass
        return out

    def send(self, payload, op=discord.OP_FRAME):
        self.sock.sendall(discord.encode(op, payload))


def channel(members):
    return {'id': '10', 'name': 'Squad', 'guild_id': '7', 'voice_states': [
        {'nick': nick, 'user': {'id': uid, 'username': f'user{uid}', 'global_name': None},
         'voice_state': {'mute': False, 'self_mute': muted, 'deaf': False, 'self_deaf': False}}
        for uid, nick, muted in members]}


class BridgeTest(unittest.TestCase):
    def setUp(self):
        self.events = []
        self.exchanged = []
        self.keyring = MemoryKeyring()

        def exchange(fields):
            self.exchanged.append(fields)
            return {'access_token': 'A', 'refresh_token': 'R', 'expires_at': int(time.time()) + 3600}

        self.bridge = discord.Bridge('123', self.events.append, keyring=self.keyring, exchange=exchange)
        ours, theirs = socket.socketpair()
        self.bridge.sock = ours
        self.discord = FakeDiscord(theirs)

    def tearDown(self):
        self.bridge.disconnect()
        self.discord.sock.close()

    def pump(self, payload, op=discord.OP_FRAME):
        self.bridge.receive(discord.encode(op, payload))
        return self.discord.frames()

    def statuses(self):
        return [e['status'] for e in self.events if e['event'] == 'status']

    def test_ready_without_token_waits_for_the_user(self):
        sent = self.pump({'cmd': 'DISPATCH', 'evt': 'READY', 'data': {}})
        self.assertEqual(sent, [])
        self.assertEqual(self.statuses(), ['needs-authorization'])

    def test_authorize_exchanges_the_code_and_keeps_the_token(self):
        self.keyring.put(discord.SECRET_REF, 'shh')
        self.pump({'cmd': 'DISPATCH', 'evt': 'READY', 'data': {}})
        self.bridge.handle('{"cmd":"authorize"}')
        (_, authorize), = self.discord.frames()
        self.assertEqual(authorize['cmd'], 'AUTHORIZE')
        self.assertEqual(authorize['args']['scopes'], ['rpc', 'rpc.voice.read', 'rpc.voice.write'])
        sent = self.pump({'cmd': 'AUTHORIZE', 'nonce': authorize['nonce'], 'data': {'code': 'C'}})
        self.assertEqual(self.exchanged[0]['code'], 'C')
        self.assertEqual(self.exchanged[0]['client_secret'], 'shh')
        self.assertEqual(sent[0][1]['cmd'], 'AUTHENTICATE')
        self.assertEqual(json.loads(self.keyring.get(discord.TOKEN_REF))['access_token'], 'A')
        self.assertNotIn('shh', json.dumps(self.events))

    def test_cancelled_prompt_goes_back_to_waiting(self):
        self.pump({'cmd': 'DISPATCH', 'evt': 'READY', 'data': {}})
        self.bridge.handle('{"cmd":"authorize"}')
        (_, authorize), = self.discord.frames()
        self.pump({'cmd': 'AUTHORIZE', 'evt': 'ERROR', 'nonce': authorize['nonce'], 'data': {'code': 5000}})
        self.assertEqual(self.statuses()[-1], 'needs-authorization')

    def test_a_session_reports_the_call(self):
        self.keyring.put(discord.TOKEN_REF, json.dumps({'access_token': 'A', 'refresh_token': 'R', 'expires_at': time.time() + 3600}))
        sent = self.pump({'cmd': 'DISPATCH', 'evt': 'READY', 'data': {}})
        self.assertEqual(sent[0][1]['args'], {'access_token': 'A'})
        sent = self.pump({'cmd': 'AUTHENTICATE', 'nonce': sent[0][1]['nonce'], 'data': {'user': {'id': '1'}}})
        self.assertEqual(self.statuses()[-1], 'ready')
        self.assertIn('GET_SELECTED_VOICE_CHANNEL', [f['cmd'] for _, f in sent])
        sent = self.pump({'cmd': 'GET_SELECTED_VOICE_CHANNEL', 'data': channel([('1', 'Me', False), ('2', 'Ada', True)])})
        self.assertEqual(sorted(f['evt'] for _, f in sent), sorted(discord.CHANNEL_EVENTS))
        joined = [e for e in self.events if e['event'] == 'channel'][-1]['channel']
        self.assertEqual(joined['name'], 'Squad')
        self.assertEqual([(m['name'], m['mute']) for m in joined['members']], [('Me', False), ('Ada', True)])
        self.pump({'cmd': 'DISPATCH', 'evt': 'SPEAKING_START', 'data': {'user_id': '2', 'channel_id': '10'}})
        self.assertEqual(self.events[-1], {'event': 'speaking', 'id': '2', 'speaking': True})
        self.pump({'cmd': 'DISPATCH', 'evt': 'VOICE_SETTINGS_UPDATE', 'data': {'mute': True, 'deaf': False}})
        self.bridge.handle('{"cmd":"toggle-mute"}')
        (_, toggle), = self.discord.frames()
        self.assertEqual((toggle['cmd'], toggle['args']), ('SET_VOICE_SETTINGS', {'mute': False}))
        sent = self.pump({'cmd': 'DISPATCH', 'evt': 'VOICE_CHANNEL_SELECT', 'data': {'channel_id': None}})
        self.assertEqual(self.events[-1], {'event': 'channel', 'channel': None})
        self.assertTrue(all(f['cmd'] == 'UNSUBSCRIBE' for _, f in sent))

    def test_a_rejected_token_is_dropped(self):
        self.keyring.put(discord.TOKEN_REF, json.dumps({'access_token': 'old', 'expires_at': time.time() + 3600}))
        sent = self.pump({'cmd': 'DISPATCH', 'evt': 'READY', 'data': {}})
        self.pump({'cmd': 'AUTHENTICATE', 'evt': 'ERROR', 'nonce': sent[0][1]['nonce'], 'data': {'code': 4009}})
        self.assertIsNone(self.keyring.get(discord.TOKEN_REF))
        self.assertEqual(self.statuses()[-1], 'needs-authorization')

    def test_an_expired_token_is_refreshed(self):
        self.keyring.put(discord.TOKEN_REF, json.dumps({'access_token': 'old', 'refresh_token': 'R', 'expires_at': 0}))
        sent = self.pump({'cmd': 'DISPATCH', 'evt': 'READY', 'data': {}})
        self.assertEqual(self.exchanged[0]['grant_type'], 'refresh_token')
        self.assertEqual(sent[0][1]['args'], {'access_token': 'A'})

    def test_ping_is_answered(self):
        sent = self.pump({'x': 1}, op=discord.OP_PING)
        self.assertEqual(sent, [(discord.OP_PONG, {'x': 1})])

    def test_invalid_client_stops_retrying(self):
        self.pump({'code': 4000, 'message': 'Invalid Client ID'}, op=discord.OP_CLOSE)
        self.assertEqual(self.events[-1], {'event': 'status', 'status': 'error', 'reason': 'invalid-client'})
        self.assertFalse(self.bridge.connect(candidates=['/nonexistent']))


class SocketTest(unittest.TestCase):
    def test_finds_the_first_listening_socket(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, 'discord-ipc-0')
            server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            server.bind(path)
            server.listen(1)
            events = []
            bridge = discord.Bridge('123', events.append, keyring=MemoryKeyring())
            self.assertTrue(bridge.connect(candidates=[os.path.join(folder, 'missing'), path]))
            conn, _ = server.accept()
            (op, hello), = discord.FrameReader().feed(conn.recv(4096))
            self.assertEqual((op, hello), (discord.OP_HANDSHAKE, {'v': 1, 'client_id': '123'}))
            bridge.disconnect()
            conn.close()
            server.close()

    def test_no_discord(self):
        events = []
        self.assertFalse(discord.Bridge('1', events.append, keyring=MemoryKeyring()).connect(candidates=['/nonexistent']))
        self.assertEqual(events, [{'event': 'status', 'status': 'no-discord'}])

    def test_candidates_cover_flatpak(self):
        paths = discord.socket_candidates({'XDG_RUNTIME_DIR': '/run/user/5'})
        self.assertIn('/run/user/5/discord-ipc-0', paths)
        self.assertIn('/run/user/5/app/com.discordapp.Discord/discord-ipc-0', paths)


if __name__ == '__main__':
    unittest.main()
