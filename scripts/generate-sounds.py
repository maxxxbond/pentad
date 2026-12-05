#!/usr/bin/env python3
"""Synthesize Pentad's interface sounds into quickshell/assets/sounds/.

Original sounds, generated here and licensed with Pentad (GPL-3.0-only): no recordings or sample
packs. Each one is a soft synth: sine voices with a brief FM edge at the start, a quiet sub octave
and a breath of filtered noise, rounded off at the top and placed in a dark room. Every pitch comes
from one five-note scale,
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


# --- the set ---------------------------------------------------------------

def screenshot():
    # A soft synthetic shutter: two felted clicks with weight under them, then a short bright note.
    parts = [(0.0, puff(level=0.9)), (0.0, thump(level=0.55)),
             (0.07, puff(level=0.65, low=800)), (0.07, thump(freq=120, level=0.35)),
             (0.09, voice(NOTE['B5'], 0.6, 0.16, attack=0.006, fm=0.6, sub=0.1, level=0.35)),
             (0.09, air(0.4, decay=0.1, level=0.05))]
    return finish(place(parts, 0.9), -2, cutoff=7000, mix=0.12, size=0.6)


def notification():
    # Two notes, a rising fourth, the second held longer: friendly and over in about a second.
    parts = [(0.0, voice(NOTE['B5'], 1.0, 0.32)),
             (0.12, voice(NOTE['E6'], 1.6, 0.6, level=0.85)),
             (0.0, air(1.2, decay=0.35, level=0.05))]
    return finish(place(parts, 1.9), -5)


def alert():
    # Critical notices and low battery: three notes, firmer, with a low root under them.
    parts = [(0.0, voice(NOTE['E6'], 0.8, 0.22, fm=1.1)),
             (0.13, voice(NOTE['B5'], 0.8, 0.22, fm=1.1, level=0.8)),
             (0.26, voice(NOTE['E6'], 1.4, 0.5, fm=1.1)),
             (0.0, voice(NOTE['E4'], 1.6, 0.6, fm=0.2, sub=0.0, attack=0.03, level=0.3)),
             (0.0, air(1.2, decay=0.4, level=0.05))]
    return finish(place(parts, 1.9), -4)


def record_start():
    # Something began: a low knock and two notes upward.
    parts = [(0.0, thump(freq=80, level=0.6)),
             (0.0, voice(NOTE['E5'], 0.7, 0.2, sub=0.3, level=0.85)),
             (0.1, voice(NOTE['B5'], 1.2, 0.42)),
             (0.05, air(0.9, decay=0.25, level=0.05))]
    return finish(place(parts, 1.5), -5)


def record_stop():
    # The mirror of start, coming home to the low note.
    parts = [(0.0, voice(NOTE['B5'], 0.7, 0.2, level=0.85)),
             (0.1, voice(NOTE['E5'], 1.2, 0.42, sub=0.3)),
             (0.1, thump(freq=80, level=0.5)),
             (0.05, air(0.9, decay=0.25, level=0.05))]
    return finish(place(parts, 1.5), -5)


def clip_saved():
    # Something kept: a round pop, then a quick rising flourish that settles on the home note.
    parts = [(0.0, thump(freq=180, decay=0.03, level=0.7)),
             (0.05, voice(NOTE['G#5'], 0.5, 0.12, fm=0.7, level=0.45)),
             (0.10, voice(NOTE['B5'], 0.5, 0.12, fm=0.7, level=0.5)),
             (0.15, voice(NOTE['E6'], 1.3, 0.48, level=0.75)),
             (0.05, air(1.0, decay=0.3, level=0.05))]
    return finish(place(parts, 1.7), -7)


def volume():
    # The volume tick: tiny and dry, gone before the next press.
    parts = [(0.0, voice(NOTE['E6'], 0.12, 0.03, attack=0.003, fm=0.5, sub=0.15, glide=0.0))]
    return finish(place(parts, 0.15), -8, mix=0.04, size=0.2)


def device_connected():
    # A device joined: three notes up the scale, the last one held.
    parts = [(0.0, voice(NOTE['E5'], 0.7, 0.22, level=0.75)),
             (0.09, voice(NOTE['G#5'], 0.7, 0.24, level=0.85)),
             (0.18, voice(NOTE['B5'], 1.3, 0.5)),
             (0.0, air(1.1, decay=0.35, level=0.05))]
    return finish(place(parts, 1.8), -5)


def device_disconnected():
    # The same three notes down, quieter.
    parts = [(0.0, voice(NOTE['B5'], 0.7, 0.22, level=0.85)),
             (0.09, voice(NOTE['G#5'], 0.7, 0.24, level=0.8)),
             (0.18, voice(NOTE['E5'], 1.2, 0.42, sub=0.3, level=0.75)),
             (0.0, air(1.0, decay=0.3, level=0.04))]
    return finish(place(parts, 1.7), -6)


def error():
    # Something did not work: two low rounded notes falling, darker, no buzz.
    parts = [(0.0, voice(NOTE['G#4'], 0.6, 0.16, fm=0.5, sub=0.35, level=0.9)),
             (0.13, voice(NOTE['E4'], 1.0, 0.32, fm=0.5, sub=0.35)),
             (0.0, air(0.8, low=900, high=4000, decay=0.25, level=0.04))]
    return finish(place(parts, 1.4), -5, cutoff=3200)


def copied():
    # Text copied, a code read: one quick light double tap.
    parts = [(0.0, voice(NOTE['C#6'], 0.35, 0.07, attack=0.004, fm=0.7, sub=0.1)),
             (0.045, voice(NOTE['F#6'], 0.6, 0.16, attack=0.004, fm=0.7, sub=0.1, level=0.75)),
             (0.0, air(0.4, decay=0.1, level=0.04))]
    return finish(place(parts, 0.8), -7, mix=0.12, size=0.6)


SOUNDS = {
    'screenshot': screenshot,
    'notification': notification,
    'notification-urgent': alert,
    'record-start': record_start,
    'record-stop': record_stop,
    'clip-saved': clip_saved,
    'copied': copied,
    'volume': volume,
    'device-connected': device_connected,
    'device-disconnected': device_disconnected,
    'error': error,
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
