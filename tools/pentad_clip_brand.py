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

Since the marks can be moved, a layout (interface.json videoMarks, see quickshell/logic/video-marks.mjs)
says which of them show and where; the two looks above are its templates.

Drawing needs pycairo (python-cairo, already used by the screenshot editor); without it the export
simply has no mark. Also a small command line:
  pentad_clip_brand.py note <clip> <text>   remembers what a game adapter caught in a clip
  pentad_clip_brand.py preview <json>       draws a layout for the editor and prints where each mark went
  pentad_clip_brand.py templates            prints the templates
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
# The layout's measures: one side margin for the stamp (the edge code needs room on the left), and
# one gap between the header and the picture.
MARGIN, EDGE_MARGIN = 56, 96
GAP = 48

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


def _logo_mask(logo):
    """The game's logo as a cairo surface cut to what it draws: Steam's logo.png keeps the wordmark in
    the middle of a wide transparent field, and that empty field must not count in the layout.
    Returns (surface, x, y, width, height) of the drawn part, or None."""
    import cairo
    try:
        surface = cairo.ImageSurface.create_from_png(str(logo))
    except Exception:
        return None
    w, h = surface.get_width(), surface.get_height()
    if w <= 0 or h <= 0 or surface.get_format() not in (cairo.FORMAT_ARGB32, cairo.FORMAT_RGB24):
        return None
    if surface.get_format() == cairo.FORMAT_RGB24:
        return surface, 0, 0, w, h
    surface.flush()
    data, stride = bytes(surface.get_data()), surface.get_stride()
    alpha_at = 3 if sys.byteorder == 'little' else 0
    rows = [y for y in range(h) if max(data[y * stride + alpha_at:y * stride + w * 4:4]) > 24]
    if not rows:
        return None
    left, right = w, -1
    for y in rows:
        row = data[y * stride + alpha_at:y * stride + w * 4:4]
        first = next((x for x in range(min(left, w)) if row[x] > 24), left)
        last = next((x for x in range(w - 1, right, -1) if row[x] > 24), right)
        left, right = min(left, first), max(right, last)
    return surface, left, rows[0], right - left + 1, rows[-1] - rows[0] + 1


# A logo is sized by the room it takes, not by a box: a long wordmark and a square emblem look
# equally heavy when their areas match. Its height stays near the stamp's, so the two sit as a pair.
LOGO_AREA = 260 * 54
LOGO_MAX_W, LOGO_MAX_H = 280, 64


def logo_size(width, height):
    """The drawn size of a logo whose visible part is `width` × `height`."""
    if width <= 0 or height <= 0:
        return 0.0, 0.0
    scale = min(math.sqrt(LOGO_AREA / (width * height)), LOGO_MAX_W / width, LOGO_MAX_H / height)
    return width * scale, height * scale


def _logo(cr, cut, x, axis, alpha):
    """Draws the logo as a white silhouette (its own colours would shout over the game), its visible
    part starting at `x` and centred on the line `axis`. Returns its height."""
    surface, cx, cy, cw, ch = cut
    width, height = logo_size(cw, ch)
    scale = width / cw
    top = axis - height / 2
    for dy, shade in ((2.0, (0, 0, 0, 0.22 * alpha)), (0.0, (1, 1, 1, alpha))):
        cr.save()
        cr.translate(x - cx * scale, top - cy * scale + dy)
        cr.scale(scale, scale)
        cr.set_source_rgba(*shade)
        cr.mask_surface(surface, 0, 0)
        cr.restore()
    return height


def _title_cap(cr):
    _font(cr, 34, bold=True)
    return _cap_height(cr)


def _cap_height(cr):
    return -cr.text_extents('H').y_bearing


def _title(cr, title, x, axis, alpha):
    """The game's name where it has no logo picture, its capitals centred on `axis`. Returns their height."""
    _font(cr, 34, bold=True)
    cap = _cap_height(cr)

    def draw():
        cr.move_to(x, axis + cap / 2)
        cr.show_text(title)
    _shadow_text(cr, draw, alpha)
    return cap




STAMP = 58


