#!/usr/bin/env python3
"""Synthesize Pentad's interface sounds into quickshell/assets/sounds/.

Original sounds, generated here and licensed with Pentad (GPL-3.0-only): no recordings or sample
packs. Each one is short (under half a second) and quiet: clean sine taps with a brief FM edge,
round pops whose pitch falls, short swipes, felted noise clicks and muted knocks, rounded off at the
top and placed in a very small room. Every pitch comes from one five-note scale,
E major pentatonic, so the set sounds like one instrument. The noise is seeded, so a run is
reproducible. logic/sounds.mjs lists the names and when each one plays.

Usage: python3 scripts/generate-sounds.py [OUTPUT_DIRECTORY]   (needs numpy, scipy and ffmpeg with libvorbis)
"""
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

import numpy as np
from scipy import signal

RATE = 48000
RNG = np.random.default_rng(5)

# E major pentatonic, the only pitches the set uses.
NOTE = {
    'E4': 329.63, 'G#4': 415.30, 'B4': 493.88, 'C#5': 554.37,
    'E5': 659.26, 'F#5': 739.99, 'G#5': 830.61, 'B5': 987.77,
    'C#6': 1108.73, 'E6': 1318.51, 'F#6': 1479.98, 'G#6': 1661.22, 'B6': 1975.53,
}



