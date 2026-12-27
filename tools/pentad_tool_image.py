"""Image operations (conversion, OCR, barcodes) of the sidebar file tools.
"""
import base64
import re
import threading
import time

from pentad_tool_heif import check_heif, HEIF_SUFFIXES, INVALID as HEIF_INVALID
from pentad_tool_core import MAX_TEXT, ToolError, _savings, choice, each, run, split_name


IMAGE_FORMATS = {'jpg': ('.jpg', 90), 'png': ('.png', None), 'webp': ('.webp', 85), 'avif': ('.avif', 60), 'heic': ('.heic', 70)}
ANIMATED = ('.gif', '.webp', '.apng')


def _magick(job, argv, timeout=180):
    run(['magick', *argv], job.work, timeout)


def _image_suffix(path):
    suffix = split_name(path.name)[1].lower()
    return '.jpg' if suffix in ('.jpeg', '.jpe') else suffix or '.png'


def image_convert(job, options):
    target = choice(options, 'format', tuple(IMAGE_FORMATS), 'jpg')
    suffix, quality = IMAGE_FORMATS[target]
    for path in each(job.inputs):
        name = job.link(path)
        source = name if suffix in ANIMATED else name + '[0]'
        flatten = ['-background', 'white', '-alpha', 'remove', '-alpha', 'off'] if target == 'jpg' else []
        out = job.scratch(name + '.out' + suffix)
        _magick(job, [source, '-auto-orient', *flatten, *(['-quality', str(quality)] if quality else []), out.name])
        job.publish(out, split_name(path.name)[0], suffix)
    return {}


# Pixel arguments are integers, not ImageMagick geometry expressions from the UI.
MAX_EDGE = 32768
MAX_FRAME_PIXELS = 120_000_000
STILL_FORMATS = frozenset(('PNG', 'JPEG', 'WEBP', 'GIF', 'BMP', 'BMP2', 'BMP3', 'TIFF', 'AVIF', 'HEIC', 'JXL'))
SWAPPED = ('LeftTop', 'RightTop', 'RightBottom', 'LeftBottom')


def _pixels(value, label, low=1, high=MAX_EDGE):
    if type(value) not in (int, str) or not re.fullmatch(r'[0-9]{1,7}', str(value)) or not low <= int(value) <= high:
        raise ToolError(f'{label} must be a whole number from {low} to {high}')
    return int(value)


def _stamp(path):
    stat = path.stat()
    return f'{stat.st_dev}:{stat.st_ino}:{stat.st_size}:{stat.st_mtime_ns}:{stat.st_ctime_ns}'


def _reject_animated_png(path):
    """Some PNG coders expose only APNG's default image, even to identify -ping.
    A valid APNG must declare acTL before the first IDAT. Seek over chunks; never
    allocate from a file-supplied length or rely on its extension or decoder frame count.
    """
    with path.open('rb') as stream:
        if stream.read(8) != b'\x89PNG\r\n\x1a\n':
            return
        end = stream.seek(0, 2)
        stream.seek(8)
        for index in range(4096):
            header = stream.read(8)
            if len(header) != 8:
                break
            length, kind = int.from_bytes(header[:4], 'big'), header[4:]
            if length > 0x7fffffff or stream.tell() + length + 4 > end:
                break
            if index == 0 and (kind != b'IHDR' or length != 13):
                break
            if kind in (b'acTL', b'fcTL', b'fdAT'):
                raise ToolError('Cannot edit this animated PNG without losing frames')
            if kind == b'IDAT':
                return
            if kind == b'IEND':
                break
            stream.seek(length + 4, 1)
        raise ToolError('Could not validate the PNG header')


