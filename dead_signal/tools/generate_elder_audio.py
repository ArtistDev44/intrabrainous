#!/usr/bin/env python3
"""DEAD SIGNAL : la voix des vieux infectés (scripts/elders.lua).

Synthèse originale, mono, dans files/sounds/zombies/ :
  ds_elder_voice   gargouillis lent : bulles dans une gorge pleine, coups creux espacés
  ds_elder_listen  il écoute : longue aspiration mouillée, deux coups de bois creux
  ds_elder_lunge   il a entendu : claquements rapprochés qui montent sur un râle
Mêmes outils que generate_audio.py ; aucune ressource tierce ni imitation.

Usage : python3 generate_elder_audio.py
"""
import numpy as np

import generate_audio as ga

SR = ga.SR


def unit(x):
    return x / (np.max(np.abs(x)) or 1.0)


def place(out, start, x, gain):
    i = int(start * SR)
    n = max(0, min(len(x), len(out) - i))
    out[i:i + n] += unit(x)[:n] * gain


def knock(f0, seed):
    """Coup creux et mat, comme une coque sèche : deux partiels qui s'éteignent vite."""
    dur = 0.11
    t = ga.t_axis(dur)
    body = np.sin(2 * np.pi * f0 * t) + 0.5 * np.sin(2 * np.pi * f0 * 2.37 * t) * np.exp(-t * 40)
    tick = ga.lowpass(ga.noise(dur, seed=seed), 1800) * np.exp(-t * 220)
    return (body + unit(tick) * 0.8) * np.exp(-t * 42) * np.minimum(1, t * 900)


def bubble(f0, dur=0.09):
    """Une bulle qui crève : un sinus qui monte."""
    t = ga.t_axis(dur)
    f = f0 * (1 + 1.6 * t / dur)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.sin(np.pi * t / dur) ** 2


def gurgle(dur, seed, rate):
    rng = np.random.default_rng(seed)
    out = np.zeros(int(dur * SR))
    at = 0.04
    while at < dur - 0.12:
        place(out, at, bubble(rng.uniform(90, 260), rng.uniform(0.05, 0.11)), rng.uniform(0.3, 1.0))
        at += rng.exponential(1.0 / rate)
    t = ga.t_axis(dur)[:len(out)]
    throat = ga.lowpass(ga.noise(dur, seed=seed + 1), 420)[:len(out)]
    throat = unit(throat) * (0.55 + 0.45 * np.sin(2 * np.pi * 7.3 * t + np.sin(2 * np.pi * 1.7 * t)))
    return unit(out) + throat * 0.35


def swell(n, attack, release):
    t = np.arange(n) / SR
    dur = n / SR
    return np.minimum(1, t / attack) * np.minimum(1, np.maximum(0, dur - t) / release)


def voice():
    out = gurgle(1.7, 61, 14)
    out *= swell(len(out), 0.25, 0.5) * 0.7
    place(out, 0.52, knock(310, 62), 0.75)
    place(out, 1.31, knock(255, 63), 0.55)
    return out


def listen():
    dur = 1.3
    n = int(dur * SR)
    t = np.arange(n) / SR
    air = ga.highpass(ga.lowpass(ga.noise(dur, seed=71), 1500), 350)[:n]
    air = unit(air) * np.sin(np.pi * np.minimum(1, t / 0.85)) ** 2
    out = air * 0.45 + gurgle(dur, 72, 6)[:n] * swell(n, 0.4, 0.3) * 0.25
    place(out, 0.88, knock(420, 73), 0.8)
    place(out, 1.09, knock(345, 74), 0.6)
    return out


def lunge():
    dur = 1.1
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = 75 + 90 * (t / dur) ** 1.5
    phase = 2 * np.pi * np.cumsum(f) / SR
    rattle = sum(np.sin(k * phase) / k for k in range(1, 9))
    rattle = ga.lowpass(rattle, 1100)[:n]
    rasp = ga.lowpass(ga.noise(dur, seed=81), 900)[:n]
    out = (unit(rattle) + unit(rasp) * 0.5) * swell(n, 0.35, 0.2) * 0.75
    at, gap = 0.02, 0.17
    for i in range(6):
        place(out, at, knock(260 + 45 * i, 82 + i), 0.9)
        at += gap
        gap *= 0.82
    return out


def main():
    for name, make in (('ds_elder_voice', voice), ('ds_elder_listen', listen), ('ds_elder_lunge', lunge)):
        ga.save_sfx(name, ga.fade_edges(make()), 'zombies', peak=0.8)


if __name__ == '__main__':
    main()
