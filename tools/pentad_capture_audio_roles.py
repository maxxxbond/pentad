"""Role of each audio stream requested by a completed Pentad recorder, in audio ordinal order.

The capture adapter invokes this module with the *final* path and the roles from the encoder
launch. No media or device names are read, stored or rewritten. An older/imported/changed clip
or a mismatch with the actual audio stream count must stay unlabelled.
"""
import os
import sqlite3
import stat
import sys
from contextlib import closing
from pathlib import Path

MAX_RECORDS = 2048
# Only the layouts Pentad's recorder actually requests.
LAYOUTS = {('system',), ('game',), ('mic',), ('system', 'mic'), ('game', 'mic')}


def _identity(path):
    path = Path(path)
    if not path.is_absolute():
        return None
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode) or info.st_size <= 0:
        return None
    return ':'.join(str(n) for n in (info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns))


def _database():
    state = Path(os.environ.get('XDG_STATE_HOME') or Path.home() / '.local/state')
    if not state.is_absolute():
        state = Path.home() / '.local/state'
    return state / 'pentad' / 'replay-audio-roles.sqlite3'


def note_capture_audio(path, roles):
    """Atomically note one finished file; failure is advisory, never a reason to lose a capture."""
    layout = tuple(roles)
    if layout not in LAYOUTS:
        return False
    try:
        key = _identity(path)
        if not key:
            return False
        db_path = _database()
        db_path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        # sqlite normally creates its database with mode 0644. Attribute this data only to the user.
        try:
            os.close(os.open(db_path, os.O_CREAT | os.O_WRONLY | os.O_EXCL, 0o600))
        except FileExistsError:
            pass
        with closing(sqlite3.connect(db_path.as_uri() + '?mode=rw', uri=True, timeout=0.3)) as db, db:
            db.execute('CREATE TABLE IF NOT EXISTS roles (identity TEXT UNIQUE, layout TEXT NOT NULL)')
            db.execute('INSERT OR REPLACE INTO roles VALUES (?, ?)', (key, ','.join(layout)))
            db.execute('DELETE FROM roles WHERE rowid IN (SELECT rowid FROM roles ORDER BY rowid DESC LIMIT -1 OFFSET ?)',
                       (MAX_RECORDS,))
        return True
    except (OSError, sqlite3.Error):
        return False


def capture_audio_roles(path, track_count):
    """Return roles for this exact file only when its probed number of audio streams agrees."""
    if type(track_count) is not int or track_count not in (1, 2):
        return ()
    try:
        key = _identity(path)
        if not key:
            return ()
        # Merely opening an old/imported clip must not create any database.
        with closing(sqlite3.connect(_database().as_uri() + '?mode=ro', uri=True, timeout=0.3)) as db:
            row = db.execute('SELECT layout FROM roles WHERE identity = ?', (key,)).fetchone()
        layout = tuple(row[0].split(',')) if row and isinstance(row[0], str) else ()
        return layout if len(layout) == track_count and layout in LAYOUTS else ()
    except (OSError, sqlite3.Error):
        return ()


if __name__ == '__main__':
    sys.exit(0 if len(sys.argv) in (3, 4) and note_capture_audio(sys.argv[1], sys.argv[2:]) else 1)
