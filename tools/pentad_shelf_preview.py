#!/usr/bin/env python3
"""Local Stash metadata and standard GNOME thumbnails, streamed as JSON lines."""
import json
import os
from pathlib import Path
import sys
import threading
import time
from urllib.parse import unquote, urlsplit

_icon_theme = None

def file_icon(names):
    global _icon_theme
    try:
        import gi
        gi.require_version('Gtk', '4.0')
        from gi.repository import Gtk
        if _icon_theme is None:
            _icon_theme = Gtk.IconTheme.new()
            _icon_theme.set_theme_name('Adwaita')
        for name in names:
            if not _icon_theme.has_icon(name):
                continue
            icon = _icon_theme.lookup_icon(name, [], 64, 1, Gtk.TextDirection.NONE, Gtk.IconLookupFlags.PRELOAD)
            file = icon.get_file()
            if file and file.get_path():
                return {'iconSource': file.get_uri(), 'iconSymbolic': name.endswith('-symbolic')}
    except (ImportError, ValueError, RuntimeError):
        pass
    return {}

def file_path(uri):
    parsed = urlsplit(uri)
    if parsed.scheme != 'file' or parsed.netloc.lower() not in ('', 'localhost') or parsed.query or parsed.fragment:
        raise ValueError('Only local file URIs are supported')
    path = unquote(parsed.path, errors='strict')
    if not path.startswith('/') or any(ord(c) < 32 for c in path):
        raise ValueError('Invalid file URI')
    return path

def pixel_size(path, mime):
    """Width and height of a picture from its header, for the tool panel's preview of a resize."""
    if not mime.startswith('image/'):
        return {}
    try:
        import gi
        gi.require_version('GdkPixbuf', '2.0')
        from gi.repository import GdkPixbuf
        found, width, height = GdkPixbuf.Pixbuf.get_file_info(path)
        return {'pixels': [width, height]} if found and width > 0 and height > 0 else {}
    except Exception:
        return {}

def metadata(uri):
    import gi
    gi.require_version('Gio', '2.0')
    from gi.repository import Gio
    try:
        path = file_path(uri)
        info = Gio.File.new_for_path(path).query_info(
            'standard::type,standard::content-type,standard::icon,standard::size,time::modified', Gio.FileQueryInfoFlags.NONE, None)
        folder = info.get_file_type() == Gio.FileType.DIRECTORY
        mime = info.get_content_type() or 'application/octet-stream'
        icon = info.get_icon()
        names = list(icon.get_names()) if isinstance(icon, Gio.ThemedIcon) else []
        size = {} if folder else {'size': info.get_size(), **pixel_size(path, mime)}
        return {'uri': uri, 'available': True, 'folder': folder, 'mimeType': mime, **size,
                'iconNames': names, 'mtime': info.get_attribute_uint64('time::modified'), 'thumbnail': '', **file_icon(names)}
    except Exception:
        return {'uri': uri, 'available': False, 'iconNames': ['text-x-generic'], 'thumbnail': '', **file_icon(['text-x-generic'])}

THUMBNAIL_SIZES = ('large', 'x-large', 'normal')

def thumbnail_directory(size='large'):
    cache = os.environ.get('XDG_CACHE_HOME') or str(Path.home() / '.cache')
    return Path(cache) / 'thumbnails' / size

def thumbnail_name(uri):
    import hashlib
    return hashlib.md5(uri.encode('utf-8')).hexdigest() + '.png'

def cached_thumbnail(uri, mtime):
    """A standard thumbnail some other app already made for this file and its current mtime."""
    from gi.repository import GdkPixbuf
    for size in THUMBNAIL_SIZES:
        path = thumbnail_directory(size) / thumbnail_name(uri)
        try:
            pixbuf = GdkPixbuf.Pixbuf.new_from_file(str(path))
        except Exception:
            continue
        if pixbuf.get_option('tEXt::Thumb::URI') == uri and pixbuf.get_option('tEXt::Thumb::MTime') == str(mtime):
            return path.as_uri()
    return ''

def save_thumbnail(pixbuf, uri, mtime):
    """Stores a thumbnail the way the freedesktop thumbnail spec asks, so file managers reuse it."""
    directory = thumbnail_directory()
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    target = directory / thumbnail_name(uri)
    temporary = directory / f'.{target.name}.{os.getpid()}.tmp'
    try:
        pixbuf.savev(str(temporary), 'png', ['tEXt::Thumb::URI', 'tEXt::Thumb::MTime'], [uri, str(mtime)])
        os.chmod(temporary, 0o600)
        os.replace(temporary, target)
    finally:
        temporary.unlink(missing_ok=True)
    return target.as_uri()

def run_quietly(command, seconds):
    import subprocess
    try:
        subprocess.run(command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       timeout=seconds, check=False)
    except (OSError, subprocess.SubprocessError):
        pass

