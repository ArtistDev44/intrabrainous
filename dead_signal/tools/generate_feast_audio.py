#!/usr/bin/env python3
"""DEAD SIGNAL : la mastication des infectés penchés sur un corps (scripts/feast.lua).

Synthèse originale, mono, dans files/sounds/zombies/ds_feast_1..3.ogg : claquements de mâchoire
mouillés, une déchirure, un grognement de gorge. Mêmes outils que generate_audio.py ; aucune
ressource tierce.

Usage : python3 generate_feast_audio.py
"""
import os
import tempfile

import numpy as np

import generate_audio as ga

SR = ga.SR
OUT = os.path.join(ga.FILES, 'sounds', 'zombies')


def unit(x):
    return x / (np.max(np.abs(x)) or 1.0)


def wet(dur, low, high, seed):
    """Bruit humide : une bande de bruit hachée par de petites bulles."""
    t = ga.t_axis(dur)
    rng = np.random.default_rng(seed)
    body = unit(ga.highpass(ga.lowpass(ga.noise(dur, seed=seed), high), low))
    grain = unit(np.abs(ga.lowpass(rng.uniform(-1, 1, len(t)), 45))) ** 2
    return body * (0.25 + grain)


def chomp(seed):
    dur = 0.13
    t = ga.t_axis(dur)
    jaw = np.sin(2 * np.pi * 120 * t * (1 - 1.6 * t)) * np.exp(-t * 45)
    return unit(wet(dur, 180, 2600, seed)) * np.exp(-t * 28) + jaw * 0.5


def tear(seed):
    dur = 0.32
    t = ga.t_axis(dur)
    return unit(wet(dur, 500, 4200, seed)) * np.sin(np.pi * t / dur) ** 0.7 * np.linspace(0.3, 1.0, len(t))


def grunt(seed):
    dur = 0.35
    t = ga.t_axis(dur)
    phase = 2 * np.pi * np.cumsum(78 - 18 * t / dur) / SR
    voice = sum(np.sin(k * phase) / k for k in range(1, 8))
    return ga.lowpass(unit(voice) * (0.7 + 0.3 * unit(ga.noise(dur, seed=seed))), 650) * np.sin(np.pi * t / dur)


def bite(variant):
    rng = np.random.default_rng(400 + variant)
    out = np.zeros(int(1.1 * SR))
    parts = [(0.02, chomp(410 + variant), 1.0), (0.22 + rng.uniform(0, 0.05), chomp(420 + variant), 0.75),
             (0.42, tear(430 + variant), 0.6 if variant != 1 else 0.85),
             (0.74, chomp(440 + variant), 0.8)]
    if variant == 2:
        parts.append((0.6, grunt(450), 0.5))
    for start, x, gain in parts:
        i = int(start * SR)
        n = min(len(x), len(out) - i)
        out[i:i + n] += unit(x)[:n] * gain
    return out


def main():
    for variant in range(3):
        name = 'ds_feast_%d' % (variant + 1)
        data = ga.fade_edges(ga.normalize(bite(variant), 0.7), 0.003, 0.05, SR)
        with tempfile.TemporaryDirectory() as tmp:
            wav = os.path.join(tmp, name + '.wav')
            ga.write_wav(wav, data, SR)
            ga.ogg_encode(wav, os.path.join(OUT, name + '.ogg'), 4, SR)
        print('  sounds/zombies/%s.ogg' % name)


if __name__ == '__main__':
    main()
