#!/usr/bin/env python3
"""Seconde série de propositions pour l'arbalète, d'après deux références : une arbalète de
chasse camouflée à arc recourbé et une arbalète tactique noire à poulies. RIEN n'est
installé : le script écrit une planche comparative.

Dessins originaux tracés au trait ; aucun pixel des références, ni marque ni texte.
Icônes de 85x30, les plus grandes dimensions des icônes d'armes du jeu. Les sprites en main
et au sol n'ont pas de viseur : il vient des calques de scripts/crossbow_mods.lua.

Usage : crossbow_designs_v2.py SORTIE.png
"""
import sys

from PIL import Image, ImageDraw, ImageFont

import generate_crossbow as base
from generate_crossbow import PALETTE, rvb
from crossbow_designs import FOND, SOL, TEINTES, agrandir, au_sol, contour, icones_du_jeu, toile

# Matières : camouflage, métal noir, couleurs vives de l'empennage.
CAMO_F, CAMO_V, CAMO_T, CAMO_K = rvb('4d5a30'), rvb('7d7c46'), rvb('b09a6c'), rvb('5c4028')
NOIR, GRIS, REFLET = rvb('2b2d34'), rvb('555b66'), rvb('98a2b0')
FIL, ACIER = PALETTE['s'], PALETTE['M']
ORANGE, VERT = rvb('f08a28'), rvb('a8d850')


def camoufler(im, points):
    """Taches du camouflage, posées seulement sur la matière déjà dessinée."""
    for couleur, x, y in points:
        if 0 <= x < im.width and 0 <= y < im.height and im.getpixel((x, y)) == CAMO_V:
            im.putpixel((x, y), couleur)


def taches(im):
    teintes = (CAMO_F, CAMO_T, CAMO_K)
    camoufler(im, [(teintes[(x * 7 + y * 13) % 3], x, y)
                   for y in range(im.height) for x in range(im.width)
                   if (x * 5 + y * 3 + x * y) % 4 < 2])


# --- D : chasse camouflée, arc recourbé, trois fentes, carquois -------------------------------

def icone_d(c, k):
    im, d = toile(85, 30)
    # Étrier en fil.
    d.line([(13, 11), (4, 11), (0, 15), (1, 17), (13, 15)], fill=c)
    # Arc recourbé : la branche du fond monte, la branche de face descend.
    d.line([(14, 11), (15, 8), (18, 5), (23, 2), (30, 0), (32, 1)], fill=c)
    d.line([(17, 11), (18, 9), (21, 6), (25, 4), (31, 2), (32, 1)], fill=c)
    d.line([(13, 13), (15, 16), (19, 18), (25, 18), (30, 19)], fill=c)
    d.line([(17, 14), (19, 15), (25, 16), (31, 17), (32, 18), (30, 19)], fill=c)
    # Corde armée, des deux poupées à la noix.
    d.line([(31, 1), (35, 3), (45, 7)], fill=k)
    d.line([(31, 18), (37, 13), (45, 9)], fill=k)
    # Carreau posé sur l'arbrier, avec son empennage.
    d.line([(5, 8), (45, 8)], fill=k)
    d.point([(6, 7), (6, 9)], fill=k)
    d.line([(35, 6), (42, 6), (44, 7)], fill=k)
    # Corps ajouré : trois fentes.
    d.line([(12, 10), (57, 10)], fill=c)
    d.line([(14, 16), (24, 15), (45, 14), (46, 15)], fill=c)
    for x0, x1 in ((20, 26), (29, 39), (42, 46)):
        d.rounded_rectangle([x0, 11, x1, 13], radius=1, outline=c)
    # Garde-main, pontet, détente.
    d.line([(27, 15), (28, 17), (39, 17), (40, 14)], fill=c)
    for x in (30, 33, 36):
        d.point((x, 16), fill=k)
    d.line([(46, 14), (47, 18), (52, 18), (53, 14), (57, 14)], fill=c)
    d.line([(50, 14), (50, 15), (49, 16)], fill=k)
    # Crosse pleine avec busc.
    d.line([(57, 10), (60, 12), (63, 9), (68, 8), (84, 9), (83, 20), (81, 21), (66, 17), (62, 16),
            (57, 14)], fill=c)
    d.line([(68, 11), (80, 12)], fill=k)
    d.line([(82, 10), (81, 19)], fill=c)
    # Rail et point rouge.
    d.rectangle([41, 5, 56, 6], outline=c)
    d.line([(52, 7), (56, 7), (56, 9), (48, 9), (48, 7)], fill=c)
    d.rectangle([46, 0, 55, 4], outline=c)
    d.line([(49, 0), (50, 0)], fill=k)
    d.point((48, 2), fill=k)
    # Carquois : trois carreaux, empennage évasé.
    d.line([(12, 16), (11, 19)], fill=c)
    d.line([(17, 16), (16, 19)], fill=c)
    d.rectangle([8, 19, 19, 21], outline=c)
    d.point([(10, 20), (13, 20), (16, 20)], fill=k)
    for x in (10, 14, 18):
        d.line([(x, 22), (x - 2, 29)], fill=c)
        d.line([(x - 2, 24), (x - 3, 28)], fill=k)
        d.point((x, 24), fill=k)
    return im


