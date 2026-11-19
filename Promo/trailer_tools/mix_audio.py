#!/usr/bin/env python3
"""Final stereo mix for the trailer: the battle sounds Movie Maker recorded + the music bed.

    python3 mix_audio.py <movie.wav> <score.wav> <out.wav> [score_offset_seconds]

The score ducks a little under loud battle sounds, the sum goes through a soft limiter.
"""
import sys
import wave

import numpy as np


def load(path):
    with wave.open(path, "rb") as f:
        sr, width, ch, n = f.getframerate(), f.getsampwidth(), f.getnchannels(), f.getnframes()
        raw = f.readframes(n)
    data = np.frombuffer(raw, dtype={2: "<i2", 4: "<i4"}[width]).astype(np.float64) / float(2 ** (8 * width - 1))
    return sr, data.reshape(-1, ch)


sr, sfx = load(sys.argv[1])
sr2, score = load(sys.argv[2])
assert sr == sr2 == 48000
offset = float(sys.argv[4]) if len(sys.argv) > 4 else 0.0
n = len(sfx)
music = np.zeros_like(sfx)
start = int(offset * sr)
length = min(len(score), n - start)
music[start:start + length] = score[:length]
t = np.arange(n) / sr
# battle sounds: held back in the quiet opening, full in the fight, out of the way of the title
sfx = sfx * np.interp(t, [0, 3.6, 4.2, 24.6, 25.1, 30.2], [0.45, 0.5, 0.8, 0.85, 0.7, 0.7])[:, None]
# duck the score under loud battle sounds (50 ms envelope, at most -4 dB)
win = int(sr * 0.05)
level = np.sqrt(np.convolve(np.mean(sfx ** 2, axis=1), np.ones(win) / win, mode="same"))
duck = 1.0 - 0.37 * np.clip(level / 0.25, 0.0, 1.0)
duck = np.convolve(duck, np.ones(win * 2) / (win * 2), mode="same")
mix = sfx + music * 1.0 * duck[:, None]
mix *= np.interp(t, [0, t[-1] - 0.45, t[-1]], [1, 1, 0])[:, None]
# soft limiter
peak = 0.891  # -1 dBFS
mix = np.tanh(mix / peak * 0.9) * peak
with wave.open(sys.argv[3], "wb") as f:
    f.setnchannels(2)
    f.setsampwidth(2)
    f.setframerate(sr)
    f.writeframes((mix * 32767).astype("<i2").tobytes())
db = lambda x: 20 * np.log10(max(float(np.sqrt(np.mean(x ** 2))), 1e-6))
sec = int(n / sr)
print("mix: %.2f s, peak %.2f dBFS" % (n / sr, 20 * np.log10(np.abs(mix).max())))
print("per second, dB   sfx:", " ".join("%.0f" % db(sfx[i * sr:(i + 1) * sr]) for i in range(sec)))
print("per second, dB score:", " ".join("%.0f" % db(music[i * sr:(i + 1) * sr]) for i in range(sec)))
print("per second, dB   mix:", " ".join("%.0f" % db(mix[i * sr:(i + 1) * sr]) for i in range(sec)))
