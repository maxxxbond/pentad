"""Prove that a HEIF/AVIF contains one still before a still-only coder edits it.

ImageMagick/libheif can return just the primary item even for a timed sequence.
Walk box headers by extent, not codec data or filename. Accept one primary image
and its grid tiles/alpha/thumbnail references; refuse unfamiliar arrangements.
"""
from pentad_tool_core import ToolError

INVALID = 'Could not verify a single still image in the HEIF/AVIF container'
MULTIPLE = 'Cannot edit an image sequence or collection without losing frames'
SEQUENCE = {b'avis', b'msf1', b'hevc', b'hevx', b'hevm', b'hevs', b'avcs', b'vvis'}
STILL = {b'avif', b'heic', b'heix', b'heim', b'heis', b'mif1', b'mif2'}
HEIF_SUFFIXES = {'.avif', '.avifs', '.heic', '.heics', '.heif', '.heifs', '.hif'}
CODED = {b'av01', b'hvc1', b'hev1', b'grid', b'iden', b'iovl'}
LIMIT = 1024


class _Boxes:
    def __init__(self, stream):
        self.stream = stream
        self.left = LIMIT

    def read(self, start, end, size):
        if size < 0 or start + size > end:
            raise ToolError(INVALID)
        self.stream.seek(start)
        data = self.stream.read(size)
        if len(data) != size:
            raise ToolError(INVALID)
        return data

    def walk(self, start, end):
        while start < end:
            self.left -= 1
            if self.left < 0:
                raise ToolError(INVALID)
            head = self.read(start, end, 8)
            size = int.from_bytes(head[:4], 'big')
            payload = start + 8
            if size == 1:
                size = int.from_bytes(self.read(payload, end, 8), 'big')
                payload += 8
            elif size == 0:
                size = end - start
            stop = start + size
            if stop < payload or stop > end:
                raise ToolError(INVALID)
            yield head[4:], payload, stop
            start = stop


def _full(r, start, end, versions):
    header = r.read(start, end, 4)
    if header[0] not in versions or header[1:] != b'\0\0\0':
        raise ToolError(INVALID)
    return header[0]


def _image_items(r, start, end):
    width = 4 if _full(r, start, end, (0, 1)) else 2
    count = int.from_bytes(r.read(start + 4, end, width), 'big')
    items = {}
    for tag, a, b in r.walk(start + 4 + width, end):
        if tag != b'infe':
            raise ToolError(INVALID)
        flags = r.read(a, b, 4)
        if flags[0] not in (2, 3) or int.from_bytes(flags[1:], 'big') not in (0, 1):
            raise ToolError(INVALID)
        w = 2 if flags[0] == 2 else 4
        head = r.read(a + 4, b, w + 6)
        ident = int.from_bytes(head[:w], 'big')
        kind = head[w+2:]
        if (not ident or ident in items or head[w:w+2] != b'\0\0'
                or kind not in CODED | {b'Exif', b'mime'}):
            raise ToolError(INVALID)
        if kind == b'mime':
            # MIME items may themselves be images. Only skip known metadata.
            loc = a + 4 + w + 6
            fields = r.read(loc, b, min(b - loc, 512)).split(b'\0', 2)
            if len(fields) != 3 or fields[1] not in (b'application/rdf+xml', b'application/xml'):
                raise ToolError(INVALID)
        items[ident] = kind
    if count != len(items):
        raise ToolError(INVALID)
    return {i: kind for i, kind in items.items() if kind in CODED}


def _references(r, start, end):
    width = 4 if _full(r, start, end, (0, 1)) else 2
    links = []
    for tag, a, b in r.walk(start + 4, end):
        if tag not in (b'auxl', b'thmb', b'dimg'):
            continue
        head = r.read(a, b, width + 2)
        src, count = int.from_bytes(head[:width], 'big'), int.from_bytes(head[width:], 'big')
        if not count or count + len(links) > LIMIT or b - a != width + 2 + count * width:
            raise ToolError(INVALID)
        targets = r.read(a + width + 2, b, count * width)
        for offset in range(0, len(targets), width):
            dst = int.from_bytes(targets[offset:offset+width], 'big')
            links.append((tag, src, dst))
    return links


def _single_primary(r, start, end):
    _full(r, start, end, (0,))
    parts = {}
    for tag, a, b in r.walk(start + 4, end):
        if tag in (b'pitm', b'iinf', b'iref'):
            if tag in parts:
                raise ToolError(INVALID)
            parts[tag] = a, b
    if b'pitm' not in parts or b'iinf' not in parts:
        raise ToolError(INVALID)
    a, b = parts[b'pitm']
    width = 4 if _full(r, a, b, (0, 1)) else 2
    if b - a != 4 + width:
        raise ToolError(INVALID)
    primary = int.from_bytes(r.read(a + 4, b, width), 'big')
    images = _image_items(r, *parts[b'iinf'])
    if primary not in images:
        raise ToolError(INVALID)
    # Follow image components away from the primary. A separate displayable
    # image is a collection even if identify -ping exposes only one entry.
    children = {}
    for kind, src, dst in (_references(r, *parts[b'iref']) if b'iref' in parts else ()):
        if src not in images or dst not in images or src == dst:
            raise ToolError(INVALID)
        if kind == b'dimg':
            if images[src] not in (b'grid', b'iden', b'iovl'):
                raise ToolError(INVALID)
        else:
            src, dst = dst, src
        children.setdefault(src, []).append(dst)
    # Reject cycles rather than treating an ambiguous dependency loop as one image.
    pending, active, seen = [(primary, False)], set(), set()
    while pending:
        node, finished = pending.pop()
        if finished:
            active.remove(node)
            seen.add(node)
        elif node in active:
            raise ToolError(INVALID)
        elif node not in seen:
            active.add(node)
            pending.append((node, True))
            pending.extend((child, False) for child in children.get(node, ()))
    if seen != images.keys():
        raise ToolError(MULTIPLE)


def check_heif(path):
    """Return True only for a proven still HEIF family file; reject ambiguous ISO media."""
    with path.open('rb') as stream:
        sig = stream.read(12)
        end = stream.seek(0, 2)
        # JXL and JPEG-2000 boxed signatures are distinct formats, not HEIF.
        if sig in (b'\0\0\0\x0cJXL \r\n\x87\n', b'\0\0\0\x0cjP  \r\n\x87\n'):
            return False
        size = int.from_bytes(sig[:4], 'big')
        if (len(sig) < 8 or sig[4:8] != b'ftyp' and not (
                (size in (0, 1) or 8 <= size <= end) and all(32 <= x <= 126 for x in sig[4:8]))):
            if path.suffix.lower() in HEIF_SUFFIXES:
                raise ToolError(INVALID)
            return False
        r = _Boxes(stream)
        brands = meta = None
        for tag, a, b in r.walk(0, end):
            if tag in (b'moov', b'moof', b'styp', b'mfra'):
                raise ToolError(MULTIPLE)
            if tag == b'ftyp':
                if brands is not None or not 8 <= b - a <= 1024 or (b - a) % 4:
                    raise ToolError(INVALID)
                data = r.read(a, b, b - a)
                brands = {data[:4]} | {data[i:i+4] for i in range(8, len(data), 4)}
                if brands & SEQUENCE:
                    raise ToolError(MULTIPLE)
            if tag == b'meta':
                if meta is not None:
                    raise ToolError(INVALID)
                meta = a, b
        if not brands or not brands & STILL or meta is None:
            raise ToolError(INVALID)
        _single_primary(r, *meta)
        return True
