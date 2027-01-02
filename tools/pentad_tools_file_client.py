"""Route explicit local file jobs to the installed Pentad Tools owner.

No renderer, encoder or file transformation is implemented here. The
resident worker uses the namespaced, cancellable host API in its own Python
interpreter. The one-shot entry point execs the same installed package in
isolated mode, preserving that runner's signal and native-child lifetime.
"""
import os
import re
import sys
import tempfile

from pentad_tool_core import Cancelled, ToolError, check_cancelled, current_scope, reporter, reports_progress

# This is a migration boundary, not a second catalog: fields/counts and actual
# work are validated by the owner. The named host-only exceptions below
# preserve replay/branding semantics that are not in the portable contract.
PORTABLE = frozenset((
    'pdf.extract', 'pdf.delete', 'pdf.split', 'pdf.rotate', 'pdf.compress',
    'pdf.merge', 'pdf.images', 'pdf.text', 'pdf.unlock', 'pdf.lock',
    'image.convert', 'image.resize', 'image.frame', 'image.crop', 'image.compress',
    'image.strip', 'image.rotate', 'image.pdf', 'image.ocr', 'image.barcode', 'ocr.languages',
    'media.gif', 'media.video', 'media.audio', 'media.trim', 'media.vertical',
    'media.fit', 'media.subtitles', 'media.silence', 'archive.extract',
    'archive.create', 'checksum',
))
_HOST_KEYS = {
    'text.translate': frozenset(('source', 'target')),
    'media.reel': frozenset(('name',)),
    'image.barcode': frozenset(),
    'media.vertical': frozenset(('fit', 'marks', 'brand', 'game', 'title', 'start', 'end', 'audioMix', 'audioSourceId')),
    'media.trim': frozenset(('start', 'end', 'precise', 'audioMix', 'audioSourceId')),
    'media.fit': frozenset(('size', 'start', 'end', 'audioMix', 'audioSourceId')),
    'media.gif': frozenset(('width', 'fps', 'start', 'end')),
}
_AUDIO_HOST = frozenset(('audioMix', 'audioSourceId'))
_OWNER_CODES = frozenset(('unavailable', 'unsupported', 'invalid-input', 'invalid-response', 'io', 'timeout'))


def route(request):
    """Return 'owner' or 'host' before any work, never after an owner failure."""
    if not isinstance(request, dict) or set(request) - {'operation', 'inputs', 'options', 'text'}:
        raise ToolError('Invalid file tool request', reason='invalid-input')
    op = request.get('operation')
    if not isinstance(op, str) or not re.fullmatch(r'[a-z][a-z0-9.-]{0,80}', op):
        raise ToolError('Invalid file tool operation', reason='invalid-input')
    options = request.get('options', {})
    if not isinstance(options, dict) or any(not isinstance(key, str) for key in options):
        raise ToolError('Options must be an object', reason='invalid-input')
    if 'text' in request and op not in ('checksum', 'text.translate'):
        raise ToolError('Unexpected text input', reason='invalid-input')
    keys = set(options)
    host = (
        op in ('text.translate', 'media.reel') or (op == 'image.barcode' and not keys)
        # The barcode exception already delegates to the canonical CLI and
        # validates/caches its read-only structured result.
        or (op == 'media.vertical' and
            (options.get('marks') == 'on' or keys & (_AUDIO_HOST | {'game', 'brand'})))
        or (op == 'media.trim' and ('precise' in keys or keys & _AUDIO_HOST))
        or (op == 'media.fit' and bool(keys & _AUDIO_HOST))
        or (op == 'media.gif' and bool(keys & {'start', 'end'}))
    )
    if host:
        if keys - _HOST_KEYS[op]:
            raise ToolError('Unsupported options for the host file action', reason='invalid-input')
        return 'host'
    if op not in PORTABLE:
        raise ToolError(f'Unknown operation {op}')
    return 'owner'


def _unavailable():
    return ToolError('Install compatible Pentad Tools in the Python environment used by Shell, then retry',
                     reason='unavailable')


def owner_for(operation):
    """No executable/path discovery or import retries. Missing/partial owner
    is explicitly unavailable, not authorization to run an older writer."""
    try:
        from pentad_tools.host import FileSession, HOST_PROTOCOL
        from pentad_tools.catalog import TOOLS
        if type(HOST_PROTOCOL) is not int or HOST_PROTOCOL != 1 or operation not in TOOLS:
            raise _unavailable()
        if not callable(FileSession) or not callable(getattr(FileSession, 'run', None)) or not callable(getattr(FileSession, 'cancel', None)):
            raise _unavailable()
        return FileSession
    except (ImportError, OSError, AttributeError, TypeError):
        raise _unavailable() from None


def execute(request):
    """A fresh owner session, bound to this worker request's cancel/progress."""
    check_cancelled()
    factory = owner_for(request['operation'])
    try:
        session = factory()
    except Exception:
        raise _unavailable() from None
    scope = current_scope()
    if scope is not None:
        # The owner session tracks its native children and private Job. The
        # worker watchdog signals this callback, including on shutdown.
        scope.on_cancel(session.cancel)
        scope.check()
    try:
        result = session.run(request, progress=reporter() if reports_progress() else None)
    except Exception:
        # No fallback after the owner may have written a file. Do not retain
        # a backend's raw exception, request or diagnostics in the worker.
        raise ToolError('Pentad Tools failed to complete the local file action') from None
    if not isinstance(result, dict) or type(result.get('ok')) is not bool:
        raise ToolError('Pentad Tools returned an invalid result', reason='invalid-response')
    if result['ok']:
        return result
    if result.get('cancelled') is True:
        check_cancelled()  # preserve the worker's timeout/shutdown reason
        if result.get('errorCode') == 'timeout':
            raise ToolError('Pentad Tools stopped after the time limit', reason='timeout')
        raise Cancelled()
    code = result.get('errorCode')
    message = result.get('reason')
    raise ToolError(message[:300] if isinstance(message, str) and message else 'Pentad Tools could not complete the action',
                    reason=code if isinstance(code, str) and code in _OWNER_CODES else 'io')


def exec_one_shot(request, raw):
    """Hand the same bounded input to the installed owner's isolated v1
    runner, replacing this process. No nested process/groups, no secret argv.

    A read of the request was necessary to choose the host-only route before
    dispatch. On Linux, anonymous memfd restores stdin for the exec. The
    unlinked private temporary file fallback covers older kernels/Python.
    """
    owner_for(request['operation'])
    try:
        from pentad_tools.cli import runner_argv
        argv = runner_argv(1)
    except (ImportError, OSError, AttributeError, TypeError):
        raise _unavailable() from None
    if (not isinstance(argv, list) or len(argv) != 5 or argv[0] != sys.executable
            or argv[1] != '-I' or not isinstance(argv[2], str) or not os.path.isabs(argv[2])
            or argv[3:] != ['--protocol', '1']):
        raise _unavailable()
    # Do not let an unset memfd implementation (or older kernel) prevent
    # a properly installed owner from working. Neither path is named.
    try:
        fd = os.memfd_create('pentad-file-request', os.MFD_CLOEXEC)
        data = os.fdopen(fd, 'w+b')
    except (AttributeError, OSError):
        data = tempfile.TemporaryFile(mode='w+b')
    try:
        data.write(raw)
        data.flush()
        data.seek(0)
        os.dup2(data.fileno(), sys.stdin.fileno(), inheritable=True)
        data.close()
        os.execv(argv[0], argv)
    except OSError:
        raise _unavailable() from None
    finally:
        data.close()
