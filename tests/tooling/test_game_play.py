import json
import os
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
import pentad_play as play

LOCALCONFIG = '''"UserLocalConfigStore"
{
\t"Software"
\t{
\t\t"Valve"
\t\t{
\t\t\t"Steam"
\t\t\t{
\t\t\t\t"apps"
\t\t\t\t{
\t\t\t\t\t"570"
\t\t\t\t\t{
\t\t\t\t\t\t"LastPlayed"\t\t"1700000000"
\t\t\t\t\t\t"LaunchOptions"\t\t"-novid"
\t\t\t\t\t}
\t\t\t\t\t"730"
\t\t\t\t\t{
\t\t\t\t\t\t"LaunchOptions"\t\t"MANGOHUD=1 %command% -console \\"quoted\\""
\t\t\t\t\t}
\t\t\t\t}
\t\t\t}
\t\t}
\t}
\t"friends"
\t{
\t}
}
'''


def settings(**values):
    base = dict(upscale=False, quality='quality', sharpness=50, fpsLimit=0, lowLatency=False, latestDlss=False, screen='', frameStats=True, diagnostics=True, saveBackups=True, profiles={})
    base.update(values)
    return base


class FrameLogTest(unittest.TestCase):
    def test_logs_frames_with_mangohud_hidden_unless_the_person_set_it_up(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory, 'frames')
            extra, note = play.frame_log({}, True, False, folder)
            self.assertEqual(extra['MANGOHUD'], '1')
            self.assertIn('no_display', extra['MANGOHUD_CONFIG'])
            self.assertIn(f'output_folder={folder}', extra['MANGOHUD_CONFIG'])
            self.assertTrue(folder.is_dir())
            self.assertIsNone(note)
            self.assertEqual(play.frame_log({}, False, False, folder), ({}, None))
            self.assertEqual(play.frame_log({'MANGOHUD': '1'}, True, False, folder)[0], {})
            self.assertIsNotNone(play.frame_log({}, True, True, folder)[1])

    def test_a_gamescope_started_by_pentad_gets_no_frame_log(self):
        profile = dict(upscale='quality', sharpness=50, fpsLimit=0, lowLatency=False, frameStats=True)
        frames = {'MANGOHUD': '1'}
        _, extra, _ = play.plan(['game'], {}, profile, (2560, 1440), '/usr/bin/gamescope', frames=frames)
        self.assertNotIn('MANGOHUD', extra)
        _, extra, _ = play.plan(['game'], {}, dict(profile, upscale='off'), frames=frames)
        self.assertEqual(extra['MANGOHUD'], '1')

    def test_finds_mangohud_by_its_vulkan_layer(self):
        with tempfile.TemporaryDirectory() as directory:
            self.assertFalse(play.mangohud_available((Path(directory),)))
            Path(directory, 'MangoHud.x86_64.json').write_text('{}')
            self.assertTrue(play.mangohud_available((Path(directory), Path(directory, 'missing'))))


