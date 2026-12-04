"""Video and audio operations of the sidebar file tools.
"""
from pentad_tool_core import ToolError, _savings, choice, each, parse_time, reporter, reports_progress, run, split_name


FFMPEG = ['ffmpeg', '-nostdin', '-hide_banner', '-loglevel', 'error']
AUDIO_FORMATS = {
    'mp3': ('.mp3', ['-c:a', 'libmp3lame', '-q:a', '2']),
    'm4a': ('.m4a', ['-c:a', 'aac', '-b:a', '192k']),
    'opus': ('.opus', ['-c:a', 'libopus', '-b:a', '128k']),
    'flac': ('.flac', ['-c:a', 'flac']),
    'wav': ('.wav', ['-c:a', 'pcm_s16le']),
}
CRF = {'high': '20', 'balanced': '24', 'small': '29'}


def _duration(job, name):
    """Length of a media file in seconds, or 0 when ffprobe cannot tell."""
    try:
        _, out, _ = run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', name], job.work, 30)
        return max(0.0, float(out.decode('utf-8', 'replace').strip() or 0))
    except (ToolError, ValueError):
        return 0.0


def _ffmpeg(job, argv, timeout=3600, source=None):
    """Run ffmpeg. With `source` (the input's name) and someone listening, report how much of its
    length is encoded."""
    extra, on_line = [], None
    seconds = _duration(job, source) if source and reports_progress() else 0.0
    if seconds > 0:
        extra = ['-progress', 'pipe:1', '-nostats']
        report = reporter()

        def on_line(line):
            key, _, value = line.partition('=')
            if key == 'out_time_us' and value.lstrip('-').isdigit():
                report(int(value) / 1e6 / seconds)
    try:
        run([*FFMPEG, *extra, *argv], job.work, timeout, on_line=on_line)
    except ToolError as error:
        if 'matches no streams' in error.detail:
            raise ToolError('This file has no audio track' if '0:a' in ' '.join(argv) else 'No usable stream found') from None
        raise


def _window(options):
    """The optional From/To stretch of the input as ffmpeg input options (before -i)."""
    start = parse_time(options.get('start'), 'Start') or 0.0
    end = parse_time(options.get('end'), 'End')
    if end is not None and end <= start:
        raise ToolError('End must be after start')
    return (['-ss', f'{start:.3f}'] if start > 0 else []) + (['-to', f'{end:.3f}'] if end is not None else [])


def media_gif(job, options):
    width = choice(options, 'width', ('320', '480', '640', '800'), '480')
    fps = choice(options, 'fps', ('10', '15', '24'), '15')
    window = _window(options)
    graph = (f"fps={fps},scale='min(iw\\,{width})':-1:flags=lanczos,split[a][b];"
             '[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4')
    for path in each(job.inputs):
        name = job.link(path)
        out = job.scratch(name + '.gif')
        _ffmpeg(job, [*window, '-i', name, '-vf', graph, '-loop', '0', out.name], source=None if window else name)
        job.publish(out, split_name(path.name)[0], '.gif')
    return {}


