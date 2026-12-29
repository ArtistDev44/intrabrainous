#!/usr/bin/env python3
"""DEAD SIGNAL : l'éclosion du zombie explosif (scripts/exploder.lua, scripts/spore_burst.lua).

Synthèse originale, mono, dans files/sounds/zombies/ ; aucune ressource tierce.
  ds_exploder_fuse  : le sac se tend (3,6 s, la durée de config.exploder.fuseTime) : membrane
                      qui grince, bulles, pression qui monte ; finit au plus fort
  ds_exploder_shot  : le même, resserré en 2 s (config.exploder.shotFuse) : touché par une balle
  ds_exploder_burst : déchirure mouillée, choc sourd, lambeaux qui retombent, souffle de spores

Usage : python3 generate_exploder_audio.py
Prérequis : numpy, ffmpeg.
"""
import numpy as np

import generate_audio as ga

SR = ga.SR
FUSE, SHOT, BURST = 3.6, 2.0, 1.8


def band(x, low, high, order=3):
    """Passe-bande par la transformée de Fourier, sans repli de la fin sur le début."""
    n = 2 * len(x)
    f = np.maximum(np.fft.rfftfreq(n, 1 / SR), 1.0)
    g = 1 / np.sqrt((1 + (low / f) ** (2 * order)) * (1 + (f / high) ** (2 * order)))
    out = np.fft.irfft(np.fft.rfft(x, n) * g, n)[:len(x)]
    return out / (np.max(np.abs(out)) or 1.0)


def add(out, at, x):
    i = int(at * SR)
    n = min(len(x), len(out) - i)
    if n > 0:
        out[i:i + n] += x[:n]


def t_of(dur):
    return np.arange(int(dur * SR)) / SR


def bubble(rng, f0, dur, gain):
    """Bulle qui crève dans la chair : note brève qui monte."""
    t = t_of(dur)
    phase = 2 * np.pi * f0 * (t + 9.0 * t * t)
    return gain * np.sin(phase) * np.sin(np.pi * np.clip(t / dur, 0, 1)) ** 2 * np.exp(-t * 30)


def creak(rng, dur, f0, gain):
    """Membrane tendue qui grince : chocs répétés qui font sonner une résonance."""
    t = t_of(dur)
    rate = np.linspace(38, 92, len(t)) * (1 + 0.2 * np.interp(t, np.linspace(0, dur, 9), rng.uniform(-1, 1, 9)))
    ticks = np.diff(np.floor(np.cumsum(rate) / SR), prepend=0.0)
    ring_t = t_of(0.03)
    ring = (np.sin(2 * np.pi * f0 * ring_t) + 0.5 * np.sin(2 * np.pi * f0 * 2.31 * ring_t)) * np.exp(-ring_t * 190)
    out = np.convolve(ticks, ring)[:len(t)]
    return gain * out * np.sin(np.pi * np.clip(t / dur, 0, 1)) ** 0.7


def fuse(dur=FUSE, seed=61):
    rng = np.random.default_rng(seed)
    t = t_of(dur)
    p, k = t / dur, dur / FUSE                           # k : les grincements se resserrent
    out = np.zeros(len(t))
    # grincements de plus en plus aigus et rapprochés, le dernier jusqu'au bout ; le premier
    # s'entend bien : c'est lui qui prévient
    for at, length, f0, gain in ((0.00, 0.70, 300, 1.00), (0.62, 0.62, 345, 0.92), (1.18, 0.56, 400, 0.86),
                              (1.68, 0.50, 470, 0.84), (2.12, 0.44, 550, 0.86), (2.50, 0.40, 640, 0.90),
                              (2.84, 0.36, 730, 0.95), (3.14, 0.46, 830, 1.0)):
        add(out, at * k, creak(rng, length * k, f0, gain))
    for _ in range(round(100 * k)):                                 # bulles de plus en plus serrées
        at = dur * rng.random() ** 0.55 * 0.97
        add(out, at, bubble(rng, rng.uniform(130, 420), rng.uniform(0.03, 0.07), 0.2 + 0.55 * at / dur))
    f = 52 + 70 * p ** 2
    pressure = np.sin(2 * np.pi * np.cumsum(f) / SR) * (0.6 + 0.4 * np.sin(2 * np.pi * np.cumsum(3 + 11 * p) / SR))
    seep = band(rng.standard_normal(len(t)), 1800, 6500) * p ** 3
    out += 0.55 * pressure * p ** 1.3 + 0.5 * seep
    # pas de fondu à la fin : l'éclatement prend le relais
    return out * np.minimum(1.0, t / 0.03) * (0.5 + 0.5 * p)


def burst(seed=67):
    rng = np.random.default_rng(seed)
    t = t_of(BURST)
    out = np.zeros(len(t))
    tear = band(rng.standard_normal(len(t)), 250, 2600) * np.exp(-t * 22)
    wet = band(rng.standard_normal(len(t)), 90, 700) * np.exp(-t * 11)
    boom = np.sin(2 * np.pi * np.cumsum(38 + 62 * np.exp(-t * 18)) / SR) * np.exp(-t * 7.5)
    out += 0.9 * tear + 0.8 * wet + 1.1 * boom
    for _ in range(34):                                  # lambeaux et gouttes qui retombent
        at = 0.04 + 0.85 * rng.random() ** 1.5
        n = int(rng.uniform(0.02, 0.06) * SR)
        splat = band(rng.standard_normal(n), 180, rng.uniform(900, 2400)) * np.exp(-np.arange(n) / SR * 80)
        add(out, at, splat * rng.uniform(0.12, 0.42) * (1 - at / 1.2))
        if rng.random() < 0.5:
            add(out, at + 0.01, bubble(rng, rng.uniform(160, 500), 0.05, 0.22))
    # le souffle de spores : une expiration pâle qui s'éloigne et s'assombrit
    swell = np.clip((t - 0.03) / 0.16, 0, 1) * np.exp(-np.maximum(t - 0.19, 0) * 2.6)
    noise = rng.standard_normal(len(t))
    bright, dark = band(noise, 1400, 7000), band(noise, 500, 2200)
    turn = np.clip(t / BURST * 1.6, 0, 1)
    grain = 0.75 + 0.25 * np.interp(t, np.linspace(0, BURST, 60), rng.uniform(-1, 1, 60))
    out += 0.62 * (bright * (1 - turn) + dark * turn) * swell * grain
    out = np.tanh(1.3 * out)
    return out * np.minimum(1.0, t / 0.004) * np.clip((BURST - t) / 0.25, 0, 1)


def main():
    ga.save_sfx('ds_exploder_fuse', fuse(), 'zombies', peak=0.85)
    ga.save_sfx('ds_exploder_shot', fuse(SHOT), 'zombies', peak=0.85)
    ga.save_sfx('ds_exploder_burst', burst(), 'zombies', peak=0.75)


if __name__ == '__main__':
    main()
