#!/usr/bin/env python3
"""Music bed for the WAR FIELD trailer (30 s, 48 kHz stereo): the game's own background
music (audio/music/war_theme.wav, 120 BPM), cut to the trailer, plus a few generated
trailer accents (wind, low pulse, riser, title hits). No third-party material.

    python3 make_soundtrack.py <war_theme.wav> <out.wav>

  0-8    the theme's quiet passage (from 1:04), muffled and low, opening up
  8-25   its main passage (from 0:31): the theme's big downbeats fall on 9, 17 and 25 s
  25-30  the downbeat at 0:48 is the title hit, reinforced; fade out
Both passages start on whole seconds of a 120 BPM track, so the beat never slips.
"""
import sys
import wave

import numpy as np

SR = 48000
N = SR * 30
rng = np.random.default_rng(7)
t_all = np.arange(N) / SR


def load(path):
    with wave.open(path, "rb") as f:
        sr, width, ch, n = f.getframerate(), f.getsampwidth(), f.getnchannels(), f.getnframes()
        data = np.frombuffer(f.readframes(n), dtype={2: "<i2", 4: "<i4"}[width]).astype(np.float64)
    data = data.reshape(-1, ch) / float(2 ** (8 * width - 1))
    if ch == 1:
        data = np.repeat(data, 2, axis=1)
    if sr != SR:
        x = np.arange(int(len(data) * SR / sr)) * sr / SR
        data = np.stack([np.interp(x, np.arange(len(data)), data[:, c]) for c in range(2)], axis=1)
    return data


def fft_filter(x, shape):
    f = np.fft.rfftfreq(len(x), 1 / SR)
    return np.fft.irfft(np.fft.rfft(x) * shape(f), len(x))


def lowpass(x, fc, order=4):
    return fft_filter(x, lambda f: 1 / np.sqrt(1 + (f / fc) ** (2 * order)))


def highpass(x, fc, order=4):
    return fft_filter(x, lambda f: 1 / np.sqrt(1 + (fc / np.maximum(f, 1e-3)) ** (2 * order)))


def piece(theme, start, length):
    """`length` seconds of the looping theme from `start` seconds."""
    idx = (int(start * SR) + np.arange(int(length * SR))) % len(theme)
    return theme[idx]


theme = load(sys.argv[1])
out = np.zeros((N, 2))

# 0-8: quiet passage, muffled at first
quiet = piece(theme, 64.0, 8.5)
dark = np.stack([lowpass(quiet[:, c], 700) for c in range(2)], axis=1)
tq = np.arange(len(quiet)) / SR
open_up = np.interp(tq, [0, 3.5, 7.5], [0.0, 0.25, 1.0])[:, None]
quiet = dark * (1 - open_up) + quiet * open_up
quiet *= np.interp(tq, [0, 0.4, 3.8, 4.0, 7.6, 8.0, 8.5], [0.0, 0.3, 0.42, 0.62, 0.8, 0.5, 0.0])[:, None]
out[: len(quiet)] += quiet
# 8-30: main passage; trailer second 25 = theme second 48 (its biggest downbeat)
main = piece(theme, 31.0 - 0.5, 22.5)
tm = np.arange(len(main)) / SR - 0.5 + 8.0
main *= np.interp(tm, [7.5, 8.0, 12.9, 13.0, 18.9, 19.0, 24.72, 24.8, 24.98, 25.0, 28.2, 29.9, 30.0],
                  [0.0, 0.8, 0.85, 0.92, 0.95, 1.05, 1.1, 0.25, 0.25, 1.15, 1.0, 0.0, 0.0])[:, None]
start = int(7.5 * SR)
out[start:start + len(main)] += main[: N - start]


def add(sig, t, gain=1.0, pan=0.0):
    i = int(t * SR)
    n = min(len(sig), N - i)
    a = (pan + 1) * np.pi / 4
    out[i:i + n, 0] += sig[:n] * gain * np.cos(a)
    out[i:i + n, 1] += sig[:n] * gain * np.sin(a)


def boom(dur=3.2, f0=82.0, f1=30.0):
    t = np.arange(int(SR * dur)) / SR
    f = f1 + (f0 - f1) * np.exp(-t * 5)
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 1.5)
    thud = lowpass(rng.standard_normal(len(t)), 300) * np.exp(-t * 16) * 1.2
    return np.tanh((body + thud) * 1.5)


def crash(dur=3.0):
    t = np.arange(int(SR * dur)) / SR
    return highpass(rng.standard_normal(len(t)), 2500) * np.exp(-t * 2.2)


# accents: wind and a slow pulse in the opening
wind = highpass(lowpass(rng.standard_normal(N), 1100), 180)
gust = 0.55 + 0.45 * np.sin(2 * np.pi * 0.13 * t_all + 1.0) * np.sin(2 * np.pi * 0.31 * t_all)
level = np.interp(t_all, [0, 1.2, 4, 8, 10, 25.2, 27, 30], [0, 0.11, 0.1, 0.04, 0.0, 0.0, 0.04, 0.0])
add(wind * gust * level, 0, 1.0, -0.2)
add(np.roll(wind, SR // 3) * (1.1 - gust) * level, 0, 0.8, 0.3)
for i, t in enumerate([1.0, 2.0, 3.0]):
    add(boom(1.2, 60, 34), t, 0.1 + 0.04 * i)
# scene downbeats
for t, g in [(4.0, 0.3), (8.0, 0.4), (13.0, 0.4), (19.0, 0.5)]:
    add(boom(2.4, 78, 32), t, g)
# riser into the title
n = int(SR * 1.72)
t = np.arange(n) / SR
noise = rng.standard_normal(n)
riser = np.zeros(n)
for k in range(6):
    seg = slice(k * n // 6, (k + 1) * n // 6)
    riser[seg] = highpass(lowpass(noise, 900 + k * 1500), 300 + k * 700)[seg]
add(riser * (t / t[-1]) ** 2.2, 23.0, 0.2)
add(np.sin(2 * np.pi * np.cumsum(110 * 2 ** (t / t[-1] * 2)) / SR) * (t / t[-1]) ** 2, 23.0, 0.07)
# the title: WAR FIELD lands at 25 / 25.25 / 25.5, COMING SOON at 26.5
add(boom(4.5, 95, 27), 25.0, 0.9)
add(crash(3.4), 25.0, 0.2, -0.1)
add(boom(1.6, 80, 34), 25.25, 0.45)
add(boom(2.0, 80, 32), 25.5, 0.6)
add(boom(3.2, 75, 28), 26.5, 0.6)
add(crash(2.2), 26.5, 0.08, 0.2)

out = np.tanh(out * 0.95) * 0.89
with wave.open(sys.argv[2], "wb") as f:
    f.setnchannels(2)
    f.setsampwidth(2)
    f.setframerate(SR)
    f.writeframes((out * 32767).astype("<i2").tobytes())
rms = [float(np.sqrt(np.mean(out[a * SR:(a + 1) * SR] ** 2))) for a in range(30)]
print("soundtrack written | rms per second (dB):", " ".join("%.0f" % (20 * np.log10(max(r, 1e-6))) for r in rms))