class SettingsTest(unittest.TestCase):
    def test_reads_the_interface_document_and_drops_wrong_values(self):
        with tempfile.TemporaryDirectory() as directory:
            Path(directory, 'interface.json').write_text(json.dumps({
                'gameUpscale': True, 'gameUpscaleQuality': 'turbo', 'gameUpscaleSharpness': 80, 'gameFpsLimit': 61,
                'gameLowLatency': 'yes', 'gameProfiles': {'steam-570': {'upscale': 'off', 'fpsLimit': 60}}}))
            value = play.load_settings(directory)
        self.assertEqual(value, dict(upscale=True, quality='quality', sharpness=80, fpsLimit=0, lowLatency=False, latestDlss=False, screen='', frameStats=True, diagnostics=True, saveBackups=True,
                                     profiles={'steam-570': {'upscale': 'off', 'fpsLimit': 60}}))

    def test_one_wrong_profile_drops_them_all_like_the_shell_does(self):
        with tempfile.TemporaryDirectory() as directory:
            Path(directory, 'interface.json').write_text(json.dumps({'gameProfiles': {'steam-1': {'upscale': 'huge'}}}))
            self.assertEqual(play.load_settings(directory)['profiles'], {})

    def test_a_missing_document_gives_the_defaults(self):
        with tempfile.TemporaryDirectory() as directory:
            self.assertEqual(play.load_settings(directory), settings())

    def test_a_profile_overrides_only_its_own_fields(self):
        value = settings(upscale=True, fpsLimit=120, lowLatency=True, profiles={'steam-570': {'upscale': 'off'}})
        self.assertEqual(play.effective_profile(value, 'steam-570'),
                         dict(screen='', upscale='off', sharpness=50, fpsLimit=120, lowLatency=True, latestDlss=False, frameStats=True, diagnostics=True))
        self.assertEqual(play.effective_profile(value, 'steam-730')['upscale'], 'quality')
        self.assertEqual(play.effective_profile(value, '')['upscale'], 'quality')

    def test_the_hook_is_wanted_only_when_a_game_would_change(self):
        self.assertFalse(play.hook_wanted(settings(diagnostics=False, saveBackups=False), mangohud=False))
        self.assertTrue(play.hook_wanted(settings(diagnostics=False, saveBackups=True), mangohud=False))
        self.assertFalse(play.hook_wanted(settings(diagnostics=False, saveBackups=False, profiles={'steam-1': {'upscale': 'off'}}), mangohud=False))
        # Frame rates for the summary after a game need the launch option, but only with MangoHud.
        self.assertTrue(play.hook_wanted(settings(), mangohud=True))
        self.assertFalse(play.hook_wanted(settings(frameStats=False, diagnostics=False, saveBackups=False), mangohud=True))
        # The crash catcher needs the game's output, so it asks for the launch option by itself.
        self.assertTrue(play.hook_wanted(settings(frameStats=False), mangohud=False))
        self.assertTrue(play.valid_profile({'replayLength': 60, 'refresh': 'max', 'voiceLevel': 50, 'musicLevel': 0}))
        self.assertTrue(play.valid_profile({'replayLength': 'off', 'replayQuality': 'ultra'}))
        self.assertFalse(play.valid_profile({'replayQuality': 'best'}))
        self.assertFalse(play.valid_profile({'refresh': 59}))
        self.assertTrue(play.hook_wanted(settings(profiles={'steam-1': {'fpsLimit': 60}})))
        self.assertTrue(play.hook_wanted(settings(lowLatency=True)))


class GameKeyTest(unittest.TestCase):
    def test_steam_and_heroic_name_their_game_in_the_environment(self):
        self.assertEqual(play.game_key({'SteamAppId': '570'}), 'steam-570')
        self.assertEqual(play.game_key({'SteamAppId': '0', 'SteamGameId': '730'}), 'steam-730')
        self.assertEqual(play.game_key({'HEROIC_APP_RUNNER': 'gog', 'HEROIC_APP_NAME': '1207658924'}), 'heroic-gog-1207658924')
        self.assertEqual(play.game_key({'HEROIC_APP_RUNNER': 'gog', 'HEROIC_APP_NAME': 'a b'}), '')
        self.assertEqual(play.game_key({}), '')

    def test_lutris_games_are_found_by_name_and_folder(self):
        with tempfile.TemporaryDirectory() as directory:
            data = Path(directory) / 'lutris'
            data.mkdir()
            connection = sqlite3.connect(data / 'pga.db')
            with connection:
                connection.execute('CREATE TABLE games (id INTEGER, name TEXT, slug TEXT, runner TEXT, directory TEXT, installed INTEGER)')
                connection.executemany('INSERT INTO games VALUES (?, ?, ?, ?, ?, 1)',
                                       [(4, 'Quake', 'quake', 'wine', '/g/a'), (9, 'Quake', 'quake-2', 'wine', '/g/b')])
            connection.close()
            with patch.object(play, 'DATA', Path(directory)):
                self.assertEqual(play.game_key({'GAME_NAME': 'Quake', 'GAME_DIRECTORY': '/g/b'}), 'lutris-9')
                self.assertEqual(play.game_key({'GAME_NAME': 'Doom'}), '')


