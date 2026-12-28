#!/usr/bin/env python3
"""Trois viseurs de remplacement sur l'icône d'origine de l'arbalète. Le reste du dessin vient
tel quel de generate_crossbow.py. RIEN n'est installé.

Usage : crossbow_viseurs.py SORTIE.png
"""
import sys

from PIL import Image, ImageDraw, ImageFont

import generate_crossbow as base
from generate_crossbow import VIDE, _boite, _droite, _forme, rvb
from crossbow_designs import FOND, TEINTES, agrandir


def reflex(d, c, k, ox, oy):
    """A : viseur ouvert, bas, une vitre inclinée."""
    _boite(d, 36, 11, 47, 12, ox, oy, fill=c)
    _droite(d, [(37, 11), (46, 11)], ox, oy, fill=k)
    _droite(d, [(37, 10), (38, 6), (40, 5), (41, 6), (40, 10)], ox, oy, fill=k)      # vitre
    _droite(d, [(41, 10), (43, 8), (46, 8), (47, 10)], ox, oy, fill=c)              # boîtier
    d.point((39 + ox, 8 + oy), fill=k)


def lunette(d, c, k, ox, oy):
    """B : lunette courte sur deux colliers."""
    _boite(d, 37, 6, 48, 9, ox, oy, fill=VIDE, outline=c)
    _boite(d, 34, 5, 37, 10, ox, oy, fill=VIDE, outline=c)                          # objectif
    _boite(d, 48, 6, 50, 9, ox, oy, fill=VIDE, outline=c)                           # oculaire
    _droite(d, [(38, 6), (47, 6)], ox, oy, fill=k)
    _droite(d, [(35, 5), (36, 5)], ox, oy, fill=k)
    _droite(d, [(42, 4), (43, 4), (43, 5), (42, 5)], ox, oy, fill=c)                # tourelle
    for x in (39, 45):
        _boite(d, x, 10, x + 1, 12, ox, oy, fill=c)
    _droite(d, [(37, 12), (48, 12)], ox, oy, fill=k)


def mire(d, c, k, ox, oy):
    """C : hausse et guidon mécaniques, très discrets."""
    _droite(d, [(36, 12), (48, 12)], ox, oy, fill=c)                                # rail
    for x in (38, 41, 44):
        d.point((x + ox, 11 + oy), fill=k)
    _forme(d, [(45, 11), (45, 8), (48, 8), (48, 11)], ox, oy, fill=VIDE, outline=c)  # hausse
    d.point([(46 + ox, 8 + oy), (47 + ox, 8 + oy)], fill=VIDE)
    d.point([(45 + ox, 7 + oy), (48 + ox, 7 + oy)], fill=k)
    _droite(d, [(36, 11), (36, 8)], ox, oy, fill=k)                                 # guidon
    _droite(d, [(35, 11), (37, 11)], ox, oy, fill=c)


def deux_ergots(d, c, k, ox, oy):
    """C1 : deux ergots de deux pixels, sans rail."""
    for x in (37, 47):
        _droite(d, [(x, 12), (x, 11)], ox, oy, fill=c)
        d.point((x + ox, 10 + oy), fill=k)


def cran(d, c, k, ox, oy):
    """C2 : un seul cran de hausse à l'arrière."""
    _droite(d, [(45, 12), (48, 12)], ox, oy, fill=c)
    d.point([(45 + ox, 11 + oy), (48 + ox, 11 + oy)], fill=k)


def guidon(d, c, k, ox, oy):
    """C3 : un seul guidon à l'avant du boîtier."""
    _droite(d, [(37, 12), (37, 10)], ox, oy, fill=c)
    d.point((37 + ox, 9 + oy), fill=k)


CHOIX = [('C (référence)', mire), ('C1 - Deux ergots', deux_ergots),
         ('C2 - Cran arrière seul', cran), ('C3 - Guidon avant seul', guidon)]


def icone(viseur, c, k):
    im = Image.new('RGBA', base.VIGNETTE, VIDE)
    d = ImageDraw.Draw(im)
    for piece in base.PIECES:
        (viseur if piece is base._viseur else piece)(d, c, k, *base.MARGE)
    return im


def planche(sortie):
    w, h = base.VIGNETTE
    image = Image.new('RGBA', (w * 8 + w * 3 + 36, len(CHOIX) * (h * 8 + 34) + 8), rvb('17150f'))
    d = ImageDraw.Draw(image)
    police = ImageFont.truetype('DejaVuSans.ttf', 17)
    for i, (titre, viseur) in enumerate(CHOIX):
        y = 8 + i * (h * 8 + 34)
        d.text((12, y), titre, fill=rvb('dbe594'), font=police)
        for x, n, t in ((12, 8, TEINTES[0]), (24 + w * 8, 3, TEINTES[0])):
            fond = Image.new('RGBA', (w * n, h * n), FOND)
            fond.alpha_composite(agrandir(icone(viseur, *t), n))
            image.alpha_composite(fond, (x, y + 24))
    image.save(sortie)


if __name__ == '__main__':
    planche(sys.argv[1])
    print(sys.argv[1])
