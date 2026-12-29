#!/usr/bin/env python3
"""DEAD SIGNAL : les sons du masque à gaz (scripts/gasmask_audio.lua).

Synthèse originale, mono, dans files/sounds/player/ds_mask_*.ogg ; aucune ressource tierce.
  ds_mask_in/out_<calme|court|siffle>_1..3 : une inspiration ou une expiration dans le masque
  ds_mask_gasp_1..3, ds_mask_cough_1..3     : sans masque, on étouffe
  ds_mask_crack_light_1..3, _heavy_1..2, _severe_1..2, ds_mask_shatter : le verre

Les respirations sont des coups séparés, pas une boucle : le jeu choisit la variante, le
rythme, la hauteur et le volume à chaque souffle.

Usage : python3 generate_gasmask_audio.py [--seulement crack,shatter] [--planche image.png]
--seulement : ne réécrit que les sons dont le nom contient un de ces mots.
Prérequis : numpy, ffmpeg (et Pillow pour --planche).
"""
import os
import subprocess
import sys
import tempfile

import numpy as np

import generate_audio as ga

SR = ga.SR
OUT = os.path.join(ga.FILES, 'sounds', 'player')


def unit(x):
    return x / (np.max(np.abs(x)) or 1.0)


def rms1(x):
    return x / (np.sqrt(np.mean(x * x)) or 1.0)


def shape(x, curve):
    """Filtre par la transformée de Fourier : curve(fréquences) rend le gain de chacune."""
    n = 2 * len(x)
    f = np.fft.rfftfreq(n, 1 / SR)
    return np.fft.irfft(np.fft.rfft(x, n) * curve(f), n)[:len(x)]


def band(f, low, high, order=3):
    g = np.maximum(f, 1.0)
    return 1 / np.sqrt((1 + (low / g) ** (2 * order)) * (1 + (g / high) ** (2 * order)))


def peak(f, centre, width, gain):
    return 1 + gain / (1 + ((f - centre) / width) ** 2)


def t_of(n):
    return np.arange(n) / SR


def slow(n, rng, hz):
    """Courbe lente et irrégulière entre -1 et 1."""
    points = max(3, int(n / SR * hz) + 2)
    return np.interp(np.linspace(0, points - 1, n), np.arange(points), rng.uniform(-1, 1, points))


def envelope(n, attack, release):
    """Montée et retombée en douceur ; attack et release en parts de la durée."""
    p = np.linspace(0, 1, n)
    up = np.sin(0.5 * np.pi * np.clip(p / attack, 0, 1)) ** 2
    down = np.sin(0.5 * np.pi * np.clip((1 - p) / release, 0, 1)) ** 2
    return up * down


def air(n, rng, low, high, formants):
    """Le souffle : un bruit passé dans la cartouche et la coque du masque."""
    def curve(f):
        g = band(f, low, high)
        for centre, width, gain in formants:
            g = g * peak(f, centre, width, gain)
        return g
    return rms1(shape(rng.standard_normal(n), curve))


def voice(n, rng, f0, f1, low, high):
    """La gorge : impulsions irrégulières, pour le râle et la voix étranglée."""
    f = np.linspace(f0, f1, n) * (1 + 0.09 * slow(n, rng, 22))
    phase = 2 * np.pi * np.cumsum(f) / SR
    x = sum(np.sin(k * phase + k) / k ** 0.8 for k in range(1, 24))
    return rms1(shape(x, lambda fr: band(fr, low, high, 2) * peak(fr, 620, 140, 2.5)))


def rattle(n, rng, hz, depth):
    """Hachage irrégulier : le souffle qui accroche."""
    f = hz * (1 + 0.35 * slow(n, rng, 9))
    pulse = (0.5 + 0.5 * np.sin(2 * np.pi * np.cumsum(f) / SR)) ** 3
    return 1 - depth + depth * 2.6 * pulse


def whistle(n, rng, f0, f1):
    """Sifflement : une note fine et instable, avec un peu de souffle autour."""
    f = np.linspace(f0, f1, n) * (1 + 0.025 * slow(n, rng, 7) + 0.006 * slow(n, rng, 40))
    phase = 2 * np.pi * np.cumsum(f) / SR
    tone = np.sin(phase) + 0.3 * np.sin(2.01 * phase)
    centre = (f0 + f1) / 2
    breath = rms1(shape(rng.standard_normal(n), lambda fr: 1 / (1 + ((fr - centre) / 70) ** 2)))
    return rms1(tone * (0.75 + 0.25 * slow(n, rng, 11))) * 0.8 + breath * 0.6