def dessus_d():
    im, d = toile(29, 27)
    # Étrier.
    d.line([(11, 5), (11, 2), (13, 0), (15, 0), (17, 2), (17, 5)], fill=ACIER)
    # Arc recourbé, épais et camouflé, pointes retournées vers l'avant.
    for dx in (0, 1):
        sens = 1 if dx == 0 else -1
        x = lambda v: v if sens == 1 else 28 - v
        d.polygon([(x(14), 4), (x(9), 5), (x(5), 7), (x(2), 10), (x(1), 13), (x(3), 13),
                   (x(4), 11), (x(6), 9), (x(10), 7), (x(14), 7)], fill=CAMO_V)
        d.point([(x(0), 12), (x(0), 11)], fill=NOIR)
    taches(im)
    # Corde en V jusqu'à la noix.
    d.line([(1, 13), (14, 17), (27, 13)], fill=FIL)
    # Arbrier et crosse pleine.
    d.rectangle([12, 4, 16, 19], fill=CAMO_V)
    d.polygon([(12, 19), (16, 19), (18, 26), (10, 26)], fill=CAMO_V)
    taches(im)
    d.line([(10, 26), (18, 26)], fill=NOIR)
    # Carreau et empennage orange, rail nu.
    d.line([(14, 2), (14, 15)], fill=NOIR)
    d.point((14, 2), fill=REFLET)
    d.line([(13, 12), (13, 15)], fill=ORANGE)
    d.line([(15, 12), (15, 15)], fill=ORANGE)
    d.rectangle([13, 16, 15, 19], fill=NOIR)
    # Carquois sous l'arc, à gauche du fût : trois carreaux à empennage orange.
    d.line([(3, 18), (11, 18)], fill=NOIR)
    for x in (3, 7, 11):
        d.line([(x, 19), (x, 23)], fill=ORANGE)
    return contour(im)


# --- E : tactique noire à poulies -------------------------------------------------------------

