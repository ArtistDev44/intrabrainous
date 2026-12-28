#!/usr/bin/env python3
"""Tire les images du site des enregistrements de recordings/ (non commités).

Une image par (vidéo, seconde, recadrage). Le recadrage écarte l'interface et le
texte de test ; aucune retouche ni agrandissement. Demande ffmpeg et Pillow.

Usage : python3 site/tools/build_captures.py
"""
import io
import subprocess
from pathlib import Path

from PIL import Image

SITE = Path(__file__).resolve().parent.parent
VIDEOS = SITE.parent / 'recordings'
OUT = SITE / 'src' / 'assets' / 'screenshots'

# nom de sortie : (vidéo, seconde, gauche, haut, largeur, hauteur)
CROPS = {
    'bandeau': ('rendu2', 19.0, 500, 180, 1420, 710),             # la horde (fond du héros)
    'quarantaine-01': ('rendu2', 16.5, 460, 130, 1460, 821),  # tirs dans la horde
    'antidote-01': ('demo', 63.5, 450, 180, 1470, 827),       # la route à la lampe
    'galerie-01': ('rendu2', 23.3, 460, 130, 1460, 821),      # explosion
    'galerie-02': ('rendu2', 32.0, 500, 250, 1280, 720),      # corps à corps
    'galerie-03': ('rendu2', 33.5, 500, 250, 1280, 720),      # le gros infecté
    'galerie-04': ('demo', 70.4, 450, 180, 1470, 827),        # visée dans le noir
    'fin': ('rendu2', 29.0, 500, 100, 1420, 799),                # fond du bas de page
}


def frame(video, second):
    png = subprocess.run(
        ['ffmpeg', '-nostdin', '-v', 'error', '-ss', str(second), '-i', str(VIDEOS / f'{video}.mp4'),
         '-frames:v', '1', '-f', 'image2pipe', '-c:v', 'png', '-'],
        check=True, capture_output=True,
    ).stdout
    return Image.open(io.BytesIO(png)).convert('RGB')


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, (video, second, x, y, w, h) in CROPS.items():
        im = frame(video, second)
        assert x + w <= im.width and y + h <= im.height, f'{name}: {im.size}'
        im.crop((x, y, x + w, y + h)).save(OUT / f'{name}.png', optimize=True)


if __name__ == '__main__':
    main()