def _hallmark(cr, right, axis, system, alpha):
    """The stamp, ending at `right` and centred on the line `axis`: spaced PENTAD over the system's
    name, then the mark in a hairline pentagon. Returns its left edge."""
    left = right - STAMP
    r = STAMP / 2 - 1
    # A pentagon standing on its base reaches r above its centre and 0.81 r below it: lowering the
    # centre by half the difference centres what is drawn.
    cx, cy = left + STAMP / 2, axis + r * (1 - math.cos(math.pi / 5)) / 2
    cr.save()
    cr.set_line_width(1.6)
    cr.set_line_join(1)  # round
    for shade, offset in (((0, 0, 0, 0.28 * alpha), 1.5), ((1, 1, 1, alpha * 0.92), 0)):
        cr.new_path()
        for i in range(5):
            angle = -math.pi / 2 + i * 2 * math.pi / 5
            (cr.move_to if i == 0 else cr.line_to)(cx + r * math.cos(angle), cy + offset + r * math.sin(angle))
        cr.close_path()
        cr.set_source_rgba(*shade)
        cr.stroke()
    cr.restore()
    _draw_mark(cr, cx - 13, cy - 13, 26, alpha)
    # The two lines of words, centred together on the same line as the pentagon.
    _font(cr, 19)
    big = _cap_height(cr)
    _font(cr, 15)
    small = _cap_height(cr) if system else 0
    gap = 10 if system else 0
    first = axis - (big + gap + small) / 2 + big
    _font(cr, 19)
    word = 'PENTAD'
    x = left - 18 - _spaced_width(cr, word, 6.5)
    _shadow_text(cr, lambda: _spaced(cr, x, first, word, 6.5), alpha)
    edge = x
    if system:
        _font(cr, 15)
        line = system.upper()
        x2 = left - 18 - _spaced_width(cr, line, 4.5)
        _shadow_text(cr, lambda: _spaced(cr, x2, first + gap + small, line, 4.5), alpha * 0.65)
        edge = min(x, x2)
    return edge


# Only the game's logo leads; the stamp, the moment and the title stay a step back.
QUIET = 0.72
TITLE_SIZE, TITLE_LEADING, TITLE_LINES = 30, 40, 2
# The moment over the title: small spaced capitals, like the stamp's.
KICKER_SIZE, KICKER_SPACING, KICKER_GAP = 20, 4, 20


def _title_lines(cr, text, width):
    """`text` broken into at most TITLE_LINES lines of `width`, the last cut with an ellipsis."""
    words, lines = text.split(' '), []
    while words and len(lines) < TITLE_LINES:
        line = words.pop(0)
        while words and cr.text_extents(line + ' ' + words[0]).x_advance <= width:
            line += ' ' + words.pop(0)
        lines.append(line)
    if words:
        lines[-1] += ' ' + ' '.join(words)
    last = lines[-1] if lines else ''
    while last and cr.text_extents(last).x_advance > width:
        last = last[:-2].rstrip() + '…'
    if lines:
        lines[-1] = last
    return lines




def _edge(cr, parts, alpha, length):
    """One line of edge code read upwards, as on a strip of film, with a tick for each of 14 seconds,
    drawn into a box from (0, 0) of its band's width and `length` tall."""
    cr.save()
    cr.translate(STRIP_BAND, length)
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


def _edge_length(cr, parts):
    _font(cr, 21)
    return 14 * 24 + 10 + sum(_spaced_width(cr, text, 3.4) for text, _ in parts) + 26 * max(0, len(parts) - 1)


def picture_box(fit, width, height):
    """Where the game's picture sits in the 9:16 frame: (top, height). Cropped, it fills the frame;
    whole, it runs across the middle, or fills the height when it is taller than 9:16."""
    if fit not in ('blur', 'whole') or width <= 0 or height <= 0:
        return 0, HEIGHT
    shown = min(HEIGHT, round(WIDTH * height / width / 2) * 2)
    return (HEIGHT - shown) // 2, shown


# ---- the layout: which marks show and where (quickshell/logic/video-marks.mjs keeps the same rules) ----

