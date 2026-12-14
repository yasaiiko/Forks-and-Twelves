"""Synthesizes the effects the DS game never had (no third-party audio), 48 kHz mono, a few variations each:

  block       shield takes a blow: wooden body thud + short metal boss ring
  stone_grind door slab or boulder dragging over stone: rumbling, rough filtered noise

Usage: python tools/foley.py <out_dir>     (e.g. gamedata/sounds/foley)
Files are named <name>_<n>.wav; the engine picks one at random for roles written "foley/<name>".
"""
import os
import sys
import wave

import numpy as np
from scipy import signal

RATE = 48000


def _env(n: int, attack: float, decay: float) -> np.ndarray:
    t = np.arange(n) / RATE
    a = np.clip(t / max(attack, 1e-4), 0, 1)
    return a * np.exp(-t * decay)


def _band(x: np.ndarray, lo: float, hi: float, order: int = 4) -> np.ndarray:
    sos = signal.butter(order, [lo, hi], btype="band", fs=RATE, output="sos")
    return signal.sosfilt(sos, x)


def block(seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(RATE * 0.75)
    t = np.arange(n) / RATE
    noise = rng.standard_normal(n)
    # Wooden shield body: low resonant thump.
    f = rng.uniform(95, 125)
    body = np.sin(2 * np.pi * f * t) * _env(n, 0.002, 22) * 0.9
    knock = _band(noise, 180, 900) * _env(n, 0.0005, 45) * 0.8
    # Metal boss: a few inharmonic partials ringing briefly.
    ring = np.zeros(n)
    base = rng.uniform(820, 980)
    for ratio, amp, dec in ((1.0, 0.35, 9), (2.76, 0.22, 13), (5.40, 0.12, 18), (8.93, 0.06, 25)):
        ring += amp * np.sin(2 * np.pi * base * ratio * t + rng.uniform(0, 6.28)) * np.exp(-t * dec)
    ring *= _env(n, 0.001, 1.0)
    clack = _band(noise, 2500, 7000) * _env(n, 0.0002, 120) * 0.35
    x = body + knock + ring * 0.55 + clack
    return signal.sosfilt(signal.butter(2, 7000, fs=RATE, output="sos"), np.tanh(1.2 * x))


def stone_grind(seed: int) -> np.ndarray:
    """Slab dragging over stone: a smooth low scrape and rumble. No impulses: they read as crackling."""
    rng = np.random.default_rng(seed)
    n = int(RATE * rng.uniform(0.8, 1.0))
    t = np.arange(n) / RATE
    noise = rng.standard_normal(n)
    # Slow, smooth irregularity in the scrape level (low-passed, so it never clicks).
    wobble = signal.sosfilt(signal.butter(2, 9, fs=RATE, output="sos"), rng.standard_normal(n))
    wobble = 0.6 + 0.4 * wobble / (np.max(np.abs(wobble)) + 1e-9)
    scrape = signal.sosfilt(signal.butter(4, [180, 1400], btype="band", fs=RATE, output="sos"), noise) * wobble
    rumble = signal.sosfilt(signal.butter(4, 120, fs=RATE, output="sos"), noise) * 3.0
    shape = np.sin(np.pi * np.clip(t / t[-1], 0, 1)) ** 0.8
    x = (scrape * 0.6 + rumble) * shape
    return signal.sosfilt(signal.butter(2, 3000, fs=RATE, output="sos"), x)


SOUNDS = {"block": block, "stone_grind": stone_grind}


def write(path: str, x: np.ndarray, peak: float = 0.8) -> None:
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    fade = min(len(x) // 8, 1500)
    x[-fade:] *= np.linspace(1, 0, fade)
    data = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data.tobytes())


def main() -> None:
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join("gamedata", "sounds", "foley")
    os.makedirs(out, exist_ok=True)
    for name, fn in SOUNDS.items():
        for i in range(4):
            write(os.path.join(out, f"{name}_{i}.wav"), fn(1000 * sum(map(ord, name)) + i))
    print(f"{len(SOUNDS) * 4} foley sounds -> {out}")


if __name__ == "__main__":
    main()