def valve(n, rng, at, gain):
    """Le clapet du masque : un petit claquement mat de caoutchouc."""
    out = np.zeros(n)
    i, m = int(at * SR), int(0.045 * SR)
    t = t_of(m)
    click = (np.sin(2 * np.pi * (330 + 40 * rng.uniform(-1, 1)) * t) * np.exp(-t * 130)
             + unit(shape(rng.standard_normal(m), lambda f: band(f, 900, 3200))) * np.exp(-t * 220) * 0.6)
    out[i:i + m] += click[:max(0, min(m, n - i))] * gain
    return out


MASK_IN = [(520, 110, 1.8), (1350, 260, 1.1), (2500, 500, 0.6)]
MASK_OUT = [(330, 90, 2.2), (900, 200, 1.0), (1900, 450, 0.4)]


def breath(kind, way, variant):
    seed = {'calme': 100, 'court': 200, 'siffle': 300}[kind] + (0 if way == 'in' else 50) + variant
    rng = np.random.default_rng(seed)
    dur = {'calme': (1.25, 1.45), 'court': (0.85, 0.95), 'siffle': (0.78, 0.92)}[kind][way == 'out']
    dur *= 1 + 0.07 * (variant - 2) + 0.03 * rng.uniform(-1, 1)
    n = int(dur * SR)
    inhale = way == 'in'
    formants = [(c * rng.uniform(0.92, 1.08), w, g) for c, w, g in (MASK_IN if inhale else MASK_OUT)]
    low, high = (260, 3600) if inhale else (130, 2400)
    env = envelope(n, 0.55, 0.3) if inhale else envelope(n, 0.14, 0.8)
    x = air(n, rng, low, high, formants) * (1 + 0.16 * slow(n, rng, 13))
    if kind == 'court':
        env = envelope(n, 0.35, 0.3) if inhale else envelope(n, 0.1, 0.7)
        x = x * rattle(n, rng, 29, 0.2) + voice(n, rng, 105, 92, 150, 1500) * 0.28
    elif kind == 'siffle':
        env = envelope(n, 0.3, 0.25) if inhale else envelope(n, 0.12, 0.6)
        f0 = (1050, 1320, 1180)[variant - 1] * (1 if inhale else 0.74)
        x = x * rattle(n, rng, 36, 0.5) * 0.65
        x += whistle(n, rng, f0, f0 * (1.22 if inhale else 0.8)) * (1.9 if inhale else 1.2)
        x += voice(n, rng, 128 if inhale else 98, 150 if inhale else 74, 180, 1800) * (0.3 if inhale else 0.65)
    x = x * env
    x = unit(x)
    x += valve(n, rng, 0.012 if inhale else 0.03, 0.22 if inhale else 0.34)
    return x


def gasp(variant):
    """On cherche l'air : une aspiration brusque, serrée, qui bute."""
    rng = np.random.default_rng(500 + variant)
    dur = (0.72, 0.6, 0.85)[variant - 1]
    n = int(dur * SR)
    x = air(n, rng, 500, 5200, [(1100, 250, 1.5), (2700, 600, 0.8)])
    x += voice(n, rng, 190 + 20 * variant, 330 + 25 * variant, 300, 2600) * 0.85
    x += whistle(n, rng, 900 + 110 * variant, 1500 + 90 * variant) * 0.35
    x *= rattle(n, rng, 31, 0.3) * envelope(n, 0.6, 0.12)
    return unit(x)


def cough(variant):
    rng = np.random.default_rng(600 + variant)
    hits = ((0.02, 0.26, 1.0), (0.31, 0.2, 0.75), (0.56, 0.24, 0.5))[:(3, 2, 3)[variant - 1]]
    out = np.zeros(int((hits[-1][0] + 0.42) * SR))
    for start, dur, gain in hits:
        start += rng.uniform(0, 0.025)
        n = int(dur * (1 + 0.15 * rng.uniform(-1, 1)) * SR)
        t = t_of(n)
        onset = np.clip(t / 0.008, 0, 1)
        burst = air(n, rng, 250, 4200, [(700, 180, 2.0), (1700, 350, 1.0)]) * np.exp(-t * 20)
        throat = voice(n, rng, 175 + 12 * variant, 95, 130, 2000) * np.exp(-t * 11) * rattle(n, rng, 42, 0.5)
        part = unit(burst * 0.9 + throat * 0.8) * onset * envelope(n, 0.01, 0.3)
        i = int(start * SR)
        m = min(n, len(out) - i)
        out[i:i + m] += part[:m] * gain
    return unit(out)


