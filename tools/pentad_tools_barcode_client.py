"""Shell client for the installed, versioned Pentad Tools barcode owner.

No decoder or XML parsing here. The owner is discovered lazily, then only
reprobed after a bounded TTL or a change to the executable identity.
"""
import base64
import hashlib
import json
import os
import re
import shutil
import stat
import threading
import time

from pentad_tool_core import ToolError, check_cancelled, file_uri, run, split_name

MAX_OUTPUT = 2 * 1024 * 1024
MAX_CATALOG = 512 * 1024
MAX_CODES = 64
MAX_CODE_BYTES = 8192
MAX_TOTAL_BYTES = 128 * 1024
MAX_SNAPSHOT_BYTES = 256 * 1024 * 1024
PROBE_TTL = 300.0
_probe = None
_probe_lock = threading.Condition()
_probing = set()


def _unavailable():
    return ToolError('Install compatible Pentad Tools and its barcode decoder, then retry', reason='unavailable')


def _invalid():
    return ToolError('Pentad Tools returned an invalid or oversized barcode result', reason='invalid-response')


def _identity(name):
    executable = shutil.which(name)
    if not executable:
        raise _unavailable()
    try:
        # Keep the actual launcher path: some entry points use argv[0].
        path = os.path.abspath(executable)
        info = os.stat(path)
        if not stat.S_ISREG(info.st_mode):
            raise _unavailable()
        return (path, info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns)
    except OSError:
        raise _unavailable() from None


def _invoke(argv, cwd, timeout, *, stdin=None, max_output=MAX_OUTPUT, probing=False):
    # Do not let owner stdout/stderr (which may contain scanned data) reach
    # the worker's diagnostics. A failed dispatch is not a request to retry.
    try:
        code, out, _ = run(argv, cwd, timeout, stdin=stdin, max_output=max_output, ok_codes=tuple(range(256)))
    except ToolError as error:
        if error.reason == 'timeout':
            raise ToolError('Pentad Tools timed out', reason='timeout') from None
        if probing:
            raise _unavailable() from None
        if error.reason == 'invalid-input':
            raise _invalid() from None
        raise ToolError('Pentad Tools barcode scan failed') from None
    if code != 0:
        if probing:
            raise _unavailable()
        raise ToolError('Pentad Tools barcode scan failed')
    return out


def _version(value):
    if not isinstance(value, str) or not re.fullmatch(r'[0-9][A-Za-z0-9.+-]{0,80}', value):
        raise _unavailable()
    return value


def _catalog(raw):
    try:
        data = json.loads(raw)
        if not isinstance(data, dict) or type(data.get('protocol')) is not int or data['protocol'] != 1:
            raise ValueError()
        operations = data.get('operations')
        if not isinstance(operations, list):
            raise ValueError()
        matches = [item for item in operations if isinstance(item, dict) and item.get('id') == 'image.barcode']
        if len(matches) != 1:
            raise ValueError()
        item = matches[0]
        if (item.get('readOnly') is not True or item.get('missing') != []
                or type(item.get('minimum')) is not int or item['minimum'] != 1
                or type(item.get('maximum')) is not int or not 1 <= item['maximum'] <= 20
                or not isinstance(item.get('optionFields'), list)):
            raise ValueError()
        fields = [field for field in item['optionFields'] if isinstance(field, dict) and field.get('id') == 'qrOnly']
        if len(fields) != 1 or fields[0].get('kind') != 'boolean':
            raise ValueError()
        version = _version(data['version']) if 'version' in data else None
        return item['maximum'], version
    except (ValueError, TypeError, RecursionError, UnicodeError):
        raise _unavailable() from None


def backend():
    """Return launcher identity, decoder identity, max inputs and a cache namespace."""
    global _probe
    check_cancelled()
    identity = (_identity('pentad-tools'), _identity('zbarimg'))
    # Up to three worker jobs may arrive together. One discovers each
    # executable identity; others wait in short cancellable intervals.
    with _probe_lock:
        while True:
            cached = _probe
            if cached and cached[0] == identity and time.monotonic() - cached[1] < PROBE_TTL:
                return cached[2]
            check_cancelled()
            if identity not in _probing:
                _probing.add(identity)
                break
            _probe_lock.wait(0.05)
    try:
        executable = identity[0][0]
        maximum, value = _catalog(_invoke([executable, 'list'], None, 4, max_output=MAX_CATALOG, probing=True))
        if value is None:
            # Protocol-1 owners shipped before additive version discovery.
            version = _invoke([executable, '--version'], None, 4, max_output=256, probing=True)
            try:
                value = _version(version.decode('ascii').strip())
            except UnicodeError:
                raise _unavailable() from None
        if identity != (_identity('pentad-tools'), _identity('zbarimg')):
            raise _unavailable()
        fingerprint = hashlib.sha256(json.dumps([identity, value], separators=(',', ':')).encode()).hexdigest()
        result = (identity, maximum, 'tools-barcode-v1:' + fingerprint)
        with _probe_lock:
            _probe = (identity, time.monotonic(), result)
        return result
    finally:
        with _probe_lock:
            _probing.discard(identity)
            _probe_lock.notify_all()


