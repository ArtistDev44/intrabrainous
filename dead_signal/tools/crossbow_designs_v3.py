#!/usr/bin/env python3
"""Trois variantes d'icône pour l'arbalète tactique, de détail intermédiaire. RIEN n'est
installé. Usage : crossbow_designs_v3.py SORTIE.png"""
import sys

from PIL import Image, ImageDraw, ImageFont

import generate_crossbow as base
from generate_crossbow import rvb
from crossbow_designs import FOND, TEINTES, agrandir, icones_du_jeu, toile


def crosse(d, c, k, y):
    """Crosse télescopique et poignée pistolet, communes aux trois."""
    d.line([(58, y), (70, y)], fill=c)                                            # tube
    d.line([(63, y + 3), (70, y + 3)], fill=c)
    d.line([(70, y - 2), (83, y - 3), (83, y + 9), (79, y + 9), (75, y + 5), (70, y + 5),
            (70, y - 2)], fill=c)
    d.line([(80, y - 1), (80, y + 7)], fill=k)
    d.line([(52, y + 4), (55, y + 12), (60, y + 12), (58, y + 4), (63, y + 3)], fill=c)
    d.line([(46, y + 4), (47, y + 8), (53, y + 8)], fill=c)                       # pontet


def lunette(d, c, k, y):
    d.rectangle([43, y, 58, y + 3], outline=c)
    d.rectangle([40, y - 1, 43, y + 4], outline=c)
    d.rectangle([58, y - 1, 61, y + 4], outline=c)
    d.line([(47, y + 4), (47, y + 5)], fill=c)
    d.line([(54, y + 4), (54, y + 5)], fill=c)
    d.line([(46, y + 1), (55, y + 1)], fill=k)


def icone_g(c, k):
    """Grand arc en demi-lune à l'avant, comme A, avec les accessoires tactiques de E."""
    im, d = toile(85, 29)
    for y in (lambda v: v, lambda v: 28 - v):
        d.line([(22, y(0)), (15, y(3)), (11, y(8)), (10, y(12))], fill=c)         # branche épaisse
        d.line([(23, y(3)), (18, y(5)), (15, y(9)), (14, y(12))], fill=c)
        d.line([(22, y(0)), (25, y(0)), (26, y(2)), (23, y(3))], fill=c)          # poulie
        d.line([(25, y(1)), (40, y(12))], fill=k)                                 # corde armée
    d.line([(3, 12), (40, 12)], fill=k)                                           # carreau
    d.polygon([(2, 12), (6, 10), (6, 14)], outline=k)
    d.line([(6, 14), (59, 14), (62, 15)], fill=c)                                 # fût
    d.line([(6, 14), (6, 18), (52, 18)], fill=c)
    crosse(d, c, k, 14)
    lunette(d, c, k, 7)
    return im


def icone_h(c, k):
    """Arc large à poulies et corde en V bien ouverte, comme B."""
    im, d = toile(85, 29)
    for y in (lambda v: v, lambda v: 28 - v):
        d.line([(9, y(12)), (10, y(7)), (15, y(3)), (27, y(1))], fill=c)
        d.line([(13, y(12)), (14, y(9)), (18, y(6)), (27, y(4))], fill=c)
        d.ellipse([27, min(y(0), y(5)), 32, max(y(0), y(5))], outline=c)
        d.line([(31, y(1)), (48, y(13))], fill=k)
    d.line([(3, 13), (48, 13)], fill=k)
    d.line([(3, 13), (6, 11)], fill=k)
    d.line([(3, 13), (6, 15)], fill=k)
    d.line([(10, 15), (59, 15), (62, 14)], fill=c)
    d.line([(10, 15), (10, 18), (52, 18)], fill=c)
    crosse(d, c, k, 14)
    lunette(d, c, k, 7)
    return im


def icone_i(c, k):
    """Arc recourbé de chasse (D) sur fût à fentes et crosse tactique."""
    im, d = toile(85, 29)
    d.line([(8, 14), (2, 14), (1, 15), (1, 17), (2, 18), (8, 18)], fill=c)        # étrier
    for y in (lambda v: v, lambda v: 28 - v):
        # Branche qui part vers l'arrière et se retrousse à la pointe.
        d.line([(9, y(12)), (12, y(7)), (18, y(3)), (26, y(2)), (29, y(0)), (31, y(1))], fill=c)
        d.line([(13, y(12)), (16, y(8)), (20, y(6)), (27, y(5)), (31, y(1))], fill=c)
        d.line([(30, y(2)), (44, y(13))], fill=k)
    d.line([(9, 13), (44, 13)], fill=k)
    d.line([(9, 12), (59, 12), (62, 14)], fill=c)
    d.line([(9, 12), (9, 19), (52, 18)], fill=c)
    for x in (17, 27, 37):
        d.rectangle([x, 14, x + 6, 16], outline=c)
    crosse(d, c, k, 14)
    lunette(d, c, k, 5)
    return im


RANGEES = [('Actuelle (dans le mod)', base.icone),
           ('G - Arc en demi-lune', icone_g),
           ('H - Arc large, corde en V', icone_h),
           ('I - Arc recourbé, fût à fentes', icone_i)]


def planche(sortie):
    pas = 222
    jeu = list(icones_du_jeu())
    image = Image.new('RGBA', (1180, pas * len(RANGEES) + 190), rvb('17150f'))
    d = ImageDraw.Draw(image)
    police = ImageFont.truetype('DejaVuSans.ttf', 17)

    def case(x, y, w, h, fond, contenu, n):
        d.rectangle([x, y, x + w - 1, y + h - 1], fill=fond)
        grand = agrandir(contenu, n)
        image.alpha_composite(grand, (x + (w - grand.width) // 2, y + (h - grand.height) // 2))

    for i, (titre, icone) in enumerate(RANGEES):
        y = 6 + i * pas
        d.text((12, y), titre, fill=rvb('dbe594'), font=police)
        case(12, y + 28, 530, 188, FOND, icone(*TEINTES[0]), 6)
        for j, teinte in enumerate(TEINTES):
            fond = FOND if j == 0 else rvb('2a2a22')
            case(556 + j * 206, y + 28, 200, 70, fond, icone(*teinte), 1)
            case(556 + j * 206, y + 104, 200, 112, fond, icone(*teinte), 2)
    y = pas * len(RANGEES) + 6
    d.text((12, y), 'Icônes du jeu : taille réelle puis x4', fill='white', font=police)
    for j, (nom, icone) in enumerate(jeu[:2]):
        case(12 + j * 584, y + 26, 120, 130, FOND, icone, 1)
        case(138 + j * 584, y + 26, 446, 130, FOND, icone, 4)
        d.text((12 + j * 584, y + 160), nom, fill='white', font=police)
    image.save(sortie)


if __name__ == '__main__':
    planche(sys.argv[1])