KINDS = ('logo', 'stamp', 'moment', 'caption', 'date', 'text', 'strip')
SIZES = {'s': 0.8, 'm': 1.0, 'l': 1.25}
ALIGNS = ('left', 'center', 'right')
VALIGNS = ('top', 'center', 'bottom')
STICKS = ('', 'above', 'below')
TEMPLATES = ('stamp', 'edge', 'none')
TEXT_MAX = 40
# The header's line in a cropped frame, the line a footer ends on, and the left edges of the film look.
HEAD, FOOT = SAFE_TOP + 24, SAFE_BOTTOM - GAP
STRIP_LEFT = 24
# Marks with the same anchor stack with this much room between them.
STACK_GAP = 20
STRIP_BAND = 17


def _round(value):
    return math.floor(value * 10000 + 0.5) / 10000


def _item(kind, on, align, x, valign, y, stick=''):
    return {'id': kind, 'on': on, 'size': 'm', 'align': align, 'x': _round(x / WIDTH), 'valign': valign,
            'y': _round(y / HEIGHT), 'stick': stick}


def clean_words(text):
    return re.sub(r'\s+', ' ', re.sub(r'[\x00-\x1f\x7f]+', ' ', str(text or ''))).strip()[:TEXT_MAX]


def template(name, text=''):
    """One of the looks Pentad had before marks could be moved, as a layout for both fits."""
    name = name if name in TEMPLATES else 'stamp'
    stamp, edge = name == 'stamp', name == 'edge'
    left, right, middle = MARGIN, WIDTH - MARGIN, WIDTH / 2
    logo_x = EDGE_MARGIN if edge else left
    whole = [
        _item('logo', stamp or edge, 'left', logo_x, 'bottom', HEAD, 'above'),
        _item('stamp', stamp, 'right', right, 'bottom', HEAD, 'above'),
        _item('moment', stamp, 'center', middle, 'top', FOOT, 'below'),
        _item('caption', True, 'center', middle, 'top', FOOT, 'below'),
        _item('date', False, 'right', right, 'bottom', SAFE_BOTTOM),
        _item('text', False, 'center', middle, 'top', SAFE_TOP),
        _item('strip', edge, 'left', STRIP_LEFT, 'bottom', SAFE_BOTTOM),
    ]
    crop = [
        _item('logo', stamp or edge, 'left', logo_x, 'top', HEAD),
        _item('stamp', stamp, 'right', right, 'top', HEAD),
        _item('moment', stamp, 'center', middle, 'bottom', FOOT),
        _item('caption', True, 'center', middle, 'bottom', FOOT),
        _item('date', False, 'right', right, 'bottom', SAFE_BOTTOM),
        _item('text', False, 'center', middle, 'top', SAFE_TOP),
        _item('strip', edge, 'left', STRIP_LEFT, 'bottom', SAFE_BOTTOM),
    ]
    return {'version': 1, 'text': clean_words(text), 'crop': crop, 'whole': whole}


def from_brand(brand):
    """The layout for a look chosen before marks could be moved (interface.json replayBrand)."""
    return template('edge' if brand == 'edge' else 'none' if brand == 'off' else 'stamp')


def _fraction(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value) and 0 <= value <= 1


def _valid_item(value):
    return (isinstance(value, dict) and value.get('id') in KINDS and isinstance(value.get('on'), bool)
            and value.get('size') in SIZES and value.get('align') in ALIGNS and value.get('valign') in VALIGNS
            and value.get('stick') in STICKS and _fraction(value.get('x')) and _fraction(value.get('y')))


def valid_marks(value):
    if not isinstance(value, dict) or value.get('version') != 1:
        return False
    if not isinstance(value.get('text'), str) or len(value['text']) > TEXT_MAX:
        return False
    for fit in ('crop', 'whole'):
        items = value.get(fit)
        if not isinstance(items, list) or len(items) != len(KINDS) or not all(_valid_item(i) for i in items):
            return False
        if len({i['id'] for i in items}) != len(KINDS):
            return False
    return True


def marks_of(document):
    """The layout in a settings document, or the one its older brand choice stands for."""
    document = document if isinstance(document, dict) else {}
    value = document.get('videoMarks')
    return value if valid_marks(value) else from_brand(document.get('replayBrand'))


def load_marks(root=None):
    """The person's layout from interface.json in Pentad's config folder."""
    config = Path(os.environ.get('XDG_CONFIG_HOME') or Path.home() / '.config')
    root = Path(root) if root else config / 'pentad'
    try:
        document = json.loads((root / 'interface.json').read_text(encoding='utf-8'))
    except (OSError, ValueError):
        document = {}
    return marks_of(document)


