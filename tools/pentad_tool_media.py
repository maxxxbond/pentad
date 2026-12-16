"""Video and audio operations of the sidebar file tools.
"""
import math
import re

from pentad_tool_core import ToolError, _savings, choice, each, parse_time, reporter, reports_progress, run, split_name


FFMPEG = ['ffmpeg', '-nostdin', '-hide_banner', '-loglevel', 'error', '-abort_on', 'empty_output']
AUDIO_FORMATS = {
    'mp3': ('.mp3', ['-c:a', 'libmp3lame', '-q:a', '2']),
    'm4a': ('.m4a', ['-c:a', 'aac', '-b:a', '192k']),
    'opus': ('.opus', ['-c:a', 'libopus', '-b:a', '128k']),
    'flac': ('.flac', ['-c:a', 'flac']),
    'wav': ('.wav', ['-c:a', 'pcm_s16le']),
}
CRF = {'high': '20', 'balanced': '24', 'small': '29'}


def _duration(job, name, *, required=False):
    """Only the progress display and optional seek validation may skip a failed probe."""
    try:
        _, out, _ = run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', name], job.work, 30)
        length = float(out.strip())
        if math.isfinite(length) and length > 0:
            return length
    except ToolError:
        if required:
            raise
    except ValueError:
        pass
    if required:
        raise ToolError('Could not read the length of the video')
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


# The whole picture across the middle of a 9:16 frame, over a blurred, darkened copy of itself that
# fills the frame: nothing of the game is cut off.
VERTICAL_BLUR = ("split[back][front];"
                 "[back]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,"
                 "boxblur=luma_radius=40:luma_power=2:chroma_radius=20:chroma_power=2,eq=brightness=-0.06[blurred];"
                 "[front]scale=1080:-2:flags=lanczos[picture];"
                 "[blurred][picture]overlay=(W-w)/2:(H-h)/2,setsar=1")


def _picture_size(job, name):
    """A reel requires these dimensions; an optional title can skip a failed probe."""
    try:
        _, out, _ = run(['ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=width,height',
                         '-of', 'csv=p=0', name], job.work, 30)
        width, height = out.strip().partition(b'\n')[0].split(b',')[:2]
        return int(width), int(height)
    except ValueError:
        raise ToolError('No usable stream found') from None


def _brand(job, path, name, options, fit):
    """The mark over the vertical frame (tools/pentad_clip_brand.py) as a PNG in the work folder, or
    None for `brand` "off" without a title, without pycairo, or when it cannot be drawn."""
    brand = choice(options, 'brand', ('hallmark', 'edge', 'off'), 'off')
    if brand == 'off' and not str(options.get('title') or '').strip():
        return None
    import pentad_clip_brand as mark
    game = str(options.get('game') or '')
    if not game and path.parent.parent.name and path.parent.name != 'Clips' and path.parent.parent.name == 'Clips':
        game = path.parent.name
    target = job.scratch(name + '.mark.png')
    try:
        when = path.stat().st_mtime
    except OSError:
        when = None
    try:
        drawn = mark.render(target, brand, fit, _picture_size(job, name), game=game, logo=mark.game_art(game),
                            fact=mark.moment(path), system=mark.system_name(), when=when,
                            title=str(options.get('title') or ''))
    except Exception:  # the mark is decoration: a clip without it beats no clip
        return None
    return target if drawn else None


