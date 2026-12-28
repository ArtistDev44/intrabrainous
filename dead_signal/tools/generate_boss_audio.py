#!/usr/bin/env python3
"""DEAD SIGNAL : les voix des sept boss (scripts/boss_data.lua), synthèse originale.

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


def boucher():
    squeal = voice(0.7, 420, 900, 5, 0.3, 40, 11, 101)
    grunt = lambda seed: voice(0.35, 130, 80, 9, 0.7, seed=seed)
    scrape = lambda dur, seed: hiss(dur, 1800, 5200, seed) * (0.6 + 0.4 * np.sign(
        np.sin(2 * np.pi * 27 * ga.t_axis(dur))))
    return {
        'spawn': mix((0, grunt(102), 1.0), (0.4, grunt(103), 0.9), (0.8, squeal, 0.8),
                     (0.2, scrape(1.4, 104), 0.35)),
        'idle': mix((0, grunt(105), 1.0), (0.45, grunt(106), 0.7), (0.6, scrape(0.7, 107), 0.3)),
        'attack': mix((0, scrape(1.1, 108), 0.6), (0.2, voice(0.9, 200, 620, 7, 0.5, seed=109), 0.9),
                      (1.0, thud(48, 110), 0.8)),
        'hurt': mix((0, voice(0.4, 700, 480, 4, 0.2, 60, 18, 111), 1.0)),
        'death': mix((0, voice(1.3, 850, 260, 6, 0.4, 70, 9, 112), 1.0), (1.1, grunt(113), 0.8),
                     (1.6, thud(36, 114, 0.9), 1.0), (1.7, metal(0.8, 620, 115), 0.35)),
    }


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


def sonneur():
    bell = lambda dur, f, seed, decay=2.2: metal(dur, f, seed, decay)
    chain = lambda dur, n, seed: blips(dur, n, 1400, 3600, seed, -2.0, 70.0)
    moan = lambda dur, f, seed: voice(dur, f, f * 0.75, 8, 0.2, 3, 4, seed)
    return {
        'spawn': mix((0, bell(2.6, 196, 301), 1.0), (1.0, bell(2.0, 185, 302), 0.8),
                     (0.3, chain(2.0, 30, 303), 0.4), (0.8, moan(1.8, 98, 304), 0.5)),
        'idle': mix((0, chain(1.4, 16, 305), 0.8), (0.3, moan(1.2, 92, 306), 0.6),
                    (0.2, bell(1.2, 392, 307, 4.0), 0.25)),
        'attack': mix((0, bell(2.4, 147, 308, 1.6), 1.0), (0, thud(34, 309, 1.0), 0.9),
                      (0.02, bell(1.6, 311, 310, 3.0), 0.5)),
        'hurt': mix((0, bell(0.6, 440, 311, 8.0), 0.6), (0, moan(0.45, 170, 312), 0.9)),
        'death': mix((0, moan(2.6, 140, 313), 0.7), (0.4, bell(1.6, 175, 314), 0.8),
                     (1.4, chain(1.2, 34, 315), 0.6), (2.0, bell(2.2, 98, 316, 1.5), 1.0),
                     (2.0, thud(30, 317, 0.9), 0.8)),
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


def goule():
    def laugh(n, f, seed, gap=0.17):
        return mix(*[(i * gap, voice(0.13, f * (1 - 0.07 * i), f * (0.8 - 0.07 * i), 7, 0.35,
                                     seed=seed + i), 1.0 - 0.08 * i) for i in range(n)])
    suck = lambda dur, seed: hiss(dur, 300, 2200, seed, 3.0)[::-1] * np.linspace(0.2, 1.0, int(dur * SR))
    wail = lambda dur, a, b, seed: voice(dur, a, b, 5, 0.1, 18, 5, seed)
    return {
        'spawn': mix((0, wail(1.6, 180, 430, 601), 0.8), (1.5, laugh(6, 330, 602), 1.0)),
        'idle': mix((0, laugh(4, 250, 610), 0.8), (0.8, suck(0.7, 620), 0.5)),
        'attack': mix((0, suck(0.6, 621), 0.8), (0.5, wail(0.7, 260, 560, 622), 1.0)),
        'hurt': mix((0, wail(0.4, 620, 350, 623), 1.0), (0.05, blips(0.3, 5, 200, 500, 624), 0.5)),
        'death': mix((0, wail(2.4, 520, 110, 625), 1.0), (0.4, laugh(5, 220, 630, 0.3), 0.5),
                     (1.9, suck(0.9, 640), 0.7)),
    }


def brumeux():
    def cough(n, seed):
        parts = []
        for i in range(n):
            burst = ga.lowpass(ga.noise(0.16, seed=seed + i), 1500) * np.exp(-ga.t_axis(0.16) * 22)
            parts += [(i * 0.24, burst, 1.0), (i * 0.24, voice(0.16, 150, 90, 8, 0.6,
                                                                seed=seed + i), 0.6)]
        return mix(*parts)
    spores = lambda dur, seed: hiss(dur, 1200, 6000, seed, 1.5)
    puff = lambda seed: ga.sfx_thump(0.7, 46, seed, 1.4)
    return {
        'spawn': mix((0, puff(701), 1.0), (0.1, spores(2.0, 702), 0.6), (1.0, cough(4, 703), 0.9)),
        'idle': mix((0, spores(1.5, 710), 0.45), (0.5, cough(2, 711), 0.8)),
        'attack': mix((0, spores(1.0, 720), 0.8), (0.1, puff(721), 0.9), (0.3, cough(3, 722), 0.8)),
        'hurt': mix((0, cough(2, 730), 1.0), (0, spores(0.4, 732), 0.4)),
        'death': mix((0, cough(5, 740), 1.0), (1.0, spores(2.2, 750), 0.7), (1.5, puff(751), 0.9),
                     (1.6, voice(1.2, 110, 45, 7, 0.5, seed=752), 0.7)),
    }


BOSSES = {f.__name__: f for f in (boucher, couveuse, sonneur, blinde, ecorche, goule, brumeux)}


def main():
    for name in sys.argv[1:] or BOSSES:
        for kind, data in BOSSES[name]().items():
            ga.save_sfx(f'ds_boss_{name}_{kind}', data, 'zombies', peak=0.75)


if __name__ == '__main__':
    main()
