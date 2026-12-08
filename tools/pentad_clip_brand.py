#!/usr/bin/env python3
"""The quiet mark on vertical clip exports: the game's logo, the moment a game adapter caught, and
where the clip was recorded ("Pentad · Arch Linux"), drawn as one transparent picture that ffmpeg
lays over the 9:16 frame.

Two looks, both white and small, kept inside the parts of the frame that short-video apps leave free
of their own buttons:
  hallmark  the Pentad mark in a hairline pentagon, like a maker's stamp on metal, with the words
            engraved beside it; the game's logo opposite.
  edge      one line of edge code up the left side, as on a strip of film: game, moment, Pentad,
            system, date.

Drawing needs pycairo (python-cairo, already used by the screenshot editor); without it the export
simply has no mark. Also a small command line:
  pentad_clip_brand.py note <clip> <text>   remembers what a game adapter caught in a clip
"""
import json
import math
import os
import re
import sys
import tempfile
import time
from pathlib import Path

STYLES = ('hallmark', 'edge', 'off')
WIDTH, HEIGHT = 1080, 1920
# Short-video apps put their title bar over the top and their buttons and caption over the bottom
# and the right side; nothing of the mark goes there.
SAFE_TOP, SAFE_BOTTOM = 220, 1600
MOMENTS_LIMIT = 500

HERE = Path(__file__).resolve().parent


def _assets():
    """The shell's assets folder: next to the helpers when installed, quickshell/assets in the source."""
    for folder in (HERE.parent / 'assets', HERE.parent / 'quickshell' / 'assets'):
        if folder.is_dir():
            return folder
    return None


# ---- what the mark says ----

def system_name(root='/'):
    """The system's own name from os-release ("Arch Linux", "CachyOS Linux", "Fedora Linux"), without
    its version, or ''."""
    for path in ('etc/os-release', 'usr/lib/os-release'):
        try:
            text = (Path(root) / path).read_text(encoding='utf-8', errors='replace')
        except OSError:
            continue
        values = {}
        for line in text.splitlines():
            key, sep, value = line.partition('=')
            if sep and key.strip():
                values[key.strip()] = value.strip().strip('"\'')
        name = values.get('NAME') or values.get('PRETTY_NAME') or ''
        return re.sub(r'[\x00-\x1f\x7f]', '', name).strip()[:40]
    return ''


def folder_name(title):
    """A game's folder name inside the clips folder (logic/instant-replay.mjs gameFolderName)."""
    name = re.sub(r'\s+', ' ', re.sub(r'[\x00-\x1f\x7f/\\]+', ' ', str(title or ''))).strip()
    name = name.lstrip('.').strip()[:80].strip()
    return '' if name == '..' else name


def game_art(game, listing=None):
    """The logo picture of the game whose clips folder is `game`, from the launchers' libraries
    (Steam keeps a transparent logo.png per game), or None."""
    if not game:
        return None
    try:
        if listing is None:
            from pentad_sources import games as listing
        for item in listing():
            if folder_name(item.get('title')) == game and item.get('logo'):
                path = Path(item['logo'])
                return path if path.is_file() else None
    except Exception:  # a broken launcher library must not stop the export
        return None
    return None


def _moments_file():
    state = os.environ.get('XDG_STATE_HOME') or str(Path.home() / '.local' / 'state')
    return Path(state) / 'pentad' / 'clip-moments.json'


def _read_moments(path):
    try:
        data = json.loads(path.read_text(encoding='utf-8'))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def clean_text(text, limit=48):
    return re.sub(r'\s+', ' ', re.sub(r'[\x00-\x1f\x7f]', ' ', str(text or ''))).strip()[:limit]