def scaled_picture(path, size):
    from gi.repository import GdkPixbuf
    try:
        return GdkPixbuf.Pixbuf.new_from_file_at_scale(path, size, size, True).apply_embedded_orientation()
    except Exception:
        return None

def first_page(size):
    return ['pdftoppm', '-f', '1', '-l', '1', '-singlefile', '-png', '-scale-to', str(size)]

def render_without_factory(item):
    """A 256 px preview from the tools Pentad already uses: the image itself, a video frame
    through ffmpeg, or a PDF's first page through pdftoppm. None when nothing can draw it."""
    import shutil
    import tempfile
    from gi.repository import GdkPixbuf
    path, mime = file_path(item['uri']), item['mimeType']
    if mime.startswith('image/'):
        return scaled_picture(path, 256)
    with tempfile.TemporaryDirectory(prefix='pentad-thumb-') as scratch:
        output = Path(scratch) / 'frame.png'
        if mime.startswith('video/') and shutil.which('ffmpeg'):
            # A second in skips a black first frame; short clips fall back to the first one.
            for offset in ('1', '0'):
                run_quietly(['ffmpeg', '-nostdin', '-v', 'error', '-ss', offset, '-i', path, '-frames:v', '1',
                             '-vf', 'scale=256:256:force_original_aspect_ratio=decrease', '-y', str(output)], 4)
                if output.exists() and output.stat().st_size:
                    break
        elif mime == 'application/pdf' and shutil.which('pdftoppm'):
            run_quietly(first_page(256) + [path, str(output.with_suffix(''))], 4)
        if not output.exists():
            return None
        try:
            return GdkPixbuf.Pixbuf.new_from_file(str(output))
        except Exception:
            return None

def thumbnail(item, factory):
    if not item['available'] or item.get('folder'):
        return ''
    from gi.repository import Gio
    uri, mtime = item['uri'], item['mtime']
    path = factory.lookup(uri, mtime) if factory is not None else None
    if path:
        return Path(path).as_uri()
    if factory is None:
        cached = cached_thumbnail(uri, mtime)
        if cached:
            return cached
    pixbuf = None
    if factory is not None:
        cancellable = Gio.Cancellable()
        deadline = threading.Timer(2, cancellable.cancel)
        deadline.start()
        try:
            pixbuf = factory.generate_thumbnail(uri, item['mimeType'], cancellable)
        except Exception:
            pixbuf = None
        finally:
            deadline.cancel()
    if pixbuf is None:
        pixbuf = render_without_factory(item)
    if pixbuf is None:
        return ''
    try:
        if factory is None:
            return save_thumbnail(pixbuf, uri, mtime)
        factory.save_thumbnail(pixbuf, uri, mtime, None)
        path = factory.lookup(uri, mtime)
        return Path(path).as_uri() if path else ''
    except Exception:
        return ''

def emit(item):
    print(json.dumps(item, ensure_ascii=False), flush=True)

def remote_mount(path):
    """As in pentad-find, skip network and auto mounts before touching the file."""
    import re
    network = {'nfs', 'nfs4', 'cifs', 'smb3', 'smbfs', '9p', 'afs', 'ceph', 'coda', 'davfs', 'autofs'}
    with open('/proc/self/mountinfo', encoding='utf-8', errors='surrogateescape') as mounts:
        for line in mounts:
            fields, _, fs = line.partition(' - ')
            if not fs.startswith('fuse.') and fs.partition(' ')[0] not in network:
                continue
            point = re.sub(r'\\([0-7]{3})', lambda match: chr(int(match[1], 8)), fields.split()[4])
            if path == point or path.startswith(point.rstrip('/') + '/'):
                return True
    return False

def local_source(uri):
    """Pin one regular file, without resolving symlinks into an offline share or opening devices."""
    import stat
    path = file_path(uri)
    if path.startswith('//') or path != os.path.normpath(path) or remote_mount(path):
        raise ValueError('Not a local file')
    fd = os.open('/', os.O_PATH)
    try:
        for part in path.split('/')[1:]:
            next_fd = os.open(part, os.O_PATH | os.O_NOFOLLOW, dir_fd=fd)
            os.close(fd)
            fd = next_fd
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise ValueError('Not a regular file')
        return open(f'/proc/self/fd/{fd}', 'rb', buffering=0)
    finally:
        os.close(fd)

TEXT_LIMIT = 64 * 1024
PNG_LIMIT = 3 * 1024 * 1024
MEDIA_SUFFIXES = {
    'video': {'.mp4', '.mkv', '.webm', '.mov', '.avi', '.m4v', '.mpg', '.mpeg', '.ogv'},
    'audio': {'.mp3', '.flac', '.ogg', '.opus', '.wav', '.m4a', '.aac', '.aiff', '.aif', '.wma'},
}
# These demuxers read a single file. Do not follow playlists or open secondary inputs.
MEDIA_FORMATS = 'mov,matroska,webm,avi,mpeg,ogg,mp3,flac,wav,aac,aiff,asf'
MEDIA_INPUT = ['-protocol_whitelist', 'file', '-format_whitelist', MEDIA_FORMATS,
               '-probesize', '2000000', '-analyzeduration', '2000000']


