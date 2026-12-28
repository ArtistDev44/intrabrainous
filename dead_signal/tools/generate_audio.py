#!/usr/bin/env python3
"""
DEAD SIGNAL — generateur audio original (synthese numpy + encodage OGG ffmpeg).

Tous les sons sont SYNTHETISES programmatiquement : originaux, aucune ressource
tierce. Direction : dark ambient oppressant, desature, sans melodie reconnaissable.

Musique (boucles sans clic, stéréo 44.1 kHz OGG Vorbis) :
  music/ds_ambience_calm.ogg     — exploration/préparation : drone grave seul,
                                   nappe desaccordée, souffle filtre (72 s)
  music/ds_ambience_combat.ogg   — combat : pulsation lente + dissonance
                                   accrue + resonances metalliques (72 s)
  music/ds_ambience_tank.ogg     — couche grave supplementaire quand un Tank
                                   est vivant (72 s, a mixer par-dessus)
  Les trois boucles ont la MEME duree et des LFO a periodes entieres dans la
  boucle + crossfade de queue sur tete : boucle sans clic garantie.
  Transitions 2-4 s gerees par audio_director.lua (fondus de volume).

Effets (mono 44.1 kHz OGG Vorbis) dans sounds/ :
  zombies/ : ds_growl_normal, ds_attack_normal, ds_death_normal,
             ds_screech_sprinter, ds_run_sprinter, ds_attack_sprinter,
             ds_death_sprinter, ds_step_tank, ds_growl_tank,
             ds_attack_tank, ds_death_tank
  waves/   : ds_wave_start, ds_wave_end, ds_spawn_distant
  player/  : ds_empty_click, ds_pickup_ammo, ds_low_ammo, ds_player_death
  ambience/: ds_wind_loop, ds_creak_1, ds_creak_2, ds_distant_1
  ui/      : ds_ui_hover, ds_ui_confirm, ds_ui_back, ds_ui_error

Usage : python3 generate_audio.py [--sample-rate 44100]
Prerequis : numpy, ffmpeg avec libvorbis.
"""
import argparse
import math
import os
import subprocess
import sys
import wave

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
FILES = os.path.join(HERE, '..', 'files')

SR = 44100


# ---------------------------------------------------------------------------
# Utilitaires de synthese
# ---------------------------------------------------------------------------

def t_axis(duration, sr=SR):
    return np.arange(int(duration * sr)) / sr


def sine(freq, duration, sr=SR, phase=0.0):
    t = t_axis(duration, sr)
    return np.sin(2 * np.pi * freq * t + phase)


def saw(freq, duration, sr=SR):
    t = t_axis(duration, sr)
    return 2.0 * ((t * freq) % 1.0) - 1.0


def noise(duration, sr=SR, seed=0):
    rng = np.random.default_rng(seed)
    return rng.uniform(-1.0, 1.0, int(duration * sr))


def lowpass(x, cutoff, sr=SR):
    """Filtre passe-bas simple a one-pole (cutoff en Hz, scalaire ou tableau)."""
    if np.isscalar(cutoff):
        a = math.exp(-2.0 * math.pi * cutoff / sr)
        y = np.empty_like(x)
        acc = 0.0
        for i in range(len(x)):
            acc = (1 - a) * x[i] + a * acc
            y[i] = acc
        return y
    # cutoff variable : version vectorisee par blocs
    y = np.empty_like(x)
    acc = 0.0
    a_arr = np.exp(-2.0 * np.pi * np.asarray(cutoff) / sr)
    for i in range(len(x)):
        acc = (1 - a_arr[i]) * x[i] + a_arr[i] * acc
        y[i] = acc
    return y


def highpass(x, cutoff, sr=SR):
    return x - lowpass(x, cutoff, sr)