def _fit_key(fit):
    return 'whole' if fit in ('blur', 'whole') else 'crop'


def _fit_text(cr, text, width, measure):
    """`text` cut with an ellipsis until `measure(text)` fits `width`."""
    while text and measure(text) > width:
        text = text[:-2].rstrip() + '…'
    return text


def _piece(cr, kind, item, data, alpha):
    """(width, height, draw) of one mark at size 1; draw() paints it in a box from (0, 0). None when the
    mark has nothing to show (no game, no moment, no caption)."""
    room = WIDTH - 2 * MARGIN
    if kind == 'logo':
        cut = data.get('cut')
        if cut:
            w, h = logo_size(*cut[3:])
            return w, h, lambda: _logo(cr, cut, 0, h / 2, alpha)
        game = data.get('game')
        if not game:
            return None
        _font(cr, 34, bold=True)
        game = _fit_text(cr, game, room, lambda t: cr.text_extents(t).x_advance)
        w, cap = cr.text_extents(game).x_advance, _cap_height(cr)
        return w, cap, lambda: _title(cr, game, 0, cap / 2, alpha)
    if kind == 'stamp':
        system = data.get('system', '')
        _font(cr, 19)
        words = _spaced_width(cr, 'PENTAD', 6.5)
        if system:
            _font(cr, 15)
            words = max(words, _spaced_width(cr, system.upper(), 4.5))
        w = words + 18 + STAMP
        return w, STAMP, lambda: _hallmark(cr, w, STAMP / 2, system, alpha * QUIET)
    if kind in ('moment', 'date'):
        if kind == 'moment':
            text = data.get('fact', '').upper()
        else:
            when = data.get('when')
            text = time.strftime('%d.%m.%y  %H:%M', time.localtime(when)) if when is not None else ''
        if not text:
            return None
        _font(cr, KICKER_SIZE)
        text = _fit_text(cr, text, room, lambda t: _spaced_width(cr, t, KICKER_SPACING))
        w, cap = _spaced_width(cr, text, KICKER_SPACING), _cap_height(cr)

        def draw():
            _font(cr, KICKER_SIZE)
            _shadow_text(cr, lambda: _spaced(cr, 0, cap, text, KICKER_SPACING), alpha * QUIET)
        return w, cap, draw
    if kind == 'caption':
        title = clean_text(data.get('title', ''), 90)
        if not title:
            return None
        _font(cr, TITLE_SIZE)
        lines = _title_lines(cr, title, room)
        widths = [cr.text_extents(line).x_advance for line in lines]
        w, cap = max(widths), _cap_height(cr)

        def draw():
            _font(cr, TITLE_SIZE)
            for index, (line, lw) in enumerate(zip(lines, widths)):
                x = 0 if item['align'] == 'left' else w - lw if item['align'] == 'right' else (w - lw) / 2
                baseline = cap + index * TITLE_LEADING
                _shadow_text(cr, lambda: (cr.move_to(x, baseline), cr.show_text(line)), alpha * QUIET)
        return w, cap + (len(lines) - 1) * TITLE_LEADING, draw
    if kind == 'text':
        words = clean_words(data.get('text', ''))
        if not words:
            return None
        _font(cr, 28, bold=True)
        words = _fit_text(cr, words, room, lambda t: cr.text_extents(t).x_advance)
        w, cap = cr.text_extents(words).x_advance, _cap_height(cr)

        def draw():
            _font(cr, 28, bold=True)
            _shadow_text(cr, lambda: (cr.move_to(0, cap), cr.show_text(words)), alpha * QUIET)
        return w, cap, draw
    if kind == 'strip':
        game, fact, system = data.get('game', ''), data.get('fact', ''), data.get('system', '')
        when = data.get('when')
        stamp = time.strftime('%d.%m.%y  %H:%M', time.localtime(when)) if when is not None else ''
        parts = [(' · '.join(filter(None, [game.upper(), fact.upper()])), 1.0)] if game or fact else []
        parts += [('/', 0.6), (' · '.join(filter(None, ['PENTAD', system.upper()])), 1.0)]
        if stamp:
            parts.append((stamp, 0.6))
        length = _edge_length(cr, parts)
        return STRIP_BAND, length, lambda: _edge(cr, parts, alpha, length)
    return None


