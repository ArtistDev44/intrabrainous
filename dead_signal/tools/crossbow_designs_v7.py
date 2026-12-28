#!/usr/bin/env python3
"""Icône d'arbalète à poulies vue de dessus, tir à gauche. RIEN n'est installé.

Usage : crossbow_designs_v7.py SORTIE.png
"""
import math
import sys

from PIL import ImageDraw

import crossbow_designs_v5 as v5
from crossbow_designs_v5 import detourer, masque, rect

C = 13.5


def miroir(forme):
    return [(x, 2 * C - y) for x, y in forme]


def disque(cx, cy, r):
    return [(cx + r * math.cos(a * math.pi / 16), cy + r * math.sin(a * math.pi / 16))
            for a in range(32)]


def arbalete():
    branche = [(9, 9), (15, 4.5), (21, 1.5), (23.5, 5.5), (18, 8), (15, 11.5)]
    fut = masque([rect(10, 11, 58, 16)])
    bloc = masque([[(6, 10.5), (9, 8.5), (16, 8.5), (16, 18.5), (9, 18.5), (6, 16.5)]])
    haut, bas = masque([branche]), masque([miroir(branche)])
    poulies = [masque([disque(24, 4.5, 4.6)]), masque([disque(24, 22.5, 4.6)])]
    boitier = masque([[(40, 9.5), (52, 9.5), (55, 11), (55, 16), (52, 17.5), (40, 17.5)]])
    crosse = masque([[(56, 11), (68, 11), (74, 7), (84, 7), (84, 20), (74, 20), (68, 16),
                      (56, 16)]])
    return [fut, haut, bas, bloc, boitier, crosse] + poulies


def icone(c, k):
    im = detourer(arbalete(), c, k)
    d = ImageDraw.Draw(im)
    d.line([(21, 9), (21, 18)], fill=c)                      # câbles entre les poulies
    d.line([(25, 9), (25, 18)], fill=c)
    for poulie, noix in ((1, 13), (25, 13)):                 # corde armée, en V
        d.line([(25, poulie), (42, noix)], fill=k)
    d.line([(5, 13), (42, 13)], fill=k)                      # carreau
    d.polygon([(0, 13), (6, 10), (5, 13), (6, 16)], fill=k)  # pointe
    for y in (4, 22):                                        # axes des poulies
        d.rectangle([23, y, 24, y + 1], fill=k)
    for x in (34, 36, 38):                                   # empennage
        d.line([(x, 12), (x + 2, 10)], fill=c)
        d.line([(x, 14), (x + 2, 16)], fill=c)
    d.line([(78, 10), (78, 17)], fill=c)
    return im


if __name__ == '__main__':
    v5.icone = icone
    v5.planche(sys.argv[1])
    print(sys.argv[1])