def env_ad(n, attack, decay, sr=SR):
    """Enveloppe attack/decay exponentielle sur n samples."""
    a = max(1, int(attack * sr))
    d = max(1, n - a)
    env = np.concatenate([
        np.linspace(0, 1, a),
        np.exp(-np.linspace(0, 6, d)),
    ])
    return env[:n]


def env_adsr(n, a, d, s_level, r, sr=SR):
    a_n = max(1, int(a * sr))
    d_n = max(1, int(d * sr))
    r_n = max(1, int(r * sr))
    s_n = max(0, n - a_n - d_n - r_n)
    env = np.concatenate([
        np.linspace(0, 1, a_n),
        np.linspace(1, s_level, d_n),
        np.full(s_n, s_level),
        np.linspace(s_level, 0, r_n),
    ])
    if len(env) < n:
        env = np.pad(env, (0, n - len(env)))
    return env[:n]


def normalize(x, peak=0.85):
    m = np.max(np.abs(x))
    if m > 0:
        x = x / m * peak
    return x


def fade_edges(x, fade_in=0.005, fade_out=0.02, sr=SR):
    n = len(x)
    fi = min(int(fade_in * sr), n // 2)
    fo = min(int(fade_out * sr), n // 2)
    if fi > 0:
        x[:fi] *= np.linspace(0, 1, fi)
    if fo > 0:
        x[-fo:] *= np.linspace(1, 0, fo)
    return x


def make_loop_safe(x, xfade=2.0, sr=SR):
    """Rend une boucle sans clic : crossfade de la queue sur la tete.

    On genere x de duree L+xfade, puis on fond les xfade dernieres secondes
    sur les xfade premieres, et on tronque a L. Le resultat boucle parfaitement.
    """
    xf = int(xfade * sr)
    L = len(x) - xf
    if L <= xf:
        return x
    head = x[:xf].copy()
    tail = x[L:L + xf].copy()
    fade = np.linspace(0, 1, xf)
    x = x[:L].copy()
    x[:xf] = head * fade + tail * (1 - fade)
    return x


def write_wav(path, data, sr=SR):
    """Ecrit un WAV 16-bit (mono ou stereo selon la forme de data)."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = np.asarray(data)
    if data.ndim == 1:
        channels = 1
        inter = data
    else:
        channels = data.shape[1]
        inter = data.reshape(-1)
    pcm = np.clip(inter, -1.0, 1.0)
    pcm = (pcm * 32767).astype('<i2')
    with wave.open(path, 'wb') as w:
        w.setnchannels(channels)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())


def ogg_encode(wav_path, ogg_path, quality=5, sr=SR):
    os.makedirs(os.path.dirname(ogg_path), exist_ok=True)
    cmd = ['ffmpeg', '-y', '-loglevel', 'error', '-i', wav_path,
           '-c:a', 'libvorbis', '-q:a', str(quality), '-ar', str(sr), ogg_path]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f'ffmpeg a echoue pour {ogg_path} : {r.stderr}')
    os.remove(wav_path)


def save_sfx(name, data, subdir, peak=0.85, sr=SR, quality=4):
    data = normalize(np.asarray(data, dtype=np.float64), peak)
    data = fade_edges(data, 0.003, 0.03, sr)
    wav = os.path.join('/tmp', f'ds_{name}.wav')
    write_wav(wav, data, sr)
    out = os.path.join(FILES, 'sounds', subdir, f'{name}.ogg')
    ogg_encode(wav, out, quality, sr)
    print(f'  sounds/{subdir}/{name}.ogg ({len(data) / sr:.2f}s)')


def save_music(name, stereo, sr=SR, quality=6):
    stereo = np.asarray(stereo, dtype=np.float64)
    m = np.max(np.abs(stereo))
    if m > 0:
        stereo = stereo / m * 0.80  # crête sans écrêtage, mix coherents
    wav = os.path.join('/tmp', f'ds_{name}.wav')
    write_wav(wav, stereo, sr)
    out = os.path.join(FILES, 'music', f'{name}.ogg')
    ogg_encode(wav, out, quality, sr)
    print(f'  music/{name}.ogg ({stereo.shape[0] / sr:.1f}s stéréo)')


# ---------------------------------------------------------------------------
# Musique : dark ambient en boucle
# ---------------------------------------------------------------------------

LOOP_SECONDS = 72.0
XFADE = 4.0


def lfo_intcycles(duration, cycles, phase=0.0):
    """LFO dont la periode divise exactement la duree (boucle parfaite)."""
    t = t_axis(duration + XFADE)
    return np.sin(2 * np.pi * cycles * t / duration + phase)


def drone_layer(duration, base_freq, detune_cents=7.0, amp=0.5, seed=1):
    """Drone grave : deux scies legerement desaccordes + sub sine."""
    total = duration + XFADE
    f2 = base_freq * 2 ** (detune_cents / 1200.0)
    d = (saw(base_freq, total) * 0.5 + saw(f2, total) * 0.5)
    d = lowpass(d, 180)
    sub = sine(base_freq / 2, total) * 0.6
    lfo = 0.75 + 0.25 * lfo_intcycles(duration, 3, seed)
    return (d + sub) * lfo * amp


def pad_layer(duration, freqs, amp=0.25, seed=2):
    """Nappe desaccordée : partiels sinistres (seconde mineure)."""
    total = duration + XFADE
    out = np.zeros(int(total * SR))
    for i, f in enumerate(freqs):
        det = 2 ** ((i * 5 - 5) / 1200.0)
        out += sine(f * det, total, phase=i * 1.3) * (0.6 + 0.4 * np.sin(i))
    lfo = 0.6 + 0.4 * lfo_intcycles(duration, 2, seed * 2.1)
    return lowpass(out, 900) * lfo * amp / len(freqs)


def metal_layer(duration, amp=0.18, seed=3, density=0.10):
    """Resonances metalliques inharmoniques, declenchees parcimonieusement."""
    total = duration + XFADE
    out = np.zeros(int(total * SR))
    rng = np.random.default_rng(seed)
    n_hits = int(total * density)
    for _ in range(n_hits):
        start = rng.uniform(0, total - 3.0)
        f0 = rng.uniform(320, 900)
        dur = rng.uniform(1.5, 3.0)
        t = t_axis(dur)
        # partiels inharmoniques type cloche
        bell = (np.sin(2 * np.pi * f0 * t) * np.exp(-t * 2.2)
                + 0.5 * np.sin(2 * np.pi * f0 * 2.76 * t) * np.exp(-t * 3.1)
                + 0.25 * np.sin(2 * np.pi * f0 * 5.40 * t) * np.exp(-t * 4.0))
        i0 = int(start * SR)
        i1 = min(len(out), i0 + len(bell))
        out[i0:i1] += bell[:i1 - i0] * rng.uniform(0.3, 1.0)
    return out * amp


def breath_layer(duration, amp=0.12, seed=4):
    """Souffle filtre : bruit passe-bas avec cutoff lent."""
    total = duration + XFADE
    n = noise(total, seed=seed)
    t = t_axis(total)
    cutoff = 300 + 200 * np.sin(2 * np.pi * 2 * t / duration)
    return lowpass(n, cutoff) * amp


def pulse_layer(duration, bpm=40.0, amp=0.30, seed=5):
    """Pulsation lente : thump grave a chaque temps (periode entiere dans la boucle)."""
    total = duration + XFADE
    out = np.zeros(int(total * SR))
    beat = 60.0 / bpm
    n_beats = int(round(duration / beat))  # nombre entier de temps dans la boucle
    beat = duration / n_beats               # ajusté pour boucle exacte
    for k in range(int(total / beat) + 1):
        start = k * beat
        dur = 0.9
        t = t_axis(dur)
        thump = (np.sin(2 * np.pi * 48 * t * np.exp(-t * 1.5))
                 * np.exp(-t * 5.0))
        thump += lowpass(noise(dur, seed=seed + k), 120) * np.exp(-t * 9.0) * 0.4
        i0 = int(start * SR)
        i1 = min(len(out), i0 + len(thump))
        if i0 < len(out):
            out[i0:i1] += thump[:i1 - i0]
    return out * amp


def dissonance_layer(duration, amp=0.16, seed=6):
    """Dissonance accrue : seconde mineure grave qui monte et descend."""
    total = duration + XFADE
    t = t_axis(total)
    f1 = 55.0
    f2 = 55.0 * 2 ** (1 / 12.0)  # seconde mineure
    swell = 0.5 + 0.5 * np.sin(2 * np.pi * 1 * t / duration - math.pi / 2)
    d = (np.sin(2 * np.pi * f1 * t) + np.sin(2 * np.pi * f2 * t)) * swell
    return lowpass(d, 240) * amp


def build_music_layers():
    """Construit les 3 boucles musicales (meme duree, boucle sans clic)."""
    dur = LOOP_SECONDS
    # --- calm : drone + nappe + souffle ---
    calm = (drone_layer(dur, 41.2, amp=0.55, seed=11)
            + pad_layer(dur, [110.0, 116.5, 164.8], amp=0.20, seed=12)
            + breath_layer(dur, amp=0.10, seed=13)
            + metal_layer(dur, amp=0.10, seed=14, density=0.05))
    # --- combat : calm + pulsation + dissonance + metal plus dense ---
    combat = (calm * 0.8
              + pulse_layer(dur, bpm=42, amp=0.32, seed=21)
              + dissonance_layer(dur, amp=0.15, seed=22)
              + metal_layer(dur, amp=0.16, seed=23, density=0.12)
              + drone_layer(dur, 61.7, amp=0.18, seed=24))
    # --- tank : couche grave supplementaire (a mixer par-dessus calm/combat) ---
    tank = (drone_layer(dur, 27.5, detune_cents=11, amp=0.60, seed=31)
            + pulse_layer(dur, bpm=30, amp=0.22, seed=32)
            + lowpass(noise(dur + XFADE, seed=33), 80) * 0.10)

    result = {}
    for name, mono in (('ds_ambience_calm', calm),
                       ('ds_ambience_combat', combat),
                       ('ds_ambience_tank', tank)):
        looped = make_loop_safe(mono, XFADE)
        # stereophonie discrete : leger decalage et difference de filtre
        left = looped
        right = np.roll(looped, int(0.011 * SR)) * 0.97
        stereo = np.stack([left, right], axis=1)
        result[name] = stereo
    return result


# ---------------------------------------------------------------------------
# Effets de synthese
# ---------------------------------------------------------------------------

def sfx_growl(dur=1.2, f0=85.0, seed=1, rough=0.5):
    t = t_axis(dur)
    f = f0 * (1.0 - 0.25 * t / dur)  # descente de pitch
    # scie a frequence variable par integration de phase
    phase = 2 * np.pi * np.cumsum(f) / SR
    body = 2.0 * ((phase / (2 * np.pi)) % 1.0) - 1.0
    n = lowpass(noise(dur, seed=seed), 500) * rough
    trem = 1.0 + 0.3 * np.sin(2 * np.pi * 23 * t)
    env = env_adsr(len(t), 0.08, 0.2, 0.7, 0.4)
    return lowpass((body * 0.7 + n) * trem, 700) * env


def sfx_screech(dur=0.9, f0=700.0, seed=2):
    t = t_axis(dur)
    f = f0 * (1.0 + 1.8 * t / dur)  # montee aiguë
    phase = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(phase) + 0.5 * np.sin(2.02 * phase)
    n = highpass(noise(dur, seed=seed), 2000) * 0.5
    env = env_adsr(len(t), 0.03, 0.15, 0.8, 0.35)
    return (body * 0.6 + n) * env


def sfx_thump(dur=0.5, f0=55.0, seed=3, noise_amt=0.5):
    t = t_axis(dur)
    body = np.sin(2 * np.pi * f0 * t * np.exp(-t * 2.0)) * np.exp(-t * 7.0)
    n = lowpass(noise(dur, seed=seed), 200) * np.exp(-t * 12.0) * noise_amt
    return body + n


def sfx_whoosh(dur=0.35, seed=4):
    t = t_axis(dur)
    n = noise(dur, seed=seed)
    cutoff = 400 + 3000 * (t / dur)
    return lowpass(n, cutoff) * np.sin(np.pi * t / dur) ** 2


def sfx_impact(dur=0.3, seed=5):
    out = sfx_thump(dur, 70.0, seed, 0.8)
    w = sfx_whoosh(0.12, seed + 1)
    out[:len(w)] += w * 0.6
    return out


def sfx_death_gurgle(dur=1.6, f0=90.0, seed=6):
    t = t_axis(dur)
    f = f0 * np.exp(-t * 1.2)
    phase = 2 * np.pi * np.cumsum(f) / SR
    body = (2.0 * ((phase / (2 * np.pi)) % 1.0) - 1.0) * 0.6
    gurgle = lowpass(noise(dur, seed=seed), 300 + 400 * np.abs(np.sin(2 * np.pi * 7 * t)))
    env = env_adsr(len(t), 0.05, 0.3, 0.6, 0.8)
    return (body + gurgle * 0.8) * env


def sfx_emitter_pulse(dur=0.7):
    """Battement de l'émetteur : deux bips sourds sur un bourdonnement de transformateur."""
    t = t_axis(dur)
    hum = (np.sin(2 * np.pi * 100.0 * t) + 0.4 * np.sin(2 * np.pi * 200.0 * t)) * np.sin(np.pi * t / dur) ** 2
    out = 0.35 * hum
    for start, f in ((0.08, 880.0), (0.30, 660.0)):
        local = t - start
        out += np.where(local >= 0, np.sin(2 * np.pi * f * t) * np.exp(-np.maximum(local, 0) * 26.0), 0.0)
    return out


def sfx_emitter_alarm(dur=1.4):
    """Émetteur frappé : trois coups de klaxon électrique qui grésillent."""
    t = t_axis(dur)
    gate = ((t % 0.45) < 0.28).astype(float)
    tone = np.sign(np.sin(2 * np.pi * 520.0 * t)) * 0.5 + np.sin(2 * np.pi * 780.0 * t) * 0.5
    crackle = highpass(noise(dur, seed=47), 2500) * 0.25
    return lowpass((tone + crackle) * gate, 2600)


def sfx_fuse(dur=0.95, seed=35):
    """Mèche de l'explosif : jet de vapeur qui enfle, sifflet qui monte et
    crépitement de plus en plus serré. Elle finit au plus fort, sans fondu :
    l'explosion prend le relais."""
    t = t_axis(dur)
    p = t / dur
    hiss = highpass(noise(dur, seed=seed), 2200) * (0.25 + 0.75 * p ** 1.5)
    f = 620.0 + 1500.0 * p ** 2
    whistle = np.sin(2 * np.pi * np.cumsum(f) / SR) * (0.15 + 0.55 * p)
    # même loi que le clignotement de scripts/exploder.lua
    blink = 0.45 + 0.55 * (np.sin(p * (18.0 + 34.0 * p)) > -0.2)
    rumble = lowpass(noise(dur, seed=seed + 1), 160) * 1.6 * p
    return (hiss * 0.8 + whistle * lowpass(blink, 300) + rumble) * np.minimum(1.0, t / 0.02)


def sfx_burst(dur=0.9, seed=37):
    """Corps qui éclate, par-dessus l'explosion du jeu : claquement mou, choc
    grave, puis éclaboussures."""
    t = t_axis(dur)
    slap = lowpass(noise(dur, seed=seed), 1600) * np.exp(-t * 16.0)
    out = 0.9 * slap + 0.9 * np.sin(2 * np.pi * 62.0 * t * np.exp(-t * 2.5)) * np.exp(-t * 8.0)
    rng = np.random.default_rng(seed + 1)
    for _ in range(14):                                     # gouttes
        start = int((0.08 + 0.55 * rng.random() ** 1.4) * SR)
        n = min(int(0.05 * SR), len(out) - start)
        td = np.arange(n) / SR
        drop = np.sin(2 * np.pi * (260.0 + 500.0 * rng.random()) * td * (1 + 6 * td))
        out[start:start + n] += drop * np.exp(-td * 70.0) * (0.15 + 0.3 * rng.random())
    return out


def sfx_inhale(dur=1.0, seed=41):
    """Préparation du hurleur : longue inspiration sifflante qui monte, portée par
    une plainte de plus en plus aiguë, coupée net. Le cri prend le relais."""
    t = t_axis(dur)
    p = t / dur
    air = highpass(lowpass(noise(dur, seed=seed), 900.0 + 3800.0 * p), 500)
    f = 240.0 + 520.0 * p ** 1.6 + 14.0 * np.sin(2 * np.pi * 9.0 * t)
    phase = 2 * np.pi * np.cumsum(f) / SR
    voice = np.sin(phase) + 0.45 * np.sin(2 * phase) + 0.25 * np.sin(3 * phase)
    rasp = 0.7 + 0.3 * np.sin(2 * np.pi * 34.0 * t)
    env = np.minimum(1.0, t / 0.08) * (0.25 + 0.75 * p ** 1.4)
    env *= np.clip((dur - t) / 0.05, 0.0, 1.0)
    return (air * 1.5 + voice * 0.30 * rasp) * env


def sfx_scream(dur=2.0, seed=43):
    """Cri de secours du hurleur : deux voix qui jurent, du souffle, un râle."""
    t = t_axis(dur)
    glide = np.minimum(1.0, t / 0.12) - 0.28 * np.clip((t - 1.1) / 0.9, 0.0, 1.0)
    out = np.zeros(len(t))
    for f0, gain in ((1180.0, 1.0), (835.0, 0.8)):
        f = f0 * (0.75 + 0.25 * glide) * (1.0 + 0.02 * np.sin(2 * np.pi * 11.0 * t))
        phase = 2 * np.pi * np.cumsum(f) / SR
        for k in (1, 2, 3):
            out += gain / k * np.sin(k * phase)
    out *= 0.65 + 0.35 * np.sign(np.sin(2 * np.pi * 47.0 * t))
    out = lowpass(out, 5200) + 0.9 * highpass(noise(dur, seed=seed), 1800)
    return out * env_adsr(len(t), 0.03, 0.25, 0.8, 0.8)


def sfx_click(dur=0.09, seed=7):
    t = t_axis(dur)
    n1 = highpass(noise(0.012, seed=seed), 3000)
    out = np.zeros(len(t))
    out[:len(n1)] += n1 * 0.8
    n2 = highpass(noise(0.008, seed=seed + 1), 4000)
    i = int(0.045 * SR)
    out[i:i + len(n2)] += n2[:len(out) - i] * 0.5
    return out


def sfx_clink(dur=0.4, f0=2100.0, seed=8):
    t = t_axis(dur)
    bell = (np.sin(2 * np.pi * f0 * t) * np.exp(-t * 18)
            + 0.6 * np.sin(2 * np.pi * f0 * 1.51 * t) * np.exp(-t * 24)
            + 0.3 * np.sin(2 * np.pi * f0 * 2.32 * t) * np.exp(-t * 30))
    return bell


def sfx_two_tone(f1, f2, dur=0.35, seed=9, soft=True):
    t = t_axis(dur)
    half = len(t) // 2
    out = np.zeros(len(t))
    out[:half] = np.sin(2 * np.pi * f1 * t[:half])
    out[half:] = np.sin(2 * np.pi * f2 * t[half:])
    env = env_adsr(len(t), 0.01, 0.05, 0.8, 0.15)
    if soft:
        out = lowpass(out, 1800)
    return out * env * 0.5


def sfx_horn(dur=2.2, f0=65.0, seed=10):
    """Cor grave de debut de vague : pile de scies, attaque lente."""
    t = t_axis(dur)
    out = np.zeros(len(t))
    for k, mult in enumerate((1.0, 1.5, 2.02, 2.98)):
        out += saw(f0 * mult, dur) * (0.5 ** k)
    out = lowpass(out, 400)
    env = env_adsr(len(t), 0.5, 0.4, 0.8, 0.9)
    return out * env


def sfx_wind_loop(dur=8.0, seed=11):
    """Vent en boucle (crossfade queue/tete)."""
    total = dur + 1.0
    n = noise(total, seed=seed)
    t = t_axis(total)
    cutoff = 250 + 150 * np.sin(2 * np.pi * 2 * t / dur)
    w = lowpass(n, cutoff)
    w *= 0.6 + 0.4 * np.sin(2 * np.pi * 3 * t / dur + 1.0)
    return make_loop_safe(w, 1.0)


def sfx_creak(dur=1.4, seed=12):
    """Craquement de batiment : resonance filtrée brutale."""
    t = t_axis(dur)
    n = noise(dur, seed=seed)
    res = np.sin(2 * np.pi * (180 + 60 * np.sin(2 * np.pi * 3 * t)) * t)
    env = np.exp(-t * 3.0) * (0.5 + 0.5 * np.sign(np.sin(2 * np.pi * 11 * t)))
    return highpass(n * 0.4 + res * 0.3, 120) * env


def sfx_distant_swell(dur=3.0, seed=13):
    """Bruit lointain : swelling passe-bas tres filtre."""
    t = t_axis(dur)
    n = lowpass(noise(dur, seed=seed), 150)
    env = np.sin(np.pi * t / dur) ** 2
    return n * env


def sfx_heartbeat_stop(dur=2.5, seed=14):
    """Mort du joueur : drone descendant + dernier battement."""
    t = t_axis(dur)
    f = 60 * np.exp(-t * 0.8)
    phase = 2 * np.pi * np.cumsum(f) / SR
    drone = np.sin(phase) * np.exp(-t * 0.9)
    out = drone * 0.7
    for k, start in enumerate((0.0, 0.35)):
        th = sfx_thump(0.4, 50.0, seed + k)
        i0 = int(start * SR)
        out[i0:i0 + len(th)] += th[:len(out) - i0] * (1.0 - 0.4 * k)
    return out


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main():
    global SR
    ap = argparse.ArgumentParser()
    ap.add_argument('--sample-rate', type=int, default=SR)
    args = ap.parse_args()
    SR = args.sample_rate

    print('== DEAD SIGNAL — generation audio originale ==')
    print('-- musique (boucles dark ambient) --')
    layers = build_music_layers()
    for name, stereo in layers.items():
        save_music(name, stereo)

    print('-- effets zombies --')
    save_sfx('ds_growl_normal', sfx_growl(1.2, 85.0, 1), 'zombies')
    save_sfx('ds_attack_normal', np.concatenate([sfx_whoosh(0.3, 2), sfx_impact(0.25, 3)]), 'zombies')
    save_sfx('ds_impact_normal', sfx_impact(0.22, 32), 'zombies')
    save_sfx('ds_death_normal', sfx_death_gurgle(1.6, 90.0, 4), 'zombies')
    save_sfx('ds_screech_sprinter', sfx_screech(0.9, 700.0, 5), 'zombies')
    save_sfx('ds_run_sprinter', np.concatenate([sfx_whoosh(0.18, 6), sfx_whoosh(0.18, 7), sfx_whoosh(0.18, 8)]), 'zombies')
    save_sfx('ds_attack_sprinter', np.concatenate([sfx_screech(0.25, 900.0, 9), sfx_whoosh(0.2, 10)]), 'zombies')
    save_sfx('ds_impact_sprinter', sfx_impact(0.16, 33), 'zombies')
    save_sfx('ds_death_sprinter', sfx_death_gurgle(1.1, 320.0, 11), 'zombies')
    save_sfx('ds_step_tank', sfx_thump(0.6, 42.0, 12, 0.9), 'zombies')
    save_sfx('ds_growl_tank', sfx_growl(1.8, 55.0, 13, 0.8), 'zombies')
    save_sfx('ds_attack_tank', np.concatenate([sfx_thump(0.5, 38.0, 14, 1.0), sfx_whoosh(0.3, 15)]), 'zombies')
    save_sfx('ds_impact_tank', sfx_thump(0.42, 34.0, 34, 1.0), 'zombies')
    save_sfx('ds_death_tank', sfx_death_gurgle(2.2, 48.0, 16), 'zombies')

    save_sfx('ds_exploder_fuse', sfx_fuse(0.95, 35), 'zombies')
    save_sfx('ds_exploder_burst', sfx_burst(0.9, 37), 'zombies', peak=0.75)
    save_sfx('ds_screamer_inhale', sfx_inhale(1.0, 41), 'zombies', peak=0.75)
    save_sfx('ds_screamer_scream', sfx_scream(2.0, 43), 'zombies', peak=0.75)

    print('-- vagues et apparitions --')
    save_sfx('ds_emitter_pulse', sfx_emitter_pulse(), 'waves', peak=0.6)
    save_sfx('ds_emitter_alarm', sfx_emitter_alarm(), 'waves', peak=0.75)
    save_sfx('ds_wave_start', sfx_horn(2.2, 65.0, 17), 'waves')
    save_sfx('ds_wave_end', sfx_two_tone(220.0, 165.0, 0.9, 18), 'waves')
    save_sfx('ds_spawn_distant', sfx_distant_swell(3.0, 19), 'waves')

    print('-- joueur et munitions --')
    save_sfx('ds_empty_click', sfx_click(0.09, 20), 'player')
    save_sfx('ds_pickup_ammo', sfx_clink(0.4, 2100.0, 21), 'player')
    save_sfx('ds_low_ammo', sfx_two_tone(440.0, 370.0, 0.5, 22), 'player')
    save_sfx('ds_player_death', sfx_heartbeat_stop(2.5, 23), 'player')

    print('-- ambience --')
    save_sfx('ds_wind_loop', sfx_wind_loop(8.0, 24), 'ambience')
    # Marge de tete specifique : la resonance haute frequence de ce craquement
    # depassait 0 dBFS apres encodage Vorbis avec le peak par defaut (0.85).
    # A 0.70, la mesure astats du OGG reste a -1.82 dBFS.
    save_sfx('ds_creak_1', sfx_creak(1.4, 25), 'ambience', peak=0.70)
    save_sfx('ds_creak_2', sfx_creak(1.1, 26), 'ambience')
    save_sfx('ds_distant_1', sfx_distant_swell(3.5, 27), 'ambience')

    print('-- interface --')
    save_sfx('ds_ui_hover', sfx_two_tone(880.0, 880.0, 0.08, 28), 'ui')
    save_sfx('ds_ui_confirm', sfx_two_tone(660.0, 990.0, 0.25, 29), 'ui')
    save_sfx('ds_ui_back', sfx_two_tone(990.0, 660.0, 0.25, 30), 'ui')
    save_sfx('ds_ui_error', sfx_two_tone(180.0, 150.0, 0.3, 31, soft=False), 'ui')

    print('== audio genere ==')


if __name__ == '__main__':
    main()
