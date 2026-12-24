#!/usr/bin/env python3
"""Starts a game with the graphics chosen in Settings → Games, and keeps the launchers pointed at it.

  pentad_play.py play [--dry-run] -- COMMAND...   start COMMAND (a launcher's game command) with the
                                                  game's profile: FSR upscaling through Gamescope, a
                                                  frame limit, low latency; on NVIDIA also DLSS and
                                                  Reflex through Proton's NVAPI. Anything that cannot be
                                                  worked out leaves the command as it is: the game
                                                  always starts.
  pentad_play.py hook apply|remove|status|sync    add Pentad's launch option to the games of Steam,
                                                  Heroic and Lutris (apply), take it out (remove),
                                                  report where it is (status), or add or remove it as
                                                  the settings ask (sync), as one JSON object.
  pentad_play.py keys PID...                      the game key (steam-730, heroic-gog-…, lutris-12) each
                                                  running game's process was started with, as JSON.

Gamescope has to start the game, so the launch option `pentad play -- %command%` is the only way in:
game mode sees a game only after it has started. A launcher is changed only while it is closed,
because Steam and Heroic write their own settings back when they quit; the file is backed up first.
Flatpak launchers cannot run programs outside their sandbox and are left alone.

The values are read from interface.json in Pentad's config folder; quickshell/logic/game-graphics.mjs
owns the same rules for the shell.
"""
import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pentad_sources as sources  # noqa: E402

HOME = Path.home()
CONFIG = Path(os.environ.get('XDG_CONFIG_HOME') or HOME / '.config')
DATA = Path(os.environ.get('XDG_DATA_HOME') or HOME / '.local/share')
STATE = Path(os.environ.get('XDG_STATE_HOME') or HOME / '.local/state')
# MangoHud's log of frame times, read by tools/pentad_game_stats.py for the summary after a game.
FRAMES = STATE / 'pentad' / 'frames'
MANGOHUD_LAYERS = (Path('/usr/share/vulkan/implicit_layer.d'), DATA / 'vulkan/implicit_layer.d')
MANGOHUD_OWN = ('MANGOHUD', 'MANGOHUD_CONFIG', 'MANGOHUD_CONFIGFILE', 'MANGOHUD_DLSYM')

QUALITIES = ('ultra', 'quality', 'balanced', 'performance')
RATIOS = dict(ultra=1.3, quality=1.5, balanced=1.7, performance=2.0)
FPS_LIMITS = (0, 30, 40, 45, 60, 72, 90, 120, 144, 165, 240)
REPLAY_LENGTHS = (15, 30, 60, 120, 300, 600, 1200, 3600, 7200)
REPLAY_QUALITIES = ('standard', 'high', 'ultra')
REFRESH_RATES = (60, 75, 100, 120, 144, 165, 180, 240, 280, 360)
MIX_LEVELS = (0, 10, 25, 50, 75, 100)
DEFAULTS = dict(gameUpscale=False, gameUpscaleQuality='quality', gameUpscaleSharpness=50, gameFpsLimit=0, gameLowLatency=False,
                gameLatestDlss=False,
                gameScreen='')
