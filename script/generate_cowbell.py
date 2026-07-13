#!/usr/bin/env python3
"""Generate a short cowbell-ish sound and write it to Resources/cowbell.wav.

A real cowbell is a bandpass-filtered percussive clang: sharp attack, short
decay, energy around a few hundred Hz plus a metallic high-frequency shimmer.
We synthesise that from:
  - two slightly detuned square/sine oscillators (metallic ring), and
  - a short burst of low-passed noise (the strike).

Pure stdlib (math + wave + struct) — no numpy required. Re-run any time:

    python3 script/generate_cowbell.py

Output: mono, 44.1 kHz, ~0.6s, normalised to ~0.9 peak.
"""

from __future__ import annotations

import math
import random
import wave
from pathlib import Path

SAMPLE_RATE = 44100
DURATION = 0.6          # seconds
FREQ_BASE = 560.0       # Hz — fundamental "ring"
FREQ_SHIMMER = 845.0    # Hz — metallic partial above the root


def synth() -> None:
    n = int(SAMPLE_RATE * DURATION)
    rng = random.Random(42)
    out = Path(__file__).resolve().parent.parent / "Resources" / "cowbell.wav"
    out.parent.mkdir(parents=True, exist_ok=True)

    frames: list[int] = []
    peak = 0.0
    # Two-pass: first compute floats to find the peak, then write int16.
    floats: list[float] = []

    for i in range(n):
        t = i / SAMPLE_RATE
        # Exponential decay envelope: ~5ms attack, ~0.4s decay.
        attack = 0.005
        decay = 0.40
        if t < attack:
            env = t / attack
        else:
            env = math.exp(-(t - attack) / decay)

        # Square-ish oscillators (sign of sin) for a metallic clang.
        base = math.copysign(0.5, math.sin(2 * math.pi * FREQ_BASE * t))
        shim = math.copysign(0.35, math.sin(2 * math.pi * FREQ_SHIMMER * t))
        # Lower sub for body.
        sub = math.sin(2 * math.pi * (FREQ_BASE / 2) * t) * 0.3

        # Strike: short low-passed noise burst at the very start.
        # Simple one-pole low-pass smoothing is applied across consecutive
        # samples below; here just generate raw noise with a 30ms decay.
        noise_env = math.exp(-t / 0.03)
        noise = (rng.gauss(0.0, 1.0)) * noise_env * 0.5

        sample = (base + shim + sub + noise) * env
        floats.append(sample)
        if abs(sample) > peak:
            peak = abs(sample)

    # One-pole low-pass on the noise component only is hard to separate now,
    # so apply a mild global smoothing to soften the high end a touch.
    smoothed: list[float] = []
    prev = 0.0
    a = 0.7  # smoothing coefficient
    for s in floats:
        prev = a * prev + (1 - a) * s
        smoothed.append(prev)

    # Normalise to 0.9 peak and convert to int16.
    norm = 0.9 / peak if peak > 0 else 1.0
    for s in smoothed:
        v = max(-1.0, min(1.0, s * norm))
        frames.append(int(v * 32767))

    with wave.open(str(out), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SAMPLE_RATE)
        w.writeframes(b"".join(struct.pack("<h", f) for f in frames))

    print(f"Wrote {out} ({out.stat().st_size} bytes, {DURATION:.2f}s mono)")


if __name__ == "__main__":
    import struct  # imported here so the top-level import list stays tidy
    synth()