# --- le verre ---------------------------------------------------------------

def add(out, at, part, gain):
    i = int(at * SR)
    m = min(len(part), len(out) - i)
    if m > 0:
        out[i:i + m] += part[:m] * gain


def ping(rng, freq, decay):
    """Un éclat qui tinte : quelques partiels sans rapport harmonique."""
    n = int(min(0.6, 6 / decay) * SR)
    t = t_of(n)
    x = sum(a * np.sin(2 * np.pi * freq * r * t + rng.uniform(0, 6)) * np.exp(-t * decay * d)
            for r, a, d in ((1, 1, 1), (1.53, 0.55, 1.4), (2.31, 0.35, 1.9)) if freq * r < 16000)
    return unit(x * np.clip(t / 0.0006, 0, 1))


def snap(rng, low, high, decay):
    """La cassure elle-même : un claquement très bref et large."""
    n = int(min(0.3, 7 / decay) * SR)
    t = t_of(n)
    x = shape(rng.standard_normal(n), lambda f: band(f, low, high, 2))
    return unit(x * np.exp(-t * decay) * np.clip(t / 0.0005, 0, 1))


def thud(freq, decay):
    """Le choc dans la coque, que l'on sent sur le visage."""
    n = int(6 / decay * SR)
    t = t_of(n)
    return unit(np.sin(2 * np.pi * freq * t * (1 - 0.9 * t)) * np.exp(-t * decay) * np.clip(t / 0.002, 0, 1))


def creep(out, rng, start, span, count, gain):
    """La fêlure qui court : de petits craquements de plus en plus espacés."""
    for k in range(count):
        p = (k + rng.uniform(0, 0.7)) / count
        add(out, start + span * p ** 1.5, snap(rng, 1800, 11000, rng.uniform(500, 1100)),
            gain * (1 - 0.7 * p) * rng.uniform(0.5, 1))


def crack(kind, variant):
    """Un coup sur le verre. Il part avec le choc du jeu et le cri de l'infecté : la cassure est
    dense (queue, tintements, saturation), sinon elle s'y noie (tests/ds_test_glass_loudness.py)."""
    seed = {'light': 700, 'heavy': 800, 'severe': 900}[kind] + variant
    rng = np.random.default_rng(seed)
    dur, pings, decay, drive = {'light': (0.5, 7, 32, 1.5), 'heavy': (0.75, 11, 24, 1.9),
                                'severe': (1.05, 16, 17, 2.2)}[kind]
    out = np.zeros(int(dur * SR))
    add(out, 0.004, snap(rng, 1500, 12000, 170), 1.0)
    add(out, 0.012, snap(rng, 2600, 9000, 45), 0.16)  # la gerbe d'éclats derrière le claquement
    for _ in range(pings):
        add(out, 0.004 + rng.uniform(0, 0.022), ping(rng, rng.uniform(2100, 6400), decay * rng.uniform(0.8, 1.6)),
            rng.uniform(0.26, 0.5))
    if kind == 'light':
        creep(out, rng, 0.05, 0.25, 9, 0.5)
    elif kind == 'heavy':
        add(out, 0.004, thud(150, 34), 0.4)
        add(out, rng.uniform(0.06, 0.1), snap(rng, 900, 9000, 80), 0.7)
        creep(out, rng, 0.05, 0.42, 17, 0.6)
    else:
        add(out, 0.004, thud(105, 22), 0.55)
        for at in (0.09, 0.21):
            add(out, at + rng.uniform(0, 0.03), snap(rng, 700, 10000, 70), 0.8)
            add(out, at + 0.01, ping(rng, rng.uniform(1700, 4200), 18), 0.4)
        creep(out, rng, 0.06, 0.7, 32, 0.7)
    return unit(np.tanh(drive * unit(out)))


def shatter():
    rng = np.random.default_rng(999)
    out = np.zeros(int(1.6 * SR))
    add(out, 0.004, snap(rng, 500, 13000, 40), 1.0)
    add(out, 0.004, thud(85, 16), 0.5)
    add(out, 0.03, snap(rng, 2500, 12000, 11), 0.5)
    creep(out, rng, 0.02, 0.5, 45, 0.6)
    for _ in range(46):
        p = rng.uniform(0, 1) ** 1.8
        add(out, 0.01 + 1.0 * p, ping(rng, rng.uniform(1900, 9000), rng.uniform(12, 45)),
            0.46 * (1 - 0.7 * p) * rng.uniform(0.3, 1))
    return unit(np.tanh(3.6 * unit(out)))


