#!/usr/bin/env python3
"""DEAD SIGNAL : les sons lourds de la horde des égouts (scripts/sewer_mood.lua).

Synthèse originale, mono, dans files/sounds/waves/ :
  ds_horde_wave   arrivée d'une vague : coup sourd, corne grave, clameur
  ds_horde_rumble boucle sans clic : grondement de la foule et pas lourds
  ds_horde_tremor secousse isolée : coup très grave et gravats
  ds_horde_over   vague repoussée : souffle grave qui retombe
Mêmes outils que generate_audio.py ; aucune ressource tierce.

Usage : python3 generate_horde_audio.py
"""
import os
import tempfile

import numpy as np

import generate_audio as ga

SR = ga.SR
OUT = os.path.join(ga.FILES, 'sounds', 'waves')


def unit(x):
    return x / (np.max(np.abs(x)) or 1.0)


def place(out, start, x, gain):
    """Ajoute x (ramené à 1) à partir de start secondes ; ce qui dépasse est coupé."""
    i = int(start * SR)
    n = min(len(x), len(out) - i)
    out[i:i + n] += unit(x)[:n] * gain


def boom(dur, f0, seed):
    t = ga.t_axis(dur)
    body = np.sin(2 * np.pi * f0 * (t + 0.25 * (1 - np.exp(-t * 8.0)) / 8.0 * 4)) * np.exp(-t * 3.5)
    grit = ga.lowpass(ga.noise(dur, seed=seed), 220) * np.exp(-t * 6.0)
    return body + unit(grit) * 0.5


def crowd(dur, seed, voices=14):
    """Beaucoup de gorges graves, chacune à sa hauteur et à son moment."""
    rng = np.random.default_rng(seed)
    t = ga.t_axis(dur)
    out = np.zeros(len(t))
    for i in range(voices):
        f0 = rng.uniform(70, 170)
        f = f0 * (1 + 0.08 * np.sin(2 * np.pi * rng.uniform(0.4, 1.6) * t + rng.uniform(0, 6)))
        phase = 2 * np.pi * np.cumsum(f) / SR
        voice = sum(np.sin(k * phase) / k for k in range(1, 7))
        swell = 0.5 + 0.5 * np.sin(2 * np.pi * rng.uniform(0.2, 0.9) * t + rng.uniform(0, 6))
        out += voice * swell ** 2
    breath = ga.lowpass(ga.noise(dur, seed=seed + 1), 600)
    return ga.lowpass(unit(out) + unit(breath) * 0.35, 900)


def horn(dur, f0):
    t = ga.t_axis(dur)
    out = sum(np.sin(2 * np.pi * f0 * m * t) / (i + 1)
              for i, m in enumerate((1.0, 1.006, 1.5, 2.01, 3.0)))
    return out * ga.env_adsr(len(t), 0.25, 0.3, 0.7, dur * 0.5)


def wave_arrival():
    out = np.zeros(int(3.2 * SR))
    place(out, 0.0, boom(1.4, 46, 201), 1.0)
    place(out, 0.1, horn(2.6, 55), 0.45)
    call = crowd(2.6, 202)
    place(out, 0.45, call * np.sin(np.pi * ga.t_axis(2.6) / 2.6) ** 1.5, 0.6)
    return out


def rumble(length=6.0, xfade=1.0):
    total = length + xfade
    t = ga.t_axis(total)
    out = unit(crowd(total, 211, 18)) * 0.55
    out += unit(ga.lowpass(ga.noise(total, seed=212), 90)) * (0.4 + 0.1 * np.sin(2 * np.pi * t / length))
    # Pas lourds, dans la partie bouclée seulement (le raccord reste lisse).
    rng = np.random.default_rng(213)
    for k in range(int(length * 5)):
        start = xfade + k / 5.0 + rng.uniform(-0.06, 0.06)
        place(out, min(start, total - 0.2), ga.sfx_thump(0.18, rng.uniform(48, 80), 214 + k, 0.8),
              rng.uniform(0.1, 0.35))
    return ga.make_loop_safe(out, xfade)


def tremor():
    out = np.zeros(int(1.5 * SR))
    place(out, 0.0, boom(1.5, 36, 221), 1.0)
    rng = np.random.default_rng(222)
    for k in range(14):
        debris = ga.highpass(ga.noise(0.05, seed=223 + k), 1200) * np.exp(-ga.t_axis(0.05) * 90)
        place(out, 0.1 + rng.random() * 0.8, debris, rng.uniform(0.03, 0.1))
    return out


def over():
    out = np.zeros(int(2.4 * SR))
    place(out, 0.0, boom(1.6, 58, 231), 0.6)
    t = ga.t_axis(2.2)
    phase = 2 * np.pi * np.cumsum(98 - 24 * t) / SR
    place(out, 0.1, (np.sin(phase) + 0.4 * np.sin(2 * phase)) * np.sin(np.pi * t / 2.2), 0.6)
    return out


def save(name, data, peak, edges=True):
    data = ga.normalize(np.asarray(data, dtype=np.float64), peak)
    if edges:
        data = ga.fade_edges(data, 0.003, 0.08, SR)
    with tempfile.TemporaryDirectory() as tmp:
        wav = os.path.join(tmp, name + '.wav')
        ga.write_wav(wav, data, SR)
        ga.ogg_encode(wav, os.path.join(OUT, name + '.ogg'), 4, SR)
    print('  sounds/waves/%s.ogg (%.2fs)' % (name, len(data) / SR))


def main():
    save('ds_horde_wave', wave_arrival(), 0.85)
    save('ds_horde_rumble', rumble(), 0.7, edges=False)
    save('ds_horde_tremor', tremor(), 0.8)
    save('ds_horde_over', over(), 0.65)


if __name__ == '__main__':
    main()
