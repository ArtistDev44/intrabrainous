#!/usr/bin/env python3
"""DEAD SIGNAL : les sons d'ambiance de SOURDINE que le jeu n'a pas (métro, hôpital, forêt, alarme).

Tous synthétisés ici : originaux, aucune ressource tierce, rien de téléchargé. Mono 44,1 kHz (le moteur ne
place dans l'espace que les sources mono). Pluie, vent, grillons, feu, alarme incendie et radios sont ceux
du jeu (files/scripts/sourdine_ambiance.lua les référence, rien n'est copié).

Usage : generate_ambiance_audio.py [dossier de sortie]   (défaut : files/sounds/ambience)
Puis   : provenance.py --declare ORIGINAL --source "tools/generate_ambiance_audio.py, synthèse" <fichiers>
"""
import os
import subprocess
import sys

import numpy as np

SR = 44100
ICI = os.path.dirname(os.path.abspath(__file__))


def temps(duree):
    return np.arange(int(duree * SR)) / SR


def sinus(f, duree):
    """f en Hz, constante ou tableau (glissando)."""
    n = int(duree * SR)
    return np.sin(2 * np.pi * np.cumsum(np.broadcast_to(f, n)) / SR)


def bruit(duree, graine, bas, haut):
    """Bruit filtré par bande (FFT) : périodique, donc bouclable sans clic."""
    n = int(duree * SR)
    spectre = np.fft.rfft(np.random.default_rng(graine).uniform(-1, 1, n))
    f = np.fft.rfftfreq(n, 1 / SR)
    spectre *= 1 / (1 + (bas / np.maximum(f, 1)) ** 4) / (1 + (f / haut) ** 4)
    x = np.fft.irfft(spectre, n)
    return x / (np.abs(x).max() + 1e-9)


def enveloppe(x, attaque, chute):
    """Fondu d'entrée et de sortie, en secondes."""
    a, c = max(1, int(attaque * SR)), max(1, int(chute * SR))
    e = np.ones(len(x))
    e[:a] *= np.linspace(0, 1, a)
    e[-c:] *= np.linspace(1, 0, c)
    return x * e


def poser(fond, x, debut, gain=1.0):
    i = int(debut * SR)
    fin = min(len(fond), i + len(x))
    fond[i:fin] += gain * x[:fin - i]
    return fond


def frappe(f, duree, declin):
    """Note percussive : fondamentale et deux partiels."""
    t = temps(duree)
    x = np.sin(2 * np.pi * f * t) + 0.4 * np.sin(2 * np.pi * 2.01 * f * t) + 0.15 * np.sin(2 * np.pi * 3.98 * f * t)
    return enveloppe(x * np.exp(-t / declin), 0.004, 0.05)


def tunnel():
    """Souffle grave d'une voie souterraine ; fréquences entières sur la durée de la boucle."""
    d = 12.0
    t = temps(d)
    lent = 0.75 + 0.25 * np.sin(2 * np.pi * t * 2 / d)
    return 0.7 * bruit(d, 11, 25, 140) * lent + 0.25 * sinus(47, d) + 0.12 * sinus(70.5, d) \
        + 0.08 * bruit(d, 12, 500, 1500) * (0.6 + 0.4 * np.sin(2 * np.pi * t * 3 / d))


def rame():
    """Une rame au loin : grondement qui monte, roues sur les joints, puis s'en va."""
    d = 7.0
    x = bruit(d, 21, 30, 220) * np.sin(np.pi * temps(d) / d) ** 2
    for i in range(14):
        debut = 1.2 + i * 0.32 + (0.09 if i % 2 else 0)
        poser(x, enveloppe(bruit(0.07, 30 + i, 200, 900), 0.002, 0.05), debut, 0.5 * np.sin(np.pi * debut / d))
    cri = sinus(np.linspace(1900, 1500, int(2 * SR)), 2.0) * np.sin(np.pi * temps(2.0) / 2.0) ** 2
    return poser(x, cri, 2.6, 0.06)


def carillon():
    """Deux notes d'annonce, dans un hall."""
    x = np.zeros(int(2.6 * SR))
    for debut, f in ((0.0, 659.3), (0.55, 523.3)):
        note = frappe(f, 1.6, 0.45)
        poser(x, note, debut)
        poser(x, note, debut + 0.17, 0.3)
        poser(x, note, debut + 0.36, 0.12)
    return x


