"""Speech operations of the sidebar media tool: subtitles for a video and cutting its silences.

Both transcribe with whisper-ctranslate2 (MIT; faster-whisper behind a command line), called as a
program from PATH like every other tool here, so it works whether it was installed with pipx or as a
package. auto-editor (Unlicense) cuts the silences. Neither is a dependency of Pentad: without them
the action fails with a message that says how to install it.

The first run downloads the chosen Whisper model from Hugging Face into ~/.cache/huggingface.
"""
import json

from pentad_tool_core import ToolError, check_cancelled, choice, each, reporter, run, split_name
from pentad_tool_media import _ffmpeg

WHISPER = 'whisper-ctranslate2'
AUTO_EDITOR = 'auto-editor'
INSTALL = {
    WHISPER: 'Subtitles need whisper-ctranslate2. Install it with: pipx install whisper-ctranslate2',
    AUTO_EDITOR: 'Trimming silence needs auto-editor. Install it with: pipx install auto-editor',
}
MODELS = ('tiny', 'base', 'small', 'medium')
LANGUAGES = ('auto', 'en', 'uk', 'de', 'fr', 'es', 'it', 'pl', 'pt', 'nl', 'cs', 'ja', 'zh', 'ko', 'tr', 'sv')
# Seconds kept before and after every spoken word, so quiet word endings are never cut off.
PADDING = {'small': 0.06, 'normal': 0.12, 'loose': 0.25}
TRANSCRIBE_TIMEOUT = 3 * 3600


def _program(argv, cwd, timeout, on_line=None):
    try:
        return run(argv, cwd, timeout, on_line=on_line)
    except ToolError as error:
        if error.reason == 'unavailable' and argv[0] in INSTALL:
            raise ToolError(INSTALL[argv[0]], reason='unavailable') from None
        raise


def transcribe(job, name, options):
    """The spoken words of a file in the work directory: ([{'word', 'start', 'end'}], language)."""
    model = choice(options, 'model', MODELS, 'small')
    language = choice(options, 'language', LANGUAGES, 'auto')
    folder = job.scratch('transcript-' + name.replace('.', '-'))
    folder.mkdir()
    argv = [WHISPER, name, '--model', model, '--output_dir', str(folder), '--output_format', 'json',
            '--word_timestamps', 'True', '--vad_filter', 'True', '--device', 'cpu', '--compute_type', 'int8',
            '--verbose', 'False']
    if language != 'auto':
        argv += ['--language', language]
    _program(argv, job.work, TRANSCRIBE_TIMEOUT)
    check_cancelled()
    stem = split_name(name)[0]
    try:
        result = json.loads((folder / (stem + '.json')).read_text(encoding='utf-8'))
    except (OSError, ValueError):
        raise ToolError('The transcription produced no readable result') from None
    return words_of(result), result.get('language') if isinstance(result, dict) else None


def words_of(result):
    """Every timed word of a whisper-ctranslate2 JSON result, in order; malformed entries are left out."""
    words = []
    segments = result.get('segments') if isinstance(result, dict) else None
    for segment in segments if isinstance(segments, list) else []:
        items = segment.get('words') if isinstance(segment, dict) else None
        for item in items if isinstance(items, list) else []:
            if not isinstance(item, dict) or not isinstance(item.get('word'), str):
                continue
            start, end = item.get('start'), item.get('end')
            if not all(isinstance(value, (int, float)) and not isinstance(value, bool) for value in (start, end)):
                continue
            if end < start or start < 0:
                continue
            words.append({'word': item['word'], 'start': float(start), 'end': float(end)})
    return words


def cues(words, per_cue):
    """Short caption lines: at most `per_cue` words each, as (start, end, text)."""
    lines = []
    for index in range(0, len(words), per_cue):
        chunk = words[index:index + per_cue]
        text = ''.join(word['word'] for word in chunk).strip()
        if text:
            lines.append((chunk[0]['start'], chunk[-1]['end'], text))
    return lines


def timestamp(seconds, separator):
    milliseconds = int(round(max(0.0, seconds) * 1000))
    hours, milliseconds = divmod(milliseconds, 3_600_000)
    minutes, milliseconds = divmod(milliseconds, 60_000)
    whole, milliseconds = divmod(milliseconds, 1000)
    return f'{hours:02}:{minutes:02}:{whole:02}{separator}{milliseconds:03}'