def _reject_multipicture_jpeg(path):
    """MPF/JPEG files have an APP2 MPF index before the first scan (CIPA DC-007).
    Some JPEG coders read only the primary image. Walk bounded marker headers
    up to SOS; don't search inside EXIF/ICC/entropy data or trust the extension.
    Any MPF (even an invalid or single-entry index) is conservatively refused.
    """
    with path.open('rb') as stream:
        if stream.read(2) != b'\xff\xd8':
            return
        end = stream.seek(0, 2)
        stream.seek(2)
        # Bound both marker count and runs of FF fill bytes. Each length is
        # unsigned 16-bit and each payload is skipped by seek, not allocated.
        for _ in range(4096):
            if stream.read(1) != b'\xff':
                break
            marker = stream.read(1)
            if marker == b'\xff':
                # Consume one fill byte, leaving the next FF as marker prefix.
                stream.seek(-1, 1)
                continue
            if marker == b'\x01':  # TEM is the only legal standalone marker here.
                continue
            if not marker or not 0xc0 <= marker[0] <= 0xfe or 0xd0 <= marker[0] <= 0xd9:
                break
            size_raw = stream.read(2)
            if len(size_raw) != 2:
                break
            size = int.from_bytes(size_raw, 'big')
            stop = stream.tell() + size - 2
            if size < 2 or stop > end:
                break
            if marker == b'\xe2':
                prefix = stream.read(min(size - 2, 4))
                if prefix == b'MPF\0':
                    raise ToolError('Cannot edit this multi-picture JPEG without losing frames')
                # A non-empty truncated MPF identifier cannot prove a still.
                if prefix and (b'MPF\0'.startswith(prefix) or prefix.startswith(b'MPF')):
                    break
            if marker == b'\xda':  # SOS: MP extensions precede the scan data.
                # Check the scan header length before leaving the marker stream.
                components = stream.read(1)
                if size >= 8 and components and components[0] and size == 6 + 2 * components[0] and stop < end:
                    return
                break
            stream.seek(stop)
        raise ToolError('Could not validate the JPEG header')


def _check_image_container(path):
    _reject_animated_png(path)
    _reject_multipicture_jpeg(path)
    return check_heif(path)


def _still_size(job, name):
    # Read dimensions in the same post-EXIF coordinate system used by the preview and export.
    # Reject multi-frame images instead of accidentally editing only the first frame.
    proven_heif = _check_image_container(job.work / name)
    _, raw, _ = run(['magick', 'identify', '-ping', '-format', '%m %w %h %[orientation] %n\n', name], job.work, 30)
    rows = raw.decode('ascii', 'replace').splitlines()
    cols = rows[0].split() if len(rows) == 1 else []
    if len(cols) != 5 or cols[4] != '1' or cols[0] not in STILL_FORMATS:
        raise ToolError('Framing requires a single still raster image')
    if cols[0] in ('HEIC', 'AVIF') and not proven_heif:
        raise ToolError(HEIF_INVALID)
    width, height = (_pixels(value, 'Image dimension', high=1_000_000) for value in cols[1:3])
    if width * height > MAX_FRAME_PIXELS:
        raise ToolError('Image is too large for the framing editor')
    return (height, width) if cols[3] in SWAPPED else (width, height)


def image_frame(job, options):
    """Read-only geometry and (on demand) a small, orientation-correct sRGB preview; never published."""
    path = job.inputs[0]
    stamp = _stamp(path)
    name = job.link(path)
    width, height = _still_size(job, name)
    value = {'imageFrame': True, 'width': width, 'height': height, 'sourceStamp': stamp}
    if options.get('preview') is True:
        _, jpeg, _ = run(['magick', name, '-auto-orient', '+repage', '-thumbnail', '640x400>',
                          '-background', '#303531', '-alpha', 'remove', '-alpha', 'off', '-colorspace', 'sRGB',
                          '-strip', '-quality', '80', 'JPEG:-'], job.work, 45)
        if not jpeg or len(jpeg) > 400_000:
            raise ToolError('Could not prepare the image preview')
        value['preview'] = 'data:image/jpeg;base64,' + base64.b64encode(jpeg).decode('ascii')
    if stamp != _stamp(path):
        raise ToolError('The image changed; reopen the preview')
    return value


