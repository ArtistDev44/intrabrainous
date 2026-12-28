#!/usr/bin/env python3
"""Trois variantes sobres pour chacun des dix accessoires montés sur l'icône de l'arbalète.
Chacune reste dans l'encombrement de la pièce qu'elle remplace. RIEN n'est installé.

Usage : crossbow_accessoires.py SORTIE      (écrit SORTIE_1.png et SORTIE_2.png)
"""
import sys

from PIL import Image, ImageDraw, ImageFont

import generate_crossbow as base
from generate_crossbow import (MIROIRS, VIDE, _boite, _branches, _carreau, _corde, _crosse,
                               _droite, _forme, _poulies, _rond, _tige, rvb)
from crossbow_designs import FOND, agrandir


def L(d, col, o, *pts):
    _droite(d, list(pts), *o, fill=col)


def R(d, col, o, x0, y0, x1, y1):
    _boite(d, x0, y0, x1, y1, *o, fill=col)


def P(d, col, o, *pts):
    _forme(d, list(pts), *o, fill=VIDE, outline=col)


def paires(y0, y1, y):
    return sorted((y(y0), y(y1)))


# --- Point rouge ----------------------------------------------------------------------------
def reddot_a(d, c, k, *o):
    L(d, c, o, (37, 12), (48, 12))
    L(d, k, o, (39, 11), (46, 11))
    L(d, c, o, (39, 10), (39, 7), (41, 5), (44, 5), (46, 7), (46, 10))
    R(d, k, o, 42, 8, 43, 9)


def reddot_b(d, c, k, *o):
    L(d, c, o, (38, 12), (48, 12))
    L(d, c, o, (39, 11), (39, 7), (42, 5), (43, 6), (41, 11))
    L(d, k, o, (40, 7), (42, 5))
    P(d, c, o, (44, 9), (47, 9), (47, 11), (44, 11))
    L(d, k, o, (45, 9), (46, 9))


def reddot_c(d, c, k, *o):
    P(d, c, o, (39, 7), (46, 7), (46, 11), (39, 11))
    L(d, k, o, (39, 8), (39, 10))
    L(d, k, o, (42, 6), (43, 6))
    R(d, k, o, 42, 9, 43, 9)
    L(d, c, o, (40, 12), (45, 12))


# --- Lunette --------------------------------------------------------------------------------
def anneaux(d, c, o, *xs):
    for x in xs:
        R(d, c, o, x, 10, x + 1, 12)


def scope_a(d, c, k, *o):
    P(d, c, o, (37, 6), (49, 6), (49, 9), (37, 9))
    P(d, c, o, (34, 5), (37, 5), (37, 10), (34, 10))
    L(d, k, o, (38, 7), (47, 7))
    L(d, k, o, (42, 4), (43, 4))
    L(d, c, o, (42, 5), (43, 5))
    anneaux(d, c, o, 39, 45)


def scope_b(d, c, k, *o):
    P(d, c, o, (38, 7), (47, 7), (47, 9), (38, 9))
    P(d, c, o, (35, 6), (38, 6), (38, 10), (35, 10))
    P(d, c, o, (47, 6), (50, 6), (50, 10), (47, 10))
    L(d, k, o, (39, 7), (46, 7))
    L(d, k, o, (35, 7), (35, 9))
    anneaux(d, c, o, 40, 44)


def scope_c(d, c, k, *o):
    P(d, c, o, (38, 12), (38, 8), (40, 6), (47, 6), (49, 8), (49, 12))
    L(d, k, o, (41, 6), (46, 6))
    L(d, k, o, (38, 8), (38, 10))
    R(d, k, o, 43, 4, 44, 5)
    L(d, c, o, (40, 10), (47, 10))


# --- Corde renforcée ------------------------------------------------------------------------
def double_corde(d, c, k, o):
    for y in MIROIRS:
        L(d, c, o, (27, y(3)), (38, y(14)))
        L(d, k, o, (28, y(3)), (39, y(14)))


def string_a(d, c, k, *o):
    double_corde(d, c, k, o)
    P(d, c, o, (37, 13), (40, 13), (40, 16), (37, 16))
    R(d, k, o, 38, 14, 39, 15)


def string_b(d, c, k, *o):
    double_corde(d, c, k, o)
    for y in MIROIRS:
        for x, v in ((31, 7), (34, 10)):
            L(d, k, o, (x + 1, y(v - 1)), (x - 1, y(v + 1)))


def string_c(d, c, k, *o):
    for y in MIROIRS:
        L(d, k, o, (27, y(3)), (38, y(14)))
        h, b = paires(3, 4, y)
        R(d, k, o, 26, h, 27, b)
        L(d, c, o, (34, y(12)), (38, y(12)))
        L(d, k, o, (33, y(10)), (35, y(8)))
    R(d, k, o, 37, 13, 38, 16)


# --- Amortisseurs ---------------------------------------------------------------------------
def dampers_a(d, c, k, *o):
    for y in MIROIRS:
        h, b = paires(6, 9, y)
        P(d, c, o, (17, h), (21, h), (21, b), (17, b))
        R(d, k, o, 18, h + 1, 20, b - 1)


