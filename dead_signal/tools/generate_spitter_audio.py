#!/usr/bin/env python3
"""DEAD SIGNAL : les sons des lancers du Lanceur (scripts/spitter.lua).

Synthèse originale, mono, dans files/sounds/zombies/ds_fung_*.ogg ; aucune ressource tierce.
  ds_fung_rip     il s'arrache le bras : craquement d'os, chairs mouillées qui cèdent
  ds_fung_pluck   il arrache ses polypores : bois mou qui casse, fibres
  ds_fung_whoosh  le vol : un sifflement qui tournoie
  ds_fung_thud    le bras retombe : choc mou et éclaboussement
  ds_fung_burst   la grappe éclate : bouffée sourde et nuage de spores
  ds_fung_sizzle  le tapis qui grésille
  ds_fung_grow    les champignons refont le bras : petits craquements humides

Usage : python3 generate_spitter_audio.py [--planche image.png]
Prérequis : numpy, ffmpeg (et Pillow pour --planche).
"""
import os
import sys
import tempfile

import numpy as np

import generate_audio as ga
import generate_gasmask_audio as gm

SR = ga.SR
OUT = os.path.join(ga.FILES, 'sounds', 'zombies')


def noise(rng, dur, low, high):
    n = int(dur * SR)
    return gm.unit(gm.shape(rng.standard_normal(n), lambda f: gm.band(f, low, high, 2)))


def decaying(x, rate, attack=0.002):
    t = gm.t_of(len(x))
    return x * np.exp(-t * rate) * np.clip(t / attack, 0, 1)


def squelch(rng, dur, centre):
    """La chair mouillée : un bruit étroit dont la résonance glisse, haché de bulles."""
    n = int(dur * SR)
    out = np.zeros(n)
    for k in range(9):
        c = centre * rng.uniform(0.6, 1.7)
        part = decaying(noise(rng, 0.06, c * 0.7, c * 1.3), rng.uniform(45, 90), 0.006)
        gm.add(out, dur * 0.8 * (k + rng.uniform(0, 0.8)) / 9, part, rng.uniform(0.4, 1))
    return gm.unit(out)


def rip():
    rng = np.random.default_rng(1100)
    out = np.zeros(int(0.55 * SR))
    gm.add(out, 0.01, squelch(rng, 0.3, 700), 0.8)
    for at in (0.14, 0.19):  # l'os cède
        gm.add(out, at, decaying(noise(rng, 0.05, 1200, 6500), 150), 0.9)
    gm.add(out, 0.19, gm.thud(130, 26), 0.6)
    strands = noise(rng, 0.28, 500, 3200) * gm.rattle(int(0.28 * SR), rng, 55, 0.9)
    gm.add(out, 0.2, gm.unit(strands) * gm.envelope(len(strands), 0.05, 0.8), 0.7)
    return out


def pluck():
    rng = np.random.default_rng(1200)
    out = np.zeros(int(0.45 * SR))
    for k in range(7):  # fibres sèches qui lâchent l'une après l'autre
        gm.add(out, 0.01 + 0.025 * k + rng.uniform(0, 0.012),
               decaying(noise(rng, 0.03, 900, 5000), 230), 0.3 + 0.08 * k)
    gm.add(out, 0.2, gm.thud(210, 40), 0.8)
    gm.add(out, 0.2, squelch(rng, 0.2, 1100), 0.45)
    return out


def whoosh():
    rng = np.random.default_rng(1300)
    n = int(0.7 * SR)
    t = gm.t_of(n)
    air = noise(rng, 0.7, 300, 1900)
    whirl = 0.3 + 0.7 * (0.5 + 0.5 * np.sin(2 * np.pi * 8.5 * t)) ** 2  # le membre tournoie
    tone = gm.unit(gm.whistle(n, rng, 720, 470)) * 0.18
    return (air + tone) * whirl * gm.envelope(n, 0.2, 0.6)


def thud():
    rng = np.random.default_rng(1400)
    out = np.zeros(int(0.5 * SR))
    gm.add(out, 0.004, gm.thud(90, 22), 1.0)
    gm.add(out, 0.004, decaying(noise(rng, 0.12, 200, 2200), 45), 0.6)
    gm.add(out, 0.02, squelch(rng, 0.3, 850), 0.5)
    return out


def burst():
    rng = np.random.default_rng(1500)
    out = np.zeros(int(0.9 * SR))
    gm.add(out, 0.004, gm.thud(110, 26), 0.8)
    puff = noise(rng, 0.7, 250, 2600)
    gm.add(out, 0.004, decaying(puff, 7, 0.012), 0.85)
    for _ in range(40):  # la poussière qui retombe
        p = rng.uniform(0, 1) ** 1.5
        gm.add(out, 0.04 + 0.7 * p, decaying(noise(rng, 0.012, 2500, 8000), 500),
               0.3 * (1 - 0.8 * p))
    return out


def sizzle():
    rng = np.random.default_rng(1600)
    n = int(2.4 * SR)
    out = noise(rng, 2.4, 1800, 6500) * (0.12 + 0.08 * gm.slow(n, rng, 9))
    for _ in range(150):
        f = rng.uniform(900, 5200)
        gm.add(out, rng.uniform(0, 2.3), decaying(noise(rng, 0.014, f * 0.8, f * 1.2), 420, 0.0008),
               rng.uniform(0.15, 0.7))
    return out * gm.envelope(n, 0.05, 0.5)


def grow():
    rng = np.random.default_rng(1700)
    out = np.zeros(int(1.3 * SR))
    for k in range(16):
        p = k / 16
        gm.add(out, 0.02 + 1.1 * p + rng.uniform(0, 0.04),
               decaying(noise(rng, 0.03, 500 + 1500 * p, 2400 + 2500 * p), 170), 0.4 + 0.5 * p)
    gm.add(out, 0.1, squelch(rng, 1.0, 600), 0.3)
    return out


# (nom, fabrique, crête) : les zombies restent discrets
SOUNDS = (('rip', rip, 0.7), ('pluck', pluck, 0.65), ('whoosh', whoosh, 0.55), ('thud', thud, 0.7),
          ('burst', burst, 0.65), ('sizzle', sizzle, 0.45), ('grow', grow, 0.45))


def main():
    for name, make, level in SOUNDS:
        data = ga.fade_edges(ga.normalize(np.asarray(make(), dtype=np.float64), level), 0.003, 0.04, SR)
        with tempfile.TemporaryDirectory() as tmp:
            wav = os.path.join(tmp, name + '.wav')
            ga.write_wav(wav, data, SR)
            ga.ogg_encode(wav, os.path.join(OUT, 'ds_fung_%s.ogg' % name), 4, SR)
    print('  %d sons dans sounds/zombies/ds_fung_*.ogg' % len(SOUNDS))
    if '--planche' in sys.argv:
        gm.OUT = OUT
        gm.sheet(['ds_fung_' + s[0] for s in SOUNDS], sys.argv[sys.argv.index('--planche') + 1])


if __name__ == '__main__':
    main()
