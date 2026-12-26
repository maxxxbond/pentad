"""Recommended apps for the welcome tour: a command shell, a terminal, a browser, a file manager and a
media player.

`recommended_apps(dirs)` lists, per category, the choices Pentad knows, whether each one is installed
(its program for a shell, a visible desktop entry for the rest) and which one is the default now.

`install_recommended_apps(request, dirs)` takes {"picks": {category: choice id}} after the person
confirmed the step. Choices that are missing are installed with pacman, and a new login shell is set
with usermod, both by one fixed root script through pkexec, so the password is asked once, and only
when something needs it. A pick that is already installed needs no password at all. Then each pick
becomes the default: xdg-mime for the browser, the file manager and the media player, and
xdg-terminals.list (read by xdg-terminal-exec, which Pentad's own terminal commands try first) for
the terminal. Only choice ids from CHOICES are accepted, so nothing from the request reaches a
program as a name of its own.
"""
from __future__ import annotations

import os
import pwd
import re
import shutil
import subprocess
from pathlib import Path

# The first choice of each row is the one Pentad recommends (logic/welcome-apps.mjs says why).
# Each choice: the pacman package, and how it is found: a shell by its program, the rest by desktop id
# (the first id that exists wins; packages renamed theirs over the years).
CHOICES = {
    'shell': (
        {'id': 'fish', 'name': 'fish', 'package': 'fish', 'path': '/usr/bin/fish'},
        {'id': 'zsh', 'name': 'Zsh', 'package': 'zsh', 'path': '/usr/bin/zsh'},
        {'id': 'bash', 'name': 'Bash', 'package': 'bash', 'path': '/usr/bin/bash'},
    ),
    'terminal': (
        {'id': 'kitty', 'name': 'kitty', 'package': 'kitty', 'desktop': ('kitty.desktop',)},
        {'id': 'foot', 'name': 'foot', 'package': 'foot', 'desktop': ('org.codeberg.dnkl.foot.desktop', 'foot.desktop')},
        {'id': 'alacritty', 'name': 'Alacritty', 'package': 'alacritty', 'desktop': ('Alacritty.desktop', 'alacritty.desktop')},
        {'id': 'ghostty', 'name': 'Ghostty', 'package': 'ghostty', 'desktop': ('com.mitchellh.ghostty.desktop',)},
    ),
    'web': (
        {'id': 'firefox', 'name': 'Firefox', 'package': 'firefox', 'desktop': ('firefox.desktop',)},
        {'id': 'chromium', 'name': 'Chromium', 'package': 'chromium', 'desktop': ('chromium.desktop',)},
    ),
    'files': (
        {'id': 'nautilus', 'name': 'Files (Nautilus)', 'package': 'nautilus', 'desktop': ('org.gnome.Nautilus.desktop',)},
        {'id': 'thunar', 'name': 'Thunar', 'package': 'thunar', 'desktop': ('thunar.desktop', 'Thunar.desktop')},
        {'id': 'dolphin', 'name': 'Dolphin', 'package': 'dolphin', 'desktop': ('org.kde.dolphin.desktop',)},
    ),
    'media': (
        {'id': 'haruna', 'name': 'Haruna', 'package': 'haruna', 'desktop': ('org.kde.haruna.desktop',)},
        {'id': 'mpv', 'name': 'mpv', 'package': 'mpv', 'desktop': ('mpv.desktop',)},
        {'id': 'vlc', 'name': 'VLC', 'package': 'vlc', 'desktop': ('vlc.desktop', 'org.videolan.VLC.desktop')},
        {'id': 'celluloid', 'name': 'Celluloid', 'package': 'celluloid',
         'desktop': ('io.github.celluloid_player.Celluloid.desktop',)},
    ),
}
ORDER = ('shell', 'terminal', 'web', 'files', 'media')
# The MIME types a default is set for. The first one is read back as the current default.
MIMES = {
    'web': ('x-scheme-handler/https', 'x-scheme-handler/http', 'text/html'),
    'files': ('inode/directory',),
    'media': ('video/mp4', 'video/x-matroska', 'video/webm', 'audio/mpeg', 'audio/flac', 'audio/ogg', 'audio/x-wav'),
}
USER_PATTERN = re.compile(r'^[a-z_][a-z0-9_.-]{0,31}$')
# The password dialog, downloads and the install itself.
INSTALL_TIMEOUT = 900
# Runs as root. $1 is the user, $2 the new login shell or "-", the rest are package names. It refuses
# anything that is not a plain name or a shell listed in /etc/shells, whoever calls it.
ROOT_SCRIPT = r"""set -u
[ "$#" -ge 2 ] || exit 64
user="$1"; shell="$2"; shift 2
case "$user" in ''|-*|*[!a-z0-9_.-]*) exit 64 ;; esac
for name in "$@"; do
  case "$name" in ''|-*|*[!a-z0-9@._+-]*) exit 64 ;; esac
done
if [ "$#" -gt 0 ]; then
  pacman -S --needed --noconfirm -- "$@" || exit 1
fi
if [ "$shell" != "-" ]; then
  case "$shell" in /usr/bin/*) ;; *) exit 64 ;; esac
  grep -qxF -- "$shell" /etc/shells || exit 65
  usermod -s "$shell" "$user" || exit 1
fi
exit 0
"""


class AppsError(Exception):
    def __init__(self, reason: str, message: str = ''):
        super().__init__(reason)
        self.reason = reason
        self.message = message


def _choice(category: str, choice_id: object) -> dict | None:
    return next((choice for choice in CHOICES.get(category, ()) if choice['id'] == choice_id), None)