def dampers_b(d, c, k, *o):
    for y in MIROIRS:
        L(d, c, o, (33, y(12)), (33, y(9)))
        h, b = paires(6, 9, y)
        P(d, c, o, (31, h), (35, h), (35, b), (31, b))
        L(d, k, o, (32, y(7)), (34, y(7)))


def dampers_c(d, c, k, *o):
    for y in MIROIRS:
        for x, v in ((17, 6), (20, 4)):
            L(d, k, o, (x, y(v)), (x + 2, y(v + 2)))
            L(d, c, o, (x + 1, y(v)), (x + 3, y(v + 2)))


# --- Branches à cames -----------------------------------------------------------------------
def cam_a(d, c, k, *o):
    _branches(d, c, k, *o)
    for h in (0, 22):
        _rond(d, 23, h, 30, h + 7, *o, fill=VIDE, outline=c)
        R(d, k, o, 26, h + 3, 27, h + 4)
        L(d, k, o, (25, h + 1), (28, h + 1))
    L(d, k, o, (26, 8), (26, 21))


def cam_b(d, c, k, *o):
    _branches(d, c, k, *o)
    for h in (1, 22):
        _rond(d, 22, h, 31, h + 6, *o, fill=VIDE, outline=c)
        L(d, k, o, (24, h + 3), (29, h + 3))
        R(d, k, o, 24, h + 2, 25, h + 4)
    L(d, c, o, (27, 8), (27, 21))


def cam_c(d, c, k, *o):
    _branches(d, c, k, *o)
    for h in (0, 22):
        _rond(d, 23, h, 30, h + 7, *o, fill=VIDE, outline=c)
        _rond(d, 25, h + 2, 28, h + 5, *o, outline=k)
    for x in (25, 28):
        L(d, c, o, (x, 8), (x, 21))


# --- Branches composites --------------------------------------------------------------------
def fond_compo(d, c, k, o):
    _branches(d, c, k, *o)
    _poulies(d, c, k, *o)


def compo_a(d, c, k, *o):
    fond_compo(d, c, k, o)
    for y in MIROIRS:
        L(d, k, o, (10, y(11)), (13, y(6)), (18, y(2)), (23, y(0)))
        L(d, c, o, (13, y(8)), (16, y(11)))
        L(d, c, o, (19, y(1)), (21, y(6)))


def compo_b(d, c, k, *o):
    fond_compo(d, c, k, o)
    for y in MIROIRS:
        L(d, k, o, (13, y(11)), (16, y(6)), (20, y(4)), (24, y(3)))
        for x in (21, 23):
            L(d, c, o, (x, y(1)), (x, y(7)))


def compo_c(d, c, k, *o):
    fond_compo(d, c, k, o)
    for y in MIROIRS:
        L(d, c, o, (11, y(12)), (14, y(6)), (19, y(3)), (24, y(1)))
        L(d, k, o, (14, y(11)), (17, y(7)), (21, y(5)), (24, y(4)))
        P(d, k, o, (13, y(9)), (15, y(7)), (18, y(9)), (16, y(11)))


# --- Crosse rembourrée ----------------------------------------------------------------------
def plaque(d, c, k, o):
    P(d, c, o, (68, 12), (70, 13), (70, 24), (68, 25))
    for y in (15, 18, 21):
        L(d, k, o, (68, y), (70, y))


def padded_a(d, c, k, *o):
    _crosse(d, c, k, *o)
    plaque(d, c, k, o)


def padded_b(d, c, k, *o):
    _tige(d, c, k, *o)
    P(d, c, o, (58, 12), (66, 11), (68, 13), (68, 24), (63, 24), (58, 18))
    P(d, c, o, (58, 11), (59, 9), (64, 9), (65, 11))
    L(d, k, o, (60, 9), (63, 9))
    for x in (64, 66):
        L(d, k, o, (x, 14), (x, 22))


def padded_c(d, c, k, *o):
    _crosse(d, c, k, *o)
    P(d, c, o, (54, 11), (56, 8), (63, 8), (65, 11))
    for x in (58, 61):
        L(d, k, o, (x, 9), (x, 10))
    L(d, k, o, (68, 13), (68, 24))


# --- Crosse ajourée -------------------------------------------------------------------------
def skeleton_a(d, c, k, *o):
    _tige(d, c, k, *o)
    L(d, c, o, (58, 14), (67, 11), (67, 24), (64, 24), (58, 17))
    L(d, k, o, (65, 13), (65, 22))
    L(d, c, o, (60, 16), (65, 16))


def skeleton_b(d, c, k, *o):
    _tige(d, c, k, *o)
    L(d, c, o, (58, 14), (66, 13))
    L(d, c, o, (58, 17), (66, 22))
    P(d, c, o, (66, 11), (68, 11), (68, 24), (66, 24))
    L(d, k, o, (67, 13), (67, 22))