class PlanTest(unittest.TestCase):
    profile = dict(upscale='quality', sharpness=50, fpsLimit=0, lowLatency=False)

    def test_upscaling_starts_the_game_in_gamescope_at_the_lower_resolution(self):
        command, extra, notes = play.plan(['/s/run', 'game'], {}, self.profile, (2560, 1440), '/usr/bin/gamescope')
        self.assertEqual(command, ['/usr/bin/gamescope', '-W', '2560', '-H', '1440', '-w', '1706', '-h', '960', '-F', 'fsr',
                                   '--fsr-sharpness', '10', '-f', '--', '/s/run', 'game'])
        self.assertEqual((extra, notes), ({}, []))

    def test_gamescope_limits_frames_when_it_upscales(self):
        profile = dict(self.profile, upscale='performance', sharpness=100, fpsLimit=60)
        command, extra, _ = play.plan(['game'], {}, profile, (1920, 1080), 'gamescope')
        self.assertEqual(command[:9], ['gamescope', '-W', '1920', '-H', '1080', '-w', '960', '-h', '540'])
        self.assertEqual(command[command.index('--fsr-sharpness') + 1], '0')
        self.assertEqual(command[command.index('-r') + 1], '60')
        self.assertNotIn('DXVK_FRAME_RATE', extra)

    def test_the_game_starts_unchanged_when_upscaling_cannot_happen(self):
        for env, size, gamescope, note in (({}, (1920, 1080), None, 'not installed'), ({}, None, 'gamescope', 'screen size'),
                                           ({'GAMESCOPE_WAYLAND_DISPLAY': 'gamescope-0'}, (1920, 1080), 'gamescope', 'already')):
            command, _, notes = play.plan(['game'], env, self.profile, size, gamescope)
            self.assertEqual(command, ['game'])
            self.assertIn(note, notes[0])
        command, _, _ = play.plan(['/usr/bin/gamescope', '-f', '--', 'game'], {}, self.profile, (1920, 1080), 'gamescope')
        self.assertEqual(command, ['/usr/bin/gamescope', '-f', '--', 'game'])

    def test_frame_limit_without_upscaling_goes_to_dxvk_and_vkd3d_unless_set(self):
        profile = dict(self.profile, upscale='off', fpsLimit=144)
        command, extra, _ = play.plan(['game'], {'VKD3D_FRAME_RATE': '90'}, profile)
        self.assertEqual((command, extra), (['game'], {'DXVK_FRAME_RATE': '144'}))

    def test_low_latency_adds_to_the_persons_own_dxvk_config(self):
        profile = dict(self.profile, upscale='off', lowLatency=True)
        _, extra, _ = play.plan(['game'], {'DXVK_CONFIG': 'dxgi.syncInterval = 0;'}, profile)
        self.assertEqual(extra, {'ENABLE_LAYER_MESA_ANTI_LAG': '1', '__GL_MaxFramesAllowed': '1',
                                 'DXVK_CONFIG': 'dxgi.syncInterval = 0; dxgi.maxFrameLatency = 1; d3d9.maxFrameLatency = 1'})
        _, extra, _ = play.plan(['game'], {'DXVK_CONFIG': 'dxgi.maxFrameLatency = 2'}, profile)
        self.assertNotIn('DXVK_CONFIG', extra)

    def test_each_card_maker_gets_its_own_low_latency_and_nvidia_gets_dlss(self):
        profile = dict(self.profile, upscale='off', lowLatency=True)
        dxvk = 'dxgi.maxFrameLatency = 1; d3d9.maxFrameLatency = 1'
        _, amd, _ = play.plan(['game'], {}, profile, vendor='amd')
        self.assertEqual(amd, {'ENABLE_LAYER_MESA_ANTI_LAG': '1', 'DXVK_CONFIG': dxvk})
        _, nvidia, _ = play.plan(['game'], {}, profile, vendor='nvidia')
        self.assertEqual(nvidia, {'PROTON_ENABLE_NVAPI': '1', '__GL_MaxFramesAllowed': '1', 'DXVK_NVAPI_VKREFLEX': '1',
                                  'DXVK_CONFIG': dxvk})
        # NVAPI comes with every NVIDIA launch, unless the person set it either way.
        _, plain, _ = play.plan(['game'], {}, dict(profile, lowLatency=False), vendor='nvidia')
        self.assertEqual(plain, {'PROTON_ENABLE_NVAPI': '1'})
        _, own, _ = play.plan(['game'], {'PROTON_DISABLE_NVAPI': '1'}, dict(profile, lowLatency=False), vendor='nvidia')
        self.assertEqual(own, {})

    def test_the_newest_dlss_is_for_nvidia_only_and_keeps_own_variables(self):
        profile = dict(self.profile, upscale='off', latestDlss=True)
        _, nvidia, _ = play.plan(['game'], {'DXVK_NVAPI_DRS_NGX_DLSS_FG_OVERRIDE': 'off'}, profile, vendor='nvidia')
        self.assertEqual(nvidia['DXVK_NVAPI_DRS_NGX_DLSS_SR_OVERRIDE_RENDER_PRESET_SELECTION'], 'render_preset_latest')
        self.assertNotIn('DXVK_NVAPI_DRS_NGX_DLSS_FG_OVERRIDE', nvidia)
        self.assertEqual(play.plan(['game'], {}, profile, vendor='amd')[1], {})

    def test_the_shader_cache_grows_only_with_room_and_never_over_an_own_limit(self):
        profile = dict(self.profile, upscale='off')
        self.assertEqual(play.plan(['game'], {}, profile, vendor='amd', cache_room=True)[1], {'MESA_SHADER_CACHE_MAX_SIZE': '12G'})
        self.assertEqual(play.plan(['game'], {}, profile, vendor='nvidia', cache_room=True)[1]['__GL_SHADER_DISK_CACHE_SIZE'], '12000000000')
        self.assertEqual(play.plan(['game'], {'MESA_SHADER_CACHE_MAX_SIZE': '5G'}, profile, vendor='amd', cache_room=True)[1], {})
        self.assertEqual(play.plan(['game'], {}, profile, vendor='', cache_room=True)[1], {})

    def test_gamescope_on_nvidia_waits_for_modeset(self):
        command, _, notes = play.plan(['game'], {}, self.profile, (1920, 1080), 'gamescope', 'nvidia', False)
        self.assertEqual(command, ['game'])
        self.assertIn('modeset', notes[0])
        command, _, _ = play.plan(['game'], {}, self.profile, (1920, 1080), 'gamescope', 'nvidia', True)
        self.assertEqual(command[0], 'gamescope')

    def test_the_card_maker_comes_from_drm(self):
        with tempfile.TemporaryDirectory() as root:
            drm = Path(root)
            for name, vendor in (('card0', '0x8086'), ('card1', '0x10de'), ('card1-DP-1', '0x1002')):
                (drm / name / 'device').mkdir(parents=True)
                (drm / name / 'device' / 'vendor').write_text(vendor + '\n')
            self.assertEqual(play.gpu_vendor(drm), 'nvidia')
            (drm / 'card1' / 'device' / 'vendor').write_text('0x1002\n')
            self.assertEqual(play.gpu_vendor(drm), 'amd')
            self.assertEqual(play.gpu_vendor(drm / 'missing'), '')
            modeset = drm / 'modeset'
            self.assertIsNone(play.nvidia_modeset(modeset))
            modeset.write_text('Y\n')
            self.assertTrue(play.nvidia_modeset(modeset))

    def test_the_screen_comes_from_the_focused_hyprland_monitor(self):
        monitors = [{'width': 1920, 'height': 1080, 'focused': False}, {'width': 3840, 'height': 2160, 'transform': 1, 'focused': True}]
        run = lambda *a, **k: type('R', (), {'returncode': 0, 'stdout': json.dumps(monitors)})()
        self.assertEqual(play.output_size(run), (2160, 3840))
        failing = lambda *a, **k: (_ for _ in ()).throw(FileNotFoundError())
        self.assertIsNone(play.output_size(failing))

    def test_a_named_screen_is_measured_instead_of_the_focused_one(self):
        monitors = [{'name': 'DP-1', 'width': 2560, 'height': 1440, 'focused': False},
                    {'name': 'HDMI-A-1', 'width': 1920, 'height': 1080, 'transform': 1, 'focused': True}]
        run = lambda *a, **k: type('R', (), {'returncode': 0, 'stdout': json.dumps(monitors)})()
        self.assertEqual(play.output_size(run, name='DP-1'), (2560, 1440))
        self.assertEqual(play.output_size(run, name='gone'), (1080, 1920))

    def test_dry_run_prints_the_plan_and_a_broken_setting_never_stops_the_game(self):
        with tempfile.TemporaryDirectory() as directory:
            Path(directory, 'interface.json').write_text(json.dumps({'gameFpsLimit': 60}))
            with patch('sys.stdout') as out:
                self.assertEqual(play.play(['--dry-run', '--', 'game'], {'SteamAppId': '570'}, directory), 0)
            printed = json.loads(''.join(call.args[0] for call in out.write.call_args_list))
            self.assertEqual(printed['game'], 'steam-570')
            self.assertEqual(printed['environment'], {'DXVK_FRAME_RATE': '60', 'VKD3D_FRAME_RATE': '60'})
            with patch.object(play, 'load_settings', side_effect=RuntimeError('boom')), patch('sys.stdout') as out:
                play.play(['--dry-run', 'game'], {}, directory)
            printed = json.loads(''.join(call.args[0] for call in out.write.call_args_list))
            self.assertEqual(printed['command'], ['game'])
        self.assertEqual(play.play([], {}), 2)