def note(clip, text, path=None):
    """Remembers what a game adapter caught in `clip` ("3 kills", "Ace"), by its file name, which
    stays the same when the clip moves into its game's folder. Keeps the newest MOMENTS_LIMIT."""
    path = path or _moments_file()
    name, text = Path(clip).name, clean_text(text)
    if not name or not text:
        return False
    data = _read_moments(path)
    data.pop(name, None)
    data[name] = text
    while len(data) > MOMENTS_LIMIT:
        data.pop(next(iter(data)))
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile('w', encoding='utf-8', dir=path.parent, delete=False) as out:
        json.dump(data, out, ensure_ascii=False)
    os.replace(out.name, path)
    return True


def moment(clip, path=None):
    """What a game adapter caught in `clip`, or ''."""
    return clean_text(_read_moments(path or _moments_file()).get(Path(clip).name, ''))


# ---- drawing ----

def _mark_paths():
    """The shell's symbolic mark as (opacity, [(command, numbers)]) pieces in a 28 × 28 box."""
    assets = _assets()
    try:
        text = (assets / 'icons' / 'brand' / 'logo-symbolic.svg').read_text(encoding='utf-8') if assets else ''
    except OSError:
        text = ''
    pieces = []
    for match in re.finditer(r'<path\b([^>]*)>', text):
        attributes = match.group(1)
        data = re.search(r'\sd="([^"]+)"', attributes)
        if not data:
            continue
        opacity = re.search(r'fill-opacity="([0-9.]+)"', attributes)
        commands = [(name, [float(n) for n in re.findall(r'-?[0-9]*\.?[0-9]+(?:e-?[0-9]+)?', numbers)])
                    for name, numbers in re.findall(r'([MLCZ])([^MLCZ]*)', data.group(1))]
        pieces.append((float(opacity.group(1)) if opacity else 1.0, commands))
    return pieces


def _draw_mark(cr, x, y, size, alpha):
    pieces = _mark_paths()
    if not pieces:
        return
    cr.save()
    cr.translate(x, y)
    cr.scale(size / 28, size / 28)
    for opacity, commands in pieces:
        cr.new_path()
        for name, n in commands:
            if name == 'M':
                cr.move_to(*n[:2])
            elif name == 'L':
                for i in range(0, len(n) - 1, 2):
                    cr.line_to(n[i], n[i + 1])
            elif name == 'C':
                for i in range(0, len(n) - 5, 6):
                    cr.curve_to(*n[i:i + 6])
            elif name == 'Z':
                cr.close_path()
        cr.set_source_rgba(1, 1, 1, alpha * opacity)
        cr.fill()
    cr.restore()


def _font(cr, size, bold=False, italic=False):
    import cairo
    # Spaced capitals of the shell's own face; Geist Mono is not something the shell ships.
    family = 'Geist'
    cr.select_font_face(family, cairo.FONT_SLANT_ITALIC if italic else cairo.FONT_SLANT_NORMAL,
                        cairo.FONT_WEIGHT_BOLD if bold else cairo.FONT_WEIGHT_NORMAL)
    cr.set_font_size(size)


def _spaced_width(cr, text, spacing):
    return sum(cr.text_extents(ch).x_advance for ch in text) + spacing * max(0, len(text) - 1)


def _spaced(cr, x, y, text, spacing):
    """Text with letter spacing, which cairo's own text has not: an engraving's spaced capitals."""
    for ch in text:
        cr.move_to(x, y)
        cr.show_text(ch)
        x += cr.text_extents(ch).x_advance + spacing
    return x


def _shadow_text(cr, draw, alpha):
    """Draws `draw` twice: a soft dark copy under it, so white text reads over a bright sky."""
    cr.save()
    cr.set_source_rgba(0, 0, 0, 0.28 * alpha)
    for dx, dy in ((0, 1.5), (0, 2.5)):
        cr.save()
        cr.translate(dx, dy)
        draw()
        cr.restore()
    cr.restore()
    cr.set_source_rgba(1, 1, 1, alpha)
    draw()