# An output name as Hyprland gives it (DP-1, HDMI-A-1); quickshell/logic/game-graphics.mjs validOutput.
OUTPUT = re.compile(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$')
GAME_KEY = re.compile(r'^(?:steam-\d{1,12}|lutris-\d{1,12}|heroic-(?:legendary|gog|nile|sideload)-[^\s/]{1,200})$')
LOW_LATENCY_DXVK = 'dxgi.maxFrameLatency = 1; d3d9.maxFrameLatency = 1'
# PCI vendor ids of the graphics cards in /sys/class/drm, strongest claim first: a computer with an
# NVIDIA card plays on it, an AMD card beats a built-in Intel one.
VENDORS = (('0x10de', 'nvidia'), ('0x1002', 'amd'), ('0x8086', 'intel'))
DRM = Path('/sys/class/drm')
# The driver forgets compiled shaders past its limit and compiles them again, which stutters. The limit
# (1 GB in Mesa and NVIDIA's driver) is smaller than one large game needs.
SHADER_CACHE = dict(amd=('MESA_SHADER_CACHE_MAX_SIZE', '12G'), intel=('MESA_SHADER_CACHE_MAX_SIZE', '12G'),
                    nvidia=('__GL_SHADER_DISK_CACHE_SIZE', '12000000000'))
SHADER_CACHE_ROOM = 40 * 10 ** 9  # free bytes on the disk before the cache may grow that far
# DLSS from Proton's updater with its newest preset, for super resolution, ray reconstruction and frame generation.
LATEST_DLSS = dict(PROTON_ENABLE_NGX_UPDATER='1', DXVK_NVAPI_DRS_NGX_DLSS_SR_OVERRIDE='on',
                   DXVK_NVAPI_DRS_NGX_DLSS_RR_OVERRIDE='on', DXVK_NVAPI_DRS_NGX_DLSS_FG_OVERRIDE='on',
                   DXVK_NVAPI_DRS_NGX_DLSS_SR_OVERRIDE_RENDER_PRESET_SELECTION='render_preset_latest',
                   DXVK_NVAPI_DRS_NGX_DLSS_RR_OVERRIDE_RENDER_PRESET_SELECTION='render_preset_latest')
NVIDIA_MODESET = Path('/sys/module/nvidia_drm/parameters/modeset')

STEAM_NATIVE = ('.local/share/Steam', '.steam/steam')
STEAM_FLATPAK = '.var/app/com.valvesoftware.Steam'
HEROIC_FLATPAK = '.var/app/com.heroicgameslauncher.hgl'
LUTRIS_FLATPAK = '.var/app/net.lutris.Lutris'


# ---- settings ---------------------------------------------------------------------------------------

def is_int(value):
    return isinstance(value, int) and not isinstance(value, bool)


def valid_profile(profile):
    if not isinstance(profile, dict):
        return False
    for field, value in profile.items():
        if field == 'upscale' and (value == 'off' or value in QUALITIES):
            continue
        if field == 'fpsLimit' and is_int(value) and value in FPS_LIMITS:
            continue
        if field == 'lowLatency' and isinstance(value, bool):
            continue
        # Fields the shell applies itself while the game is open (quickshell/logic/game-graphics.mjs).
        if field == 'replayLength' and (value == 'off' or is_int(value) and value in REPLAY_LENGTHS):
            continue
        if field == 'replayQuality' and value in REPLAY_QUALITIES:
            continue
        if field == 'refresh' and (value == 'max' or is_int(value) and value in REFRESH_RATES):
            continue
        if field in ('voiceLevel', 'musicLevel') and is_int(value) and value in MIX_LEVELS:
            continue
        if field == 'screen' and isinstance(value, str) and (value == 'auto' or OUTPUT.match(value)):
            continue
        if field == 'fullscreen' and isinstance(value, bool):
            continue
        return False
    return True


def load_settings(root=None):
    """The graphics keys of interface.json; a missing or wrong value falls back to its default."""
    root = Path(root) if root else CONFIG / 'pentad'
    try:
        document = json.loads((root / 'interface.json').read_text(encoding='utf-8'))
    except (OSError, ValueError):
        document = {}
    document = document if isinstance(document, dict) else {}
    value = lambda key, ok: document[key] if key in document and ok(document[key]) else DEFAULTS[key]
    profiles = document.get('gameProfiles')
    if not isinstance(profiles, dict) or len(profiles) > 500 or not all(
            isinstance(key, str) and GAME_KEY.match(key) and valid_profile(profile) for key, profile in profiles.items()):
        profiles = {}
    return dict(
        upscale=value('gameUpscale', lambda v: isinstance(v, bool)),
        quality=value('gameUpscaleQuality', lambda v: v in QUALITIES),
        sharpness=value('gameUpscaleSharpness', lambda v: is_int(v) and 0 <= v <= 100),
        fpsLimit=value('gameFpsLimit', lambda v: is_int(v) and v in FPS_LIMITS),
        lowLatency=value('gameLowLatency', lambda v: isinstance(v, bool)),
        latestDlss=value('gameLatestDlss', lambda v: isinstance(v, bool)),
        screen=value('gameScreen', lambda v: isinstance(v, str) and (v == '' or bool(OUTPUT.match(v)))),
        frameStats=document.get('gameFrameStats', True) is not False,
        diagnostics=document.get('gameDiagnostics', True) is not False,
        saveBackups=document.get('gameSaveBackups', True) is not False,
        profiles=profiles)


def effective_profile(settings, key):
    own = settings['profiles'].get(key) if key else None
    own = own if isinstance(own, dict) else {}
    screen = own.get('screen', settings.get('screen', ''))
    return dict(screen='' if screen == 'auto' else screen, upscale=own.get('upscale', settings['quality'] if settings['upscale'] else 'off'),
                sharpness=settings['sharpness'], fpsLimit=own.get('fpsLimit', settings['fpsLimit']),
                lowLatency=own.get('lowLatency', settings['lowLatency']), latestDlss=settings.get('latestDlss', False),
                frameStats=settings.get('frameStats', True),
                diagnostics=settings.get('diagnostics', True))


def mangohud_available(layers=MANGOHUD_LAYERS):
    """Whether MangoHud's Vulkan layer is installed, so a game can log its frame times."""
    for folder in layers:
        try:
            if any(path.name.lower().startswith('mangohud') for path in folder.glob('*.json')):
                return True
        except OSError:
            continue
    return False


def hook_wanted(settings, mangohud=None):
    if settings['upscale'] or settings['fpsLimit'] or settings['lowLatency'] or settings.get('latestDlss') or settings.get('screen'):
        return True
    if settings.get('frameStats') and (mangohud_available() if mangohud is None else mangohud):
        return True
    if settings.get('diagnostics') or settings.get('saveBackups'):
        return True
    return any(profile.get('upscale', 'off') != 'off' or profile.get('fpsLimit', 0) or profile.get('lowLatency') is True
               or profile.get('screen', 'auto') != 'auto' for profile in settings['profiles'].values())


# ---- which game is starting -----------------------------------------------------------------------

def lutris_game(name, directory):
    """Lutris names the game in GAME_NAME (and GAME_DIRECTORY); its id comes from Lutris' database."""
    for database in (DATA / 'lutris' / 'pga.db', HOME / LUTRIS_FLATPAK / 'data/lutris/pga.db'):
        if not database.is_file():
            continue
        rows = [row for row in sources.lutris_rows(database) if row[1] == name]
        if directory and len(rows) > 1:
            rows = [row for row in rows if row[4] == directory] or rows
        if rows:
            return f'lutris-{rows[0][0]}'
    return ''


def game_key(env):
    """The game's id in Spotlight's games source, from what its launcher puts in the environment."""
    for name in ('SteamAppId', 'SteamGameId'):
        value = env.get(name, '')
        if value.isdigit() and value != '0' and len(value) <= 12:
            return f'steam-{value}'
    runner, app = env.get('HEROIC_APP_RUNNER', ''), env.get('HEROIC_APP_NAME', '')
    if runner in ('legendary', 'gog', 'nile', 'sideload') and app:
        key = f'heroic-{runner}-{app}'
        return key if GAME_KEY.match(key) else ''
    if env.get('GAME_NAME'):
        return lutris_game(env['GAME_NAME'], env.get('GAME_DIRECTORY', ''))
    return ''


def process_env(pid, proc='/proc'):
    """A process's environment, or {} when it is gone or not ours."""
    try:
        raw = Path(proc, str(int(pid)), 'environ').read_bytes()
    except (OSError, ValueError):
        return {}
    env = {}
    for item in raw.split(b'\0'):
        name, sep, value = item.partition(b'=')
        if sep:
            env[name.decode('utf-8', 'replace')] = value.decode('utf-8', 'replace')
    return env


def keys(pids, proc='/proc'):
    """The game key of each window's process, for the shell's per-game settings: {pid: key or ''}."""
    return {str(pid): game_key(process_env(pid, proc)) for pid in pids if str(pid).isdigit()}


# ---- the command --------------------------------------------------------------------------------

def output_size(run=subprocess.run, name=''):
    """The screen `name` (else the focused one) in physical pixels, from Hyprland; None when it cannot
    be asked."""
    try:
        result = run(['hyprctl', '-j', 'monitors'], capture_output=True, text=True, timeout=2)
        monitors = json.loads(result.stdout) if result.returncode == 0 else []
    except (OSError, ValueError, subprocess.SubprocessError):
        return None
    monitors = [monitor for monitor in monitors if isinstance(monitor, dict)] if isinstance(monitors, list) else []
    monitor = next((m for m in monitors if name and m.get('name') == name), None) \
        or next((m for m in monitors if m.get('focused') is True), monitors[0] if monitors else None)
    if not monitor or not is_int(monitor.get('width')) or not is_int(monitor.get('height')):
        return None
    width, height = monitor['width'], monitor['height']
    if is_int(monitor.get('transform')) and monitor['transform'] % 2 == 1:
        width, height = height, width
    return (width, height) if width > 0 and height > 0 else None


def render_size(width, height, quality):
    ratio = RATIOS[quality]
    even = lambda value: max(2, round(value / ratio / 2) * 2)
    return min(width, even(width)), min(height, even(height))


def gpu_vendor(drm=DRM):
    """'nvidia', 'amd', 'intel', or '' when no card says."""
    found = set()
    try:
        for card in drm.iterdir():
            if re.fullmatch(r'card\d+', card.name):
                try:
                    found.add((card / 'device' / 'vendor').read_text().strip().lower())
                except OSError:
                    pass
    except OSError:
        return ''
    return next((name for vendor, name in VENDORS if vendor in found), '')


def nvidia_modeset(path=NVIDIA_MODESET):
    """Whether nvidia-drm runs with modeset=1, which Gamescope needs on NVIDIA; None without the module."""
    try:
        return path.read_text().strip().upper() in ('Y', '1')
    except OSError:
        return None


def inside_gamescope(command, env):
    """The game already runs in Gamescope: the person's own launch option or a Gamescope session."""
    return bool(env.get('GAMESCOPE_WAYLAND_DISPLAY')) or any(
        os.path.basename(part) in ('gamescope', '.gamescope-wrapped') for part in command)


def shader_cache_room(home=None):
    """Whether the disk with the home folder has room for a larger shader cache."""
    try:
        return shutil.disk_usage(home or HOME).free >= SHADER_CACHE_ROOM
    except OSError:
        return False


def frame_log(env, mangohud, own_config, folder=FRAMES):
    """MangoHud's variables for a hidden log of frame times, or a note why there is none: MangoHud is
    not installed, or the person set it up themselves (their overlay and logs stay theirs)."""
    if not mangohud:
        return {}, None
    if own_config or any(env.get(name) for name in MANGOHUD_OWN):
        return {}, 'MangoHud is set up by you; the summary after the game shows no frame rate'
    try:
        folder.mkdir(parents=True, exist_ok=True)
    except OSError:
        return {}, None
    return dict(MANGOHUD='1', MANGOHUD_CONFIG=f'no_display,autostart_log=1,log_interval=50,output_folder={folder}'), None


def plan(command, env, profile, size=None, gamescope=None, vendor='', modeset=None, frames=None, cache_room=False):
    """The command to run and the variables to add. `size` is the screen, `gamescope` its path,
    `vendor` the graphics card's maker ('' when unknown: every vendor's variables are added, each
    ignored where it does not apply), `modeset` whether nvidia-drm has modeset on, `frames` the
    variables that log frame times (frame_log), `cache_room` whether the shader cache may grow."""
    command, extra, notes = list(command), {}, []
    # On NVIDIA, Proton hands the game DLSS and Reflex only with its NVAPI library switched on.
    if vendor == 'nvidia' and not env.get('PROTON_ENABLE_NVAPI') and not env.get('PROTON_DISABLE_NVAPI'):
        extra['PROTON_ENABLE_NVAPI'] = '1'
    if vendor == 'nvidia' and profile.get('latestDlss') and not env.get('PROTON_DISABLE_NVAPI'):
        extra.update({name: value for name, value in LATEST_DLSS.items() if not env.get(name)})
    if cache_room and vendor in SHADER_CACHE and not env.get(SHADER_CACHE[vendor][0]):
        extra.update([SHADER_CACHE[vendor]])
    scaled = False
    if profile['upscale'] != 'off':
        if inside_gamescope(command, env):
            notes.append('already in Gamescope; upscaling left to it')
        elif not gamescope:
            notes.append('gamescope is not installed; the game starts without upscaling')
        elif not size:
            notes.append('the screen size is unknown; the game starts without upscaling')
        elif vendor == 'nvidia' and modeset is False:
            notes.append('nvidia-drm runs without modeset=1, which Gamescope needs; the game starts without upscaling')
        else:
            width, height = size
            game_width, game_height = render_size(width, height, profile['upscale'])
            wrapper = [gamescope, '-W', str(width), '-H', str(height), '-w', str(game_width), '-h', str(game_height),
                       '-F', 'fsr', '--fsr-sharpness', str(round((100 - profile['sharpness']) / 5)), '-f']
            if profile['fpsLimit']:
                wrapper += ['-r', str(profile['fpsLimit'])]
            command = wrapper + ['--'] + command
            scaled = True
    if profile['fpsLimit'] and not scaled:
        # DXVK (Direct3D 8-11) and VKD3D-Proton (Direct3D 12) limit the frames of games under Proton.
        for name in ('DXVK_FRAME_RATE', 'VKD3D_FRAME_RATE'):
            if not env.get(name):
                extra[name] = str(profile['fpsLimit'])
    if profile['lowLatency']:
        # AMD and Intel: Mesa's Anti-Lag layer. NVIDIA: one queued frame in OpenGL, and Reflex in
        # Vulkan games through DXVK-NVAPI's layer (Direct3D games get Reflex from NVAPI itself); the
        # game's own Reflex switch still has to be on.
        if vendor != 'nvidia' and not env.get('ENABLE_LAYER_MESA_ANTI_LAG'):
            extra['ENABLE_LAYER_MESA_ANTI_LAG'] = '1'
        if vendor not in ('amd', 'intel') and not env.get('__GL_MaxFramesAllowed'):
            extra['__GL_MaxFramesAllowed'] = '1'
        if vendor == 'nvidia' and not env.get('DXVK_NVAPI_VKREFLEX'):
            extra['DXVK_NVAPI_VKREFLEX'] = '1'
        own = env.get('DXVK_CONFIG', '').strip().rstrip(';')
        if 'maxFrameLatency' not in own:
            extra['DXVK_CONFIG'] = f'{own}; {LOW_LATENCY_DXVK}' if own else LOW_LATENCY_DXVK
    # The game's screen first in its list of displays, so it opens there at that screen's resolution
    # (SDL 3 on X11, Wayland and KMSDRM; quickshell/services/GameHub.qml moves what still opens elsewhere).
    if profile.get('screen') and not scaled and not env.get('SDL_VIDEO_DISPLAY_PRIORITY'):
        extra['SDL_VIDEO_DISPLAY_PRIORITY'] = profile['screen']
    # Gamescope started here would log its own frames instead of the game's.
    if frames and not scaled:
        extra.update(frames)
    return command, extra, notes


def compat_tool(env):
    """The folder of the Proton a Steam game starts through (STEAM_COMPAT_TOOL_PATHS), or ''."""
    for folder in str(env.get('STEAM_COMPAT_TOOL_PATHS', '')).split(':'):
        if folder.startswith('/') and (Path(folder) / 'version').is_file():
            return folder
    return ''


def back_up_saves(key, env, run=subprocess.Popen):
    """Before a Steam game's first start on a new build or a new Proton, its saves are packed
    (tools/pentad_save_backup.py); the island hears of it through a notification."""
    if not key.startswith('steam-'):
        return None
    import pentad_save_backup as saves
    result = saves.before_start(key[len('steam-'):], compat_tool(env))
    if result and result.get('ok') and shutil.which('notify-send', path=env.get('PATH')):
        from pentad_i18n import Text
        text = Text.from_env(env)
        reason = 'Before the game update' if Path(result['path']).name.endswith('_update.tar.gz') else 'Before the Proton update'
        try:
            run(['notify-send', '-a', 'Pentad', '-i', 'document-save', '--', text('Saves backed up'), text(reason)],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        except OSError:
            pass
    return result


def play(arguments, env=None, settings_root=None):
    env = dict(os.environ if env is None else env)
    dry = False
    if arguments[:1] == ['--dry-run']:
        dry, arguments = True, arguments[1:]
    if arguments[:1] == ['--']:
        arguments = arguments[1:]
    if not arguments:
        print('Usage: pentad play [--dry-run] -- COMMAND...', file=sys.stderr)
        return 2
    command, extra, notes, key, watched = arguments, {}, [], '', False
    try:
        key = game_key(env)
        profile = effective_profile(load_settings(settings_root), key)
        watched = profile['diagnostics']
        size = output_size(name=profile.get('screen', '')) if profile['upscale'] != 'off' else None
        vendor = gpu_vendor()
        frames, frame_note = frame_log(env, mangohud_available(), (CONFIG / 'MangoHud' / 'MangoHud.conf').is_file()) \
            if profile['frameStats'] else ({}, None)
        command, extra, notes = plan(arguments, env, profile, size, shutil.which('gamescope', path=env.get('PATH')),
                                     vendor, nvidia_modeset() if vendor == 'nvidia' else None, frames, shader_cache_room())
        if frame_note:
            notes.append(frame_note)
    except Exception as error:  # the game must start even when Pentad's part fails
        notes = [f'profile not applied: {error}']
        command, extra = arguments, {}
    if dry:
        print(json.dumps(dict(game=key, command=command, environment=extra, notes=notes)))
        return 0
    try:
        if key and load_settings(settings_root).get('saveBackups', True):
            saved = back_up_saves(key, env)
            if saved and not saved.get('ok'):
                notes.append(f"saves not backed up: {saved.get('reason')}")
    except Exception as error:  # a backup never keeps a game from starting
        notes.append(f'saves not backed up: {error}')
    for note in notes:
        print(f'pentad play: {note}', file=sys.stderr)
    env.update(extra)
    if watched:
        try:
            return play_watched(command, env, key)
        except Exception as error:  # diagnostics never keep a game from starting
            print(f'pentad play: diagnostics off for this launch: {error}', file=sys.stderr)
    try:
        os.execvpe(command[0], command, env)
    except OSError as error:
        print(f'pentad play: cannot start {command[0]}: {error}', file=sys.stderr)
        return 127


def play_watched(command, env, key, diag=None, popen=subprocess.Popen):
    """Starts the game as a child instead of replacing this process, so what it prints goes to a log
    and how it ended is known (tools/pentad_game_diag.py reads both when the game closes). Signals
    sent to this process reach the game. Raises before the game starts when the log cannot be made."""
    if diag is None:
        import pentad_game_diag as diag
    started = time.time()
    path, log = diag.open_log(key, started)
    env = dict(env)
    env.update(diag.launch_environment(env))
    try:
        child = popen(command, env=env, stdout=log, stderr=log)
    finally:
        os.close(log)
    record = dict(key=key, pid=child.pid, started=started, log=str(path), proton=diag.proton_of(command),
                  command=os.path.basename(command[0]))
    try:
        diag.write_run(record)
    except OSError:
        pass
    for number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(number, lambda received, _frame: child.send_signal(received) if child.poll() is None else None)
    code = child.wait()
    record.update(ended=time.time(), code=code if code >= 0 else None, signal=-code if code < 0 else 0)
    try:
        diag.write_run(record)
    except OSError:
        pass
    return code if code >= 0 else 128 - code


# ---- the launchers -------------------------------------------------------------------------------

def hook_command():
    """How launchers call Pentad: `pentad` when it is this install's own script on the PATH, else
    that script's full path, so a launcher never reaches an older `pentad` that has no `play`."""
    here = Path(__file__).resolve().parent
    found = shutil.which('pentad')
    # tools/ in a checkout, dist/quickshell/helpers/ in a checkout's build, share/pentad/quickshell/helpers/
    # in an install.
    candidates = (here.parent / 'scripts' / 'pentad',
                  here.parents[2] / 'scripts' / 'pentad' if len(here.parents) > 2 else None,
                  here.parents[3] / 'bin' / 'pentad' if len(here.parents) > 3 else None)
    for candidate in candidates:
        if candidate and candidate.is_file():
            if found and Path(found).resolve() == candidate.resolve():
                return 'pentad'
            return str(candidate)
    return 'pentad' if found else ''


HOOK_PATTERN = re.compile(r"(?:'[^']*pentad'|\S*pentad) play --\s*")


def running(name, proc='/proc'):
    try:
        entries = os.listdir(proc)
    except OSError:
        return False
    for entry in entries:
        if entry.isdigit():
            try:
                with open(os.path.join(proc, entry, 'comm'), encoding='utf-8', errors='replace') as handle:
                    if handle.read().strip() == name:
                        return True
            except OSError:
                continue
    return False


def write_atomic(path, text):
    path = Path(path)
    existed = path.is_file()
    if existed:
        shutil.copy2(path, path.with_name(path.name + '.pentad-backup'))
    handle, temporary = tempfile.mkstemp(dir=path.parent, prefix='.' + path.name + '.')
    try:
        with os.fdopen(handle, 'w', encoding='utf-8') as stream:
            stream.write(text)
        if existed:
            shutil.copymode(path, temporary)
        os.replace(temporary, path)
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise


def with_hook(options, command):
    """Steam launch options with Pentad's in front of %command%; an existing hook gets this command."""
    options = options or ''
    found = HOOK_PATTERN.search(options)
    if found:  # a hook written by another install may call a `pentad` that cannot play
        return options[:found.start()] + f'{command} play -- ' + options[found.end():]
    hook = f'{command} play -- %command%'
    if '%command%' in options:
        return options.replace('%command%', hook, 1)
    return f'{hook} {options}'.strip()


def without_hook(options):
    options = HOOK_PATTERN.sub('', options or '', count=1)
    return '' if options.strip() == '%command%' else options


# Steam's KeyValues text, kept in order with the strings as written (escapes included), so a file
# Pentad rewrites differs only where a launch option changed.
KV_TOKEN = re.compile(r'\s+|//[^\n]*|"((?:[^"\\]|\\.)*)"|([{}])|(\S+)')


def kv_parse(text):
    root, stack, key = [], [], None
    current = root
    position = 0
    while position < len(text):
        match = KV_TOKEN.match(text, position)
        if not match:
            raise ValueError('unreadable file')
        position = match.end()
        quoted, brace, bare = match.group(1), match.group(2), match.group(3)
        if brace == '{':
            if key is None:
                raise ValueError('a block without a name')
            child = []
            current.append([key, child])
            stack.append(current)
            current, key = child, None
        elif brace == '}':
            if not stack or key is not None:
                raise ValueError('unbalanced block')
            current = stack.pop()
        elif bare is not None:
            raise ValueError('unquoted text')  # conditions such as [$WIN32] are not written by Steam here
        elif quoted is not None:
            if key is None:
                key = quoted
            else:
                current.append([key, quoted])
                key = None
    if stack or key is not None:
        raise ValueError('unfinished file')
    return root


def kv_dump(entries, depth=0):
    lines = []
    indent = '\t' * depth
    for key, value in entries:
        if isinstance(value, list):
            lines += [f'{indent}"{key}"', f'{indent}{{', kv_dump(value, depth + 1), f'{indent}}}'] if value else \
                [f'{indent}"{key}"', f'{indent}{{', f'{indent}}}']
        else:
            lines.append(f'{indent}"{key}"\t\t"{value}"')
    return '\n'.join(line for line in lines if line != '')


def kv_child(entries, name, create=False):
    for entry in entries:
        if entry[0].lower() == name.lower() and isinstance(entry[1], list):
            return entry[1]
    if not create:
        return None
    child = []
    entries.append([name, child])
    return child


def kv_escape(text):
    return text.replace('\\', '\\\\').replace('"', '\\"')


def steam_update(text, appids, change):
    """localconfig.vdf with `change(options)` applied to the launch options of every app in `appids`."""
    tree = kv_parse(text)
    store = kv_child(tree, 'UserLocalConfigStore', create=True)
    apps = store
    for name in ('Software', 'Valve', 'Steam', 'apps'):
        apps = kv_child(apps, name, create=True)
    changed = 0
    for appid in appids:
        app = kv_child(apps, appid, create=change is not without_hook)
        if app is None:
            continue
        entry = next((item for item in app if item[0].lower() == 'launchoptions' and isinstance(item[1], str)), None)
        before = entry[1] if entry else ''
        after = kv_escape(change(before.replace('\\"', '"').replace('\\\\', '\\')))
        if after == before:
            continue
        if entry:
            entry[1] = after
        else:
            app.append(['LaunchOptions', after])
        changed += 1
    return kv_dump(tree) + '\n', changed


def steam_hook(want, command, home=HOME, write=None):
    roots, seen = [], set()
    for name in STEAM_NATIVE:
        try:
            real = (home / name).resolve(strict=True)
        except OSError:
            continue
        if real not in seen:
            seen.add(real)
            roots.append(real)
    if not roots:
        return dict(id='steam', state='flatpak' if (home / STEAM_FLATPAK).is_dir() else 'absent')
    configs = [path for root in roots for path in sorted((root / 'userdata').glob('*/config/localconfig.vdf'))]
    if not configs:
        return dict(id='steam', state='absent')
    appids = sorted({game['key'][6:] for game in sources.steam(roots=[str(root) for root in roots])})
    change = (lambda options: with_hook(options, command)) if want else without_hook
    updates = []
    for path in configs:
        text, changed = steam_update(path.read_text(errors='replace'), appids, change)
        if changed:
            updates.append((path, text))
    return finish('steam', want, updates, write, games=len(appids))


def finish(launcher, want, updates, write, **extra):
    """Writes the changed files unless the launcher is open, and says where it stands."""
    if updates and running(launcher):
        return dict(id=launcher, state='waiting', **extra)
    for path, text in updates:
        (write or write_atomic)(path, text)
    state = ('pending' if updates else 'hooked' if want else 'clear') if write is DRY else ('hooked' if want else 'clear')
    return dict(id=launcher, state=state, **extra)


def DRY(path, text):  # noqa: N802 - a marker: status reads what apply would write
    pass


def heroic_entry(command):
    return dict(exe=command if command.startswith('/') else shutil.which(command) or command, args='play --')


def is_heroic_hook(entry):
    return isinstance(entry, dict) and os.path.basename(str(entry.get('exe', ''))) == 'pentad' \
        and str(entry.get('args', '')).strip() == 'play --'


def heroic_settings(document, games_config):
    """The settings objects that hold wrapperOptions: the defaults, or one per game."""
    if not isinstance(document, dict):
        return []
    if not games_config:
        return [document['defaultSettings']] if isinstance(document.get('defaultSettings'), dict) else []
    return [value for key, value in document.items() if key not in ('version', 'explicit') and isinstance(value, dict)]


def heroic_change(document, games_config, want, command):
    changed = False
    for settings in heroic_settings(document, games_config):
        wrappers = settings.get('wrapperOptions') if isinstance(settings.get('wrapperOptions'), list) else []
        kept = [entry for entry in wrappers if not is_heroic_hook(entry)]
        after = [heroic_entry(command)] + kept if want else kept
        if after != wrappers:
            settings['wrapperOptions'] = after
            changed = True
    return changed


def json_indent(text):
    match = re.search(r'\n([ \t]+)"', text)
    return match.group(1) if match else 2


def heroic_hook(want, command, home=HOME, config=None, write=None):
    root = Path(config) if config else CONFIG / 'heroic'
    if not (root / 'config.json').is_file():
        return dict(id='heroic', state='flatpak' if (home / HEROIC_FLATPAK).is_dir() else 'absent')
    files = [(root / 'config.json', False)] + [(path, True) for path in sorted((root / 'GamesConfig').glob('*.json'))[:4096]]
    updates = []
    for path, games_config in files:
        try:
            text = path.read_text(encoding='utf-8')
            document = json.loads(text)
        except (OSError, ValueError):
            continue
        if heroic_change(document, games_config, want, command):
            updates.append((path, json.dumps(document, indent=json_indent(text), ensure_ascii=False) + '\n'))
    return finish('heroic', want, updates, write)


def lutris_prefix(value, want, command):
    value = value if isinstance(value, str) else ''
    if want:
        return value if HOOK_PATTERN.search(value) else f'{command} play -- {value}'.strip()
    return HOOK_PATTERN.sub('', value, count=1).strip()


def lutris_hook(want, command, home=HOME, config=None, write=None):
    root = Path(config) if config else (CONFIG / 'lutris' if (CONFIG / 'lutris').is_dir() else DATA / 'lutris')
    if not (root / 'games').is_dir() and not (root / 'system.yml').is_file():
        return dict(id='lutris', state='flatpak' if (home / LUTRIS_FLATPAK).is_dir() else 'absent')
    try:
        import yaml  # Lutris itself needs PyYAML, so it is there wherever Lutris is installed natively
    except ImportError:
        return dict(id='lutris', state='error', reason='python-yaml is missing')
    updates = []
    for path in [root / 'system.yml'] + sorted((root / 'games').glob('*.yml'))[:4096]:
        system_file = path.name == 'system.yml'
        try:
            document = yaml.safe_load(path.read_text(encoding='utf-8')) if path.is_file() else {}
        except (OSError, yaml.YAMLError):
            continue
        document = document if isinstance(document, dict) else {}
        system = document.get('system') if isinstance(document.get('system'), dict) else {}
        before = system.get('prefix_command')
        if not system_file and not before:
            continue  # a game without its own prefix gets the one in system.yml
        after = lutris_prefix(before, want, command)
        if after == (before or ''):
            continue
        if after:
            system['prefix_command'] = after
        else:
            system.pop('prefix_command', None)
        document['system'] = system
        updates.append((path, yaml.safe_dump(document, default_flow_style=False, allow_unicode=True)))
    return finish('lutris', want, updates, write)


def hook(action, settings_root=None, home=HOME):
    command = hook_command()
    want = hook_wanted(load_settings(settings_root)) if action in ('status', 'sync') else action == 'apply'
    if '"' in command or '\\' in command:
        return dict(wanted=want, command='', launchers=[], reason='the path to pentad cannot be written into launchers')
    if not command:
        if want:
            return dict(wanted=want, command='', launchers=[], reason='pentad is not installed')
        command = 'pentad'  # removing needs no path: any `… pentad play --` is Pentad's
    quoted = shlex.quote(command)
    write = DRY if action == 'status' else None
    launchers = []
    for step in (steam_hook, heroic_hook, lutris_hook):
        try:
            launchers.append(step(want, command if step is heroic_hook else quoted, home=home, write=write))
        except Exception as error:  # one broken launcher must not stop the others
            launchers.append(dict(id=step.__name__.split('_')[0], state='error', reason=str(error)[:200]))
    return dict(wanted=want, command=f'{quoted} play -- %command%', launchers=launchers)


def main(argv):
    if argv[:1] == ['play']:
        return play(argv[1:])
    if argv[:1] == ['keys']:
        print(json.dumps(keys(argv[1:65])))
        return 0
    if len(argv) == 2 and argv[0] == 'hook' and argv[1] in ('apply', 'remove', 'status', 'sync'):
        print(json.dumps(hook(argv[1])))
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