def subtitle_text(lines, kind):
    if kind == 'vtt':
        body = '\n'.join(f'{timestamp(start, ".")} --> {timestamp(end, ".")}\n{text}\n' for start, end, text in lines)
        return 'WEBVTT\n\n' + body
    return '\n'.join(f'{number}\n{timestamp(start, ",")} --> {timestamp(end, ",")}\n{text}\n'
                     for number, (start, end, text) in enumerate(lines, 1))


def keep_spans(words, pad):
    """The stretches auto-editor must keep: every word with `pad` seconds around it, overlaps merged."""
    spans = []
    for word in words:
        start, end = max(0.0, word['start'] - pad), word['end'] + pad
        if spans and start <= spans[-1][1]:
            spans[-1][1] = max(spans[-1][1], end)
        else:
            spans.append([start, end])
    return spans


def _no_speech():
    return ToolError('No speech found; nothing was made', reason='invalid-input')


def media_subtitles(job, options):
    kind = choice(options, 'format', ('srt', 'vtt'), 'srt')
    per_cue = int(choice(options, 'words', ('5', '7', '12'), '7'))
    burn = choice(options, 'burn', ('no', 'yes'), 'no')
    report = reporter()
    for path in each(job.inputs):
        name = job.link(path)
        report(0.05)
        words, _ = transcribe(job, name, options)
        lines = cues(words, per_cue)
        if not lines:
            raise _no_speech()
        stem = split_name(path.name)[0]
        if burn == 'yes':
            # The filter reads the cues from a neutral name in the work directory.
            job.scratch('cues.srt').write_text(subtitle_text(lines, 'srt'), encoding='utf-8')
            out = job.scratch(name + '.subtitled.mp4')
            report(0.6)
            _ffmpeg(job, ['-i', name, '-map', '0:v:0', '-map', '0:a?', '-vf', 'subtitles=cues.srt', '-c:v', 'libx264',
                          '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p', '-c:a', 'copy',
                          '-movflags', '+faststart', out.name])
            job.publish(out, stem + '-subtitled', '.mp4')
        else:
            out = job.scratch(name + '.' + kind)
            out.write_text(subtitle_text(lines, kind), encoding='utf-8')
            job.publish(out, stem, '.' + kind)
        report(1.0)
    return {}


def media_silence(job, options):
    pad = PADDING[choice(options, 'padding', tuple(PADDING), 'normal')]
    with_subtitles = choice(options, 'subtitles', ('no', 'yes'), 'no') == 'yes'
    report = reporter()
    path = job.inputs[0]
    name = job.link(path)
    stem, suffix = split_name(path.name)
    suffix = suffix.lower() or '.mp4'
    report(0.02)
    words, language = transcribe(job, name, options)
    spans = keep_spans(words, pad)
    if not spans:
        raise ToolError('No speech found; nothing was cut', reason='invalid-input')
    report(0.4)
    out = job.scratch(name + '.cut' + suffix)
    argv = [AUTO_EDITOR, name, '--margin', '0.15s', '--add-in', *[f'{start:.3f}sec,{end:.3f}sec' for start, end in spans],
            '-o', out.name, '--no-open']
    _program(argv, job.work, TRANSCRIBE_TIMEOUT)
    check_cancelled()
    report(0.8 if with_subtitles else 0.95)
    if with_subtitles:
        # A second pass on the cut file, so the subtitles match the edit.
        again = dict(options, language=language if language in LANGUAGES else options.get('language', 'auto'))
        cut_words, _ = transcribe(job, out.name, again)
        lines = cues(cut_words, 7)
        if lines:
            subtitles = job.scratch(name + '.cut.srt')
            subtitles.write_text(subtitle_text(lines, 'srt'), encoding='utf-8')
            job.publish(out, stem + '-cut', suffix)
            job.publish(subtitles, stem + '-cut', '.srt')
            report(1.0)
            return {}
    job.publish(out, stem + '-cut', suffix)
    report(1.0)
    return {}