def _scrims(cr, boxes):
    """Soft dark bands behind marks that sit over the picture, so white reads over a bright scene."""
    import cairo
    spans = sorted((b['y'] - 140, b['y'] + b['height'] + 140) for b in boxes if b['id'] != 'strip')
    merged = []
    for top, bottom in spans:
        if merged and top <= merged[-1][1]:
            merged[-1][1] = max(merged[-1][1], bottom)
        else:
            merged.append([top, bottom])
    for top, bottom in merged:
        top, bottom = max(0, top), min(HEIGHT, bottom)
        if bottom - top < 1:
            continue
        gradient = cairo.LinearGradient(0, top, 0, bottom)
        edge = min(0.45, 140 / (bottom - top))
        gradient.add_color_stop_rgba(0, 0, 0, 0, 0)
        gradient.add_color_stop_rgba(edge, 0, 0, 0, 0.36)
        gradient.add_color_stop_rgba(1 - edge, 0, 0, 0, 0.36)
        gradient.add_color_stop_rgba(1, 0, 0, 0, 0)
        cr.rectangle(0, top, WIDTH, bottom - top)
        cr.set_source(gradient)
        cr.fill()


def render_marks(target, marks, fit='crop', size=(1920, 1080), game='', logo=None, fact='', system='', when=None, title='',
                 text=None):
    """Draws the layout `marks` (valid_marks) for `fit` into the PNG `target` (1080 × 1920, transparent).
    Returns the drawn marks as [{id, x, y, width, height}] in frame pixels, or None when nothing is
    drawn or pycairo is missing (no file is written then)."""
    if not valid_marks(marks):
        return None
    items = [item for item in marks[_fit_key(fit)] if item['on']]
    if not items:
        return None
    try:
        import cairo
    except ImportError:
        return None
    _use_shell_fonts()
    surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, WIDTH, HEIGHT)
    cr = cairo.Context(surface)
    pic_top, shown = picture_box(fit, *size)
    whole = shown < HEIGHT
    alpha = 0.86
    data = dict(game=clean_text(game, 60), cut=_logo_mask(logo) if logo else None, fact=clean_text(fact),
                system=clean_text(system, 40), when=when, title=title,
                text=marks.get('text', '') if text is None else text)
    groups, order = {}, []
    for item in items:
        piece = _piece(cr, item['id'], item, data, alpha)
        if not piece:
            continue
        scale = SIZES[item['size']]
        stick, valign, y = item['stick'], item['valign'], item['y'] * HEIGHT
        if stick and not whole:
            # A picture that fills the frame has no edge to stand against: the header's or footer's line.
            stick, valign, y = '', 'top' if stick == 'above' else 'bottom', HEAD if stick == 'above' else FOOT
        key = ('stick', stick, item['align'], item['x']) if stick else ('at', item['align'], item['x'], valign, y)
        if key not in groups:
            groups[key] = []
            order.append(key)
        groups[key].append((item, scale, piece))
    totals = {key: sum(piece[1] * scale for _, scale, piece in groups[key]) + STACK_GAP * (len(groups[key]) - 1)
              for key in order}
    # Stacks on one line side by side (the logo and the stamp) share a middle, as a pair does.
    line = lambda key: key[:2] if key[0] == 'stick' else (key[0],) + key[3:]
    rows = {}
    for key in order:
        rows[line(key)] = max(rows.get(line(key), 0), totals[key])
    boxes, draws = [], []
    for key in order:
        members, total, row = groups[key], totals[key], rows[line(key)]
        if key[0] == 'stick':
            top = pic_top - GAP - (row + total) / 2 if key[1] == 'above' else pic_top + shown + GAP + (row - total) / 2
        else:
            anchor, valign = key[4], key[3]
            top = (anchor + (row - total) / 2 if valign == 'top' else anchor - (row + total) / 2 if valign == 'bottom'
                   else anchor - total / 2)
        top = min(max(0, top), max(0, HEIGHT - total))
        for item, scale, (w0, h0, draw) in members:
            w, h = w0 * scale, h0 * scale
            x = item['x'] * WIDTH
            left = x if item['align'] == 'left' else x - w if item['align'] == 'right' else x - w / 2
            left = min(max(0, left), max(0, WIDTH - w))
            boxes.append({'id': item['id'], 'x': round(left, 1), 'y': round(top, 1), 'width': round(w, 1), 'height': round(h, 1)})
            draws.append((left, top, scale, draw))
            top += h + STACK_GAP
    if not boxes:
        return None
    if not whole:
        _scrims(cr, boxes)
    else:
        _scrims(cr, [b for b in boxes if b['y'] < pic_top + shown and b['y'] + b['height'] > pic_top])
    for left, top, scale, draw in draws:
        cr.save()
        cr.translate(left, top)
        cr.scale(scale, scale)
        draw()
        cr.restore()
    surface.write_to_png(str(target))
    return boxes


