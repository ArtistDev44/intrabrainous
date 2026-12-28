#!/usr/bin/env python3
"""DEAD SIGNAL : les sons de la morsure et des lunettes (scripts/visor_signs.lua).

Synthèse originale, mono, dans files/sounds/player/ds_mask_{heart,creak,scrape,nvg_*}_*.ogg ;
aucune ressource tierce.

Usage : python3 generate_visor_audio.py [--planche image.png]
Prérequis : numpy, ffmpeg (et Pillow pour --planche).
"""
import os
import sys
import tempfile

import numpy as np

import generate_audio as ga
import generate_gasmask_audio as gm

SR = ga.SR
OUT = os.path.join(ga.FILES, 'sounds', 'player')


def noise(rng, n, low, high):
    return gm.unit(gm.shape(rng.standard_normal(n), lambda f: gm.band(f, low, high, 2)))


def heart(v):
    """Deux coups sourds dans le crâne."""
    out = np.zeros(int(0.42 * SR))
    gm.add(out, 0.01, gm.thud(62 + 4 * v, 30), 1.0)
    gm.add(out, 0.17 + 0.01 * v, gm.thud(52 + 3 * v, 34), 0.7)
    return out


def creak(v):
    """La visière qui plie : un grincement de plastique, par à-coups de plus en plus serrés."""
    rng = np.random.default_rng(1400 + v)
    n = int((0.45 + 0.1 * v) * SR)
    f = np.linspace(42 + 9 * v, 120 + 15 * v, n) * (1 + 0.25 * gm.slow(n, rng, 11))
    phase = np.cumsum(f) / SR
    stick = np.exp(-(phase % 1.0) * 14)  # accroche puis lâche
    x = gm.shape(stick, lambda fr: gm.band(fr, 500, 5200) * gm.peak(fr, 1250 + 180 * v, 120, 6) * gm.peak(fr, 2900, 200, 3))
    return gm.unit(x) * gm.envelope(n, 0.2, 0.35)


def scrape(v):
    """Des ongles ou des dents sur le verre."""
    rng = np.random.default_rng(1500 + v)
    n = int((0.3 + 0.08 * v) * SR)
    x = noise(rng, n, 1800, 7800) * gm.rattle(n, rng, 70 + 20 * v, 0.8)
    x = gm.unit(x) * gm.envelope(n, 0.05, 0.7) * 0.8
    gm.add(x, 0.005, gm.thud(150, 45), 0.8)
    gm.add(x, 0.03, gm.unit(gm.whistle(int(0.18 * SR), rng, 2300 + 200 * v, 1800)) * gm.envelope(int(0.18 * SR), 0.2, 0.6), 0.25)
    return x


def tone(freq, dur, attack=0.01, release=0.3):
    t = gm.t_of(int(dur * SR))
    x = np.sin(2 * np.pi * freq * t) + 0.25 * np.sin(2 * np.pi * 2 * freq * t)
    return gm.unit(x) * gm.envelope(len(t), attack / dur, release)


def nvg_tick(v):
    """Un relais dans le boîtier."""
    rng = np.random.default_rng(1600 + v)
    out = np.zeros(int(0.09 * SR))
    gm.add(out, 0.003, gm.snap(rng, 1400, 7000, 420), 1.0)
    gm.add(out, 0.004, tone(1900 + 130 * v, 0.04, 0.001, 0.8), 0.5)
    return out


def nvg_drop(v):
    """Le tube qui décroche : la haute tension tombe en grésillant."""
    rng = np.random.default_rng(1700 + v)
    n = int((0.3 + 0.05 * v) * SR)
    f = np.linspace(2400, 240, n)
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * 0.6 + noise(rng, n, 900, 6000) * gm.rattle(n, rng, 85, 0.9) * 0.5
    return gm.unit(x) * gm.envelope(n, 0.02, 0.6)


def sweep(low, high, dur, v):
    n = int(dur * SR)
    f = low * (high / low) ** (np.linspace(0, 1, n) ** 0.5) * (1 + 0.004 * v)
    phase = 2 * np.pi * np.cumsum(f) / SR
    return gm.unit(np.sin(phase) + 0.3 * np.sin(2 * phase) + 0.12 * np.sin(3 * phase))


def nvg_on(v):
    x = sweep(500, 3100, 0.75, v)
    return x * gm.envelope(len(x), 0.08, 0.6)


def nvg_off(v):
    x = sweep(2200, 300, 0.45, v)
    return x * gm.envelope(len(x), 0.03, 0.7)


def whine(v):
    """La haute tension qui siffle, stable ; le jeu en change la hauteur et la relance."""
    rng = np.random.default_rng(1800 + v)
    n = int(1.9 * SR)
    x = gm.whistle(n, rng, 2650 + 20 * v, 2650 + 20 * v)
    return gm.unit(x) * gm.envelope(n, 0.18, 0.18)


def charge(v):
    """Le condensateur qui se remplit : une note sourde qui grimpe un peu à chaque relance."""
    x = sweep(880, 1080 + 10 * v, 1.9, v)
    t = gm.t_of(len(x))
    return x * (0.72 + 0.28 * np.sin(2 * np.pi * 6 * t)) * gm.envelope(len(x), 0.2, 0.2)


def beep(v):
    out = np.zeros(int(0.22 * SR))
    gm.add(out, 0.005, tone(1180 + 6 * v, 0.18), 1.0)
    return out


def full(v):
    out = np.zeros(int(0.34 * SR))
    gm.add(out, 0.005, tone(1560 + 8 * v, 0.1), 0.9)
    gm.add(out, 0.17, tone(2090 + 8 * v, 0.14), 1.0)
    return out


FAMILIES = (('heart', heart, 2, 0.8), ('creak', creak, 3, 0.6), ('scrape', scrape, 2, 0.62),
            ('nvg_tick', nvg_tick, 2, 0.6), ('nvg_drop', nvg_drop, 2, 0.55), ('nvg_on', nvg_on, 2, 0.45),
            ('nvg_off', nvg_off, 2, 0.4), ('nvg_whine', whine, 2, 0.4), ('nvg_charge', charge, 2, 0.45),
            ('nvg_beep', beep, 2, 0.45), ('nvg_full', full, 2, 0.45))


def sounds():
    return [('ds_mask_%s_%d' % (name, v), make(v), level)
            for name, make, count, level in FAMILIES for v in range(1, count + 1)]


def main():
    made = sounds()
    for name, data, level in made:
        data = ga.fade_edges(ga.normalize(np.asarray(data, dtype=np.float64), level), 0.003, 0.03, SR)
        with tempfile.TemporaryDirectory() as tmp:
            wav = os.path.join(tmp, name + '.wav')
            ga.write_wav(wav, data, SR)
            ga.ogg_encode(wav, os.path.join(OUT, name + '.ogg'), 4, SR)
    print('  %d sons dans sounds/player/' % len(made))
    if '--planche' in sys.argv:
        gm.sheet([m[0] for m in made], sys.argv[sys.argv.index('--planche') + 1])


if __name__ == '__main__':
    main()
