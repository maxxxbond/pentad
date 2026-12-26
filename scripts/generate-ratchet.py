#!/usr/bin/env python3
"""Regenerate Pentad's original, unpitched pawl click. No recorded samples or playback."""
import argparse
import math
from pathlib import Path
import random
import struct
import subprocess
import tempfile
import wave

def generate(destination):
    rate = 48000
    rng = random.Random(0x5041574c)
    prev = 0.0
    signal = []
    # Two closely spaced noise contacts (tooth, then seat); no pitched oscillator or reverb.
    length = round(0.026 * rate)
    for i in range(length):
        t = i / rate
        noise = rng.uniform(-1, 1)
        high = noise - prev
        prev += 0.61 * (noise - prev)
        def contact(age, fall):
            return 0.0 if age < 0 else (1 - math.exp(-age / 0.00030)) * math.exp(-age / fall)
        sample = high * (contact(t, 0.0028) + 0.48 * contact(t - 0.0039, 0.0040))
        signal.append(sample * min(1.0, (length - i - 1) / 80))
    peak = max(abs(v) for v in signal)
    with tempfile.TemporaryDirectory() as work:
        wav = Path(work) / 'ratchet.wav'
        with wave.open(str(wav), 'wb') as out:
            out.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
            out.writeframes(b''.join(struct.pack('<h', round(v / peak * 6200)) for v in signal))
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-y', '-i', str(wav), '-map_metadata', '-1',
                        '-fflags', '+bitexact', '-flags:a', '+bitexact', '-c:a', 'libvorbis', '-q:a', '5', str(destination)], check=True)

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('destination', nargs='?', type=Path,
                        default=Path(__file__).resolve().parents[1] / 'quickshell/assets/sounds/ratchet.oga')
    generate(parser.parse_args().destination)
