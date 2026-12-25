import importlib.util
import json
import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TOOL = ROOT / 'tools/pentad_game_limits.py'
SPEC = importlib.util.spec_from_file_location('pentad_game_limits', TOOL)
limits = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(limits)

BASE = '/user.slice/user-1000.slice/user@1000.service/'


def unit(name, slice_name='app.slice', state='active', quota='infinity', group=None):
    return dict(Id=name, ActiveState=state, Slice=slice_name, CPUQuotaPerSecUSec=quota,
                ControlGroup=f'{BASE}{slice_name}/{name}' if group is None else group)


# A systemctl that keeps its units in a JSON file.
FAKE = '''#!%s
import json, sys
path = %r
units = json.load(open(path))
args = sys.argv[2:]
if args[0] == 'show':
    names = [a for a in args[1:] if a.endswith('.service')]
    chosen = [u for u in units if names == ['*.service'] or u['Id'] in names]
    print('\\n\\n'.join('\\n'.join(f'{k}={v}' for k, v in u.items()) for u in chosen))
else:
    name, value = args[-2], args[-1].split('=')[1]
    for u in units:
        if u['Id'] == name:
            u['CPUQuotaPerSecUSec'] = f'{int(value[:-1]) * 10}ms' if value else 'infinity'
    json.dump(units, open(path, 'w'))
'''


class SelectionTest(unittest.TestCase):
    def test_only_background_services_are_limited(self):
        units = [unit('bot.service'), unit('sync.service', 'background.slice'), unit('job.service', state='activating'),
                 unit('foo@1.service', 'app-foo.slice'),
                 unit('pipewire.service', 'session.slice'), unit('easyeffects.service'), unit('sunshine.service'),
                 unit('app-steam@autostart.service'), unit('dbus-:1.2-org.example@0.service'), unit('term.scope'),
                 unit('own.service', quota='4s'), unit('off.service', state='inactive', group='')]
        self.assertEqual(limits.background(units), ['bot.service', 'sync.service', 'job.service', 'foo@1.service'])

    def test_the_unit_of_the_game_is_left_alone(self):
        units = [unit('launcher.service'), unit('launcher2.service')]
        self.assertEqual(limits.background(units, [f'{BASE}app.slice/launcher.service/game']), ['launcher2.service'])

    def test_share_of_the_processor(self):
        self.assertEqual([limits.quota(*n) for n in ((1, 5), (4, 10), (16, 10), (16, 50))], [20, 40, 160, 800])


class HoldTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.units = self.root / 'units.json'
        self.write([unit('bot.service'), unit('own.service', quota='4s')])
        fake = self.root / 'systemctl'
        fake.write_text(FAKE % (sys.executable, str(self.units)))
        fake.chmod(0o755)
        self.env = {**os.environ, 'PATH': f'{self.root}:{os.environ["PATH"]}', 'XDG_RUNTIME_DIR': str(self.root)}

    def write(self, units):
        self.units.write_text(json.dumps(units))

    def quotas(self):
        try:
            return {u['Id']: u['CPUQuotaPerSecUSec'] for u in json.loads(self.units.read_text())}
        except ValueError:  # the fake is writing
            return {}

    def wait_for(self, check):
        end = time.time() + 15
        while time.time() < end:
            if check(self.quotas()):
                return
            time.sleep(0.05)
        self.fail(f'gave up at {self.quotas()}')

    def start(self):
        process = subprocess.Popen([sys.executable, str(TOOL), 'hold', '0', '10'], env=self.env)
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)
        return process

    def test_limits_go_however_the_holder_ends(self):
        for number in (signal.SIGTERM, signal.SIGKILL):
            with self.subTest(signal=number):
                process = self.start()
                self.wait_for(lambda q: q.get('bot.service', 'infinity') != 'infinity')
                self.assertEqual(self.quotas()['own.service'], '4s')
                process.send_signal(number)
                process.wait(5)
                self.wait_for(lambda q: q.get('bot.service') == 'infinity')
                self.assertEqual(self.quotas()['own.service'], '4s')

    def test_the_next_game_waits_for_the_last_and_limits_again(self):
        first = self.start()
        self.wait_for(lambda q: q.get('bot.service', 'infinity') != 'infinity')
        self.start()
        first.terminate()
        self.wait_for(lambda q: q.get('bot.service') == 'infinity')
        self.wait_for(lambda q: q.get('bot.service', 'infinity') != 'infinity')

    def test_a_quota_changed_meanwhile_stays_and_a_leftover_goes(self):
        value = f'{limits.quota(os.cpu_count() or 1, 10) * 10}ms'
        self.write([unit('bot.service', quota='7s'), unit('left.service', quota=value)])
        with open(self.root / 'record', 'w+', encoding='utf-8') as record:
            json.dump({'bot.service': value, 'left.service': value, 'gone.service': value}, record)
            record.seek(0)
            call = lambda *a: limits.systemctl(*a, run=lambda c, **k: subprocess.run(c, **{**k, 'env': self.env}))
            held = limits.Limits(record, 100, call)
            held.restore()
            self.assertEqual(held.units, {})
        self.assertEqual(self.quotas(), {'bot.service': '7s', 'left.service': 'infinity'})


class GameCommandTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.state = self.root / 'pentad-game.state'

    def pentad(self, *args):
        result = subprocess.run(['sh', str(ROOT / 'scripts/pentad'), 'game', *args], capture_output=True, text=True, timeout=10,
                                env={'PATH': '/usr/bin:/bin', 'HOME': str(self.root), 'XDG_RUNTIME_DIR': str(self.root)})
        return result.returncode, result.stdout.strip()

    def test_status(self):
        dead = subprocess.Popen(['true'])
        dead.wait()
        for text, expected in ((None, (1, 'none')), (f'playing {os.getpid()}\n', (0, 'playing')), (f'open {os.getpid()}\n', (0, 'open')),
                               (f'none {os.getpid()}\n', (1, 'none')), (f'playing {dead.pid}\n', (1, 'none')),
                               ('playing\n', (1, 'none')), ('', (1, 'none')), (f'later {os.getpid()}\n', (1, 'none'))):
            with self.subTest(text=text):
                if text is not None:
                    self.state.write_text(text)
                self.assertEqual(self.pentad('status'), expected)

    def test_wait_returns_without_a_game_and_arguments_are_checked(self):
        self.assertEqual(self.pentad('wait'), (0, ''))
        self.assertEqual(self.pentad()[0], 2)
        self.assertEqual(self.pentad('stop')[0], 2)


if __name__ == '__main__':
    unittest.main()
