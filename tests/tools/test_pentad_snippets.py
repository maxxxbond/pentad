import importlib.util
import json
import os
from pathlib import Path
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import unittest

HELPER = Path(__file__).resolve().parents[2] / 'tools' / 'pentad_snippets.py'
spec = importlib.util.spec_from_file_location('pentad_snippets', HELPER)
snippets = importlib.util.module_from_spec(spec)
spec.loader.exec_module(snippets)

NORMAL, PASSWORD, PIN, TERMINAL = 0, 8, 9, 13


def field(before, after='', purpose=NORMAL, hint=0, active=True, selected=0):
    value = snippets.Field(active)
    value.text = before + after
    value.cursor = len(before.encode())
    value.anchor = value.cursor - selected
    value.purpose, value.hint = purpose, hint
    return value


class ExpanderTests(unittest.TestCase):
    def setUp(self):
        self.now = 0
        self.expander = snippets.Expander(lambda: self.now)
        self.expander.load([{'keyword': ';mail', 'text': 'me@example.com'}, {'keyword': ';é', 'text': 'x'}])

    def type(self, text, start='', after='', **options):
        self.expander.entered()
        found = [self.expander.update(field(start, after, **options))]
        for count in range(1, len(text) + 1):
            found.append(self.expander.update(field(start + text[:count], after, **options)))
        return [item for item in found if item]

    def test_expands_when_the_last_letter_is_typed(self):
        self.assertEqual(self.type('to ;mail'), [(';mail', 'me@example.com')])
        self.now += 1
        self.assertEqual(self.type(';mail', start='(', after=') end'), [(';mail', 'me@example.com')])
        self.now += 1
        self.assertEqual(self.type(';é'), [(';é', 'x')])

    def test_never_in_a_field_that_is_secret_or_does_not_say(self):
        for options in ({'purpose': PASSWORD}, {'purpose': PIN}, {'purpose': TERMINAL}, {'purpose': None}, {'purpose': 99},
                        {'hint': snippets.HINT_HIDDEN}, {'hint': snippets.HINT_SENSITIVE}, {'active': False}):
            self.assertEqual(self.type(';mail', **options), [], options)
        self.assertEqual(self.type(';mail', selected=2), [])

    def test_a_field_that_turns_secret_forgets_what_was_typed(self):
        self.expander.update(field(';mai'))
        self.assertIsNone(self.expander.update(field(';mai', purpose=PASSWORD)))
        self.assertIsNone(self.expander.previous)
        self.assertIsNone(self.expander.update(field(';mail')))

    def test_only_typing_counts(self):
        self.expander.update(field('', ';mail'))
        self.assertIsNone(self.expander.update(field(';mail')), 'the cursor moved to the end')
        self.expander.entered()
        self.assertIsNone(self.expander.update(field(';mail')), 'the field already held it')
        self.expander.update(field(';mailx'))
        self.assertIsNone(self.expander.update(field(';mail')), 'a letter was deleted')

    def test_the_keyword_stands_on_its_own(self):
        for start in ('a', '1', '_', ';'):
            self.assertEqual(self.type(';mail', start=start), [], start)

    def test_long_fields_report_a_moving_window(self):
        text = 'word ' * 300
        self.expander.update(field((text + ';mai')[-900:]))
        self.assertEqual(self.expander.update(field((text + ';mail')[-900:])), (';mail', 'me@example.com'))

    def test_the_inserted_text_does_not_expand_again(self):
        self.expander.load([{'keyword': ';a', 'text': ';b'}, {'keyword': ';b', 'text': ';a'}])
        self.assertEqual(self.type(';a'), [(';a', ';b')])
        self.expander.update(field(''))
        self.assertIsNone(self.expander.update(field(';b')))

    def test_load_drops_what_the_settings_would_refuse(self):
        self.expander.load([None, {}, {'keyword': 'mail', 'text': 'x'}, {'keyword': ';', 'text': 'x'}, {'keyword': ';a b', 'text': 'x'},
                            {'keyword': ';big', 'text': 'x' * 4001}, {'keyword': ';nul', 'text': '\0'}, {'keyword': ';ok', 'text': 'x'}])
        self.assertEqual(self.expander.snippets, {';ok': 'x'})
        self.expander.load('junk')
        self.assertEqual(self.expander.snippets, {})