def media_vertical(job, options):
    """A 9:16 video for phones and short-video apps: the middle of a wide picture, 1080 × 1920,
    with every audio track mixed into one, since those apps play only the first."""
    window = _window(options)
    graph = "crop='min(iw\\,ih*9/16)':ih,scale=1080:1920:flags=lanczos,setsar=1"
    for path in each(job.inputs):
        name = job.link(path)
        out = job.scratch(name + '.vertical.mp4')
        tracks = _audio_tracks(job, name)
        audio = ([] if tracks == 0 else ['-map', '0:a:0'] if tracks == 1 else
                 ['-filter_complex', f"amix=inputs={tracks}:normalize=0[a]", '-map', '[a]'])
        _ffmpeg(job, [*window, '-i', name, '-map', '0:v:0', *audio, '-vf', graph, '-c:v', 'libx264', '-preset', 'veryfast',
                      '-crf', '20', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k', '-movflags', '+faststart', out.name],
                source=None if window else name)
        job.publish(out, split_name(path.name)[0] + '-vertical', '.mp4')
    return {}


def media_fit(job, options):
    """A copy that fits in a chat app's upload limit (Discord's 10 MB without Nitro): two-pass H.264
    at the bitrate the length allows, smaller and at 30 fps when that bitrate is low, with every audio
    track mixed into one."""
    size = choice(options, 'size', ('8', '10', '25', '50'), '10')
    limit = int(size) * 1_000_000
    window = _window(options)
    start = parse_time(options.get('start'), 'Start') or 0.0
    end = parse_time(options.get('end'), 'End')
    for path in each(job.inputs):
        name = job.link(path)
        whole = _duration(job, name)
        seconds = (min(end, whole) if end is not None and whole > 0 else end if end is not None else whole) - start
        if seconds <= 0:
            raise ToolError('Could not read the length of the video')
        tracks = _audio_tracks(job, name)
        audio_kbps = 96 if tracks else 0
        audio = ([] if tracks == 0 else ['-map', '0:a:0'] if tracks == 1 else
                 ['-filter_complex', f"amix=inputs={tracks}:normalize=0[a]", '-map', '[a]'])
        out = job.scratch(name + '.fit.mp4')
        share = 0.94
        for _ in range(2):
            video_kbps = int(limit * 8 * share / seconds / 1000) - audio_kbps
            if video_kbps < 150:
                raise ToolError(f'Too long to fit in {size} MB; trim it first')
            height = 480 if video_kbps < 900 else 720 if video_kbps < 2500 else 1080
            fps = ['-r', '30'] if video_kbps < 2500 else []
            video = [*window, '-i', name, '-map', '0:v:0', '-vf', f"scale=-2:'min(ih\\,{height})'", *fps,
                     '-c:v', 'libx264', '-preset', 'medium', '-b:v', f'{video_kbps}k', '-pix_fmt', 'yuv420p', '-passlogfile', 'fit']
            _ffmpeg(job, [*video, '-pass', '1', '-an', '-f', 'null', '-y', '/dev/null'])
            _ffmpeg(job, [*video, '-pass', '2', *audio, '-c:a', 'aac', '-b:a', f'{audio_kbps or 96}k', '-movflags', '+faststart',
                          '-y', out.name], source=None if window else name)
            if out.stat().st_size <= limit:
                break
            share *= 0.85
        else:
            raise ToolError(f'Could not fit it in {size} MB; trim it first')
        job.publish(out, split_name(path.name)[0] + f'-{size}mb', '.mp4')
    return {}


def _audio_tracks(job, name):
    """How many audio tracks a file has: game sound and the microphone are recorded apart."""
    try:
        _, out, _ = run(['ffprobe', '-v', 'error', '-select_streams', 'a', '-show_entries', 'stream=index', '-of', 'csv=p=0', name],
                        job.work, 30)
        return len([line for line in out.decode('utf-8', 'replace').splitlines() if line.strip()])
    except ToolError:
        return 1


def media_video(job, options):
    quality = choice(options, 'quality', tuple(CRF), 'balanced')
    height = choice(options, 'height', ('keep', '1080', '720', '480'), 'keep')
    scale = [] if height == 'keep' else ['-vf', f"scale=-2:'min(ih\\,{height})'"]
    before = after = skipped = 0
    for path in each(job.inputs):
        name = job.link(path)
        out = job.scratch(name + '.out.mp4')
        _ffmpeg(job, ['-i', name, '-map', '0:v:0', '-map', '0:a:0?', *scale, '-c:v', 'libx264', '-preset', 'medium',
                      '-crf', CRF[quality], '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart', out.name],
                source=name)
        size_in, size_out = path.stat().st_size, out.stat().st_size
        same_container = split_name(path.name)[1].lower() == '.mp4'
        if same_container and size_out >= size_in:
            skipped += 1
            out.unlink()
            continue
        before += size_in
        after += size_out
        job.publish(out, split_name(path.name)[0] + ('-compressed' if same_container else ''), '.mp4')
    return _savings(before, after, skipped) if before > after or skipped else {}


def media_audio(job, options):
    target = choice(options, 'format', tuple(AUDIO_FORMATS), 'mp3')
    suffix, codec = AUDIO_FORMATS[target]
    for path in each(job.inputs):
        name = job.link(path)
        out = job.scratch(name + '.out' + suffix)
        _ffmpeg(job, ['-i', name, '-map', '0:a:0', '-vn', *codec, out.name], source=name)
        job.publish(out, split_name(path.name)[0], suffix)
    return {}


def media_trim(job, options):
    start = parse_time(options.get('start'), 'Start') or 0.0
    end = parse_time(options.get('end'), 'End')
    if end is not None and end <= start:
        raise ToolError('End must be after start')
    path = job.inputs[0]
    name = job.link(path)
    suffix = split_name(path.name)[1].lower() or '.mp4'
    out = job.scratch(name + '.trim' + suffix)
    window = ['-ss', f'{start:.3f}'] + (['-to', f'{end:.3f}'] if end is not None else [])
    if choice(options, 'precise', ('no', 'yes'), 'no') == 'yes':
        # To the frame: the picture is encoded again, every audio track is kept as it is.
        _ffmpeg(job, [*window, '-i', name, '-map', '0:v:0', '-map', '0:a?', '-c:v', 'libx264', '-preset', 'veryfast',
                      '-crf', '18', '-pix_fmt', 'yuv420p', '-c:a', 'copy', '-movflags', '+faststart', out.name])
        job.publish(out, split_name(path.name)[0] + '-trimmed', suffix)
        return {}
    _ffmpeg(job, [*window, '-i', name, '-map', '0', '-c', 'copy', out.name])
    job.publish(out, split_name(path.name)[0] + '-trimmed', suffix)
    return {'summary': 'Cut at the nearest keyframes, without re-encoding'}