def icone_e(c, k):
    im, d = toile(85, 30)
    # Étrier et ses deux butées.
    d.line([(8, 14), (3, 13), (1, 15), (1, 19), (3, 21), (8, 18)], fill=c)
    d.rectangle([0, 16, 2, 18], outline=k)
    # Branches doubles fendues, en haut et en bas.
    for haut, dy in ((True, 0), (False, 0)):
        y = (lambda v: v) if haut else (lambda v: 29 - v)
        d.line([(10, y(12)), (14, y(7)), (21, y(4)), (28, y(3))], fill=c)
        d.line([(11, y(13)), (15, y(9)), (21, y(6)), (28, y(5))], fill=c)
        d.line([(15, y(12)), (19, y(9)), (28, y(7))], fill=c)
        # Poulie au bout des branches.
        d.ellipse([27, y(0) if haut else y(8), 35, y(8) if haut else y(0)], outline=c)
        d.ellipse([29, y(2) if haut else y(6), 33, y(6) if haut else y(2)], outline=c)
        d.point((31, y(4)), fill=k)
    # Corde et câbles.
    d.line([(31, 0), (61, 9)], fill=k)
    d.line([(31, 29), (61, 12)], fill=k)
    d.line([(31, 8), (31, 21)], fill=k)
    d.line([(33, 7), (20, 20)], fill=k)
    # Rail ajouré et carreau.
    d.line([(4, 11), (44, 11)], fill=k)
    d.line([(6, 13), (64, 12), (66, 14)], fill=c)
    d.line([(8, 18), (50, 18)], fill=c)
    d.line([(8, 13), (8, 18)], fill=c)
    for x in range(12, 50, 4):
        d.line([(x + 1, 14), (x, 16)], fill=c)
    for x in range(36, 49, 3):
        d.point((x, 19), fill=c)
    # Poignée avant et poignée pistolet.
    d.line([(38, 20), (40, 23), (49, 23), (50, 19)], fill=c)
    d.line([(51, 18), (52, 21), (56, 21), (57, 18)], fill=c)
    d.line([(54, 18), (53, 20)], fill=k)
    d.line([(57, 18), (59, 27), (64, 27), (63, 18), (66, 14)], fill=c)
    d.line([(60, 21), (62, 21)], fill=k)
    d.line([(60, 24), (63, 24)], fill=k)
    # Crosse télescopique : tube puis sabot.
    d.line([(64, 12), (71, 12)], fill=c)
    d.line([(66, 15), (71, 15)], fill=c)
    d.line([(71, 11), (84, 9), (84, 23), (80, 23), (76, 17), (71, 17), (71, 11)], fill=c)
    d.line([(81, 11), (81, 21)], fill=k)
    d.line([(74, 14), (78, 14)], fill=k)
    # Lunette sur ses deux colliers.
    d.rectangle([43, 3, 62, 6], outline=c)
    d.rectangle([40, 2, 44, 7], outline=c)
    d.rectangle([61, 2, 65, 7], outline=c)
    d.rectangle([51, 0, 54, 2], outline=c)
    d.line([(47, 7), (47, 11)], fill=c)
    d.line([(57, 7), (57, 11)], fill=c)
    d.line([(45, 10), (64, 10)], fill=c)
    return im


def dessus_e():
    im, d = toile(29, 27)
    d.line([(11, 4), (11, 1), (13, 0), (15, 0), (17, 1), (17, 4)], fill=GRIS)
    for x in (lambda v: v, lambda v: 28 - v):
        # Deux lames séparées par un jour.
        d.line([(x(12), 4), (x(7), 5), (x(3), 8), (x(2), 10)], fill=REFLET)
        d.line([(x(12), 8), (x(8), 8), (x(5), 10), (x(4), 11)], fill=GRIS)
        # Poulie.
        d.ellipse([min(x(0), x(5)), 9, max(x(0), x(5)), 14], fill=ACIER, outline=NOIR)
        d.point((x(2), 11), fill=NOIR)
        d.point((x(3), 12), fill=ORANGE)
    d.line([(3, 9), (25, 9)], fill=REFLET)                     # câble
    d.line([(2, 14), (14, 18), (26, 14)], fill=FIL)            # corde
    d.rectangle([12, 3, 16, 19], fill=NOIR)
    for y in range(5, 17, 3):
        d.point([(12, y), (16, y)], fill=REFLET)
    d.line([(14, 2), (14, 16)], fill=ACIER)
    d.line([(14, 12), (14, 16)], fill=ORANGE)
    d.rectangle([13, 17, 15, 19], fill=GRIS)
    d.line([(17, 19), (19, 21)], fill=GRIS, width=2)           # poignée pistolet
    d.line([(14, 20), (14, 23)], fill=ACIER)                   # tube télescopique
    d.rectangle([11, 23, 17, 26], fill=NOIR)
    d.line([(12, 24), (16, 24)], fill=GRIS)
    return contour(im)


