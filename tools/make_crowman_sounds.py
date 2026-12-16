"""Makes the crow man's sounds (player/crowman/sounds/*.wav) from recordings that
are already in the project (the crow calls, the spider's CC0 steps) and from
shaped noise. See player/crowman/sounds/LICENSES.md.

Usage: python -I tools/make_crowman_sounds.py <project dir>   (needs numpy, scipy)
"""
import os
import sys
import wave

import numpy as np
from scipy.signal import butter, sosfilt, resample_poly, lfilter

SR = 44100
P = sys.argv[1]
OUT = os.path.join(P, "player/crowman/sounds")
R = np.random.default_rng(48)


def load(path):
    w = wave.open(os.path.join(P, path))
    n, ch, sr, wd = w.getnframes(), w.getnchannels(), w.getframerate(), w.getsampwidth()
    b = w.readframes(n)
    assert wd == 2, path
    x = np.frombuffer(b, np.int16).astype(np.float64).reshape(-1, ch).mean(1) / 32768
    return resample_poly(x, SR, sr) if sr != SR else x


def band(x, lo, hi, order=2):
    if lo:
        x = sosfilt(butter(order, lo, "high", fs=SR, output="sos"), x)
    if hi:
        x = sosfilt(butter(order, hi, "low", fs=SR, output="sos"), x)
    return x


def pitch(x, f):
    """Slower and deeper (f < 1), like a tape."""
    t = np.arange(0, len(x) - 1, f)
    return np.interp(t, np.arange(len(x)), x)


def put(buf, x, at, g=1.0):
    i = int(at * SR)
    n = min(len(x), len(buf) - i)
    if n > 0:
        buf[i:i + n] += x[:n] * g


def norm(x, peak=1.0):
    return x / (np.abs(x).max() + 1e-9) * peak


def env(n, attack, decay):
    t = np.arange(n) / SR
    return np.minimum(t / attack, 1.0) * np.exp(-np.maximum(t - attack, 0) / decay)


