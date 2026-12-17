"""The giant's hand (City of Life): crumbling stone while it moves, a dull bang when it shuts.
All made here from noise and sines, nothing recorded. python tools/make_hand_sounds.py"""
import os
import wave
import numpy as np
from scipy.signal import butter, sosfilt

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "worlds", "monster", "hand")
rng = np.random.default_rng(32)


def band(x, lo, hi, order=2):
    return sosfilt(butter(order, [lo, hi], "band", fs=SR, output="sos"), x)


def slow(n, rate):
    """Smooth random curve 0..1."""
    k = max(int(n / SR * rate) + 4, 4)
    return np.interp(np.linspace(0, k - 1, n), np.arange(k), rng.random(k))


def crumble(n, force):
    """Crumbling stone: so many small soft grains that they melt into one trickle.
    No single one may stand out, or it ticks."""
    out = np.zeros(n + SR)
    for lo, hi, rate, long_, loud in ((1100, 3600, 420, 0.030, 0.5), (450, 1500, 260, 0.055, 0.8), (160, 620, 90, 0.13, 1.0)):
        grit = band(rng.normal(size=n + SR), lo, hi)
        grit /= grit.std()
        env = np.zeros(n + SR)
        for t in rng.uniform(0, n / SR, int(rate * n / SR)):
            i = int(t * SR)
            m = int(SR * long_ * rng.uniform(0.6, 1.8))
            x = np.arange(m) / m
            env[i:i + m] += np.sin(np.pi * x ** 0.55) ** 2 * force[i] * rng.uniform(0.3, 1.0)
        out += grit * env * loud / (rate * long_) ** 0.5
    return out[:n]


def move(seconds, force):
    n = int(seconds * SR)
    f = np.interp(np.linspace(0, 1, n), *force)
    f = np.convolve(f, np.hanning(SR // 2) / np.hanning(SR // 2).sum(), "same")
    rumble = band(rng.normal(size=n), 35, 110)
    rumble *= 0.45 / rumble.std() * f * (0.7 + 0.3 * slow(n, 2))
    x = crumble(n, f * (0.6 + 0.4 * slow(n, 3))) + rumble
    edge = np.minimum(np.minimum(np.arange(n), np.arange(n)[::-1]) / (0.4 * SR), 1)
    return x * edge


def bang():
    n = int(3.0 * SR)
    t = np.arange(n) / SR
    drop = 2 * np.pi * np.cumsum(38 + 52 * np.exp(-t * 16)) / SR
    x = np.sin(drop) * np.exp(-t * 5.5) * 1.1
    x += band(rng.normal(size=n), 90, 900) * np.exp(-t * 26) * 2.2
    x += band(rng.normal(size=n), 900, 3800) * np.exp(-t * 70) * 0.9
    x += band(rng.normal(size=n), 35, 160) * np.exp(-t * 2.4) * 0.8  # rolls on over the clouds
    for _ in range(46):  # grit falls
        i = int((0.15 + rng.exponential(0.5)) * SR)
        m = int(SR * rng.uniform(0.01, 0.05))
        if i + m < n:
            x[i:i + m] += band(rng.normal(size=m), 600, 3200) * np.exp(-np.arange(m) / m * 6) * rng.uniform(0.03, 0.22)
    return x * np.minimum(t / 0.002, 1) * np.minimum((3.0 - t) / 0.4, 1)


def save(name, x, peak):
    x = np.tanh(x / np.abs(x).max() * 1.6)
    x = x / np.abs(x).max() * peak
    with wave.open(os.path.join(OUT, name), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((x * 32767).astype("<i2").tobytes())


save("hand_close.wav", move(6.5, ([0, 0.15, 0.5, 0.8, 0.95, 1], [0.1, 0.6, 1, 0.7, 0.8, 0.3])), 0.5)
save("hand_open.wav", move(6.4, ([0, 0.15, 0.45, 0.8, 1], [0.1, 0.7, 0.8, 0.45, 0])), 0.42)
# fist_bang.wav: he likes it as it is, so it is only made when missing.
if not os.path.exists(os.path.join(OUT, "fist_bang.wav")):
    save("fist_bang.wav", bang(), 0.95)