def text_prefix(raw, truncated):
    import codecs
    import unicodedata
    encoding = 'utf-8-sig'
    if raw.startswith((codecs.BOM_UTF32_LE, codecs.BOM_UTF32_BE)):
        encoding = 'utf-32'
    elif raw.startswith((codecs.BOM_UTF16_LE, codecs.BOM_UTF16_BE)):
        encoding = 'utf-16'
    try:
        # A partial code point at the byte limit is omitted.
        value = codecs.getincrementaldecoder(encoding)().decode(raw, final=not truncated)
    except UnicodeError:
        return None
    if any(char not in '\t\r\n\f' and unicodedata.category(char) == 'Cc' for char in value):
        return None
    return value


def preview_png(raw):
    import base64
    if raw.startswith(b'\x89PNG\r\n\x1a\n') and len(raw) <= PNG_LIMIT:
        return {'image': 'data:image/png;base64,' + base64.b64encode(raw).decode('ascii')}
    return {}


def run_decoder(command, **options):
    # Quick Look runs on the main thread. Quickshell may SIGKILL its helper on dismissal,
    # so a decoder must also end if Python cannot unwind and reap it itself.
    import subprocess
    from pentad_tool_core import _die_with_parent
    parent = os.getpid()

    def configure_decoder():
        _die_with_parent()
        # The helper may have exited before the kernel notification was registered.
        if os.getppid() != parent:
            os._exit(1)

    return subprocess.run(command, preexec_fn=configure_decoder, **options)


def media_frame(fd, stream):
    import subprocess
    try:
        render = run_decoder(['ffmpeg', '-v', 'error', '-nostdin', '-threads', '1',
                                 '-filter_threads', '1', *MEDIA_INPUT, '-i', f'/proc/self/fd/{fd}',
                                 '-map', stream, '-frames:v', '1',
                                 '-vf', 'scale=768:768:force_original_aspect_ratio=decrease',
                                 '-c:v', 'png', '-threads', '1', '-f', 'image2pipe', 'pipe:1'],
                                pass_fds=(fd,), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.DEVNULL, timeout=2, check=True)
        return preview_png(render.stdout)
    except (OSError, subprocess.SubprocessError):
        return {}


def media_preview(source, kind):
    import math
    import subprocess
    fd = source.fileno()
    pinned = f'/proc/self/fd/{fd}'
    reply = {'available': True, 'kind': kind}
    try:
        probe = run_decoder(['ffprobe', '-v', 'error', *MEDIA_INPUT,
                                '-show_entries', 'format=duration,size:format_tags=title,artist:'
                                'stream=index,codec_type,width,height,duration:'
                                'stream_disposition=attached_pic:stream_tags=title,artist',
                                '-of', 'json', pinned],
                               pass_fds=(fd,), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                               stderr=subprocess.DEVNULL, timeout=2, check=True)
        facts = json.loads(probe.stdout)
    except FileNotFoundError:
        # ffmpeg can still draw the first picture when ffprobe is absent.
        return dict(reply, **media_frame(fd, '0:v:0'))
    except (OSError, ValueError, subprocess.SubprocessError):
        return reply
    streams = facts.get('streams', [])
    picture = next((stream for stream in streams if stream.get('codec_type') == 'video'
                    and not stream.get('disposition', {}).get('attached_pic')), None)
    audio = next((stream for stream in streams if stream.get('codec_type') == 'audio'), None)
    cover = next((stream for stream in streams if stream.get('disposition', {}).get('attached_pic')), None)
    if not picture and not audio:
        return reply
    info = facts.get('format', {})
    for candidate in (info.get('duration'), (picture or audio).get('duration')):
        try:
            duration = float(candidate)
        except (TypeError, ValueError):
            continue
        if math.isfinite(duration) and duration > 0:
            reply['duration'] = duration
            break
    reply.update(kind='video' if picture else 'audio', playable=True)
    if picture:
        size = info.get('size', '')
        reply.update(width=picture.get('width', 0), height=picture.get('height', 0),
                     size=int(size) if isinstance(size, str) and size.isdecimal() else os.fstat(fd).st_size)
    else:
        tags = {key.lower(): value for item in (audio, info) for key, value in item.get('tags', {}).items()}
        for key in ('title', 'artist'):
            if isinstance(tags.get(key), str):
                reply[key] = ' '.join(tags[key][:256].split())
    frame = picture or cover
    if frame:
        reply.update(media_frame(fd, f'0:{frame["index"]}'))
    return reply


