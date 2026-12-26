import io
import json
import os
from pathlib import Path
from contextlib import closing
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
import pentad_sources as sources
import pentad_spotlight as spotlight


class HistoryTest(unittest.TestCase):
    def test_remembers_commands_sources_and_files_but_pins_only_apps(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / 'pentad'
            for identity in ('cmd-lock', 'src-ssh-box', 'file-/home/u/a.txt'):
                reply = spotlight.handle({'operation': 'record', 'id': identity}, root, '')
                self.assertEqual(reply['history']['recent'][0]['id'], identity)
            for identity in ('window-0x1', 'cmd-run', 'calc-1+1'):
                with self.assertRaises(ValueError):
                    spotlight.handle({'operation': 'record', 'id': identity}, root, '')
            with self.assertRaises(ValueError):
                spotlight.handle({'operation': 'pin', 'id': 'cmd-lock'}, root, '')

    def test_keeps_two_hundred_recent_results(self):
        recent = [{'id': f'app-{n}.desktop', 'count': 1, 'used': n} for n in range(300)]
        value = spotlight.history_value(json.dumps({'version': 1, 'pinned': [], 'recent': recent}))
        self.assertEqual(len(value['recent']), 200)
        self.assertEqual(value['recent'][0]['id'], 'app-299.desktop')


class SourceOperationTest(unittest.TestCase):
    def test_runs_a_source_in_its_folder_and_reads_json_lines(self):
        with tempfile.TemporaryDirectory() as directory:
            script = Path(directory) / 'list.py'
            script.write_text('import os\nprint(\'{"title": "%s"}\' % os.path.basename(os.getcwd()))\nprint("noise")\n')
            reply = spotlight.handle({'operation': 'source', 'list': [sys.executable, str(script)], 'cwd': directory}, '', '')
            self.assertEqual(reply['items'], [{'title': Path(directory).name}])

    def test_a_slow_source_does_not_hold_up_other_requests(self):
        with tempfile.TemporaryDirectory() as directory:
            slow = Path(directory) / 'slow.py'
            slow.write_text('import time\ntime.sleep(0.6)\nprint(\'[{"title": "late"}]\')\n')
            lines = [json.dumps({'id': 1, 'request': {'operation': 'source', 'list': [sys.executable, str(slow)]}}),
                     json.dumps({'id': 2, 'request': {'operation': 'source', 'list': 'not argv'}}),
                     json.dumps({'id': 3, 'request': {'operation': 'history'}})]
            stdout = io.BytesIO()
            spotlight.serve(str(Path(directory) / 'state'), '', io.BytesIO(('\n'.join(lines) + '\n').encode()), stdout)
            replies = [json.loads(line) for line in stdout.getvalue().splitlines()]
            self.assertEqual([reply['id'] for reply in replies][-1], 1, 'the slow source answers last')
            self.assertEqual(sorted(reply['id'] for reply in replies), [1, 2, 3])
            by_id = {reply['id']: reply['result'] for reply in replies}
            self.assertEqual(by_id[1]['items'], [{'title': 'late'}])
            self.assertEqual(by_id[2], {'ok': False, 'reason': 'io', 'message': 'ValueError'})
            self.assertTrue(by_id[3]['ok'])

    def test_refuses_a_relative_folder_and_a_shell_string(self):
        with self.assertRaises(ValueError):
            spotlight.handle({'operation': 'source', 'list': ['true'], 'cwd': 'relative'}, '', '')
        with self.assertRaises(ValueError):
            spotlight.handle({'operation': 'source', 'list': 'echo hi'}, '', '')

    def test_terminal_prefers_xdg_terminal_exec_then_the_users_terminal(self):
        which = {'xdg-terminal-exec': None, 'foot': '/usr/bin/foot', 'kitty': '/usr/bin/kitty'}
        with patch.object(spotlight.shutil, 'which', side_effect=lambda name: which.get(name)), \
                patch.dict(os.environ, {'TERMINAL': 'foot'}):
            self.assertEqual(spotlight.terminal_command(['ssh', 'box']), ['/usr/bin/foot', '--', 'ssh', 'box'])
        which['xdg-terminal-exec'] = '/usr/bin/xdg-terminal-exec'
        with patch.object(spotlight.shutil, 'which', side_effect=lambda name: which.get(name)):
            self.assertEqual(spotlight.terminal_command(['ssh', 'box']), ['xdg-terminal-exec', 'ssh', 'box'])
        with patch.object(spotlight.shutil, 'which', return_value=None), self.assertRaises(ValueError):
            spotlight.terminal_command(['ssh', 'box'])

    def test_spawn_validates_argv_and_detaches(self):
        with patch.object(spotlight.subprocess, 'Popen') as popen:
            self.assertTrue(spotlight.handle({'operation': 'spawn', 'argv': ['true']}, '', '')['ok'])
            self.assertTrue(popen.call_args.kwargs['start_new_session'])
        with self.assertRaises(ValueError):
            spotlight.handle({'operation': 'spawn', 'argv': ['']}, '', '')


class BuiltinSourcesTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.home = Path(self.directory.name)
        patches = [patch.object(sources, 'HOME', self.home), patch.object(sources, 'CONFIG', self.home / '.config'),
                   patch.object(sources, 'DATA', self.home / '.local/share'), patch.object(sources, 'CACHE', self.home / '.cache')]
        for item in patches:
            item.start()
            self.addCleanup(item.stop)
        self.addCleanup(self.directory.cleanup)

    def test_ssh_lists_named_hosts_from_config_and_includes(self):
        ssh = self.home / '.ssh'
        (ssh / 'conf.d').mkdir(parents=True)
        (ssh / 'config').write_text('Include conf.d/*\nHost box web-?\n  HostName 10.0.0.2\n  User me\nHost *\n  User x\n')
        (ssh / 'conf.d' / 'work').write_text('Host build\n  HostName build.example\n')
        items = sources.ssh()
        self.assertEqual([item['title'] for item in items], ['box', 'build'])
        self.assertEqual(items[0]['subtitle'], 'me@10.0.0.2')
        self.assertEqual(items[0]['actions'][0], {'label': 'Connect', 'terminal': ['ssh', '--', 'box']})

    def test_vscode_reads_recent_folders_without_locking(self):
        project = self.home / 'src' / 'pentad'
        project.mkdir(parents=True)
        storage = self.home / '.config' / 'Code' / 'User' / 'globalStorage'
        storage.mkdir(parents=True)
        with closing(sqlite3.connect(storage / 'state.vscdb')) as connection, connection:
            connection.execute('CREATE TABLE ItemTable (key TEXT, value TEXT)')
            entries = {'entries': [{'folderUri': project.as_uri()}, {'folderUri': 'vscode-remote://x/y'},
                                   {'fileUri': (self.home / 'a.txt').as_uri()}]}
            connection.execute('INSERT INTO ItemTable VALUES (?, ?)', ('history.recentlyOpenedPathsList', json.dumps(entries)))
        with patch.object(sources.shutil, 'which', side_effect=lambda name: '/usr/bin/code' if name == 'code' else None):
            items = sources.vscode()
        self.assertEqual([(item['title'], item['subtitle']) for item in items], [('pentad', '~/src')])
        self.assertEqual(items[0]['actions'][0]['run'], ['/usr/bin/code', str(project)])

    def test_obsidian_links_notes_by_vault_and_skips_hidden_folders(self):
        vault = self.home / 'Notes'
        (vault / 'Daily').mkdir(parents=True)
        (vault / '.obsidian').mkdir()
        (vault / 'Daily' / 'Plan & ideas.md').write_text('x')
        (vault / '.obsidian' / 'hidden.md').write_text('x')
        config = self.home / '.config' / 'obsidian'
        config.mkdir(parents=True)
        (config / 'obsidian.json').write_text(json.dumps({'vaults': {'a': {'path': str(vault)}}}))
        items = sources.obsidian()
        self.assertEqual([item['title'] for item in items], ['Plan & ideas'])
        self.assertEqual(items[0]['actions'][0]['open'], 'obsidian://open?vault=Notes&file=Daily%2FPlan%20%26%20ideas')

    def test_captures_lists_existing_files_with_their_text(self):
        state = self.home / 'state'
        (state / 'pentad').mkdir(parents=True)
        kept = self.home / 'Pentad-1.png'
        kept.write_bytes(b'png')
        entries = [dict(path=str(kept), time=1796213100000, width=8, height=7, text='Invoice total\n1 250 EUR'),
                   dict(path=str(self.home / 'gone.png'), time=1, text='gone'), dict(path='relative.png', time=1), 'junk']
        (state / 'pentad' / 'captures.json').write_text(json.dumps(dict(version=1, entries=entries)))
        with patch.object(sources, 'STATE', state):
            items = sources.captures()
        self.assertEqual([item['title'] for item in items], ['Pentad-1.png'])
        self.assertTrue(items[0]['subtitle'].endswith(' · Invoice total 1 250 EUR'))
        self.assertEqual(items[0]['actions'][0], dict(label='Open', open=str(kept)))
        (state / 'pentad' / 'captures.json').write_text('{"version": 2}')
        with patch.object(sources, 'STATE', state):
            self.assertEqual(sources.captures(), [])
        with patch.object(sources, 'STATE', self.home / 'missing'):
            self.assertEqual(sources.captures(), [])

    def steam_library(self):
        steam = self.home / '.local/share/Steam'
        apps = steam / 'steamapps'
        apps.mkdir(parents=True)
        other = self.home / 'Disk' / 'SteamLibrary'
        (other / 'steamapps' / 'common' / 'Hollow').mkdir(parents=True)
        (apps / 'libraryfolders.vdf').write_text(
            '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n\t"1"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' % (steam, other))
        def manifest(folder, appid, name, flags='4', played='0', installdir=''):
            (folder / f'appmanifest_{appid}.acf').write_text(
                '"AppState"\n{\n\t"appid"\t\t"%s"\n\t"name"\t\t"%s"\n\t"StateFlags"\t\t"%s"\n\t"installdir"\t\t"%s"\n'
                '\t"LastPlayed"\t\t"%s"\n\t"UserConfig"\n\t{\n\t\t"language"\t\t"english"\n\t}\n}\n' % (appid, name, flags, installdir, played))
        manifest(apps, '730', 'Counter-Strike 2', played='1700000000')
        manifest(other / 'steamapps', '367520', 'Hollow Knight', played='1600000000', installdir='Hollow')
        manifest(apps, '1493710', 'Proton Experimental')
        manifest(apps, '1145360', 'Hades', flags='1026')  # still downloading
        cache = steam / 'appcache' / 'librarycache'
        (cache / '730').mkdir(parents=True)
        (cache / '730' / 'header.jpg').write_bytes(b'\xff\xd8\xff')
        (cache / '730' / ('a' * 40 + '.jpg')).write_bytes(b'\xff\xd8\xff')
        (cache / '730' / 'logo.png').write_bytes(b'\x89PNG')
        (cache / '367520_library_600x900.jpg').write_bytes(b'\xff\xd8\xff')
        # ~/.steam/steam is the same installation through a link; its games must not repeat.
        (self.home / '.steam').mkdir()
        (self.home / '.steam' / 'steam').symlink_to(steam)
        return steam, other

    def test_readers_close_the_database_even_if_the_table_is_missing(self):
        db = self.home / 'empty.sqlite'
        with closing(sqlite3.connect(db)):
            pass
        real_connect, handles = sqlite3.connect, []
        def observed(*args, **kwargs):
            connection = real_connect(*args, **kwargs)
            handles.append(connection)
            self.addCleanup(connection.close)
            return connection
        with patch.object(sources.sqlite3, 'connect', side_effect=observed):
            self.assertEqual(sources.recent_paths(db), [])
            self.assertEqual(sources.lutris_rows(db), [])
        self.assertEqual(len(handles), 2)
        for handle in handles:
            with self.assertRaises(sqlite3.ProgrammingError):
                handle.execute("SELECT 1")

    def test_steam_enumerates_manifests_once_per_library(self):
        steam, other = self.steam_library()
        # Steam often lists the default library in its own inventory as well.
        (steam / 'steamapps/libraryfolders.vdf').write_text(
            f'"libraryfolders" {{ "0" {{ "path" "{steam}" }} "1" {{ "path" "{other}" }} }}')
        real_glob, scanned = Path.glob, []
        def count(path, pattern):
            if pattern == 'appmanifest_*.acf':
                scanned.append(path)
            return real_glob(path, pattern)
        with patch.object(Path, 'glob', count):
            items = sources.games()
        self.assertCountEqual([item['title'] for item in items], ['Counter-Strike 2', 'Hollow Knight'])
        self.assertCountEqual(scanned, [steam / 'steamapps', other / 'steamapps'])

    def test_a_disappearing_library_list_keeps_games_from_the_default_folder(self):
        steam, _ = self.steam_library()
        original = Path.read_text
        def disappearing(path, *args, **kwargs):
            if path == steam / 'steamapps/libraryfolders.vdf':
                raise FileNotFoundError(path)
            return original(path, *args, **kwargs)
        with patch.object(Path, 'read_text', disappearing):
            self.assertIn('Counter-Strike 2', [item['title'] for item in sources.games()])

    def test_games_lists_installed_steam_games_with_art_and_skips_tools(self):
        steam, other = self.steam_library()
        items = sources.games()
        self.assertEqual([item['title'] for item in items], ['Counter-Strike 2', 'Hollow Knight'])
        cs, hollow = items
        self.assertEqual(cs['subtitle'], 'Steam')
        self.assertEqual(cs['actions'][0], {'label': 'Play game', 'open': 'steam://rungameid/730'})
        self.assertEqual(cs['image'], str(steam / 'appcache/librarycache/730/header.jpg'))
        self.assertEqual(cs['icon'], str(steam / 'appcache/librarycache/730' / ('a' * 40 + '.jpg')))
        self.assertEqual(hollow['image'], str(steam / 'appcache/librarycache/367520_library_600x900.jpg'))
        # The hub's tall cover comes from the same cache; a game without one has none.
        self.assertEqual(hollow['cover'], str(steam / 'appcache/librarycache/367520_library_600x900.jpg'))
        self.assertNotIn('hero', hollow)
        self.assertNotIn('icon', hollow)
        # The logo the hub shows in place of the title; a game without one keeps its name.
        self.assertEqual(cs['logo'], str(steam / 'appcache/librarycache/730/logo.png'))
        self.assertNotIn('logo', hollow)
        self.assertEqual(hollow['actions'][-1], {'label': 'Open folder', 'open': str(other / 'steamapps/common/Hollow')})

    def test_games_show_how_long_they_were_played_today_and_this_week(self):
        import datetime
        self.steam_library()
        today = datetime.date(2026, 12, 5)
        record = Path(tempfile.mkdtemp()) / 'play-time.json'
        self.addCleanup(lambda: record.unlink(missing_ok=True))
        record.write_text(json.dumps({'games': {'steam-730': {'title': 'CS2', 'days': {
            '2026-12-05': 4500, '2026-12-01': 7200, '2026-11-20': 9999}}, 'steam-1': 'broken'}}))
        self.assertEqual(sources.play_time(record, today), {'steam-730': (4500, 11700)})
        with patch.object(sources, 'play_time', return_value={'steam-730': (4500, 11700)}):
            items = sources.games()
        self.assertEqual(items[0]['subtitle'], 'Steam · 1 h 15 min today · 3 h 15 min this week')
        self.assertEqual(sources.hours(2700), '45 min')
        self.assertEqual(sources.hours(7200), '2 h')

    def test_games_reads_heroic_libraries_and_its_image_cache(self):
        heroic = self.home / '.config/heroic'
        (heroic / 'store_cache').mkdir(parents=True)
        (heroic / 'store').mkdir()
        (heroic / 'images-cache').mkdir()
        cover = 'https://cdn.example/fortnite-wide.jpg'
        digest = __import__('hashlib').sha256(cover.encode()).hexdigest()
        (heroic / 'images-cache' / digest).write_bytes(b'\xff\xd8\xff')
        (heroic / 'store_cache' / 'legendary_library.json').write_text(json.dumps({'library': [
            {'app_name': 'Quail', 'title': 'Alan Wake', 'runner': 'legendary', 'is_installed': True,
             'art_cover': cover, 'art_square': 'https://cdn.example/missing.jpg', 'install': {'install_path': '/nowhere'}},
            {'app_name': 'Owned', 'title': 'Not installed', 'runner': 'legendary', 'is_installed': False}]}))
        (heroic / 'store_cache' / 'gog_library.json').write_text(json.dumps({'games': [
            {'app_name': '1207658924', 'title': 'Witcher', 'runner': 'gog', 'is_installed': True}]}))
        (heroic / 'store' / 'timestamp.json').write_text(json.dumps({'1207658924': {'lastPlayed': '2026-01-02T03:04:05.000Z'}}))
        items = sources.games()
        self.assertEqual([(item['title'], item['subtitle']) for item in items],
                         [('Witcher', 'GOG · Heroic'), ('Alan Wake', 'Epic Games · Heroic')])
        self.assertEqual(items[1]['actions'], [{'label': 'Play game', 'open': 'heroic://launch?appName=Quail&runner=legendary'}])
        self.assertEqual(items[1]['image'], str(heroic / 'images-cache' / digest))
        self.assertNotIn('icon', items[1])

    def test_games_reads_lutris_without_hidden_or_steam_games(self):
        data = self.home / '.local/share/lutris'
        (data / 'coverart').mkdir(parents=True)
        (data / 'coverart' / 'osu.jpg').write_bytes(b'\xff\xd8\xff')
        icons = self.home / '.local/share/icons/hicolor/128x128/apps'
        icons.mkdir(parents=True)
        (icons / 'lutris_osu.png').write_bytes(b'\x89PNG\r\n\x1a\n')
        with closing(sqlite3.connect(data / 'pga.db')) as connection, connection:
            connection.execute('CREATE TABLE games (id INTEGER PRIMARY KEY, name TEXT, slug TEXT, runner TEXT, directory TEXT, '
                               'lastplayed INTEGER, installed INTEGER, hidden INTEGER)')
            connection.executemany('INSERT INTO games VALUES (?, ?, ?, ?, ?, ?, ?, ?)', [
                (3, 'osu!', 'osu', 'wine', None, 5, 1, 0), (4, 'Secret', 'secret', 'linux', None, 9, 1, 1),
                (5, 'Dota 2', 'dota-2', 'steam', None, 9, 1, 0), (6, 'Gone', 'gone', 'wine', None, 9, 0, 0)])
        items = sources.games()
        self.assertEqual(len(items), 1)
        self.assertEqual(items[0]['actions'][0], {'label': 'Play game', 'open': 'lutris:rungameid/3'})
        self.assertEqual(items[0]['image'], str(data / 'coverart' / 'osu.jpg'))
        self.assertEqual(items[0]['cover'], str(data / 'coverart' / 'osu.jpg'))
        self.assertEqual(items[0]['icon'], str(icons / 'lutris_osu.png'))

    def test_games_reads_epic_launcher_manifests(self):
        manifests = self.home / '.config/Epic/EpicGamesLauncher/Data/Manifests'
        manifests.mkdir(parents=True)
        (manifests / 'a.item').write_text(json.dumps({
            'AppName': 'Fortnite', 'DisplayName': 'Fortnite', 'CatalogNamespace': 'fn',
            'CatalogItemId': '4fe75bbc', 'InstallLocation': str(self.home)}))
        (manifests / 'half.item').write_text(json.dumps({
            'AppName': 'Half', 'DisplayName': 'Half', 'CatalogNamespace': 'x', 'CatalogItemId': 'y',
            'bIsIncompleteInstall': True}))
        (manifests / 'broken.item').write_text('{not json')
        items = sources.games()
        self.assertEqual([item['title'] for item in items], ['Fortnite'])
        self.assertEqual(items[0]['subtitle'], 'Epic Games')
        self.assertEqual(items[0]['actions'][0], {
            'label': 'Play game', 'open': 'com.epicgames.launcher://apps/fn%3A4fe75bbc%3AFortnite?action=launch&silent=true'})
        self.assertEqual(items[0]['actions'][1], {'label': 'Open folder', 'open': str(self.home)})

    def test_games_reads_the_linux_epic_launcher(self):
        data = self.home / '.local/share/com.epicgames.eglv2'
        data.mkdir(parents=True)
        fortnite, other = self.home / 'Games/Fortnite', self.home / 'Games/Other Game'
        fortnite.mkdir(parents=True)
        other.mkdir()

        def record(key, folder, complete=True, artifact='Fortnite'):
            return json.dumps({'installationId': key, 'complete': complete, 'dir': str(folder), 'namespace': 'fn',
                               'itemId': '4fe75bbc', 'artifactId': artifact})
        (data / 'installations.jsonl').write_text('\n'.join([
            '{"version":1,"entries":0}', record('a', fortnite, complete=False), '{cut', record('a', fortnite),
            record('b', other, artifact='0' * 32), record('c', self.home / 'gone', artifact='Gone'),
            record('d', other, artifact='Stopped'), record('d', other, complete=False, artifact='Stopped')]))
        icon = data / 'icon.png'
        icon.write_bytes(b'\x89PNG\r\n\x1a\n')
        (self.home / 'Desktop').mkdir()
        (self.home / 'Desktop/Fortnite.desktop').write_text(
            f'[Desktop Entry]\nName=Fortnite Battle\nIcon={icon}\n'
            'X-Epic-Games-Launcher-Link=com.epicgames.launcher://apps/fn:4fe75bbc:Fortnite?action=launch\n')
        items = sources.games()
        self.assertEqual([item['title'] for item in items], ['Fortnite Battle', 'Other Game'])
        self.assertEqual(items[0]['icon'], str(icon))
        self.assertEqual(items[0]['actions'][0], {
            'label': 'Play game', 'open': 'com.epicgames.launcher://apps/fn:4fe75bbc:Fortnite?action=launch'})

    def test_games_survive_broken_launcher_files(self):
        (self.home / '.local/share/Steam/steamapps').mkdir(parents=True)
        (self.home / '.local/share/Steam/steamapps/libraryfolders.vdf').write_text('"libraryfolders" { "0" { "path" ')
        (self.home / '.config/heroic/store_cache').mkdir(parents=True)
        (self.home / '.config/heroic/store_cache/legendary_library.json').write_text('{not json')
        (self.home / '.local/share/lutris').mkdir(parents=True)
        (self.home / '.local/share/lutris/pga.db').write_text('not a database')
        self.assertEqual(sources.games(), [])

    def test_tmux_and_missing_programs_are_empty(self):
        with patch.object(sources.shutil, 'which', return_value=None):
            self.assertEqual(sources.tmux(), [])
            self.assertEqual(sources.vscode(), [])
        output = subprocess.CompletedProcess([], 0, stdout='main\t2\t1\nscratch\t1\t0\n')
        with patch.object(sources.shutil, 'which', return_value='/usr/bin/tmux'), \
                patch.object(sources.subprocess, 'run', return_value=output):
            items = sources.tmux()
        self.assertEqual([(item['title'], item['subtitle']) for item in items],
                         [('main', '2 windows · attached'), ('scratch', '1 window')])

    def test_cli_prints_an_empty_list_for_a_missing_config(self):
        script = Path(__file__).resolve().parents[2] / 'tools' / 'pentad_sources.py'
        env = dict(os.environ, HOME=str(self.home), XDG_CONFIG_HOME=str(self.home / '.config'))
        output = subprocess.run([sys.executable, str(script), 'ssh'], env=env, capture_output=True, text=True, timeout=10)
        self.assertEqual(json.loads(output.stdout), [])


if __name__ == '__main__':
    unittest.main()
