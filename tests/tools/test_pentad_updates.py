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
        self.assertEqual(reply, {'ok': True, 'command': ['yay']})
        self.assertEqual(started[0][:2], ['kitty', '--'])
        self.assertEqual(started[0][-1], 'yay')
        with patch.object(updates.shutil, 'which', which('foot')), \
                patch.object(updates.subprocess, 'Popen', lambda argv, **kwargs: started.append(argv)), \
                patch.dict(updates.os.environ, {'TERMINAL': ''}):
            self.assertEqual(run({'operation': 'upgrade'})['command'], ['sudo', 'pacman', '-Syu'])
        with patch.object(updates.shutil, 'which', which()), patch.dict(updates.os.environ, {'TERMINAL': ''}):
            self.assertEqual(run({'operation': 'upgrade'}), {'ok': False, 'reason': 'no-terminal'})

    def test_unknown_operation(self):
        self.assertEqual(run({'operation': 'nope'}), {'ok': False, 'reason': 'unknown-operation'})


if __name__ == '__main__':
    unittest.main()