def quick_look(uri, hold_media=False):
    """Render a bounded sample. A playback request keeps only the validated file descriptor open."""
    import subprocess
    sys.path.append(str(Path(__file__).resolve().parent))  # The worker runs under python -I.
    from pentad_read_input import sniff
    if not isinstance(uri, str) or len(uri) > 8192:
        return {'available': False}
    try:
        source = local_source(uri)
    except (OSError, ValueError):
        return {'available': False}
    with source:
        size = os.fstat(source.fileno()).st_size
        raw = os.pread(source.fileno(), TEXT_LIMIT, 0)
        mime = sniff(raw[:32]) or ''
        # A text file can begin with “BM”; the reserved BMP header bytes must be zero.
        if mime == 'image/bmp' and raw[6:10] != b'\0' * 4:
            mime = ''
        suffix = Path(file_path(uri)).suffix.lower()
        kind = 'pdf' if mime == 'application/pdf' else mime.partition('/')[0]
        if not mime:
            kind = next((key for key, suffixes in MEDIA_SUFFIXES.items() if suffix in suffixes), '')
        if kind in MEDIA_SUFFIXES:
            reply = media_preview(source, kind)
            if hold_media and reply.get('playable'):
                emit(dict(reply, playbackUri=f'file:///proc/{os.getpid()}/fd/{source.fileno()}'))
                # EOF or SIGTERM releases the file when the preview goes away.
                sys.stdin.buffer.read(1)
                return None
            return reply
        if kind in ('pdf', 'image'):
            reply = {'available': True, 'kind': kind}
            if size >= 64_000_000:
                return dict(reply, reason='too-large')
            try:
                if kind == 'pdf':
                    png = run_decoder(first_page(768) + ['-'], stdin=source, stdout=subprocess.PIPE,
                                         stderr=subprocess.DEVNULL, check=True, timeout=4).stdout
                else:
                    import gi
                    gi.require_version('GdkPixbuf', '2.0')
                    picture = scaled_picture(f'/proc/self/fd/{source.fileno()}', 768)
                    if not picture:
                        return reply
                    _, png = picture.save_to_bufferv('png', [], [])
            except (ImportError, OSError, ValueError, subprocess.SubprocessError):
                return reply
            return dict(reply, **preview_png(png))
        truncated = size > len(raw)
        value = text_prefix(raw, truncated) if not mime else None
        if value is not None:
            return {'available': True, 'kind': 'text', 'text': value, 'truncated': truncated}
        return {'available': True, 'reason': 'unsupported-format'}

def main():
    hold_media = sys.argv[1:] == ['--hold-media']
    read = sys.stdin.buffer.readline if hold_media else sys.stdin.buffer.read
    raw = read(1024 * 1024 + 1)
    if len(raw) > 1024 * 1024:
        raise ValueError('Input exceeds limit')
    request = json.loads(raw)
    if 'quickLook' in request:
        # Bound decoder allocations even for a small file with a huge declared resolution.
        import resource
        cap = 1024 * 1024 * 1024  # A 4K photo needs more than 512 MB of address space with current decoders.
        soft, hard = resource.getrlimit(resource.RLIMIT_AS)
        if soft == resource.RLIM_INFINITY or soft > cap:
            resource.setrlimit(resource.RLIMIT_AS, (cap, hard))
        if hold_media:
            import signal

            def terminate(signum, frame):
                # Unwind subprocess.run so it kills and reaps any decoder in flight.
                raise SystemExit(0)

            signal.signal(signal.SIGTERM, terminate)
        reply = quick_look(request['quickLook'], hold_media)
        if reply is not None:
            emit(reply)
        return
    uris = request.get('uris')
    if not isinstance(uris, list) or len(uris) > 350 or any(not isinstance(u, str) or len(u) > 8192 for u in uris):
        raise ValueError('Invalid file list')
    import gi
    gi.require_version('GdkPixbuf', '2.0')
    try:
        gi.require_version('GnomeDesktop', '4.0')
    except ValueError:
        try:
            gi.require_version('GnomeDesktop', '3.0')
        except ValueError:
            pass
    try:
        from gi.repository import GnomeDesktop
        factory = GnomeDesktop.DesktopThumbnailFactory.new(GnomeDesktop.DesktopThumbnailSize.LARGE)
    except (ImportError, ValueError):
        factory = None
    items = []
    for uri in dict.fromkeys(uris):
        item = metadata(uri)
        emit(item)
        items.append(item)
    deadline = time.monotonic() + 12
    for item in items:
        if time.monotonic() >= deadline:
            break
        source = thumbnail(item, factory)
        if source:
            emit(dict(item, thumbnail=source))

if __name__ == '__main__':
    try:
        main()
    except Exception as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