def render(target, style, fit='crop', size=(1920, 1080), game='', logo=None, fact='', system='', when=None, title='', title_align='center'):
    """Draws one of the older looks (`style` "hallmark", "edge", or "off" for the title alone) into the
    PNG `target`. False when there is nothing to draw or pycairo is missing."""
    if style not in STYLES:
        return False
    marks = from_brand(style)
    if title_align == 'left':
        for key in ('crop', 'whole'):
            for item in marks[key]:
                if item['id'] == 'caption':
                    item.update(align='left', x=_round(MARGIN / WIDTH))
    return bool(render_marks(target, marks, fit, size, game=game, logo=logo, fact=fact, system=system, when=when, title=title))


def preview(request):
    """The editor's picture of a layout: draws `request["marks"]` over a frame the size of the video
    (`width` × `height`) into `out`, with sample words where a mark has nothing of its own yet.
    Returns {ok, boxes, picture: {top, height}, drawable}; `drawable` is false without pycairo."""
    marks, fit = request.get('marks'), 'whole' if request.get('fit') in ('blur', 'whole') else 'crop'
    if not valid_marks(marks):
        return {'ok': False, 'reason': 'Invalid marks'}
    out = str(request.get('out') or '')
    if not out.endswith('.png') or '\x00' in out:
        return {'ok': False, 'reason': 'Invalid target'}
    try:
        width, height = int(request.get('width') or 1920), int(request.get('height') or 1080)
    except (TypeError, ValueError):
        width, height = 1920, 1080
    samples = request.get('samples') if isinstance(request.get('samples'), dict) else {}
    path = Path(str(request.get('path') or ''))
    game = str(request.get('game') or '')
    if not game and path.parent.parent.name == 'Clips' and path.parent.name:
        game = path.parent.name
    logo = game_art(game) if game else None
    fact = moment(path) if path.name else ''
    try:
        when = path.stat().st_mtime if path.name else time.time()
    except OSError:
        when = time.time()
    boxes = render_marks(out, marks, fit, (width, height), game=game or str(samples.get('game') or ''), logo=logo,
                         fact=fact or str(samples.get('moment') or ''), system=system_name(), when=when,
                         title=str(request.get('title') or samples.get('caption') or ''),
                         text=marks.get('text') or str(samples.get('text') or ''))
    top, shown = picture_box(fit, width, height)
    if boxes is None:
        try:
            Path(out).unlink()
        except OSError:
            pass
    try:
        import cairo  # noqa: F401
        drawable = True
    except ImportError:
        drawable = False
    return {'ok': True, 'boxes': boxes or [], 'picture': {'top': top, 'height': shown}, 'drawable': drawable}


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
    if len(argv) == 3 and argv[1] == 'preview':
        try:
            request = json.loads(argv[2])
        except ValueError:
            request = None
        result = preview(request) if isinstance(request, dict) else {'ok': False, 'reason': 'Invalid request'}
        print(json.dumps(result))
        return 0 if result.get('ok') else 1
    if len(argv) == 2 and argv[1] == 'templates':
        print(json.dumps({name: template(name) for name in TEMPLATES}, sort_keys=True))
        return 0
    print('\n'.join(line.strip() for line in __doc__.splitlines() if 'pentad_clip_brand.py ' in line), file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