def t_axis(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def lowpass(x, cutoff, order=2):
    sos = signal.butter(order, cutoff, btype='low', fs=RATE, output='sos')
    return signal.sosfilt(sos, x)


def bandpass(x, low, high, order=2):
    sos = signal.butter(order, [low, high], btype='bandpass', fs=RATE, output='sos')
    return signal.sosfilt(sos, x)


def voice(freq, length=1.0, decay=0.45, attack=0.010, fm=0.9, fm_ratio=2.0, fm_decay=0.06,
          glide=0.012, sub=0.22, level=1.0, cents=2.5):
    """One synth note in stereo: a sine with a short, gentle FM bite at the start (the "digital"
    edge, faded out within tens of milliseconds so it never rings), a slight pitch settle, a quiet
    octave-down sine for body, and two voices a few cents apart, one per side."""
    t = t_axis(length)
    env = np.exp(-t / decay) * (1 - np.exp(-t / (attack / 3)))
    fade = np.clip((length - t) / 0.05, 0, 1)
    bend = 1 + glide * np.exp(-t / 0.035)          # starts a touch sharp and settles
    index = fm * np.exp(-t / fm_decay)               # FM depth falls away quickly
    sides = []
    for sign in (-1, 1):
        f = freq * 2 ** (sign * cents / 1200) * bend
        phase = 2 * np.pi * np.cumsum(f) / RATE
        mod = index * np.sin(phase * fm_ratio)
        body = np.sin(phase + mod) + sub * np.sin(phase / 2)
        sides.append(body * env * fade * level)
    return np.stack(sides, axis=1)


def air(length, low=1800, high=9000, attack=0.02, decay=0.18, level=0.06):
    """A breath of filtered noise under a note: the soft hiss that makes it feel analogue."""
    t = t_axis(length)
    env = (1 - np.exp(-t / attack)) * np.exp(-t / decay)
    sides = []
    for _ in range(2):
        n = bandpass(RNG.standard_normal(len(t)), low, high)
        n /= np.max(np.abs(n)) + 1e-9
        sides.append(n * env * level)
    return np.stack(sides, axis=1)


def thump(length=0.12, freq=95, decay=0.035, level=0.5):
    """A round low knock: a sine that drops in pitch, for weight under a click."""
    t = t_axis(length)
    f = freq * (1 + 1.2 * np.exp(-t / 0.012))
    x = np.sin(2 * np.pi * np.cumsum(f) / RATE) * np.exp(-t / decay) * (1 - np.exp(-t / 0.0015))
    return np.stack([x, x], axis=1) * level


def puff(length=0.07, low=600, high=5000, decay=0.012, level=0.5):
    """A short felted click: band-limited noise with a fast fall, no hard edge."""
    t = t_axis(length)
    n = bandpass(RNG.standard_normal(len(t)), low, high)
    n /= np.max(np.abs(n)) + 1e-9
    x = n * np.exp(-t / decay) * (1 - np.exp(-t / 0.001))
    return np.stack([x, x * 0.9], axis=1) * level


def place(parts, length):
    """parts: list of (start seconds, stereo array)."""
    out = np.zeros((int(RATE * length), 2))
    for start, part in parts:
        i = int(RATE * start)
        j = min(len(out), i + len(part))
        out[i:j] += part[: j - i]
    return out


def room(stereo, mix=0.16, size=0.9, tone=4200):
    """A soft, dark room: a decaying filtered-noise impulse per side, a little pre-delay."""
    n = int(RATE * size)
    t = np.arange(n) / RATE
    wet = []
    for side, seed in enumerate((11, 23)):
        rng = np.random.default_rng(seed)
        ir = rng.standard_normal(n) * np.exp(-t / (size / 5.0))
        ir = lowpass(ir, tone)
        ir[: int(RATE * 0.012)] = 0
        ir /= np.sqrt(np.sum(ir ** 2))
        w = signal.fftconvolve(stereo[:, side], ir)[: len(stereo) + n]
        wet.append(np.pad(w, (0, len(stereo) + n - len(w))))
    dry = np.concatenate([stereo, np.zeros((n, 2))])
    return trim(dry + mix * np.stack(wet, axis=1))


def finish(stereo, peak_db, cutoff=6500, mix=0.16, size=0.9):
    """Tame the top so nothing is shrill, add the room, set the level."""
    soft = np.stack([lowpass(stereo[:, 0], cutoff), lowpass(stereo[:, 1], cutoff)], axis=1)
    return normalize(room(soft, mix, size), peak_db)


def trim(stereo, floor_db=-70):
    level = np.max(np.abs(stereo), axis=1)
    peak = np.max(level)
    keep = np.nonzero(level > peak * 10 ** (floor_db / 20))[0]
    end = min(len(stereo), keep[-1] + int(RATE * 0.02)) if len(keep) else len(stereo)
    out = stereo[:end].copy()
    fade = min(len(out), int(RATE * 0.06))
    out[-fade:] *= np.linspace(1, 0, fade)[:, None]
    return out


def normalize(stereo, peak_db):
    return stereo * (10 ** (peak_db / 20) / (np.max(np.abs(stereo)) + 1e-9))


# --- the set: one short, quiet family, each sound with its own shape -------

N = NOTE


def tap(note, length=0.25, decay=0.06, level=1.0, fm=0.6, attack=0.003):
    """A clean digital tap (sine with a brief FM edge): the voice of 'copied' and 'volume'."""
    return voice(N[note] if isinstance(note, str) else note, length, decay, attack=attack, fm=fm,
                 sub=0.0, cents=0.0, glide=0.0, level=level)


def pop(freq, length=0.12, decay=0.028, drop=0.45, level=1.0):
    """A round pop: a sine whose pitch falls fast."""
    t = t_axis(length)
    f = freq * (1 + drop * np.exp(-t / 0.010))
    x = np.sin(2 * np.pi * np.cumsum(f) / RATE) * np.exp(-t / decay) * (1 - np.exp(-t / 0.0012))
    return np.stack([x, x], axis=1) * level


def sweep(f0, f1, length=0.16, level=1.0, curve=3.0, tail=0.05):
    """A short gliding tone: rises or falls from f0 to f1, a swipe you can hear."""
    t = t_axis(length + tail)
    k = np.clip(t / length, 0, 1)
    f = f0 * (f1 / f0) ** (1 - (1 - k) ** curve)
    env = np.sin(np.pi * np.clip(t / (length + tail), 0, 1)) ** 1.5
    phase = 2 * np.pi * np.cumsum(f) / RATE
    x = (np.sin(phase) + 0.12 * np.sin(2 * phase)) * env
    return np.stack([x, x], axis=1) * level


def whoosh(length=0.18, rising=True, level=0.5):
    """Filtered noise that opens up (or closes): the breath of a plug going in or out."""
    t = t_axis(length)
    n = RNG.standard_normal(len(t))
    lo, hi = (500, 4000) if rising else (4000, 500)
    out = np.zeros_like(n)
    step = 480
    for i in range(0, len(n), step):
        c = lo * (hi / lo) ** (i / len(n))
        seg = bandpass(n[max(0, i - 2000):i + step], c * 0.7, min(c * 1.4, RATE / 2.2))
        out[i:i + step] = seg[-len(out[i:i + step]):]
    env = np.sin(np.pi * t / length) ** 2
    out = out / (np.max(np.abs(out)) + 1e-9) * env
    return np.stack([out, out], axis=1) * level


def knock(freq, length=0.16, decay=0.045, level=1.0):
    """A muted wooden knock: a soft triangle-like tone, no ring."""
    t = t_axis(length)
    f = freq * (1 + 0.15 * np.exp(-t / 0.008))
    phase = 2 * np.pi * np.cumsum(f) / RATE
    x = (np.sin(phase) + np.sin(3 * phase) / 9 + np.sin(5 * phase) / 25) * np.exp(-t / decay)
    x *= 1 - np.exp(-t / 0.002)
    return np.stack([x, x], axis=1) * level


def falling_knock(f0, f1, length=0.22, decay=0.07, level=1.0):
    """A muted knock whose pitch sinks as it fades: the 'no' that ends low."""
    t = t_axis(length)
    f = f1 + (f0 - f1) * np.exp(-t / 0.06)
    phase = 2 * np.pi * np.cumsum(f) / RATE
    x = (np.sin(phase) + np.sin(3 * phase) / 9 + np.sin(5 * phase) / 25) * np.exp(-t / decay) * (1 - np.exp(-t / 0.002))
    return np.stack([x, x], axis=1) * level


def tick(length=0.035, low=3000, high=11000, decay=0.006, level=0.6):
    """A tiny bright tick of noise: the edge of a camera's shutter."""
    t = t_axis(length)
    n = bandpass(RNG.standard_normal(len(t)), low, high)
    n /= np.max(np.abs(n)) + 1e-9
    x = n * np.exp(-t / decay) * (1 - np.exp(-t / 0.0006))
    return np.stack([x, x], axis=1) * level


def short(parts, length, peak=-12, cutoff=6000):
    return finish(place(parts, length), peak, cutoff=cutoff, mix=0.05, size=0.22)


SOUNDS = {
    # A digital camera: a bright tick and two quick taps up a fifth.
    'screenshot': lambda: short([(0.0, tick(level=0.5)), (0.005, tap('E6', 0.1, 0.022, 0.8, 0.9)),
                                 (0.045, tap('B6', 0.16, 0.04, 0.7, 0.9))], 0.25, -13, 8000),
    # Two clean taps up a fourth: the friendliest one.
    'notification': lambda: short([(0.0, tap('B5', 0.25, 0.07)), (0.08, tap('E6', 0.35, 0.10, 0.9))], 0.45),
    # Three fast high pops: asks for attention without alarm.
    'notification-urgent': lambda: short([(0.0, pop(N['E6'], drop=0.3)), (0.065, pop(N['E6'], drop=0.3)),
                                          (0.13, pop(N['B6'], 0.16, 0.04, 0.3))], 0.32, -10),
    # A swipe up with a soft dot at the top: something began.
    'record-start': lambda: short([(0.0, sweep(N['E5'] / 2, N['B5'], 0.13, 0.8)), (0.14, pop(N['B5'], 0.12, 0.03, 0.2, 0.7))], 0.3),
    # The same swipe down: it ended.
    'record-stop': lambda: short([(0.0, pop(N['B5'], 0.12, 0.03, 0.2, 0.7)), (0.05, sweep(N['B5'], N['E5'] / 2, 0.13, 0.8))], 0.3),
    # A pop and a quick glitter of four tiny taps: something was kept.
    'clip-saved': lambda: short([(0.0, pop(520, 0.1, 0.03, 0.8, 0.8))]
                                + [(0.05 + 0.03 * i, tap(n, 0.12, 0.025, 0.45 + 0.1 * i, 0.4))
                                   for i, n in enumerate(['B5', 'E6', 'G#6', 'B6'])], 0.35),
    'copied': lambda: short([(0.0, tap('C#6', 0.2, 0.05)), (0.045, tap('F#6', 0.28, 0.08, 0.75))], 0.36, -13),
    'volume': lambda: short([(0.0, tap('E6', 0.1, 0.025, 1.0, 0.5))], 0.12, -14),
    # A breath opening and a click home: plugged in.
    'device-connected': lambda: short([(0.0, whoosh(0.16, True, 0.45)), (0.12, pop(N['G#5'], 0.12, 0.03, 0.4)),
                                       (0.17, pop(N['B5'], 0.14, 0.035, 0.4, 0.9))], 0.34, -12),
    # The reverse: a click, then the breath closing.
    'device-disconnected': lambda: short([(0.0, pop(N['B5'], 0.12, 0.03, 0.4, 0.9)), (0.05, pop(N['G#5'], 0.12, 0.03, 0.4, 0.8)),
                                          (0.08, whoosh(0.16, False, 0.4))], 0.3, -13),
    # Two low wooden knocks, the second sinking lower as it fades: no, gently.
    'error': lambda: short([(0.0, knock(N['G#4'], 0.14, 0.04)), (0.1, falling_knock(N['E4'], N['B4'] / 2, 0.24, 0.07))], 0.38, -11, 3500),
}


def write_wav(path, stereo):
    data = np.clip(stereo, -1, 1)
    pcm = (data * 32767).astype('<i2')
    with wave.open(str(path), 'wb') as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(pcm.tobytes())


def main():
    default = Path(__file__).resolve().parent.parent / 'quickshell' / 'assets' / 'sounds'
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else default
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as scratch:
        for name, make in SOUNDS.items():
            stereo = make()
            wav = Path(scratch) / f'{name}.wav'
            write_wav(wav, stereo)
            # Vorbis in Ogg, like the freedesktop sound theme; -bitexact keeps the files reproducible.
            subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i', str(wav),
                            '-c:a', 'libvorbis', '-q:a', '6', '-map_metadata', '-1', '-fflags', '+bitexact',
                            str(out / f'{name}.oga')], check=True)
            print(f'{name:22s} {len(stereo) / RATE:5.2f} s')


if __name__ == '__main__':
    main()