def _desktop_id(choice: dict, apps: dict) -> str:
    return next((desktop_id for desktop_id in choice.get('desktop', ()) if desktop_id in apps), '')


def _installed(choice: dict, apps: dict) -> bool:
    if 'path' in choice:
        return os.access(choice['path'], os.X_OK)
    return _desktop_id(choice, apps) != ''


def terminals_list(env=os.environ) -> Path:
    base = env.get('XDG_CONFIG_HOME') or os.path.join(env.get('HOME') or os.path.expanduser('~'), '.config')
    return Path(base) / 'xdg-terminals.list'


def _terminal_entries(env=os.environ) -> list[str]:
    try:
        text = terminals_list(env).read_text(encoding='utf-8')
    except (OSError, UnicodeDecodeError):
        return []
    return [line.strip() for line in text.splitlines() if line.strip() and not line.lstrip().startswith('#')]


def _login_shell() -> str:
    try:
        return pwd.getpwuid(os.getuid()).pw_shell or ''
    except KeyError:
        return ''


def _current(category: str, apps: dict, query, env) -> str:
    """The id of the choice that is the default now, or '' when it is something Pentad does not list."""
    if category == 'shell':
        name = os.path.basename(_login_shell())
        return next((choice['id'] for choice in CHOICES['shell'] if os.path.basename(choice['path']) == name), '')
    if category == 'terminal':
        entries = _terminal_entries(env)
        for entry in entries[:1]:
            for choice in CHOICES['terminal']:
                if entry in choice['desktop']:
                    return choice['id']
        return ''
    current = query(MIMES[category][0])
    return next((choice['id'] for choice in CHOICES[category] if current in choice['desktop']), '')


def _query_default(run):
    def query(mime: str) -> str:
        try:
            return run(['xdg-mime', 'query', 'default', mime]).strip()
        except (OSError, subprocess.SubprocessError):
            return ''
    return query


def recommended_apps(applications, run, env=os.environ, which=shutil.which) -> dict:
    """{"ok", "canInstall", "categories": [{"category", "current", "choices": [{"id", "name", "installed"}]}]}."""
    apps = applications()
    query = _query_default(run)
    categories = []
    for category in ORDER:
        categories.append({
            'category': category,
            'current': _current(category, apps, query, env),
            'choices': [{'id': choice['id'], 'name': choice['name'], 'installed': _installed(choice, apps)}
                        for choice in CHOICES[category]],
        })
    return {'ok': True, 'canInstall': which('pacman') is not None and which('pkexec') is not None,
            'categories': categories}


def _set_terminal(desktop_id: str, env=os.environ) -> None:
    """Puts the terminal first in xdg-terminals.list and keeps the other lines in their order."""
    path = terminals_list(env)
    try:
        lines = path.read_text(encoding='utf-8').splitlines()
    except FileNotFoundError:
        lines = []
    kept = [line for line in lines if line.strip() != desktop_id]
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(path.name + '.pentad-tmp')
    temporary.write_text('\n'.join([desktop_id] + kept) + '\n', encoding='utf-8')
    os.replace(temporary, path)


def validate_picks(request: dict) -> dict:
    picks = request.get('picks')
    if not isinstance(picks, dict) or not picks or len(picks) > len(ORDER):
        raise AppsError('invalid-request')
    for category, choice_id in picks.items():
        if category not in CHOICES or _choice(category, choice_id) is None:
            raise AppsError('invalid-request')
    return picks


def install_recommended_apps(request: dict, applications, run, env=os.environ, which=shutil.which,
                             privileged=subprocess.run) -> dict:
    picks = validate_picks(request)
    apps = applications()
    query = _query_default(run)
    missing = [_choice(category, choice_id)['package'] for category, choice_id in picks.items()
               if not _installed(_choice(category, choice_id), apps)]
    shell = ''
    if 'shell' in picks and _current('shell', apps, query, env) != picks['shell']:
        shell = _choice('shell', picks['shell'])['path']
    if missing or shell:
        if missing and which('pacman') is None:
            raise AppsError('no-pacman')
        pkexec = which('pkexec')
        if pkexec is None:
            raise AppsError('no-pkexec')
        try:
            user = pwd.getpwuid(os.getuid()).pw_name
        except KeyError as error:
            raise AppsError('failed') from error
        if not USER_PATTERN.match(user):
            raise AppsError('failed', 'unusual user name')
        try:
            done = privileged([pkexec, 'sh', '-c', ROOT_SCRIPT, 'pentad-apps', user, shell or '-', *missing],
                              capture_output=True, text=True, timeout=INSTALL_TIMEOUT)
        except subprocess.TimeoutExpired as error:
            raise AppsError('timeout') from error
        if done.returncode in (126, 127):
            raise AppsError('denied')
        if done.returncode == 65:
            raise AppsError('shell-not-allowed')
        if done.returncode != 0:
            text = (done.stderr or done.stdout or '').strip()
            raise AppsError('install-failed', text.splitlines()[-1][:200] if text else '')
        apps = applications()
    defaults = []
    not_found = []
    for category, choice_id in picks.items():
        if category == 'shell':
            continue
        desktop_id = _desktop_id(_choice(category, choice_id), apps)
        if not desktop_id:
            not_found.append(category)
            continue
        if category == 'terminal':
            _set_terminal(desktop_id, env)
        else:
            try:
                run(['xdg-mime', 'default', desktop_id, *MIMES[category]])
            except (OSError, subprocess.SubprocessError):
                not_found.append(category)
                continue
        defaults.append(category)
    return {'ok': True, 'installed': missing, 'shellChanged': bool(shell), 'defaults': defaults, 'notFound': not_found}
