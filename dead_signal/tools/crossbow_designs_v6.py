#!/usr/bin/env python3
"""Icône d'arbalète vue de dessus, tir à gauche : l'arc en travers et la corde en V la font
reconnaître. Même tracé et même détourage que la v5. RIEN n'est installé.

Usage : crossbow_designs_v6.py SORTIE.png
"""
import sys

from PIL import ImageDraw

import crossbow_designs_v5 as v5
from crossbow_designs_v5 import detourer, masque, rect

C = 13.5                                     # axe de l'arme


def miroir(forme):
    return [(x, 2 * C - y) for x, y in forme]


def arbalete():
    # branche : épaisse à la racine, courbée vers l'arrière, bout recourbé vers l'avant
    branche = [(9, 10), (10, 6.5), (14, 3), (20, 0.8), (26, 0), (29.5, 0), (29.5, 3),
               (25, 3.2), (20, 4.5), (16, 7), (14.5, 11)]
    fut = masque([rect(9, 11, 58, 16)])
    bloc = masque([rect(8, 9, 16, 18)])
    haut = masque([branche])
    bas = masque([miroir(branche)])
    boitier = masque([[(40, 9.5), (52, 9.5), (55, 11), (55, 16), (52, 17.5), (40, 17.5)]])
    crosse = masque([[(56, 11), (68, 11), (74, 7), (84, 7), (84, 20), (74, 20), (68, 16),
                      (56, 16)]])
    return [fut, haut, bas, bloc, boitier, crosse]


def icone(c, k):
    im = detourer(arbalete(), c, k)
    d = ImageDraw.Draw(im)
    for bout in (2, 24):                                     # corde armée, en V
        d.line([(29, bout), (42, 13)], fill=k)
    d.line([(5, 13), (42, 13)], fill=k)                      # carreau
    d.polygon([(0, 13), (7, 9), (6, 13), (7, 17)], fill=k)   # pointe
    for x in (33, 35, 37):                                   # empennage
        d.line([(x, 12), (x + 2, 10)], fill=c)
        d.line([(x, 14), (x + 2, 16)], fill=c)
    d.line([(78, 10), (78, 17)], fill=c)                     # plaque de couche
    return im


if __name__ == '__main__':
    v5.icone = icone
    v5.planche(sys.argv[1])
    print(sys.argv[1])