def skeleton_c(d, c, k, *o):
    _tige(d, c, k, *o)
    P(d, c, o, (58, 12), (67, 11), (67, 24), (63, 24), (58, 18))
    P(d, c, o, (60, 15), (65, 14), (65, 21))
    L(d, k, o, (59, 12), (65, 11))
    L(d, k, o, (67, 14), (67, 21))


# --- Pointes de chasse ----------------------------------------------------------------------
def plumes(d, c, k, o):
    _forme(d, [(29, 13), (31, 11), (35, 11), (34, 13)], *o, fill=k, outline=c)


def broad_a(d, c, k, *o):
    _forme(d, [(-2, 14), (6, 10), (4, 13), (7, 14), (4, 15), (6, 18)], *o, fill=c, outline=k)
    L(d, k, o, (6, 14), (34, 14))
    plumes(d, c, k, o)


def broad_b(d, c, k, *o):
    L(d, k, o, (8, 10), (0, 14), (8, 18))
    L(d, c, o, (8, 10), (6, 14), (8, 18))
    L(d, k, o, (0, 14), (34, 14))
    plumes(d, c, k, o)


def broad_c(d, c, k, *o):
    _carreau(d, c, k, *o)
    L(d, k, o, (7, 11), (10, 14), (7, 17))
    R(d, k, o, 1, 14, 5, 14)
    plumes(d, c, k, o)


# --- Carreaux d'acier -----------------------------------------------------------------------
def steel_a(d, c, k, *o):
    _carreau(d, c, k, *o)
    L(d, k, o, (6, 13), (34, 13))
    R(d, c, o, 18, 12, 19, 16)
    plumes(d, c, k, o)


def steel_b(d, c, k, *o):
    _forme(d, [(0, 14), (3, 12), (7, 13), (7, 15), (3, 16)], *o, fill=k, outline=c)
    L(d, k, o, (7, 14), (34, 14))
    for x in (13, 21):
        R(d, k, o, x, 12, x + 1, 16)
    plumes(d, c, k, o)


def steel_c(d, c, k, *o):
    P(d, k, o, (0, 14), (3, 12), (10, 12), (10, 16), (3, 16))
    L(d, c, o, (4, 14), (9, 14))
    L(d, k, o, (10, 14), (34, 14))
    L(d, c, o, (11, 15), (34, 15))
    R(d, k, o, 20, 13, 21, 15)
    plumes(d, c, k, o)


# nom, titre, variantes (les pièces remplacées restent celles du générateur)
LOTS = [
    ('ds_xbow_reddot', 'Point rouge', (reddot_a, reddot_b, reddot_c)),
    ('ds_xbow_scope', 'Lunette', (scope_a, scope_b, scope_c)),
    ('ds_xbow_heavy_string', 'Corde renforcée', (string_a, string_b, string_c)),
    ('ds_xbow_dampers', 'Amortisseurs', (dampers_a, dampers_b, dampers_c)),
    ('ds_xbow_cam_limbs', 'Branches à cames', (cam_a, cam_b, cam_c)),
    ('ds_xbow_composite_limbs', 'Branches composites', (compo_a, compo_b, compo_c)),
    ('ds_xbow_padded_stock', 'Crosse rembourrée', (padded_a, padded_b, padded_c)),
    ('ds_xbow_skeleton_stock', 'Crosse ajourée', (skeleton_a, skeleton_b, skeleton_c)),
    ('ds_xbow_broadhead', 'Pointes de chasse', (broad_a, broad_b, broad_c)),
    ('ds_xbow_steel_bolts', "Carreaux d'acier", (steel_a, steel_b, steel_c)),
]


def vignette(nom, dessin):
    """Comme generate_crossbow.vignette, avec un autre dessin pour la pièce."""
    remplacees, actuel = base.VIGNETTES[nom]
    base.VIGNETTES[nom] = (remplacees, dessin or actuel)
    try:
        return base.vignette(nom, 'active')
    finally:
        base.VIGNETTES[nom] = (remplacees, actuel)


def planche(lots, sortie):
    w, h, n = base.VIGNETTE[0], base.VIGNETTE[1], 4
    image = Image.new('RGBA', (4 * (w * n + 8) + 8, len(lots) * (h * n + 30) + 8), rvb('17150f'))
    d = ImageDraw.Draw(image)
    police = ImageFont.truetype('DejaVuSans.ttf', 17)
    for i, (nom, titre, variantes) in enumerate(lots):
        y = 8 + i * (h * n + 30)
        for j, (lettre, dessin) in enumerate(zip(('actuel', 'A', 'B', 'C'),
                                                 (None,) + variantes)):
            x = 8 + j * (w * n + 8)
            d.text((x + 4, y), '%s — %s' % (titre, lettre), fill=rvb('dbe594'), font=police)
            fond = Image.new('RGBA', (w * n, h * n), FOND)
            fond.alpha_composite(agrandir(vignette(nom, dessin), n))
            image.alpha_composite(fond, (x, y + 22))
    image.save(sortie)
    print(sortie)


if __name__ == '__main__':
    planche(LOTS[:5], sys.argv[1] + '_1.png')
    planche(LOTS[5:], sys.argv[1] + '_2.png')