# --- F : mélange, arc camouflé recourbé à poulies sur fût noir --------------------------------

def icone_f(c, k):
    im, d = toile(85, 30)
    d.line([(11, 11), (3, 11), (0, 15), (1, 17), (11, 16)], fill=c)
    # Arc recourbé large, terminé par deux poulies.
    for y in (lambda v: v, lambda v: 27 - v):
        d.line([(12, y(11)), (14, y(7)), (18, y(4)), (24, y(2)), (28, y(2))], fill=c)
        d.line([(16, y(11)), (18, y(8)), (22, y(6)), (28, y(5))], fill=c)
        d.ellipse([28, min(y(0), y(6)), 34, max(y(0), y(6))], outline=c)
        d.point((31, y(3)), fill=k)
    d.line([(31, 0), (48, 8)], fill=k)
    d.line([(31, 27), (48, 10)], fill=k)
    d.line([(31, 6), (31, 21)], fill=k)
    d.line([(4, 9), (48, 9)], fill=k)
    d.point([(5, 8), (5, 10)], fill=k)
    d.line([(37, 7), (44, 7), (46, 8)], fill=k)
    # Corps à trois fentes.
    d.line([(10, 11), (62, 11), (64, 13)], fill=c)
    d.line([(10, 17), (47, 17)], fill=c)
    for x0, x1 in ((18, 25), (28, 36), (39, 45)):
        d.rounded_rectangle([x0, 13, x1, 15], radius=1, outline=c)
    d.line([(47, 17), (48, 20), (53, 20), (54, 17)], fill=c)
    d.line([(51, 17), (50, 19)], fill=k)
    # Poignée pistolet et crosse télescopique.
    d.line([(54, 17), (56, 26), (61, 26), (60, 17), (64, 13)], fill=c)
    d.line([(62, 12), (71, 12)], fill=c)
    d.line([(63, 15), (71, 15)], fill=c)
    d.line([(71, 10), (84, 9), (84, 22), (80, 22), (76, 17), (71, 17), (71, 10)], fill=c)
    d.line([(81, 11), (81, 20)], fill=k)
    # Point rouge.
    d.rectangle([44, 5, 59, 6], outline=c)
    d.line([(50, 7), (50, 10)], fill=c)
    d.line([(56, 7), (56, 10)], fill=c)
    d.rectangle([49, 0, 58, 4], outline=c)
    d.point((51, 2), fill=k)
    # Carquois sous l'avant.
    d.rectangle([8, 19, 19, 21], outline=c)
    d.line([(12, 17), (12, 18)], fill=c)
    d.line([(16, 17), (16, 18)], fill=c)
    for x in (10, 14, 18):
        d.line([(x, 22), (x - 2, 29)], fill=c)
        d.line([(x - 2, 25), (x - 3, 28)], fill=k)
    return im


def dessus_f():
    im, d = toile(29, 27)
    d.line([(11, 4), (11, 2), (13, 0), (15, 0), (17, 2), (17, 4)], fill=ACIER)
    for x in (lambda v: v, lambda v: 28 - v):
        d.polygon([(x(14), 3), (x(8), 4), (x(4), 7), (x(2), 10), (x(4), 11), (x(6), 8),
                   (x(9), 7), (x(14), 6)], fill=CAMO_V)
    taches(im)
    for x in (lambda v: v, lambda v: 28 - v):
        d.ellipse([min(x(0), x(5)), 9, max(x(0), x(5)), 14], fill=NOIR, outline=NOIR)
        d.ellipse([min(x(1), x(4)), 10, max(x(1), x(4)), 13], outline=REFLET)
        d.point((x(2), 11), fill=ORANGE)
    d.line([(2, 14), (14, 17), (26, 14)], fill=FIL)
    d.rectangle([12, 3, 16, 19], fill=CAMO_V)
    taches(im)
    d.line([(14, 2), (14, 15)], fill=NOIR)
    d.point((14, 2), fill=REFLET)
    d.line([(13, 12), (13, 15)], fill=VERT)
    d.line([(15, 12), (15, 15)], fill=ORANGE)
    d.rectangle([13, 16, 15, 19], fill=NOIR)
    d.line([(17, 19), (19, 21)], fill=NOIR, width=2)
    d.line([(14, 20), (14, 23)], fill=ACIER)
    d.rectangle([11, 23, 17, 26], fill=NOIR)
    d.line([(12, 24), (16, 24)], fill=GRIS)
    d.line([(3, 18), (11, 18)], fill=NOIR)
    for x in (3, 7, 11):
        d.line([(x, 19), (x, 23)], fill=ORANGE)
    return contour(im)