def media_vertical(job, options):
    """A 9:16 video for phones and short-video apps, 1080 × 1920, with every audio track mixed into one,
    since those apps play only the first. `fit` is "crop" (the middle of a wide picture fills the
    frame) or "blur" (the whole picture over a blurred copy of itself). `brand` "hallmark" or "edge"
    lays a small mark over it (the game's logo, what a game adapter caught, Pentad and the system;
    tools/pentad_clip_brand.py), "off" (the default) none; `game` names the game's clips folder and
    `title` puts the person's own words under the picture."""
    window = _window(options)
    fit = choice(options, 'fit', ('crop', 'blur'), 'crop')
    graph = VERTICAL_BLUR if fit == 'blur' else "crop='min(iw\\,ih*9/16)':ih,scale=1080:1920:flags=lanczos,setsar=1"
    for path in each(job.inputs):
        name = job.link(path)
        out = job.scratch(name + '.vertical.mp4')
        tracks = _audio_tracks(job, name)
        mark = _brand(job, path, name, options, fit)
        video = f'[0:v:0]{graph}[v]' if not mark else f'[0:v:0]{graph}[base];[base][1:v]overlay=0:0:format=auto[v]'
        audio = ('' if tracks == 0 else ';[0:a:0]anull[a]' if tracks == 1 else
                 ';' + ''.join(f'[0:a:{i}]' for i in range(tracks)) + f'amix=inputs={tracks}:normalize=0[a]')
        inputs = ['-i', name] + (['-i', mark.name] if mark else [])
        _ffmpeg(job, [*window, *inputs, '-filter_complex', video + audio, '-map', '[v]', *(['-map', '[a]'] if tracks else []),
                      '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k',
                      '-movflags', '+faststart', out.name],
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
        whole = _duration(job, name, required=end is None)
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


REEL_FADE = 0.5


def media_reel(job, options):
    """The highlights of the day: clips joined in order with a short crossfade, at the first clip's
    size (at most 1080p) and 60 fps, every audio track of each clip mixed into one."""
    name = str(options.get('name') or 'Highlights').strip()
    if not re.fullmatch(r'[A-Za-z0-9_-]{1,80}', name):
        raise ToolError('Invalid name')
    links = [job.link(path) for path in job.inputs]
    lengths = [_duration(job, link, required=True) for link in links]
    clips = [(link, length) for link, length in zip(links, lengths) if length > REEL_FADE * 3]
    if len(clips) < 2:
        raise ToolError('Needs at least two clips')
    width, height = _picture_size(job, clips[0][0])
    if not width or not height:
        raise ToolError('No usable stream found')
    scale = min(1.0, 1920 / width, 1080 / height)
    width, height = max(2, int(width * scale) // 2 * 2), max(2, int(height * scale) // 2 * 2)
    inputs, graph = [], []
    for index, (link, length) in enumerate(clips):
        inputs += ['-i', link]
        graph.append(f'[{index}:v:0]scale={width}:{height}:force_original_aspect_ratio=decrease:flags=lanczos,'
                     f'pad={width}:{height}:(ow-iw)/2:(oh-ih)/2,fps=60,format=yuv420p,setsar=1,settb=AVTB[v{index}]')
        tracks = _audio_tracks(job, link)
        if tracks:
            mixed = ''.join(f'[{index}:a:{track}]' for track in range(tracks))
            mix = f'amix=inputs={tracks}:normalize=0:duration=longest,' if tracks > 1 else ''
            graph.append(f'{mixed}{mix}aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo,'
                         f'apad,atrim=duration={length:.3f}[a{index}]')
        else:
            graph.append(f'anullsrc=r=48000:cl=stereo,atrim=duration={length:.3f},aformat=sample_fmts=fltp[a{index}]')
    video, audio, offset = 'v0', 'a0', 0.0
    for index in range(1, len(clips)):
        offset += clips[index - 1][1] - REEL_FADE
        graph.append(f'[{video}][v{index}]xfade=transition=fade:duration={REEL_FADE}:offset={offset:.3f}[vx{index}]')
        graph.append(f'[{audio}][a{index}]acrossfade=d={REEL_FADE}[ax{index}]')
        video, audio = f'vx{index}', f'ax{index}'
    out = job.scratch('reel.mp4')
    _ffmpeg(job, [*inputs, '-filter_complex', ';'.join(graph), '-map', f'[{video}]', '-map', f'[{audio}]',
                  '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-c:a', 'aac', '-b:a', '160k',
                  '-movflags', '+faststart', out.name], timeout=3 * 3600)
    job.publish(out, name, '.mp4')
    return {}


def redact_graph(boxes, width, height):
    """An ffmpeg filter graph that blurs private boxes for a while, and the name of its output, or
    (None, None) when no box is usable. `boxes` is a list of { from, to, x, y, width, height } in
    seconds and the video's pixels (tools/pentad_redact.py)."""
    if not isinstance(boxes, list) or len(boxes) > 64:
        return None, None
    graph, last = [], '0:v:0'
    for index, box in enumerate(boxes):
        try:
            start, end = float(box['from']), float(box['to'])
            x, y = max(0, int(box['x'])), max(0, int(box['y']))
            w, h = min(width - x, int(box['width'])), min(height - y, int(box['height']))
        except (KeyError, TypeError, ValueError):
            continue
        if w < 8 or h < 8 or end <= start:
            continue
        graph.append(f'[{last}]split[base{index}][cut{index}];[cut{index}]crop={w}:{h}:{x}:{y},boxblur=20:4[blur{index}];'
                     f"[base{index}][blur{index}]overlay={x}:{y}:enable='between(t,{start:.2f},{end:.2f})'[v{index}]")
        last = f'v{index}'
    return (';'.join(graph), f'[{last}]') if graph else (None, None)


def _audio_tracks(job, name):
    """How many audio tracks a file has: game sound and the microphone are recorded apart."""
    # An empty listing is silence. A failed listing tells us nothing: assuming a
    # single track can silently omit the microphone from an otherwise valid export.
    _, out, _ = run(['ffprobe', '-v', 'error', '-select_streams', 'a', '-show_entries', 'stream=index', '-of', 'csv=p=0', name],
                    job.work, 30)
    # MPEG-TS can list a stream both under its program and at top level.
    tracks = {line.strip().split(b',', 1)[0] for line in out.splitlines() if line.strip()}
    if any(not index.isdigit() for index in tracks):
        raise ToolError('Could not read the audio tracks', reason='invalid-response')
    return len(tracks)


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
    # Stream copy may otherwise seek backwards to the last keyframe and export
    # an unrelated part of the input, even when the requested range is empty.
    if start > 0:
        duration = _duration(job, name)
        if duration and start >= duration:
            raise ToolError('Start must be before the end of the file', reason='invalid-input')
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
