#!/usr/bin/env python3
"""Recadre les images du site depuis diagnostics/ (hors dépôt) vers src/assets/screenshots/.

QUARANTAINE : captures en jeu. ANTIDOTE : rendus éclairés de la carte.
Jamais de rendu sans lumière : une image doit montrer le jeu tel qu'on le joue.
 Les scènes de horde viennent des captures de test (jeu en marche).
Recadrage 16:9 uniquement, sans retouche ni agrandissement.

Usage : python3 site/tools/build_captures.py
"""
from pathlib import Path

from PIL import Image

SITE = Path(__file__).resolve().parent.parent
DIAG = SITE.parent / 'diagnostics'
OUT = SITE / 'src' / 'assets' / 'screenshots'
JEU = 'playtest_quarantaine/'
CARTE = 'carte/'

# nom de sortie : (source, gauche, haut, largeur) ; hauteur = largeur * 9/16
# Priorité aux scènes avec des infectés proches, sans interface ni texte de test.
CROPS = {
    'quarantaine-01': (JEU + 'at3', 390, 130, 960),   # la porte cède
    'antidote-01': (CARTE + 't4_l1', 0, 560, 1328),   # barrage débordé
    'galerie-01': (JEU + 'at4', 390, 130, 960),       # ils sont entrés
    'galerie-02': (JEU + 'w3', 520, 370, 900),        # la meute dans le brouillard
    'galerie-03': (JEU + 'x2', 420, 300, 860),        # encerclé
    'galerie-04': (CARTE + 't3_l1', 0, 130, 1088),    # poste de secours
    'fin': (JEU + 'm2', 0, 0, 1920),                  # barrage rouge (fond du CTA)
}
# Bande d'ambiance derrière le héros (ratio libre).
BANDEAU = (CARTE + 'lum', 0, 500, 1600, 800)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, (src, x, y, w) in CROPS.items():
        im = Image.open(DIAG / f'{src}.png').convert('RGB')
        h = round(w * 9 / 16)
        assert x + w <= im.width and y + h <= im.height, f'{name}: {im.size}'
        im.crop((x, y, x + w, y + h)).save(OUT / f'{name}.png', optimize=True)
    src, x, y, w, h = BANDEAU
    im = Image.open(DIAG / f'{src}.png').convert('RGB')
    im.crop((x, y, x + w, y + h)).save(OUT / 'bandeau.png', optimize=True)


if __name__ == '__main__':
    main()