def _logo(cr, logo, x, y, max_w, max_h, alpha, anchor_bottom=False):
    """The game's logo as a white silhouette (its own colours would shout over the game)."""
    import cairo
    try:
        surface = cairo.ImageSurface.create_from_png(str(logo))
    except Exception:
        return False
    w, h = surface.get_width(), surface.get_height()
    if w <= 0 or h <= 0:
        return False
    scale = min(max_w / w, max_h / h)
    top = y - h * scale if anchor_bottom else y
    for dy, shade in ((2.0, (0, 0, 0, 0.22 * alpha)), (0.0, (1, 1, 1, alpha))):
        cr.save()
        cr.translate(x, top + dy)
        cr.scale(scale, scale)
        cr.set_source_rgba(*shade)
        cr.mask_surface(surface, 0, 0)
        cr.restore()
    return True


def _title(cr, title, x, y, alpha, anchor_bottom=False):
    """The game's name where it has no logo picture."""
    _font(cr, 34, bold=True)
    baseline = y if anchor_bottom else y + 34

    def draw():
        cr.move_to(x, baseline)
        cr.show_text(title)
    _shadow_text(cr, draw, alpha)


def _scrim(cr, top, bottom, strength, down=True):
    import cairo
    gradient = cairo.LinearGradient(0, top, 0, bottom)
    gradient.add_color_stop_rgba(0, 0, 0, 0, 0 if down else strength)
    gradient.add_color_stop_rgba(1, 0, 0, 0, strength if down else 0)
    cr.rectangle(0, top, WIDTH, bottom - top)
    cr.set_source(gradient)
    cr.fill()


def _hallmark(cr, right, baseline, system, alpha):
    """The stamp, right-aligned at `right`: spaced PENTAD over the system's name, then the mark in a
    hairline pentagon. Returns its left edge."""
    size = 58
    left = right - size
    cx, cy, r = left + size / 2, baseline - 16, size / 2 - 1
    cr.save()
    cr.set_line_width(1.6)
    cr.set_line_join(1)  # round
    for shade, offset in (((0, 0, 0, 0.28 * alpha), 1.5), ((1, 1, 1, alpha * 0.92), 0)):
        cr.new_path()
        for i in range(5):
            angle = -math.pi / 2 + i * 2 * math.pi / 5
            (cr.move_to if i == 0 else cr.line_to)(cx + r * math.cos(angle), cy + offset + r * math.sin(angle) + 3)
        cr.close_path()
        cr.set_source_rgba(*shade)
        cr.stroke()
    cr.restore()
    _draw_mark(cr, cx - 14, cy - 11, 28, alpha)
    _font(cr, 19)
    word = 'PENTAD'
    x = left - 18 - _spaced_width(cr, word, 6.5)
    _shadow_text(cr, lambda: _spaced(cr, x, baseline - 22, word, 6.5), alpha)
    if system:
        _font(cr, 15)
        line = system.upper()
        x2 = left - 18 - _spaced_width(cr, line, 4.5)
        _shadow_text(cr, lambda: _spaced(cr, x2, baseline + 2, line, 4.5), alpha * 0.65)
    return min(x, x2 if system else x)


def _edge(cr, parts, alpha):
    """One line of edge code read upwards along the left side, with a tick for each of 14 seconds."""
    cr.save()
    cr.translate(40, SAFE_BOTTOM)
    cr.rotate(-math.pi / 2)
    x = 0.0
    for i in range(14):
        h = 14 if i % 5 == 0 else 8
        cr.rectangle(x, -h / 2 - 7, 2, h)
        x += 24
    cr.set_source_rgba(1, 1, 1, alpha)
    cr.fill()
    x += 10
    _font(cr, 21)
    for index, (text, weight) in enumerate(parts):
        if index:
            x += 26
        start = x
        _shadow_text(cr, lambda: _spaced(cr, start, 0, text, 3.4), alpha * weight)
        x = start + _spaced_width(cr, text, 3.4)
    cr.restore()


def picture_box(fit, width, height):
    """Where the game's picture sits in the 9:16 frame: (top, height). Cropped, it fills the frame;
    whole, it runs across the middle."""
    if fit != 'blur' or width <= 0 or height <= 0:
        return 0, HEIGHT
    shown = round(WIDTH * height / width / 2) * 2
    return (HEIGHT - shown) // 2, shown