class SteamHookTest(unittest.TestCase):
    def test_launch_options_gain_and_lose_the_hook_around_command(self):
        cases = [('', "pentad play -- %command%"), ('-novid', 'pentad play -- %command% -novid'),
                 ('VAR=1 %command% -x', 'VAR=1 pentad play -- %command% -x'),
                 ('gamescope -f -- %command%', 'gamescope -f -- pentad play -- %command%')]
        for before, after in cases:
            self.assertEqual(play.with_hook(before, 'pentad'), after)
            self.assertEqual(play.with_hook(after, 'pentad'), after)
            self.assertEqual(play.with_hook(after, '/other/pentad'), after.replace('pentad play', '/other/pentad play'))
        self.assertEqual(play.without_hook('pentad play -- %command%'), '')
        self.assertEqual(play.without_hook("VAR=1 '/opt/my games/pentad' play -- %command% -x"), 'VAR=1 %command% -x')

    def test_a_build_in_a_checkout_hooks_its_own_script_not_an_older_install(self):
        with tempfile.TemporaryDirectory() as folder:
            checkout = Path(folder)
            helper = checkout / 'dist' / 'quickshell' / 'helpers' / 'pentad_play.py'
            helper.parent.mkdir(parents=True)
            helper.write_text('')
            (checkout / 'scripts').mkdir()
            (checkout / 'scripts' / 'pentad').write_text('')
            with patch.object(play, '__file__', str(helper)), patch.object(play.shutil, 'which', return_value='/usr/bin/pentad'):
                self.assertEqual(play.hook_command(), str(checkout / 'scripts' / 'pentad'))
            with patch.object(play, '__file__', str(helper)), \
                    patch.object(play.shutil, 'which', return_value=str(checkout / 'scripts' / 'pentad')):
                self.assertEqual(play.hook_command(), 'pentad')

    def test_keyvalues_round_trip_unchanged(self):
        self.assertEqual(play.kv_dump(play.kv_parse(LOCALCONFIG)) + '\n', LOCALCONFIG)
        with self.assertRaises(ValueError):
            play.kv_parse('"a"\n{\n"b" "c"\n')
        with self.assertRaises(ValueError):
            play.kv_parse('"a" [$WIN32]')

    def test_only_launch_options_change_and_quotes_survive(self):
        text, changed = play.steam_update(LOCALCONFIG, ['570', '730', '440'], lambda value: play.with_hook(value, 'pentad'))
        self.assertEqual(changed, 3)
        self.assertIn('"LaunchOptions"\t\t"pentad play -- %command% -novid"', text)
        self.assertIn('"LaunchOptions"\t\t"MANGOHUD=1 pentad play -- %command% -console \\"quoted\\""', text)
        self.assertIn('"440"\n\t\t\t\t\t{\n\t\t\t\t\t\t"LaunchOptions"\t\t"pentad play -- %command%"', text)
        back, changed = play.steam_update(text, ['570', '730', '440', '999'], play.without_hook)
        self.assertEqual(changed, 3)
        self.assertIn('"LaunchOptions"\t\t"%command% -novid"', back)
        self.assertIn('"LaunchOptions"\t\t"MANGOHUD=1 %command% -console \\"quoted\\""', back)
        self.assertNotIn('"999"', back)

    def make_steam(self, home):
        root = home / '.local/share/Steam'
        (root / 'steamapps').mkdir(parents=True)
        (root / 'steamapps' / 'appmanifest_570.acf').write_text('"AppState"\n{\n"appid" "570"\n"name" "Dota 2"\n"StateFlags" "4"\n}\n')
        (root / 'steamapps' / 'appmanifest_1493710.acf').write_text('"AppState"\n{\n"appid" "1493710"\n"name" "Proton Experimental"\n"StateFlags" "4"\n}\n')
        config = root / 'userdata' / '42' / 'config'
        config.mkdir(parents=True)
        (config / 'localconfig.vdf').write_text(LOCALCONFIG)
        return config / 'localconfig.vdf'

    def test_steam_is_changed_only_while_it_is_closed_and_backed_up(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory)
            path = self.make_steam(home)
            with patch.object(play, 'running', return_value=True):
                self.assertEqual(play.steam_hook(True, 'pentad', home=home)['state'], 'waiting')
            self.assertEqual(path.read_text(), LOCALCONFIG)
            with patch.object(play, 'running', return_value=False):
                self.assertEqual(play.steam_hook(True, 'pentad', home=home, write=play.DRY)['state'], 'pending')
                self.assertEqual(play.steam_hook(True, 'pentad', home=home), dict(id='steam', state='hooked', games=1))
                self.assertIn('pentad play -- %command% -novid', path.read_text())
                self.assertNotIn('1493710', path.read_text())
                self.assertEqual(path.with_name('localconfig.vdf.pentad-backup').read_text(), LOCALCONFIG)
                self.assertEqual(play.steam_hook(True, 'pentad', home=home, write=play.DRY)['state'], 'hooked')
                self.assertEqual(play.steam_hook(False, 'pentad', home=home)['state'], 'clear')
                self.assertIn('"LaunchOptions"\t\t"%command% -novid"', path.read_text())

    def test_flatpak_steam_is_left_alone(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory)
            (home / '.var/app/com.valvesoftware.Steam').mkdir(parents=True)
            self.assertEqual(play.steam_hook(True, 'pentad', home=home), dict(id='steam', state='flatpak'))
            self.assertEqual(play.steam_hook(True, 'pentad', home=Path(directory) / 'none'), dict(id='steam', state='absent'))


