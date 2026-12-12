"""Cuts the crow recordings in audio/crow_rec/*.mp3 into single calls,
audio/crow/crow_call_N.wav (mono 44.1 kHz 16-bit), used by CrowFlock.

Each call: found where the (high-passed) loudness rises well above the
recording's noise floor, trimmed with a short lead-in and tail, faded,
and brought to the same loudness. Weak or very short/long bits are dropped.

Usage (no Python on PATH; uv fetches one):
  uv run --with miniaudio --with numpy python -I tools/cut_crow_calls.py <project dir>
"""
import glob
import os
import sys
import wave

import miniaudio
import numpy as np

SR = 44100
MAX_PER_FILE = 6
MIN_LEN, MAX_LEN = 0.12, 1.4  # seconds
MIN_SNR_DB = 16.0


def decode(path):
    d = miniaudio.decode_file(path, output_format=miniaudio.SampleFormat.FLOAT32, nchannels=1, sample_rate=SR)
    return np.frombuffer(d.samples, dtype=np.float32).astype(np.float64)


def highpass(x, fc):
    k = 1.0 - np.exp(-2 * np.pi * fc / SR)
    y = np.empty_like(x)
    lp = 0.0
    for i, v in enumerate(x):  # one pole; fine for a few seconds of audio
        lp += (v - lp) * k
        y[i] = v - lp
    return y


def regions(x):
    hop = int(0.01 * SR)
    n = len(x) // hop
    rms = np.sqrt(np.mean(x[: n * hop].reshape(n, hop) ** 2, axis=1) + 1e-12)
    rms = np.convolve(rms, np.ones(3) / 3, mode="same")
    floor = np.percentile(rms, 20)
    thr = max(floor * 10 ** (12 / 20), rms.max() * 0.08)
    on = rms > thr
    segs = []
    i = 0
    while i < n:
        if on[i]:
            j = i
            while j < n and (on[j] or np.any(on[j : j + 8])):  # bridge gaps < 80 ms
                j += 1
            segs.append((i, j))
            i = j
        else:
            i += 1
    out = []
    for a, b in segs:
        dur = (b - a) * hop / SR
        snr = 20 * np.log10(rms[a:b].max() / floor)
        if MIN_LEN <= dur <= MAX_LEN and snr >= MIN_SNR_DB:
            out.append((a * hop, b * hop, snr))
    out.sort(key=lambda s: -s[2])  # cleanest first
    return out[:MAX_PER_FILE], floor


def finish(seg):
    seg = seg.copy()
    fi, fo = int(0.006 * SR), int(0.05 * SR)
    seg[:fi] *= np.linspace(0, 1, fi)
    seg[-fo:] *= np.linspace(1, 0, fo)
    # Same loudness for every call (RMS of the loud part), then keep peaks safe.
    loud = np.sort(np.abs(seg))[-max(len(seg) // 4, 1):]
    seg *= 0.18 / (np.sqrt(np.mean(loud**2)) + 1e-9)
    peak = np.abs(seg).max()
    if peak > 0.89:
        seg *= 0.89 / peak
    return seg


def save(path, x):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())


def main():
    root = sys.argv[1]
    out_dir = os.path.join(root, "audio", "crow")
    os.makedirs(out_dir, exist_ok=True)
    for old in glob.glob(os.path.join(out_dir, "crow_call_*.wav")):
        os.remove(old)
    n = 0
    for path in sorted(glob.glob(os.path.join(root, "audio", "crow_rec", "*.mp3"))):
        x = decode(path)
        xh = highpass(x, 250.0)  # wind/handling rumble out
        segs, _ = regions(xh)
        segs.sort()
        for a, b, snr in segs:
            a2, b2 = max(a - int(0.03 * SR), 0), min(b + int(0.09 * SR), len(xh))
            save(os.path.join(out_dir, "crow_call_%d.wav" % n), finish(xh[a2:b2]))
            print("crow_call_%d  %s  %.2f s  snr %.0f dB" % (n, os.path.basename(path), (b2 - a2) / SR, snr))
            n += 1
    print("%d calls" % n)


main()