def render(target, style, fit='crop', size=(1920, 1080), game='', logo=None, fact='', system='', when=None):
    """Draws the mark into the PNG `target` (1080 × 1920, transparent). False when there is nothing to
    draw or pycairo is missing."""
    if style not in STYLES or style == 'off':
        return False
    try:
        import cairo
    except ImportError:
        return False
    _use_shell_fonts()
    surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, WIDTH, HEIGHT)
    cr = cairo.Context(surface)
    top, shown = picture_box(fit, *size)
    whole = shown < HEIGHT
    game, fact, system = clean_text(game, 60), clean_text(fact), clean_text(system, 40)
    alpha = 0.86
    if style == 'hallmark':
        if not whole:
            _scrim(cr, SAFE_BOTTOM - 560, HEIGHT, 0.42)
        # The game's logo above the picture (or in the top corner of a cropped one), the moment and
        # the stamp on one line below it.
        logo_y = top - 40 if whole else SAFE_TOP + 16
        if logo and _logo(cr, logo, 48, logo_y, 280, 112, alpha, anchor_bottom=whole):
            pass
        elif game:
            _title(cr, game, 48, logo_y, alpha, anchor_bottom=whole)
        baseline = min(top + shown + 64, SAFE_BOTTOM - 40) if whole else SAFE_BOTTOM - 90
        stamp_left = _hallmark(cr, WIDTH - (48 if whole else 150), baseline, system, alpha)
        if fact:
            _font(cr, 26, italic=True)
            while fact and cr.text_extents(fact).x_advance > stamp_left - 48 - 32:
                fact = fact[:-2].rstrip() + '…'
            _shadow_text(cr, lambda: (cr.move_to(48, baseline - 10), cr.show_text(fact)), alpha * 0.9)
    else:
        logo_y = top - 40 if whole else SAFE_TOP + 16
        if logo:
            _logo(cr, logo, 96, logo_y, 300, 112, alpha, anchor_bottom=whole)
        stamp = time.strftime('%d.%m.%y  %H:%M', time.localtime(when)) if when else ''
        parts = [(' · '.join(filter(None, [game.upper(), fact.upper()])), 1.0)] if game or fact else []
        parts += [('/', 0.6), (' · '.join(filter(None, ['PENTAD', system.upper()])), 1.0)]
        if stamp:
            parts.append((stamp, 0.6))
        _edge(cr, parts, alpha)
    surface.write_to_png(str(target))
    return True


_FONTS_READY = False


def _use_shell_fonts():
    """Lets cairo find Geist, which the shell ships in its assets, through a fontconfig file that adds
    that folder to the system's. Must run before cairo looks up its first font."""
    global _FONTS_READY
    if _FONTS_READY or os.environ.get('FONTCONFIG_FILE'):
        return
    _FONTS_READY = True
    assets = _assets()
    if not assets or not (assets / 'fonts').is_dir():
        return
    folder = Path(tempfile.gettempdir()) / f'pentad-fonts-{os.getuid()}'
    try:
        folder.mkdir(mode=0o700, exist_ok=True)
        conf = folder / 'fonts.conf'
        dirs = ''.join(f'<dir>{d}</dir>' for d in (assets / 'fonts',) if d.is_dir())
        conf.write_text('<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "fonts.dtd"><fontconfig>'
                        '<include ignore_missing="yes">/etc/fonts/fonts.conf</include>'
                        f'{dirs}<cachedir>{folder}/cache</cachedir></fontconfig>', encoding='utf-8')
        os.environ['FONTCONFIG_FILE'] = str(conf)
    except OSError:
        pass


def main(argv):
    if len(argv) == 4 and argv[1] == 'note':
        return 0 if note(argv[2], argv[3]) else 1
    print(__doc__.strip().splitlines()[-1].strip(), file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