class RivalTests(unittest.TestCase):
    def test_a_configured_or_running_input_method_wins(self):
        self.assertTrue(snippets.rival_configured({'XMODIFIERS': '@im=fcitx'}))
        self.assertTrue(snippets.rival_configured({'GTK_IM_MODULE': 'ibus'}))
        self.assertFalse(snippets.rival_configured({'GTK_IM_MODULE': 'wayland', 'QT_IM_MODULE': ''}))
        with tempfile.TemporaryDirectory() as proc:
            Path(proc, '12').mkdir()
            Path(proc, '12', 'comm').write_text('bash\n')
            self.assertFalse(snippets.rival_running(proc))
            Path(proc, '12', 'comm').write_text('fcitx5\n')
            self.assertTrue(snippets.rival_running(proc))


@unittest.skipIf(shutil.which('fcitx5') or shutil.which('fcitx') or snippets.rival_running(), 'an input method is installed')
class WaylandTests(unittest.TestCase):
    """The real helper against a small stand-in for the compositor's side of the socket."""

    def start(self, globals_):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        path = str(Path(self.directory.name, 'wayland-test'))
        server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.addCleanup(server.close)
        server.bind(path)
        server.listen(1)
        server.settimeout(5)
        self.helper = subprocess.Popen([sys.executable, '-I', str(HELPER)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                       text=True, env={'PATH': os.defpath, 'WAYLAND_DISPLAY': path})
        self.addCleanup(self.stop)
        self.helper.stdin.write(json.dumps({'snippets': [{'keyword': ';mail', 'text': 'zoë@example.com'}]}) + '\n')
        self.helper.stdin.flush()
        self.peer, _ = server.accept()
        self.peer.settimeout(5)
        self.addCleanup(self.peer.close)
        self.assertEqual([self.request()[:2] for _ in range(2)], [(1, 1), (1, 0)])
        for name, interface in enumerate(globals_, 1):
            self.event(2, 0, struct.pack('=I', name) + snippets.text_argument(interface) + struct.pack('=I', 1))
        self.event(3, 0, struct.pack('=I', 0))

    def stop(self):
        self.helper.kill()
        self.helper.wait()
        self.helper.stdin.close()
        self.helper.stdout.close()

    def exactly(self, size):
        data = b''
        while len(data) < size:
            part = self.peer.recv(size - len(data))
            self.assertTrue(part, 'the helper hung up')
            data += part
        return data

    def request(self):
        target, word = struct.unpack('=II', self.exactly(8))
        return target, word & 0xffff, self.exactly((word >> 16) - 8)

    def event(self, target, opcode, body=b''):
        self.peer.sendall(struct.pack('=II', target, (8 + len(body)) << 16 | opcode) + body)

    def report(self, text, purpose):
        size = len(text.encode())
        self.event(6, 2, snippets.text_argument(text) + struct.pack('=II', size, size))
        self.event(6, 4, struct.pack('=II', 0, purpose))
        self.event(6, 5)

    def test_replaces_the_keyword_and_leaves_a_password_alone(self):
        self.start(['wl_seat', 'zwp_input_method_manager_v2'])
        self.assertEqual([self.request()[:2] for _ in range(3)], [(2, 0), (2, 0), (5, 0)])
        self.assertEqual(json.loads(self.helper.stdout.readline()), {'status': 'ready'})
        for purpose in (PASSWORD, NORMAL):
            self.event(6, 0)
            for end in range(6):
                self.report(';mail'[:end], purpose)
        # The first thing the helper asks for is the ordinary field's: done number 12, not 6.
        done = struct.pack('=I', 12)
        self.assertEqual([self.request() for _ in range(4)], [
            (6, 2, struct.pack('=II', 5, 0)), (6, 3, done), (6, 0, snippets.text_argument('zoë@example.com')), (6, 3, done)])
        self.helper.stdin.close()
        self.assertEqual(self.helper.wait(5), 0)
        self.assertEqual(self.helper.stdout.read(), '', 'typed text is never printed')

    def test_says_when_the_seat_is_taken_or_the_desktop_cannot(self):
        self.start(['wl_seat', 'zwp_input_method_manager_v2'])
        self.event(6, 6)
        self.assertEqual(json.loads(self.helper.stdout.readline()), {'status': 'busy'})
        self.stop()
        self.start(['wl_seat'])
        self.assertEqual(json.loads(self.helper.stdout.readline()), {'status': 'unsupported'})


if __name__ == '__main__':
    unittest.main()