class HeroicHookTest(unittest.TestCase):
    def test_the_wrapper_goes_first_in_the_defaults_and_every_game(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / 'heroic'
            (root / 'GamesConfig').mkdir(parents=True)
            (root / 'config.json').write_text(json.dumps({'defaultSettings': {'wrapperOptions': []}, 'version': 'v0'}, indent='\t'))
            other = {'exe': '/usr/bin/obs-gamecapture', 'args': ''}
            (root / 'GamesConfig' / 'Fortnite.json').write_text(json.dumps(
                {'Fortnite': {'wrapperOptions': [other]}, 'version': 'v0', 'explicit': True}, indent=2))
            with patch.object(play, 'running', return_value=False):
                self.assertEqual(play.heroic_hook(True, '/usr/bin/pentad', home=Path(directory), config=root)['state'], 'hooked')
                game = json.loads((root / 'GamesConfig' / 'Fortnite.json').read_text())
                self.assertEqual(game['Fortnite']['wrapperOptions'], [{'exe': '/usr/bin/pentad', 'args': 'play --'}, other])
                self.assertTrue((root / 'config.json').read_text().startswith('{\n\t"defaultSettings"'))
                play.heroic_hook(True, '/usr/bin/pentad', home=Path(directory), config=root)
                game = json.loads((root / 'GamesConfig' / 'Fortnite.json').read_text())
                self.assertEqual(len(game['Fortnite']['wrapperOptions']), 2)
                play.heroic_hook(False, '/usr/bin/pentad', home=Path(directory), config=root)
                game = json.loads((root / 'GamesConfig' / 'Fortnite.json').read_text())
                self.assertEqual(game['Fortnite']['wrapperOptions'], [other])
            with patch.object(play, 'running', return_value=True):
                self.assertEqual(play.heroic_hook(True, '/usr/bin/pentad', home=Path(directory), config=root)['state'], 'waiting')


class LutrisHookTest(unittest.TestCase):
    def test_the_prefix_goes_into_system_and_games_with_their_own(self):
        try:
            import yaml
        except ImportError:
            self.skipTest('PyYAML is not installed')
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / 'lutris'
            (root / 'games').mkdir(parents=True)
            (root / 'games' / 'quake-1.yml').write_text(yaml.safe_dump({'game': {'exe': '/g/q.exe'}, 'system': {'prefix_command': 'obs-gamecapture'}}))
            (root / 'games' / 'doom-2.yml').write_text(yaml.safe_dump({'game': {'exe': '/g/d.exe'}}))
            with patch.object(play, 'running', return_value=False):
                play.lutris_hook(True, 'pentad', home=Path(directory), config=root)
                self.assertEqual(yaml.safe_load((root / 'system.yml').read_text()), {'system': {'prefix_command': 'pentad play --'}})
                quake = yaml.safe_load((root / 'games' / 'quake-1.yml').read_text())
                self.assertEqual(quake['system']['prefix_command'], 'pentad play -- obs-gamecapture')
                self.assertNotIn('system', yaml.safe_load((root / 'games' / 'doom-2.yml').read_text()))
                play.lutris_hook(False, 'pentad', home=Path(directory), config=root)
                self.assertEqual(yaml.safe_load((root / 'system.yml').read_text()), {'system': {}})
                quake = yaml.safe_load((root / 'games' / 'quake-1.yml').read_text())
                self.assertEqual(quake['system']['prefix_command'], 'obs-gamecapture')


if __name__ == '__main__':
    unittest.main()


class ScreenTest(unittest.TestCase):
    def test_the_screen_and_full_screen_are_valid_profile_fields(self):
        self.assertTrue(play.valid_profile({'screen': 'DP-1', 'fullscreen': True}))
        self.assertTrue(play.valid_profile({'screen': 'auto', 'fullscreen': False}))
        self.assertFalse(play.valid_profile({'screen': 'DP 1'}))
        self.assertFalse(play.valid_profile({'fullscreen': 'yes'}))

    def test_a_profile_screen_overrides_the_setting_and_auto_clears_it(self):
        value = settings(screen='DP-1', profiles={'steam-1': {'screen': 'auto'}, 'steam-2': {'screen': 'HDMI-A-1'}})
        self.assertEqual(play.effective_profile(value, 'steam-1')['screen'], '')
        self.assertEqual(play.effective_profile(value, 'steam-2')['screen'], 'HDMI-A-1')
        self.assertEqual(play.effective_profile(value, 'steam-3')['screen'], 'DP-1')

    def test_the_screen_goes_first_in_the_games_display_list(self):
        profile = dict(screen='DP-1', upscale='off', sharpness=50, fpsLimit=0, lowLatency=False, frameStats=False)
        _, extra, _ = play.plan(['game'], {}, profile)
        self.assertEqual(extra['SDL_VIDEO_DISPLAY_PRIORITY'], 'DP-1')
        _, extra, _ = play.plan(['game'], {'SDL_VIDEO_DISPLAY_PRIORITY': 'HDMI-A-1'}, profile)
        self.assertNotIn('SDL_VIDEO_DISPLAY_PRIORITY', extra)
        _, extra, _ = play.plan(['game'], {}, dict(profile, screen=''))
        self.assertNotIn('SDL_VIDEO_DISPLAY_PRIORITY', extra)

    def test_a_screen_needs_the_launch_option(self):
        self.assertTrue(play.hook_wanted(settings(screen='DP-1'), mangohud=False))
        self.assertTrue(play.hook_wanted(settings(profiles={'steam-1': {'screen': 'DP-1'}}), mangohud=False))
        self.assertFalse(play.hook_wanted(settings(diagnostics=False, saveBackups=False, profiles={'steam-1': {'screen': 'auto', 'fullscreen': True}}), mangohud=False))

    def test_the_settings_read_the_game_screen(self):
        with tempfile.TemporaryDirectory() as directory:
            Path(directory, 'interface.json').write_text(json.dumps({'gameScreen': 'DP-1'}))
            self.assertEqual(play.load_settings(directory)['screen'], 'DP-1')
            Path(directory, 'interface.json').write_text(json.dumps({'gameScreen': 'bad name'}))
            self.assertEqual(play.load_settings(directory)['screen'], '')


class SaveBackupHookTest(unittest.TestCase):
    def test_compat_tool_and_backup_on_a_new_build(self):
        with tempfile.TemporaryDirectory() as folder:
            tool = Path(folder) / 'Proton'
            tool.mkdir()
            (tool / 'version').write_text('1 proton-9.0-2\n')
            env = {'STEAM_COMPAT_TOOL_PATHS': f'/nope:{tool}', 'PATH': folder}
            self.assertEqual(play.compat_tool(env), str(tool))
            self.assertIsNone(play.back_up_saves('lutris-3', env))
            import pentad_save_backup as saves
            with patch.object(saves, 'before_start', return_value={'ok': True, 'path': '/b/620/x_update.tar.gz'}) as called:
                self.assertTrue(play.back_up_saves('steam-620', env)['ok'])
            called.assert_called_once_with('620', str(tool))