def _validated(raw, count):
    try:
        data = json.loads(raw)
        if (not isinstance(data, dict) or data.get('ok') is not True or data.get('outputs') != []
                or data.get('truncated') is not False):
            raise ValueError()
        codes = data.get('codes')
        if not isinstance(codes, list) or len(codes) > MAX_CODES:
            raise ValueError()
        records, texts, total = [], [], 0
        for item in codes:
            if not isinstance(item, dict):
                raise ValueError()
            kind, index, bounds = item.get('type'), item.get('inputIndex'), item.get('bounds')
            if (not isinstance(kind, str) or not re.fullmatch(r'[A-Za-z0-9/ +.-]{1,64}', kind)
                    or type(index) is not int or not 0 <= index < count):
                raise ValueError()
            if bounds is not None and (not isinstance(bounds, list) or len(bounds) != 4
                    or any(type(n) is not int or not -2147483647 <= n <= 2147483647 for n in bounds)
                    or bounds[0] >= bounds[2] or bounds[1] >= bounds[3]):
                raise ValueError()
            # Native polygons at image edges may extend outside the image.
            # Keep the payload but withhold coordinates we cannot validate.
            if bounds is not None and min(bounds) < 0:
                bounds = None
            record = {'type': kind, 'inputIndex': index, 'bounds': bounds}
            text = item.get('text')
            if isinstance(text, str) and 'encoding' not in item and 'dataBase64' not in item:
                payload = text.encode('utf-8', 'strict')
                record['text'] = text
                texts.append(text)
            elif text is None and item.get('encoding') == 'base64' and isinstance(item.get('dataBase64'), str):
                encoded = item['dataBase64']
                if len(encoded) > 4 * ((MAX_CODE_BYTES + 2) // 3):
                    raise ValueError()
                payload = base64.b64decode(encoded, validate=True)
                if base64.b64encode(payload).decode('ascii') != encoded:
                    raise ValueError()
                # Binary records must actually be non-UTF-8; never silently
                # change their meaning or send their base64 as ordinary text.
                try:
                    payload.decode('utf-8', 'strict')
                except UnicodeError:
                    pass
                else:
                    raise ValueError()
                record.update(text=None, encoding='base64', dataBase64=encoded)
            else:
                raise ValueError()
            total += len(payload)
            if len(payload) > MAX_CODE_BYTES or total > MAX_TOTAL_BYTES:
                raise ValueError()
            records.append(record)
        binary = len(records) - len(texts)
        summary = f'{len(records)} code{"s" if len(records) != 1 else ""} found' if records else 'No QR code or barcode found'
        if binary:
            summary += f' ({binary} non-UTF-8)'
        return {'codes': records, 'text': '\n'.join(texts), 'summary': summary, 'truncated': False}
    except (ValueError, TypeError, RecursionError, UnicodeError, OverflowError):
        raise _invalid() from None


def scan(backend_info, paths, work, *, qr_only=False):
    identity, maximum, _ = backend_info
    if not 1 <= len(paths) <= maximum:
        raise ToolError('Too many files for the installed barcode decoder', reason='invalid-input')
    if identity != (_identity('pentad-tools'), _identity('zbarimg')):
        raise _unavailable()
    request = {'operation': 'image.barcode', 'inputs': [file_uri(path) for path in paths], 'options': {'qrOnly': qr_only}}
    raw = _invoke([identity[0][0], 'run', '--protocol', '1'], work, min(300, 90 * len(paths)), stdin=json.dumps(request).encode())
    result = _validated(raw, len(paths))
    if qr_only and any(record['type'] != 'QR-Code' for record in result['codes']):
        raise _invalid()
    return result


def snapshot_inputs(job):
    """Keep nested owner's temporary directory inside the job we can clean up.

    The resident cached route already supplies its own private snapshot and
    does not call this. No file name from the source enters the owner argv.
    """
    snapshots, total = [], 0
    for index, source in enumerate(job.inputs):
        check_cancelled()
        suffix = re.sub(r'[^a-z0-9.]', '', split_name(source.name)[1].lower())[:12]
        destination = job.work / f'barcode-input-{index}{suffix}'
        try:
            fd = os.open(source, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
            with os.fdopen(fd, 'rb') as original:
                info = os.fstat(original.fileno())
                if not stat.S_ISREG(info.st_mode) or info.st_size > MAX_SNAPSHOT_BYTES - total:
                    raise ToolError('Barcode inputs are limited to 256 MiB', reason='invalid-input')
                with os.fdopen(os.open(destination, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'wb') as copy:
                    while True:
                        check_cancelled()
                        block = original.read(1024 * 1024)
                        if not block:
                            break
                        total += len(block)
                        if total > MAX_SNAPSHOT_BYTES:
                            raise ToolError('Barcode inputs are limited to 256 MiB', reason='invalid-input')
                        copy.write(block)
        except OSError:
            raise ToolError('Could not read the selected barcode image') from None
        snapshots.append(destination)
    return snapshots


def worker_value(result):
    # The existing v1 widget capability promises text strings. Binary payloads
    # are additive, separately labelled, and never substituted for text.
    codes, binary = [], []
    for item in result['codes']:
        record = {'type': item['type']}
        if item['bounds'] is not None:
            record['bounds'] = item['bounds']
        if item['text'] is not None:
            codes.append(dict(record, text=item['text']))
        else:
            binary.append(dict(record, encoding='base64', dataBase64=item['dataBase64']))
    value = {'codes': codes}
    if binary:
        value['binaryCodes'] = binary
    return value
