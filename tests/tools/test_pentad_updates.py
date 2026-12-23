import importlib.util
import io
import json
import subprocess
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import patch

MODULE = Path(__file__).resolve().parents[2] / 'tools/pentad_updates.py'
SPEC = importlib.util.spec_from_file_location('pentad_updates', MODULE)
updates = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(updates)

FEED = """<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0"><channel>
<item><title>Old news</title><link>https://archlinux.org/news/old/</link><pubDate>Mon, 01 Sep 2025 10:00:00 +0000</pubDate></item>
<item><title>New manual step</title><link>https://archlinux.org/news/new/</link><pubDate>Tue, 25 Nov 2025 10:00:00 +0000</pubDate></item>
<item><title>Elsewhere</title><link>https://example.com/x</link><pubDate>Tue, 25 Nov 2025 10:00:00 +0000</pubDate></item>
</channel></rss>"""


def run(request):
    with patch('sys.stdin', io.StringIO(json.dumps(request) + '\n')), \
            patch('sys.stdout', new_callable=io.StringIO) as out:
        updates.main(['pentad_updates.py'])
    return json.loads(out.getvalue())


def which(*present):
    return lambda name: f'/usr/bin/{name}' if name in present else None


def fake_run(table):
    def runner(argv, timeout=updates.CHECK_TIMEOUT):
        code, out = table[argv[0]]
        return subprocess.CompletedProcess(argv, code, out, '')
    return runner


class UpdatesTests(unittest.TestCase):
    def test_parses_update_lines_and_ignored_markers(self):
        text = 'linux 6.1-1 -> 6.2-1\nmesa 1:1-1 -> 1:2-1 [ignored]\nnot a line\n'
        self.assertEqual(updates.parse_lines(text, 'repo'), [
            {'name': 'linux', 'from': '6.1-1', 'to': '6.2-1', 'source': 'repo'},
            {'name': 'mesa', 'from': '1:1-1', 'to': '1:2-1', 'source': 'repo'}])

    def test_without_checkupdates_it_is_unavailable(self):
        with patch.object(updates.shutil, 'which', which()):
            self.assertEqual(run({'operation': 'check'}), {'ok': False, 'reason': 'unavailable'})

    def test_check_merges_sources_and_reads_exit_codes(self):
        table = {'checkupdates': (0, 'linux 1-1 -> 2-1\n'), 'paru': (0, 'foo-git r1-1 -> r2-1\n'),
                 'flatpak': (0, 'org.gimp.GIMP\t3.2.0\n')}
        with patch.object(updates.shutil, 'which', which('checkupdates', 'paru', 'flatpak')), \
                patch.object(updates, 'run', fake_run(table)), patch.object(updates, 'last_upgrade', lambda: None):
            reply = run({'operation': 'check'})
        self.assertTrue(reply['ok'])
        self.assertEqual([(item['name'], item['source']) for item in reply['packages']],
                         [('linux', 'repo'), ('foo-git', 'aur'), ('org.gimp.GIMP', 'flatpak')])
        self.assertEqual(reply['upgrader'], 'paru')
        self.assertEqual(reply['news'], [])
        table['checkupdates'] = (2, '')
        with patch.object(updates.shutil, 'which', which('checkupdates')), \
                patch.object(updates, 'run', fake_run(table)), patch.object(updates, 'last_upgrade', lambda: None):
            self.assertEqual(run({'operation': 'check'})['packages'], [])
        table['checkupdates'] = (1, '')
        with patch.object(updates.shutil, 'which', which('checkupdates')), patch.object(updates, 'run', fake_run(table)):
            self.assertEqual(run({'operation': 'check'}), {'ok': False, 'reason': 'failed'})

    def test_news_since_last_upgrade_only_from_archlinux_org(self):
        since = datetime(2025, 11, 1, tzinfo=timezone.utc)
        self.assertEqual([item['title'] for item in updates.parse_news(FEED, since)], ['New manual step'])
        self.assertEqual(len(updates.parse_news(FEED, None)), 2)
        with self.assertRaises(updates.UpdatesError):
            updates.parse_news('<not xml', since)

    def test_news_failure_does_not_fail_the_check(self):
        def offline():
            raise updates.UpdatesError('network')
        with patch.object(updates.shutil, 'which', which('checkupdates')), \
                patch.object(updates, 'run', fake_run({'checkupdates': (2, '')})), \
                patch.object(updates, 'fetch_news', offline), patch.object(updates, 'last_upgrade', lambda: None):
            reply = run({'operation': 'check', 'news': True})
        self.assertTrue(reply['ok'])
        self.assertEqual(reply['newsReason'], 'network')

    def test_last_upgrade_reads_the_newest_full_upgrade(self):
        log = ('[2025-10-01T09:00:00+0200] [PACMAN] starting full system upgrade\n'
               '[2025-11-20T21:15:03+0100] [PACMAN] starting full system upgrade\n'
               '[2025-11-21T08:00:00+0100] [PACMAN] Running \'pacman -S foo\'\n')
        with tempfile.NamedTemporaryFile('w', delete=False) as handle:
            handle.write(log)
        stamp = updates.last_upgrade(handle.name)
        Path(handle.name).unlink()
        self.assertEqual(stamp.astimezone(timezone.utc), datetime(2025, 11, 20, 20, 15, 3, tzinfo=timezone.utc))
        self.assertIsNone(updates.last_upgrade('/nonexistent/pacman.log'))

    def test_upgrade_opens_a_terminal_with_the_aur_helper(self):
        started = []
        with patch.object(updates.shutil, 'which', which('yay', 'kitty')), \
                patch.object(updates.subprocess, 'Popen', lambda argv, **kwargs: started.append(argv)), \
                patch.dict(updates.os.environ, {'TERMINAL': ''}):
            reply = run({'operation': 'upgrade'})
        self.assertEqual(reply, {'ok': True, 'command': ['yay'], 'snapshot': False})
        self.assertEqual(started[0][:2], ['kitty', '--'])
        self.assertEqual(started[0][-1], 'yay')
        with patch.object(updates.shutil, 'which', which('foot')), \
                patch.object(updates.subprocess, 'Popen', lambda argv, **kwargs: started.append(argv)), \
                patch.dict(updates.os.environ, {'TERMINAL': ''}):
            self.assertEqual(run({'operation': 'upgrade'})['command'], ['sudo', 'pacman', '-Syu'])
        with patch.object(updates.shutil, 'which', which()), patch.dict(updates.os.environ, {'TERMINAL': ''}):
            self.assertEqual(run({'operation': 'upgrade'}), {'ok': False, 'reason': 'no-terminal'})

    def test_upgrade_takes_a_snapshot_first_where_it_can_be_undone(self):
        started = []
        with patch.object(updates.shutil, 'which', which('kitty')), \
                patch.object(updates, 'snapshot_support', lambda: ''), \
                patch.object(updates.subprocess, 'Popen', lambda argv, **kwargs: started.append(argv)), \
                patch.dict(updates.os.environ, {'TERMINAL': ''}):
            reply = run({'operation': 'upgrade'})
        self.assertEqual(reply, {'ok': True, 'command': ['sudo', 'pacman', '-Syu'], 'snapshot': True})
        argv = started[0]
        self.assertEqual(argv[:4], ['kitty', '--', 'sh', '-c'])
        self.assertIn('snapper -c root create', argv[4])
        self.assertEqual(argv[5], 'pentad-upgrade')
        self.assertTrue(argv[6].endswith('pentad_updates.py'))
        self.assertEqual(argv[7:], ['sudo', 'pacman', '-Syu'])

    def test_unknown_operation(self):
        self.assertEqual(run({'operation': 'nope'}), {'ok': False, 'reason': 'unknown-operation'})


class SnapshotTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        environment = patch.dict(updates.os.environ, {'XDG_STATE_HOME': self.temp.name, 'TERMINAL': ''})
        environment.start()
        self.addCleanup(environment.stop)
        self.config = Path(self.temp.name) / 'root'
        self.config.write_text('SUBVOLUME="/"\n')

    def support(self, table, home_device=2, snapper=True):
        devices = {'/': 1, '/home': home_device}
        stat = lambda path: type('S', (), {'st_dev': devices[path]})()
        with patch.object(updates.shutil, 'which', which('snapper') if snapper else which()):
            return updates.snapshot_support(table, str(self.config), stat)

    def test_support_needs_snapper_btrfs_root_and_its_own_home(self):
        btrfs = [('/', 'ext4'), ('/', 'btrfs'), ('/boot', 'vfat')]
        self.assertEqual(self.support(btrfs), '')
        self.assertEqual(self.support(btrfs, snapper=False), 'no-snapper')
        self.assertEqual(self.support([('/', 'ext4')]), 'not-btrfs')
        self.assertEqual(self.support(btrfs, home_device=1), 'home-in-snapshot')
        self.config.unlink()
        self.assertEqual(self.support(btrfs), 'no-snapper-config')

    def test_mount_table_reads_escaped_mount_points(self):
        with tempfile.NamedTemporaryFile('w', delete=False) as handle:
            handle.write('/dev/sda2 / btrfs rw,subvol=/@ 0 0\n/dev/sda1 /boot vfat rw 0 0\n/dev/sdb /mnt/my\\040disk ext4 rw 0 0\n')
        table = updates.mount_table(handle.name)
        Path(handle.name).unlink()
        self.assertEqual(updates.mounted(table, '/'), 'btrfs')
        self.assertEqual(updates.mounted(table, '/boot'), 'vfat')
        self.assertEqual(updates.mounted(table, '/mnt/my disk'), 'ext4')
        self.assertEqual(updates.mounted(table, '/efi'), '')

    def test_snapshots_are_recorded_forgotten_and_the_newest_recent_one_offered(self):
        self.assertIsNone(updates.latest_snapshot())
        self.assertEqual(run({'operation': 'record-snapshot', 'number': 41}), {'ok': True, 'number': 41})
        self.assertEqual(run({'operation': 'record-snapshot', 'number': 42}), {'ok': True, 'number': 42})
        self.assertEqual(updates.latest_snapshot()['number'], 42)
        later = datetime.now(timezone.utc) + updates.timedelta(days=updates.SNAPSHOT_KEEP_DAYS + 1)
        self.assertIsNone(updates.latest_snapshot(now=later))
        run({'operation': 'forget-snapshot', 'number': 42})
        self.assertEqual(updates.latest_snapshot()['number'], 41)
        for number in (0, -1, True, '42', 10 ** 10):
            self.assertEqual(run({'operation': 'record-snapshot', 'number': number}), {'ok': False, 'reason': 'invalid-request'})
        # A damaged file reads as no snapshots rather than failing the check.
        updates.snapshots_path().write_text('{')
        self.assertEqual(updates.read_snapshots(), [])

    def test_rollback_only_for_the_newest_snapshot_where_supported(self):
        started = []
        run({'operation': 'record-snapshot', 'number': 7})
        with patch.object(updates, 'snapshot_support', lambda: 'not-btrfs'):
            self.assertEqual(run({'operation': 'rollback', 'number': 7}), {'ok': False, 'reason': 'rollback-unavailable'})
        with patch.object(updates, 'snapshot_support', lambda: ''), \
                patch.object(updates.shutil, 'which', which('foot')), \
                patch.object(updates, 'mount_table', lambda: [('/', 'btrfs'), ('/boot', 'vfat')]), \
                patch.object(updates.subprocess, 'Popen', lambda argv, **kwargs: started.append(argv)):
            self.assertEqual(run({'operation': 'rollback', 'number': 6}), {'ok': False, 'reason': 'no-snapshot'})
            self.assertEqual(run({'operation': 'rollback', 'number': 7}), {'ok': True, 'number': 7})
        argv = started[0]
        self.assertEqual(argv[:2], ['foot', 'sh'])
        self.assertIn('undochange "$number"..0', argv[3])
        self.assertEqual(argv[4], 'pentad-rollback')
        self.assertEqual(argv[6:], ['7', '1'])

    def test_check_reports_the_rollback_state(self):
        table = {'checkupdates': (2, '')}
        run({'operation': 'record-snapshot', 'number': 9})
        with patch.object(updates.shutil, 'which', which('checkupdates')), \
                patch.object(updates, 'run', fake_run(table)), patch.object(updates, 'last_upgrade', lambda: None), \
                patch.object(updates, 'snapshot_support', lambda: ''):
            reply = run({'operation': 'check'})
        self.assertEqual(reply['rollback']['supported'], True)
        self.assertEqual(reply['rollback']['snapshot']['number'], 9)
        with patch.object(updates.shutil, 'which', which('checkupdates')), \
                patch.object(updates, 'run', fake_run(table)), patch.object(updates, 'last_upgrade', lambda: None), \
                patch.object(updates, 'snapshot_support', lambda: 'no-snapper'):
            reply = run({'operation': 'check'})
        self.assertEqual(reply['rollback'], {'supported': False, 'reason': 'no-snapper', 'snapshot': None})

    def test_the_rollback_script_asks_before_changing_anything(self):
        done = subprocess.run(['/bin/sh', '-c', updates.ROLLBACK_SCRIPT.replace('read -r -p "Press Enter to close" _', 'true'),
                               'pentad-rollback', '/nonexistent', '7', '0'], input='n\n', capture_output=True, text=True,
                              env={'PATH': '/usr/bin:/bin'}, timeout=10)
        self.assertEqual(done.returncode, 1)
        self.assertIn('Nothing was changed.', done.stdout)
        refused = subprocess.run(['/bin/sh', '-c', updates.ROLLBACK_SCRIPT, 'pentad-rollback', '/x', '7; reboot', '0'],
                                 capture_output=True, text=True, timeout=10)
        self.assertEqual(refused.returncode, 64)


if __name__ == '__main__':
    unittest.main()
