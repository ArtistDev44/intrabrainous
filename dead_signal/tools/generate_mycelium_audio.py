#!/usr/bin/env python3
"""DEAD SIGNAL : le mycélium qui écoute (scripts/mycelium.lua).

Synthèse originale, mono : un pas humide sur les filaments (ds_myc_squelch_1..3) et le
frémissement qui part quand le tapis alerte (ds_myc_alert), dans files/sounds/zombies/.
Mêmes outils que generate_audio.py ; aucune ressource tierce.

Usage : python3 generate_mycelium_audio.py
"""
import numpy as np

import generate_audio as ga

SR = ga.SR


def unit(x):
    return x / (np.max(np.abs(x)) or 1.0)


def bubbles(dur, count, low, high, seed):
    """Petites bulles qui crèvent : des sinus brefs dont la hauteur monte."""
    rng = np.random.default_rng(seed)
    out = np.zeros(int(dur * SR))
    for _ in range(count):
        t = ga.t_axis(rng.uniform(0.012, 0.035))
        f = rng.uniform(low, high)
        pop = np.sin(2 * np.pi * f * t * (1 + 9 * t)) * np.sin(np.pi * t / t[-1]) ** 2
        at = int(rng.uniform(0, max(1, len(out) - len(t))))
        out[at:at + len(t)] += pop * rng.uniform(0.3, 1.0)
    return unit(out)


def squelch(variant):
    dur = 0.24
    t = ga.t_axis(dur)
    mud = unit(ga.highpass(ga.lowpass(ga.noise(dur, seed=700 + variant), 1700), 220))
    suck = mud * (np.exp(-t * 30) + 0.55 * np.exp(-((t - 0.13) / 0.03) ** 2))
    return suck + 0.7 * bubbles(dur, 9, 260, 900, 710 + variant) * np.exp(-t * 9)


def alert():
    """Un frisson mouillé qui s'éloigne : crépitement de plus en plus serré et aigu."""
    dur = 0.9
    t = ga.t_axis(dur)
    rng = np.random.default_rng(731)
    trem = 0.5 + 0.5 * np.sin(2 * np.pi * np.cumsum(14 + 22 * t / dur) / SR)
    hiss = unit(ga.highpass(ga.lowpass(ga.noise(dur, seed=732), 3600), 700))
    crackle = unit(ga.highpass(rng.uniform(-1, 1, len(t)) * (rng.uniform(0, 1, len(t)) > 0.985), 900))
    low = np.sin(2 * np.pi * np.cumsum(70 + 50 * t / dur) / SR) * np.exp(-t * 4)
    env = np.minimum(1, t / 0.04) * (1 - t / dur) ** 0.8
    return (hiss * trem ** 2 * 0.7 + crackle * 0.8 + bubbles(dur, 40, 400, 1500, 733) * 0.5) * env + low * 0.6


def main():
    for variant in range(3):
        ga.save_sfx('ds_myc_squelch_%d' % (variant + 1), squelch(variant), 'zombies', peak=0.7)
    ga.save_sfx('ds_myc_alert', alert(), 'zombies', peak=0.8)


if __name__ == '__main__':
    main()
