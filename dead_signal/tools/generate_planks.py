#!/usr/bin/env python3
"""DEAD SIGNAL : planches clouées sur les portes (scripts/barricade.lua), vues de dessus.

Produit files/textures/world/ds_planks.png et .txt. Dessin original, entièrement calculé ici :
aucun pixel du jeu n'est lu ni copié. Mêmes règles que ds_world : aplats, contour sombre d'un
pixel, aucune transparence partielle. Une planche fait 48x7 px, la largeur d'une porte du jeu.

Usage : generate_planks.py [dossier de sortie]
"""
import os
import random
import sys

from PIL import Image

MOD = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
SORTIE = os.path.join(MOD, 'files', 'textures', 'world')
NOMS = ('ds_plank_1', 'ds_plank_2', 'ds_plank_3')
LARGEUR, HAUTEUR = 48, 7


def rvb(code):
    return tuple(int(code[i:i + 2], 16) for i in (0, 2, 4)) + (255,)


TRAIT, FIBRE, OMBRE, BOIS, CLAIR = map(rvb, ('2a1b0f', '5b3b20', '76502c', '916537', 'ad8250'))
CLOU, REFLET = rvb('34363a'), rvb('b8c0c0')


def planche_de_bois(nom):
    alea = random.Random(nom)
    im = Image.new('RGBA', (LARGEUR, HAUTEUR), (0, 0, 0, 0))
    px = im.load()
    # Bouts sciés de travers : chaque rangée commence et finit à un pixel près.
    bords = [(alea.choice((0, 0, 1)), LARGEUR - alea.choice((0, 0, 1))) for _ in range(HAUTEUR)]
    for y, (debut, fin) in enumerate(bords):
        for x in range(debut, fin):
            px[x, y] = (None, CLAIR, BOIS, BOIS, BOIS, OMBRE, None)[y] or TRAIT
        px[debut, y] = px[fin - 1, y] = TRAIT
    # Fil du bois : traits courts, sombres ou clairs.
    for _ in range(9):
        y, x, long = alea.randrange(2, 5), alea.randrange(2, LARGEUR - 12), alea.randrange(4, 12)
        ton = alea.choice((OMBRE, OMBRE, FIBRE, CLAIR))
        for u in range(x, x + long):
            px[u, y] = ton
    # Un nœud.
    n = alea.randrange(12, LARGEUR - 14)
    for u, v in ((n, 3), (n + 1, 3), (n + 2, 3), (n + 1, 2), (n + 1, 4)):
        px[u, v] = FIBRE
    px[n + 1, 3] = TRAIT
    # Un clou à chaque bout : tête sombre de 2x2 et son reflet.
    for x in (3, LARGEUR - 5):
        for u, v in ((0, 0), (1, 0), (0, 1), (1, 1)):
            px[x + u, 2 + v] = CLOU
        px[x, 2] = REFLET
        px[x, 4] = px[x + 1, 4] = FIBRE
    return im


def planche():
    """(image, texte) : les planches l'une sous l'autre, 1 px d'écart."""
    feuille = Image.new('RGBA', (LARGEUR + 2, len(NOMS) * (HAUTEUR + 1) + 1), (0, 0, 0, 0))
    lignes = []
    for i, nom in enumerate(NOMS):
        y = 1 + i * (HAUTEUR + 1)
        feuille.paste(planche_de_bois(nom), (1, y))
        lignes.append('%s = 1 %d %d %d\n' % (nom, y, LARGEUR, HAUTEUR))
    return feuille, ''.join(lignes)


def main():
    dossier = sys.argv[1] if len(sys.argv) > 1 else SORTIE
    os.makedirs(dossier, exist_ok=True)
    feuille, texte = planche()
    feuille.save(os.path.join(dossier, 'ds_planks.png'), optimize=True)
    with open(os.path.join(dossier, 'ds_planks.txt'), 'w', encoding='utf-8', newline='\n') as f:
        f.write(texte)
    print('ds_planks : %d images, %dx%d' % (len(NOMS), *feuille.size))


if __name__ == '__main__':
    main()
