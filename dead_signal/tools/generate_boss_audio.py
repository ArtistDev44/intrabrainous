#!/usr/bin/env python3
"""DEAD SIGNAL : les voix des trois boss (scripts/boss_data.lua), synthèse originale.

Cinq sons par boss dans files/sounds/zombies/ds_boss_<id>_<genre>.ogg :
spawn (arrivée), idle (présence), attack (annonce du coup), hurt, death.
Mêmes outils que generate_audio.py ; aucune ressource tierce, résultat déterministe.

Usage : python3 generate_boss_audio.py [id...]
"""
import sys

import numpy as np

import generate_audio as ga

SR = ga.SR


def mix(*parts):
    """(début en s, signal, gain) superposés."""
    n = max(int(start * SR) + len(x) for start, x, _ in parts)
    out = np.zeros(n)
    for start, x, gain in parts:
        i = int(start * SR)
        peak = np.max(np.abs(x)) or 1.0
        out[i:i + len(x)] += x / peak * gain
    return out


def voice(dur, f0, f1, harmonics=6, rough=0.0, vib=0.0, rate=6.0, seed=1):
    """Gorge : harmoniques d'une hauteur qui glisse de f0 à f1, râpée par un trémolo."""
    t = ga.t_axis(dur)
    f = f0 + (f1 - f0) * t / dur + vib * np.sin(2 * np.pi * rate * t)
    phase = 2 * np.pi * np.cumsum(f) / SR
    out = sum(np.sin(k * phase) / k for k in range(1, harmonics + 1))
    if rough:
        out *= 1.0 - rough * (0.5 + 0.5 * np.sign(np.sin(2 * np.pi * 31.0 * t)))
        out += ga.lowpass(ga.noise(dur, seed=seed), 900) * rough * 2.0
    return out * ga.env_adsr(len(t), 0.05, 0.12, 0.8, min(0.4, dur * 0.4))


def hiss(dur, low, high, seed, shape=1.0):
    """Souffle entre deux fréquences, gonflé puis retombé."""
    t = ga.t_axis(dur)
    x = ga.highpass(ga.lowpass(ga.noise(dur, seed=seed), high), low)
    return x * np.sin(np.pi * t / dur) ** shape


def metal(dur, f0, seed, decay=9.0):
    """Plaque ou cloche : partiels qui ne s'accordent pas."""
    t = ga.t_axis(dur)
    out = np.zeros(len(t))
    for k, (mult, gain) in enumerate(((1.0, 1.0), (1.47, 0.7), (2.09, 0.6), (2.56, 0.45),
                                       (3.41, 0.3), (4.33, 0.2))):
        out += gain * np.sin(2 * np.pi * f0 * mult * t) * np.exp(-t * decay * (1 + 0.3 * k))
    click = ga.highpass(ga.noise(0.02, seed=seed), 2500)
    out[:len(click)] += click * 0.6
    return out


def blips(dur, count, low, high, seed, rise=-4.0, sharp=45.0):
    """Gouttes, bulles ou claquements d'os : brèves sinusoïdes semées."""
    rng = np.random.default_rng(seed)
    out = np.zeros(int(dur * SR))
    for _ in range(count):
        start = int(rng.random() * (dur - 0.09) * SR)
        td = np.arange(int(0.08 * SR)) / SR
        f = low + (high - low) * rng.random()
        drop = np.sin(2 * np.pi * f * td * (1 + rise * td)) * np.exp(-td * sharp)
        out[start:start + len(td)] += drop * (0.4 + 0.6 * rng.random())
    return out


def thud(f0, seed, dur=0.6):
    return ga.sfx_thump(dur, f0, seed, 1.0)