def sounds():
    """[(nom, signal, crête)]. Crêtes proches par famille : le volume se règle dans le jeu."""
    out = []
    for kind, level in (('calme', 0.55), ('court', 0.65), ('siffle', 0.72)):
        for way in ('in', 'out'):
            for v in (1, 2, 3):
                out.append(('ds_mask_%s_%s_%d' % (way, kind, v), breath(kind, way, v), level))
    out += [('ds_mask_gasp_%d' % v, gasp(v), 0.75) for v in (1, 2, 3)]
    out += [('ds_mask_cough_%d' % v, cough(v), 0.8) for v in (1, 2, 3)]
    for kind, count, level in (('light', 3, 0.74), ('heavy', 2, 0.82), ('severe', 2, 0.8)):
        out += [('ds_mask_crack_%s_%d' % (kind, v), crack(kind, v), level) for v in range(1, count + 1)]
    out.append(('ds_mask_shatter', shatter(), 0.72))
    return out


def decode(path):
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-f', 'f32le', '-ac', '1', '-'],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype='<f4')


def sheet(names, path):
    """Une vignette par son : forme d'onde et spectrogramme (0 à 14 kHz) du fichier encodé."""
    from PIL import Image, ImageDraw
    cols, w, wave_h, spec_h = 4, 380, 60, 120
    cell = wave_h + spec_h + 30
    image = Image.new('RGB', (cols * (w + 10), ((len(names) + cols - 1) // cols) * cell), (20, 20, 24))
    draw = ImageDraw.Draw(image)
    for i, name in enumerate(names):
        x = decode(os.path.join(OUT, name + '.ogg'))
        cx, cy = (i % cols) * (w + 10), (i // cols) * cell
        draw.text((cx + 4, cy + 2), '%s  %.2fs  crete %.2f  rms %.1fdB  bords %.4f/%.4f' % (
            name[8:], len(x) / SR, np.abs(x).max(), 20 * np.log10(np.sqrt(np.mean(x * x)) + 1e-9),
            abs(x[0]), abs(x[-1])), fill=(230, 230, 230))
        mid = cy + 16 + wave_h // 2
        for c, chunk in enumerate(np.array_split(x, w)):
            draw.line([(cx + c, mid - chunk.max() * wave_h / 2), (cx + c, mid - chunk.min() * wave_h / 2)],
                      fill=(120, 200, 140))
        size = 1024
        padded = np.concatenate([np.zeros(size // 2), x, np.zeros(size // 2)])
        starts = np.linspace(0, len(padded) - size, w).astype(int)
        frames = np.stack([padded[s:s + size] * np.hanning(size) for s in starts])
        db = 20 * np.log10(np.abs(np.fft.rfft(frames, axis=1)) / (size / 4) + 1e-9)
        keep = int(14000 / (SR / size))
        level = np.clip((db[:, :keep] + 90) / 75, 0, 1).T[::-1]
        rgb = np.stack([np.clip(level * 2, 0, 1), np.clip(level * 2 - 0.7, 0, 1),
                        np.clip(0.5 * level + np.clip(level * 3 - 2.2, 0, 1), 0, 1)], axis=2)
        image.paste(Image.fromarray((rgb * 255).astype(np.uint8)).resize((w, spec_h)), (cx, cy + 20 + wave_h))
    image.save(path)


def main():
    made = sounds()
    if '--seulement' in sys.argv:
        words = sys.argv[sys.argv.index('--seulement') + 1].split(',')
        made = [m for m in made if any(w in m[0] for w in words)]
    for name, data, level in made:
        data = ga.fade_edges(ga.normalize(np.asarray(data, dtype=np.float64), level), 0.003, 0.04, SR)
        with tempfile.TemporaryDirectory() as tmp:
            wav = os.path.join(tmp, name + '.wav')
            ga.write_wav(wav, data, SR)
            ga.ogg_encode(wav, os.path.join(OUT, name + '.ogg'), 6 if 'crack' in name or 'shatter' in name else 4, SR)
    print('  %d sons dans sounds/player/ds_mask_*.ogg' % len(made))
    if '--planche' in sys.argv:
        sheet([m[0] for m in made], sys.argv[sys.argv.index('--planche') + 1])


if __name__ == '__main__':
    main()