def moniteur():
    """Un moniteur cardiaque : trois bips réguliers, le dernier qui traîne."""
    x = np.zeros(int(3.6 * SR))
    for debut, duree in ((0.0, 0.11), (1.0, 0.11), (2.0, 1.4)):
        poser(x, enveloppe(sinus(988, duree), 0.005, 0.02 if duree < 1 else 0.6), debut)
    return x


def hopital():
    """Néons et ventilation."""
    d = 8.0
    t = temps(d)
    neon = sum(sinus(100 * k, d) / k ** 1.6 for k in (1, 2, 3, 5, 7))
    return 0.22 * neon * (0.9 + 0.1 * np.sin(2 * np.pi * t * 5 / d)) + 0.55 * bruit(d, 41, 90, 700)


def chouette():
    x = np.zeros(int(2.4 * SR))
    for debut, duree, f in ((0.0, 0.35, 390), (0.62, 0.2, 370), (0.95, 0.75, 355)):
        vibre = f * (1 + 0.012 * np.sin(2 * np.pi * 7 * temps(duree)))
        poser(x, enveloppe(sinus(vibre, duree) + 0.12 * bruit(duree, 51, 300, 900), 0.08, 0.14), debut)
    return x


def corbeau():
    """Trois croassements : dents de scie rauques, hauteur qui retombe."""
    x = np.zeros(int(1.6 * SR))
    for i, debut in enumerate((0.0, 0.45, 0.9)):
        d = 0.27
        f = np.linspace(560, 430, int(d * SR)) * (1 + 0.03 * bruit(d, 60 + i, 20, 90))
        phase = np.cumsum(f) / SR
        cra = (2 * (phase % 1) - 1) * (0.6 + 0.4 * np.abs(bruit(d, 70 + i, 30, 120)))
        poser(x, enveloppe(cra + 0.5 * bruit(d, 80 + i, 900, 3000), 0.02, 0.09), debut, 1.0 - 0.18 * i)
    return x


def branche():
    """Un craquement sec dans les feuilles."""
    x = np.zeros(int(0.9 * SR))
    for i, (debut, gain) in enumerate(((0.05, 1.0), (0.09, 0.6), (0.21, 0.8))):
        poser(x, enveloppe(bruit(0.05, 90 + i, 700, 5000), 0.001, 0.045), debut, gain)
    return poser(x, enveloppe(bruit(0.6, 95, 1500, 6000), 0.05, 0.5), 0.2, 0.18)


def klaxon():
    """Alarme de voiture : deux tons qui alternent ; deux cycles bouclables."""
    d, x = 1.6, []
    for f in (740, 988, 740, 988):
        note = sum(sinus(f * k, d / 4) / k for k in (1, 3, 5))
        x.append(enveloppe(note, 0.01, 0.04))
    return np.concatenate(x)


# nom -> (synthèse, niveau de crête)
SONS = {
    'ds_amb_tunnel': (tunnel, 0.55), 'ds_amb_rame': (rame, 0.8), 'ds_amb_carillon': (carillon, 0.6),
    'ds_amb_moniteur': (moniteur, 0.45), 'ds_amb_hopital': (hopital, 0.4), 'ds_amb_chouette': (chouette, 0.55),
    'ds_amb_corbeau': (corbeau, 0.6), 'ds_amb_branche': (branche, 0.75), 'ds_amb_klaxon': (klaxon, 0.65),
}


def ecrire(chemin, x, crete):
    pcm = (x / (np.abs(x).max() + 1e-9) * crete * 32767).astype('<i2').tobytes()
    # -bitexact et -serial_offset : deux générations donnent le même fichier (empreintes de provenance)
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-f', 's16le', '-ar', str(SR), '-ac', '1', '-i', 'pipe:0',
                    '-c:a', 'libvorbis', '-q:a', '4', '-ac', '1', '-fflags', '+bitexact', '-flags:a', '+bitexact',
                    '-serial_offset', '1', chemin], input=pcm, check=True)


def main(sortie):
    os.makedirs(sortie, exist_ok=True)
    for nom, (synthese, crete) in SONS.items():
        ecrire(os.path.join(sortie, nom + '.ogg'), synthese(), crete)
        print(nom)


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ICI, '..', 'files', 'sounds', 'ambience'))