# (titre, icône, vue de dessus, point du viseur dans la vue, accessoire montré)
DESSINS = [
    ('D - Chasse camouflée : arc recourbé, trois fentes, carquois (photo 1)',
     icone_d, dessus_d, (14, 14), 'ds_xbow_reddot'),
    ('E - Tactique noire : branches fendues, poulies, crosse télescopique (photo 2)',
     icone_e, dessus_e, (14, 14), 'ds_xbow_scope'),
    ('F - Mélange : arc camouflé à poulies, fût à fentes, crosse tactique',
     icone_f, dessus_f, (14, 14), 'ds_xbow_reddot'),
]


def avec_viseur(vue, point, nom):
    """La vue en main avec le calque de l'accessoire posé sur son point de visée."""
    calque = dict(base.calques())[nom]
    vx, vy = base.ANCRES['viseur']
    im = vue.copy()
    im.alpha_composite(calque, (point[0] - vx, point[1] - vy))
    return im


def planche(sortie):
    pas = 290
    jeu = list(icones_du_jeu())
    image = Image.new('RGBA', (1500, 40 + pas * len(DESSINS) + 190), rvb('17150f'))
    d = ImageDraw.Draw(image)
    police = ImageFont.truetype('DejaVuSans.ttf', 17)

    def case(x, y, w, h, fond, contenu, n):
        d.rectangle([x, y, x + w - 1, y + h - 1], fill=fond)
        grand = agrandir(contenu, n)
        image.alpha_composite(grand, (x + (w - grand.width) // 2, y + (h - grand.height) // 2))

    d.text((12, 10), 'Icône de menu 85x30 (x6, et x2 dans les trois teintes)', fill='white', font=police)
    d.text((556, 10), 'En main (x8)', fill='white', font=police)
    d.text((804, 10), 'En main + viseur choisi (x8)', fill='white', font=police)
    d.text((1068, 10), 'Au sol (x8)', fill='white', font=police)
    for i, (titre, icone, dessus, point, viseur) in enumerate(DESSINS):
        y = 40 + i * pas
        vue = dessus()
        d.text((12, y + 4), titre, fill=rvb('dbe594'), font=police)
        case(12, y + 30, 530, 190, FOND, icone(*TEINTES[0]), 6)
        for j, teinte in enumerate(TEINTES):
            case(12 + j * 178, y + 222, 174, 64, FOND if j == 0 else rvb('2a2a22'),
                 icone(*teinte), 2 if j else 1)
        case(556, y + 30, 242, 232, SOL, vue, 8)
        case(804, y + 30, 258, 232, SOL, avec_viseur(vue, point, viseur), 8)
        case(1068, y + 30, 420, 232, SOL, au_sol(vue), 8)
    y = 40 + pas * len(DESSINS)
    d.text((12, y + 8), 'Icônes du jeu, pour la continuité de style (x4)', fill='white', font=police)
    for j, (nom, icone) in enumerate(jeu):
        case(12 + j * 490, y + 36, 480, 120, FOND, icone, 4)
        d.text((12 + j * 490, y + 162), nom, fill='white', font=police)
    image.save(sortie)


if __name__ == '__main__':
    planche(sys.argv[1])
    print(sys.argv[1])
