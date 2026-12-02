#!/usr/bin/env python3
"""Draw the wallpapers that ship with Pentad into quickshell/assets/wallpapers/.

Original artwork, generated here and licensed with Pentad (GPL-3.0-only): a deep field, two soft light
pools and a blurred five-petal bloom, the same composition as the brand wallpaper in tests/showcase.qml.
A seeded dither keeps the gradients free of banding after JPEG compression, so a run is reproducible.

Usage: python3 scripts/generate-wallpapers.py [OUTPUT_DIRECTORY]   (needs numpy and ImageMagick's magick)
"""

import subprocess
import sys
from pathlib import Path

import numpy as np

WIDTH, HEIGHT = 3840, 2160

# name: base colour, light pools (x, y, radius as a share of the width, colour, strength), bloom colour and
# strength, and the veil that keeps the picture quiet behind windows.
WALLPAPERS = {
    "emerald": {"base": "#08100C",
                "pools": [(0.05, 0.0, 0.80, "#1F5A3D", 1.0), (1.0, 1.0, 0.60, "#164A34", 0.9), (0.45, 1.1, 0.45, "#0F2E3A", 0.7)],
                "bloom": ("#4FA77A", 0.62), "veil": 0.22},
    "dusk": {"base": "#0C0A12",
             "pools": [(0.05, 0.0, 0.80, "#3B2350", 1.0), (1.0, 1.0, 0.60, "#5C3A1A", 0.9), (0.45, 1.1, 0.45, "#2A1B3D", 0.7)],
             "bloom": ("#B0759A", 0.55), "veil": 0.22},
    "mist": {"base": "#E8EDE9",
             "pools": [(0.05, 0.0, 0.80, "#BFDCCB", 1.0), (1.0, 1.0, 0.60, "#F1DFC6", 0.95), (0.45, 1.1, 0.45, "#CFE0E6", 0.8)],
             "bloom": ("#8FC4A6", 0.55), "veil": 0.0},
}

def rgb(hex_colour: str) -> np.ndarray:
    value = hex_colour.lstrip("#")
    return np.array([int(value[i:i + 2], 16) / 255 for i in (0, 2, 4)], dtype=np.float64)

def blend(canvas: np.ndarray, colour: np.ndarray, alpha: np.ndarray) -> np.ndarray:
    return canvas * (1 - alpha[..., None]) + colour * alpha[..., None]

def draw(spec: dict, seed: int) -> np.ndarray:
    y, x = np.mgrid[0:HEIGHT, 0:WIDTH].astype(np.float64)
    canvas = np.broadcast_to(rgb(spec["base"]), (HEIGHT, WIDTH, 3)).copy()
    for cx, cy, radius, colour, strength in spec["pools"]:
        distance = np.hypot(x - cx * WIDTH, y - cy * HEIGHT) / (radius * WIDTH)
        falloff = np.clip(1 - distance, 0, 1)
        canvas = blend(canvas, rgb(colour), strength * falloff ** 1.6)
    # The bloom: five soft round petals around a centre, tilted a little, right of centre.
    cx, cy, tilt = 0.70 * WIDTH, 0.55 * HEIGHT, np.deg2rad(-8)
    reach, length, width = 0.105 * WIDTH, 0.092 * WIDTH, 0.078 * WIDTH
    bloom = np.zeros((HEIGHT, WIDTH))
    for k in range(5):
        theta = tilt - np.pi / 2 + k * 2 * np.pi / 5
        px, py = cx + reach * np.cos(theta), cy + reach * np.sin(theta)
        along = (x - px) * np.cos(theta) + (y - py) * np.sin(theta)
        across = -(x - px) * np.sin(theta) + (y - py) * np.cos(theta)
        petal = np.exp(-((along / length) ** 2 + (across / width) ** 2) ** 1.7)  # flat top, soft rim
        bloom = 1 - (1 - bloom) * (1 - petal)  # screen: overlapping petals brighten, never clip
    colour, strength = spec["bloom"]
    canvas = blend(canvas, rgb(colour), strength * bloom)
    core = np.exp(-(np.hypot(x - cx, y - cy) / (0.045 * WIDTH)) ** 2)
    canvas = blend(canvas, np.minimum(rgb(colour) * 1.3, 1), 0.3 * strength * core)
    canvas *= 1 - spec["veil"]
    rng = np.random.default_rng(seed)
    canvas += rng.uniform(-1.5, 1.5, canvas.shape) / 255
    return (np.clip(canvas, 0, 1) * 255 + 0.5).astype(np.uint8)

def main() -> int:
    root = Path(__file__).resolve().parents[1]
    output = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "quickshell/assets/wallpapers"
    output.mkdir(parents=True, exist_ok=True)
    for seed, (name, spec) in enumerate(WALLPAPERS.items(), start=1):
        pixels = draw(spec, seed)
        target = output / f"{name}.jpg"
        subprocess.run(["magick", "-size", f"{WIDTH}x{HEIGHT}", "-depth", "8", "rgb:-", "-strip",
                        "-sampling-factor", "4:2:0", "-quality", "86", str(target)],
                       input=pixels.tobytes(), check=True)
        print(f"{target} {target.stat().st_size // 1024} KiB")
    return 0

if __name__ == "__main__":
    sys.exit(main())