def _rounded(numerator, denominator):
    return max(1, (2 * numerator + denominator) // (2 * denominator))


def _fill(iw, ih, w, h):
    # Crop first, not after a potentially huge intermediate up-scale of a panorama.
    cw, ch = (min(iw, _rounded(ih * w, h)), ih) if iw * h >= ih * w else (iw, min(ih, _rounded(iw * h, w)))
    if w <= cw and h <= ch:
        ow, oh = w, h
    elif cw * h <= ch * w:
        ow, oh = cw, min(ch, _rounded(cw * h, w))
    else:
        ow, oh = min(cw, _rounded(ch * w, h)), ch
    return [*(_crop_args((iw - cw) // 2, (ih - ch) // 2, cw, ch)), '-resize', f'{ow}x{oh}!']


def _crop_args(x, y, w, h):
    return ['+repage', '-gravity', 'NorthWest', '-crop', f'{w}x{h}+{x}+{y}', '+repage']


def image_resize(job, options):
    mode = choice(options, 'mode', ('side', 'fit', 'fill'), 'side')
    if mode == 'side':
        size = options.get('size', '1920')
        if size == '50%':
            args, label = ['-resize', '50%'], 'half'
        else:
            edge = _pixels(size, 'Longest side')
            args, label = ['-resize', f'{edge}x{edge}>'], str(edge)
    else:
        w, h = _pixels(options.get('width'), 'Width'), _pixels(options.get('height'), 'Height')
        args, label = ['-resize', f'{w}x{h}>'], f'{mode}-{w}x{h}'
    for path in each(job.inputs):
        name = job.link(path)
        suffix = _image_suffix(path)
        out = job.scratch(name + '.out' + suffix)
        if mode == 'fill':
            edits = _fill(*_still_size(job, name), w, h)
        else:
            _check_image_container(job.work / name)
            edits = args
        _magick(job, [name, '-auto-orient', *edits, out.name])
        if suffix in HEIF_SUFFIXES and not check_heif(out):
            raise ToolError(HEIF_INVALID)  # A build may fall back to another encoder without failing.
        job.publish(out, f'{split_name(path.name)[0]}-{label}', suffix)
    return {}


def image_crop(job, options):
    path = job.inputs[0]
    stamp = options.get('sourceStamp')
    if stamp != _stamp(path):
        raise ToolError('The image changed; reopen the preview')
    x, y = (_pixels(options.get(key), key, low=0, high=1_000_000) for key in ('x', 'y'))
    w, h = (_pixels(options.get(key), key, high=1_000_000) for key in ('cropWidth', 'cropHeight'))
    name = job.link(path)
    iw, ih = _still_size(job, name)
    if x + w > iw or y + h > ih:
        raise ToolError('Crop must stay inside the image')
    edge = options.get('outputSize')
    resize = []
    if edge not in (None, ''):
        edge = _pixels(edge, 'Longest side')
        resize = ['-resize', f'{edge}x{edge}>']
    suffix = _image_suffix(path)
    out = job.scratch(name + '.out' + suffix)
    _magick(job, [name, '-auto-orient', *_crop_args(x, y, w, h), *resize, out.name])
    if suffix in HEIF_SUFFIXES and not check_heif(out):
        raise ToolError(HEIF_INVALID)
    if stamp != _stamp(path):
        raise ToolError('The image changed; reopen the preview')
    job.publish(out, split_name(path.name)[0] + '-crop', suffix)
    return {}


def image_compress(job, options):
    quality = int(choice(options, 'quality', ('60', '75', '85'), '75'))
    before = after = skipped = 0
    for path in each(job.inputs):
        name = job.link(path)
        suffix = _image_suffix(path)
        out = job.scratch(name + '.out' + suffix)
        if suffix == '.png':
            settings = ['-define', 'png:compression-level=9', '-define', 'png:compression-filter=5']
        elif suffix in ('.jpg', '.webp', '.avif', '.heic', '.jxl'):
            settings = ['-quality', str(quality)] + (['-sampling-factor', '4:2:0', '-interlace', 'JPEG'] if suffix == '.jpg' else [])
        else:
            raise ToolError(f'{path.name}: compression supports JPEG, PNG, WebP, AVIF and HEIC')
        _magick(job, [name, '-auto-orient', '-strip', *settings, out.name])
        size_in, size_out = path.stat().st_size, out.stat().st_size
        if size_out >= size_in:
            skipped += 1
            out.unlink()
            continue
        before += size_in
        after += size_out
        job.publish(out, split_name(path.name)[0] + '-compressed', suffix)
    return _savings(before, after, skipped)


def image_strip(job, options):
    for path in each(job.inputs):
        name = job.link(path)
        suffix = _image_suffix(path)
        out = job.scratch(name + '.out' + suffix)
        _magick(job, [name, '-auto-orient', '-strip', out.name])
        job.publish(out, split_name(path.name)[0] + '-clean', suffix)
    return {'summary': 'EXIF, GPS and other metadata removed'}


def image_rotate(job, options):
    transform = choice(options, 'transform', ('90', '180', '270', 'flip-h', 'flip-v'), '90')
    operation = {'flip-h': ['-flop'], 'flip-v': ['-flip']}.get(transform, ['-rotate', transform])
    for path in each(job.inputs):
        name = job.link(path)
        suffix = _image_suffix(path)
        out = job.scratch(name + '.out' + suffix)
        _magick(job, [name, '-auto-orient', *operation, out.name])
        job.publish(out, split_name(path.name)[0] + '-rotated', suffix)
    return {}


def image_pdf(job, options):
    names = [job.link(path) + '[0]' for path in job.inputs]
    _magick(job, [*names, '-auto-orient', 'out.pdf'], timeout=600)
    job.publish(job.scratch('out.pdf'), split_name(job.inputs[0].name)[0], '.pdf')
    return {'summary': f'{len(names)} page{"s" if len(names) != 1 else ""}'}


# `tesseract --list-langs` costs a process start; the resident worker asks for it on every OCR
# request, so a successful listing is kept for a short while. Failures are not kept.
LANGUAGES_TTL = 60.0
_languages = {'at': None, 'value': []}
_languages_lock = threading.Lock()


def _list_ocr_languages():
    try:
        _, out, err = run(['tesseract', '--list-langs'], None, 15)
    except ToolError:
        return None
    lines = (out or err).decode('utf-8', 'replace').splitlines()
    return [line.strip() for line in lines[1:] if re.fullmatch(r'[A-Za-z_]+', line.strip()) and line.strip() != 'osd']


def ocr_languages(max_age=LANGUAGES_TTL):
    """Installed tesseract languages (without osd); [] when tesseract is missing or fails."""
    with _languages_lock:
        at = _languages['at']
        if at is not None and time.monotonic() - at < max_age:
            return list(_languages['value'])
    value = _list_ocr_languages()
    if value is None:
        return []
    with _languages_lock:
        _languages['at'] = time.monotonic()
        _languages['value'] = value
    return list(value)


def ocr_language(requested, languages, filter_installed=False):
    """Resolve the `-l` value. With `filter_installed` (the bar's behaviour) missing packs are
    dropped and nothing left falls back to the default; otherwise a missing pack is an error."""
    default = 'eng' if 'eng' in languages else (languages or ['eng'])[0]
    if requested in (None, ''):
        return default
    if not isinstance(requested, str) or len(requested) > 200:
        raise ToolError('Unsupported OCR language', reason='unsupported')
    parts = requested.split('+')
    if filter_installed:
        kept = list(dict.fromkeys(part for part in parts if part in languages))
        return '+'.join(kept) if kept else default
    if not all(part in languages for part in parts):
        raise ToolError(f'OCR language {requested} is not installed', reason='unavailable')
    return requested


def ocr_psm(value):
    """Tesseract page segmentation mode 0–13, or None for tesseract's default."""
    if value in (None, ''):
        return None
    if isinstance(value, str) and value.isdigit():
        value = int(value)
    if not isinstance(value, int) or isinstance(value, bool) or not 0 <= value <= 13:
        raise ToolError('Unsupported page segmentation mode', reason='unsupported')
    return value


def image_ocr(job, options, *, resolved_language=None):
    """Options: `language` ('eng', 'eng+ukr'), `filterInstalled` (drop missing packs), `psm`
    (the bar uses 6) and `dropBlankLines` (the bar strips whitespace-only lines)."""
    language = resolved_language or ocr_language(options.get('language'), ocr_languages(), options.get('filterInstalled') is True)
    psm = ocr_psm(options.get('psm'))
    texts = []
    for path in each(job.inputs):
        argv = ['tesseract', job.link(path), 'stdout', '-l', language] + (['--psm', str(psm)] if psm is not None else [])
        _, out, _ = run(argv, job.work, 180)
        texts.append(out.decode('utf-8', 'replace').strip())
    text = '\n\n'.join(part for part in texts if part)
    if options.get('dropBlankLines') is True:
        text = '\n'.join(line for line in text.splitlines() if line.strip())
    return {'text': text[:MAX_TEXT], 'summary': f'{len(text.split())} words recognized' if text else 'No text recognized'}


MAX_WORDS = 5000


def parse_ocr_words(tsv):
    """Words from `tesseract ... tsv`: {text, x, y, width, height, line} in image pixels, in
    tesseract's reading order. `line` names the block, paragraph and line the word belongs to."""
    words = []
    for row in tsv.splitlines()[1:]:
        cells = row.split('\t')
        if len(cells) < 12 or cells[0] != '5':
            continue
        text = cells[11].strip()
        try:
            left, top, width, height = (int(value) for value in cells[6:10])
            confidence = float(cells[10])
        except ValueError:
            continue
        if not text or confidence < 0 or width <= 0 or height <= 0:
            continue
        words.append({'text': text[:200], 'x': left, 'y': top, 'width': width, 'height': height,
                      'line': f'{cells[2]}.{cells[3]}.{cells[4]}'})
        if len(words) >= MAX_WORDS:
            break
    return words


def image_ocr_words(job, options, *, resolved_language=None):
    """Like image_ocr for one image, plus where every word is, for selecting text on a picture."""
    language = resolved_language or ocr_language(options.get('language'), ocr_languages(), options.get('filterInstalled') is True)
    psm = ocr_psm(options.get('psm'))
    path = job.inputs[0]
    argv = ['tesseract', job.link(path), 'stdout', '-l', language] + (['--psm', str(psm)] if psm is not None else []) + ['tsv']
    _, out, _ = run(argv, job.work, 180)
    words = parse_ocr_words(out.decode('utf-8', 'replace'))
    lines, current = [], None
    for word in words:
        if word['line'] != current:
            lines.append([])
            current = word['line']
        lines[-1].append(word['text'])
    text = '\n'.join(' '.join(line) for line in lines)
    return {'text': text[:MAX_TEXT], 'words': words}


def image_barcode(job, options):
    found = []
    for path in each(job.inputs):
        code, out, _ = run(['zbarimg', '--quiet', '--raw', job.link(path)], job.work, 60, ok_codes=(0, 4))
        if code == 0:
            found.append(out.decode('utf-8', 'replace').strip())
    text = '\n'.join(found)
    return {'text': text[:MAX_TEXT], 'summary': f'{len(text.splitlines())} code{"s" if len(text.splitlines()) != 1 else ""} found' if text else 'No QR code or barcode found'}