def couveuse():
    sigh = lambda dur, f, seed: voice(dur, f, f * 0.6, 3, 0.25, 12, 5, seed)
    wet = lambda dur, n, seed: blips(dur, n, 180, 620, seed, 6.0, 40.0)
    return {
        'spawn': mix((0, wet(2.4, 46, 201), 0.9), (0.2, sigh(1.8, 310, 202), 0.6),
                     (0.6, hiss(1.4, 120, 700, 203), 0.7)),
        'idle': mix((0, wet(1.6, 20, 204), 0.9), (0.5, sigh(0.9, 260, 205), 0.4)),
        'attack': mix((0, wet(1.9, 60, 206), 0.7), (0, sigh(1.9, 180, 207), 0.4),
                      (1.8, ga.sfx_burst(0.8, 208), 1.0)),
        'hurt': mix((0, sigh(0.45, 540, 209), 0.9), (0, wet(0.45, 8, 210), 0.7)),
        'death': mix((0, sigh(2.2, 420, 211), 0.8), (0.3, wet(2.4, 70, 212), 0.8),
                     (1.9, ga.sfx_burst(0.9, 213), 1.0)),
    }


def blinde():
    breath = lambda dur, seed: hiss(dur, 250, 1100, seed, 0.6)
    clang = lambda f, seed: metal(0.7, f, seed, 11.0)
    growl = lambda dur, f, seed: ga.lowpass(voice(dur, f, f * 0.8, 10, 0.6, seed=seed), 420)
    return {
        'spawn': mix((0, thud(40, 401), 0.9), (0.5, thud(40, 402), 0.9), (0.5, clang(230, 403), 0.6),
                     (1.0, breath(0.8, 404), 0.7), (1.7, growl(0.9, 85, 405), 0.9),
                     (1.0, clang(310, 406), 0.5)),
        'idle': mix((0, breath(0.7, 407), 0.8), (0.8, breath(0.9, 408), 0.55),
                    (0.75, clang(520, 409), 0.2)),
        'attack': mix((0, growl(0.8, 110, 410), 0.9), (0.55, clang(180, 411), 1.0),
                      (0.55, thud(44, 412), 0.9)),
        'hurt': mix((0, clang(760, 413), 1.0), (0.02, growl(0.35, 130, 414), 0.6)),
        'death': mix((0, growl(1.4, 95, 415), 0.9), (0.9, clang(260, 416), 0.8),
                     (1.3, clang(190, 417), 0.9), (1.5, thud(32, 418, 1.0), 1.0),
                     (1.7, breath(1.0, 419), 0.5)),
    }


def ecorche():
    shriek = lambda dur, a, b, seed: voice(dur, a, b, 4, 0.25, a * 0.06, 14, seed)
    bones = lambda dur, n, seed: blips(dur, n, 900, 2400, seed, -6.0, 120.0)
    whistle = lambda dur, seed: ga.sfx_screech(dur, 900.0, seed)
    return {
        'spawn': mix((0, shriek(0.5, 700, 1500, 501), 0.9), (0.55, shriek(0.9, 1600, 650, 502), 1.0),
                     (0.3, bones(1.3, 24, 503), 0.7)),
        'idle': mix((0, bones(1.1, 18, 504), 0.8), (0.4, shriek(0.5, 520, 640, 505), 0.35)),
        'attack': mix((0, bones(0.9, 26, 506), 0.6), (0.1, shriek(0.8, 500, 1900, 507), 0.8),
                      (0.85, whistle(0.45, 508), 0.9)),
        'hurt': mix((0, shriek(0.3, 1900, 1100, 509), 1.0), (0, bones(0.3, 6, 510), 0.5)),
        'death': mix((0, shriek(1.7, 1700, 300, 511), 1.0), (0.9, bones(1.4, 40, 512), 0.8),
                     (1.8, thud(60, 513), 0.7)),
    }


BOSSES = {f.__name__: f for f in (couveuse, blinde, ecorche)}


def main():
    for name in sys.argv[1:] or BOSSES:
        for kind, data in BOSSES[name]().items():
            ga.save_sfx(f'ds_boss_{name}_{kind}', data, 'zombies', peak=0.75)


if __name__ == '__main__':
    main()
