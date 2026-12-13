"""Synthesizes stone-floor footstep sounds (no third-party audio): boot thump + gravel crunch, 8 variations.

Usage: python tools/footsteps.py <out_dir>     (e.g. gamedata/sounds/footsteps)
To use other footsteps you own, put WAV files in gamedata/custom_sounds/footsteps/: the engine prefers them.
"""
import os
import sys
import wave

import numpy as np
from scipy import signal

RATE = 48000


def step(seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(RATE * 0.32)
    t = np.arange(n) / RATE
    # Heel thump: low sine sweep with a fast decay.
    f0 = rng.uniform(70, 95)
    thump = np.sin(2 * np.pi * (f0 * t - 18 * t * t)) * np.exp(-t * rng.uniform(28, 36))
    # Gravel / grit: band-passed noise in two short bursts (heel, then toe).
    noise = rng.standard_normal(n)
    sos = signal.butter(4, [rng.uniform(900, 1400), rng.uniform(3500, 5200)], btype="band", fs=RATE, output="sos")
    grit = signal.sosfilt(sos, noise)
    toe = int(RATE * rng.uniform(0.05, 0.08))
    env = np.exp(-t * 55) + 0.6 * np.exp(-np.clip(t - toe / RATE, 0, None) * 70) * (t >= toe / RATE)
    crunch = grit * env * 0.35
    # Stone body: a little mid resonance.
    sos_mid = signal.butter(2, [250, 700], btype="band", fs=RATE, output="sos")
    body = signal.sosfilt(sos_mid, noise) * np.exp(-t * 40) * 0.5
    x = thump * 0.9 + crunch + body
    x = x / np.max(np.abs(x)) * 0.8
    fade = np.ones(n)
    fade[-2000:] = np.linspace(1, 0, 2000)
    return x * fade


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for i in range(8):
        x = (step(i) * 32767).astype(np.int16)
        with wave.open(os.path.join(out, f"step_{i}.wav"), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(x.tobytes())
    print(f"8 footsteps -> {out}")


if __name__ == "__main__":
    main()