def save(name, x, peak=0.8):
    x = band(x, 35, None)
    f = int(0.004 * SR)
    x[:f // 4] *= np.linspace(0, 1, f // 4)
    k = min(int(0.03 * SR), len(x) // 3)
    x[-k:] *= np.linspace(1, 0, k) ** 2
    x = norm(np.tanh(norm(x) * 1.15), peak)
    w = wave.open(os.path.join(OUT, name + ".wav"), "wb")
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes((x * 32767).astype(np.int16).tobytes())
    w.close()


def thud(f0, f1, decay, length=0.3):
    t = np.arange(int(length * SR)) / SR
    f = f1 + (f0 - f1) * np.exp(-t / 0.018)
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * env(len(t), 0.002, decay)
    skin = band(R.normal(size=len(t)), 90, 520) * env(len(t), 0.001, decay * 0.5)
    return norm(body) + 0.55 * norm(skin)


def rustle(length, shape, dense=420, lo=1500, hi=7500):
    """Feathers sliding over feathers: many tiny dry ticks over a soft hiss."""
    n = int(length * SR)
    x = np.zeros(n)
    at = np.arange(n) / n
    e = np.interp(at, np.linspace(0, 1, len(shape)), shape)
    for _ in range(int(dense * length)):
        i = int(R.random() * n)
        m = int(R.uniform(0.002, 0.011) * SR)
        g = R.normal(size=m) * np.hanning(m) * R.exponential(0.6) * e[i]
        x[i:i + m] += g[:max(0, min(m, n - i))]
    x = norm(band(x, lo, hi))
    soft = norm(band(R.normal(size=n), 500, 2600)) * e
    return x * 0.7 + soft * 0.3


def flap(length=0.34, depth=1.0):
    """One beat of a big wing: the push of air, then the feathers clap to."""
    n = int(length * SR)
    a = np.sin(np.pi * np.clip(np.arange(n) / (n * 0.75), 0, 1)) ** 2.2
    air = norm(band(R.normal(size=n), 70, 480 * depth)) * a
    mid = norm(band(R.normal(size=n), 420, 1900)) * a ** 2
    x = air + 0.32 * mid + 0.22 * rustle(length, [0.1, 1, 0.8, 0.2, 0])
    put(x, thud(120, 70, 0.03, 0.12), length * 0.36, 0.35)
    return x


def calls(i, f):
    return pitch(norm(load("art/crow/audio/crow_call_%d.wav" % i)), f)


def croak(i, f, rough=0.35, length=None):
    """A crow's call an octave lower, through a chest as big as a man's."""
    x = calls(i, f)
    if length:
        x = x[:int(length * SR)]
    t = np.arange(len(x)) / SR
    sub = calls(i, f * 0.5)[:len(x)]
    sub = np.pad(sub, (0, len(x) - len(sub)))
    x = x * (1 - rough * (0.5 + 0.5 * np.sin(2 * np.pi * 31 * t + 2 * np.sin(2 * np.pi * 5 * t))))
    x = x + 0.45 * sub
    chest = sum(g * norm(band(x, c * 0.8, c * 1.25)) for c, g in ((190, 0.5), (430, 0.6), (980, 0.5), (1750, 0.35)))
    return band(0.5 * norm(x) + chest, 90, 5200)


def clack(f, decay=0.011):
    """The beak snaps shut: two pieces of horn."""
    n = int(0.09 * SR)
    t = np.arange(n) / SR
    x = sum(g * np.sin(2 * np.pi * f * k * t + R.random() * 6) * np.exp(-t / (decay / k ** 0.5)) for k, g in ((1, 1), (1.83, 0.6), (2.71, 0.4), (4.2, 0.2)))
    return x + 0.8 * norm(band(R.normal(size=n), 900, 5000)) * np.exp(-t / 0.003)


hard = [load("player/spider/sounds/step_hard_%d.wav" % (i + 1)) for i in range(16)]
soft = [load("player/spider/sounds/step_soft_%d.wav" % (i + 1)) for i in range(8)]
dirt = [load("worlds/shadow/audio/gen/step_grass_%d.wav" % i) for i in range(6)]
os.makedirs(OUT, exist_ok=True)

# Bird's feet: a soft heavy ball, then three claws ticking down one after the other.
for i in range(10):
    x = np.zeros(int(0.3 * SR))
    put(x, thud(R.uniform(125, 150), R.uniform(58, 70), R.uniform(0.026, 0.036), 0.25), 0.004, 0.42)
    at = 0.0
    for k in range(3 + i % 2):
        put(x, norm(pitch(hard[R.integers(16)], R.uniform(0.62, 0.95))), at, (1.0, 0.75, 0.5, 0.35)[k])
        at += R.uniform(0.009, 0.026)
    put(x, rustle(0.2, [0, 1, 0.4, 0]), 0.03, 0.10)
    save("step_hard_%d" % (i + 1), x)
for i in range(8):
    x = np.zeros(int(0.34 * SR))
    put(x, thud(110, R.uniform(52, 64), 0.036, 0.25), 0.004, 0.5)
    put(x, norm(pitch(dirt[i % 6], R.uniform(0.85, 1.1))), 0.0, 0.5)
    for k in range(2):
        put(x, norm(pitch(soft[R.integers(8)], R.uniform(0.6, 0.85))), R.uniform(0.0, 0.03), 0.4)
    put(x, rustle(0.22, [0, 1, 0.4, 0]), 0.03, 0.12)
    save("step_soft_%d" % (i + 1), x)

for i in range(6): # the cloak and sleeves with each stride
    save("rustle_%d" % (i + 1), rustle(R.uniform(0.26, 0.4), [0, 0.7, 1, 0.5, 0.15, 0], 520))
for i in range(5):
    save("flap_%d" % (i + 1), flap(R.uniform(0.28, 0.38), R.uniform(0.85, 1.2)))
for i in range(3): # off the ground: one mighty beat, claws scrape
    x = np.zeros(int(0.6 * SR))
    for k in range(4):
        put(x, norm(pitch(hard[R.integers(16)], R.uniform(0.6, 0.9))), k * 0.014, 0.28)
    put(x, flap(0.42, 1.25), 0.01, 1.0)
    put(x, rustle(0.4, [0.2, 1, 0.5, 0.2, 0], 500), 0.12, 0.35)
    save("jump_%d" % (i + 1), x)
for i in range(3): # down: both feet, then the cloak settles
    x = np.zeros(int(0.85 * SR))
    put(x, thud(140, 46, 0.075, 0.45), 0.0, 1.1)
    put(x, thud(130, 52, 0.05, 0.3), R.uniform(0.02, 0.04), 0.6)
    for k in range(7):
        put(x, norm(pitch(hard[R.integers(16)], R.uniform(0.55, 0.9))), R.uniform(0, 0.07), 0.33)
    put(x, flap(0.36, 1.0), 0.05, 0.45)
    put(x, rustle(0.6, [0.3, 1, 0.6, 0.25, 0.1, 0], 480), 0.12, 0.35)
    save("land_%d" % (i + 1), x)
for i in range(3): # crouching: everything folds together
    x = np.zeros(int(0.62 * SR))
    put(x, rustle(0.55, [0, 0.5, 1, 0.7, 0.35, 0], 620, 1100, 6000), 0, 0.9)
    put(x, norm(band(R.normal(size=int(0.4 * SR)), 120, 600)) * np.hanning(int(0.4 * SR)), 0.05, 0.25)
    save("crouch_%d" % (i + 1), x)
for i in range(2):
    save("rise_%d" % (i + 1), rustle(0.42, [0, 1, 0.6, 0.2, 0], 560, 1500, 7500))

# The cloak flying behind him while he sprints (loop): flutter, no beginning or end.
n = 3 * SR
t = np.arange(n) / SR
x = R.normal(size=n)
F = np.fft.rfft(x)
fr = np.fft.rfftfreq(n, 1 / SR)
F *= np.exp(-((np.log(np.maximum(fr, 1) / 330) / 0.85) ** 2)) + 0.16 * np.exp(-((np.log(np.maximum(fr, 1) / 2600) / 0.5) ** 2))
x = norm(np.fft.irfft(F, n)) # periodic, so it loops without a seam
beat = 0.45 + 0.55 * np.abs(np.sin(np.pi * 8 * t + 0.9 * np.sin(2 * np.pi * t / 3 * 2))) ** 1.5
x = norm(x * beat * (0.8 + 0.2 * np.sin(2 * np.pi * t / 3 * 4 + 1)), 0.7)
w = wave.open(os.path.join(OUT, "flutter.wav"), "wb")
w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
w.writeframes((x * 32767).astype(np.int16).tobytes()); w.close()

# His voice.
for k, (i, f) in enumerate(((16, 0.60), (19, 0.56), (23, 0.62), (28, 0.58))):
    save("croak_%d" % (k + 1), croak(i, f))
for k, (i, f) in enumerate(((4, 0.62), (13, 0.60), (15, 0.66))): # short, when he leaps
    save("hup_%d" % (k + 1), croak(i, f, 0.2, 0.34))
for k, f in enumerate((0.40, 0.44, 0.42)): # low in the throat, when he ducks or stands about
    x = croak((6, 8, 14)[k], f, 0.75)
    save("grumble_%d" % (k + 1), band(x, 60, 1500), 0.7)
for k in range(3): # ravens knock: toc-toc-toc
    x = np.zeros(int(0.75 * SR))
    at = 0.0
    f = R.uniform(620, 820)
    for j in range((2, 5, 7)[k]):
        put(x, clack(f * R.uniform(0.97, 1.03), 0.014), at, R.uniform(0.75, 1.0))
        at += (0.13, 0.085, 0.062)[k] * R.uniform(0.94, 1.06)
    save("knock_%d" % (k + 1), x[:int((at + 0.12) * SR)])
print(len(os.listdir(OUT)), "files")
