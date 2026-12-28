#!/usr/bin/env python3
"""Trois propositions de dessin pour l'arbalète. RIEN n'est installé par ce script : il
écrit une planche comparative, l'utilisateur choisit, generate_crossbow.py reprendra le
dessin retenu.

Dessins originaux, entièrement calculés. La planche met à côté, pour comparer le style, des
icônes d'armes du jeu lues dans _reference : elle reste donc hors du mod.

Usage : crossbow_designs.py SORTIE.png
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

import generate_crossbow as base
from generate_crossbow import PALETTE, rvb

REFERENCE = os.path.join(base.MOD, '..', '_reference', 'game_extracted', 'textures', 'spritesheets')
FOND = rvb('3e5208')
SOL = rvb('4a463f')
TEINTES = [(rvb('ccaf55'), rvb('dbe594')), (rvb('b72626'), rvb('e77428')),
           (rvb('1a596c'), rvb('318b99'))]


def toile(largeur, hauteur):
    im = Image.new('RGBA', (largeur, hauteur), base.VIDE)
    return im, ImageDraw.Draw(im)


def contour(im):
    """Ajoute le liseré sombre d'un pixel des sprites du monde."""
    sortie = im.copy()
    for y in range(im.height):
        for x in range(im.width):
            if im.getpixel((x, y))[3]:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                u, v = x + dx, y + dy
                if 0 <= u < im.width and 0 <= v < im.height and im.getpixel((u, v))[3]:
                    sortie.putpixel((x, y), PALETTE['#'])
                    break
    return sortie


# --- A : arbalète de chasse en bois, arc en demi-lune vu de trois quarts ----------------------

def icone_a(c, k):
    im, d = toile(85, 25)
    d.line([(1, 10), (7, 9), (7, 15), (1, 14), (1, 10)], fill=c)              # étrier
    arc = [(20, 0), (15, 2), (11, 6), (9, 10), (9, 14), (11, 18), (15, 22), (20, 24)]
    d.line(arc, fill=c)
    d.line([(x + 3, y) for x, y in arc], fill=c)
    d.line([(20, 0), (23, 0)], fill=k)
    d.line([(20, 24), (23, 24)], fill=k)
    d.line([(22, 1), (44, 10), (22, 23)], fill=k)                             # corde armée
    d.line([(7, 10), (62, 10)], fill=k)                                       # arbrier
    d.line([(12, 14), (38, 14)], fill=c)
    d.line([(3, 8), (8, 8)], fill=k)                                          # pointe du carreau
    d.line([(38, 14), (40, 19), (46, 19), (47, 15), (52, 15)], fill=c)        # détente
    d.line([(42, 15), (42, 17)], fill=k)
    d.line([(52, 15), (57, 20), (61, 19), (60, 15), (68, 15), (78, 20), (83, 20)], fill=c)
    d.line([(62, 10), (66, 12), (74, 12), (83, 13), (83, 20)], fill=c)
    d.line([(66, 12), (73, 12)], fill=k)
    d.rectangle([44, 8, 49, 10], outline=c)                                   # noix
    return im


def dessus_a():
    im, d = toile(27, 19)
    d.line([(12, 1), (14, 1)], fill=PALETTE['M'])                             # étrier
    d.point([(11, 2), (15, 2)], fill=PALETTE['M'])
    d.line([(1, 10), (3, 7), (8, 5), (13, 4), (18, 5), (23, 7), (25, 10)], fill=PALETTE['B'])
    d.line([(1, 11), (3, 8), (8, 6), (13, 5), (18, 6), (23, 8), (25, 11)], fill=PALETTE['C'])
    d.line([(1, 11), (13, 13), (25, 11)], fill=PALETTE['s'])
    d.rectangle([12, 4, 14, 17], fill=PALETTE['b'])
    d.line([(13, 2), (13, 12)], fill=PALETTE['L'])                            # carreau
    d.rectangle([12, 10, 14, 11], fill=PALETTE['R'])
    d.rectangle([11, 16, 15, 17], fill=PALETTE['B'])
    return contour(im)


# --- B : vue de dessus, grand arc recourbé, la corde dessine un V -----------------------------

def icone_b(c, k):
    im, d = toile(85, 25)
    haut = [(16, 12), (15, 8), (17, 4), (22, 1), (27, 0), (29, 1)]
    for decalage in (0, 4):
        d.line([(x - decalage, y) for x, y in haut[:-1]], fill=c)
        d.line([(x - decalage, 24 - y) for x, y in haut[:-1]], fill=c)
    d.line([(23, 0), (29, 1), (27, 3), (22, 1)], fill=c)                      # poupées
    d.line([(23, 24), (29, 23), (27, 21), (22, 23)], fill=c)
    d.line([(28, 2), (46, 12), (28, 22)], fill=k)                             # corde en V
    d.line([(4, 12), (46, 12)], fill=k)                                       # carreau
    d.polygon([(1, 12), (6, 9), (6, 15)], outline=k)
    d.line([(16, 10), (60, 10), (66, 8), (83, 7), (83, 17), (66, 16), (60, 14), (16, 14)], fill=c)
    d.line([(48, 12), (58, 12)], fill=c)
    d.line([(44, 10), (48, 8), (52, 10)], fill=k)
    d.line([(68, 10), (80, 9)], fill=k)
    return im


def dessus_b():
    im, d = toile(25, 21)
    arc = [(1, 11), (1, 8), (3, 6), (6, 4), (12, 3), (18, 4), (21, 6), (23, 8), (23, 11)]
    d.line(arc, fill=PALETTE['M'])
    d.line([(x, y + 1) for x, y in arc[1:-1]], fill=PALETTE['m'])
    d.line([(1, 11), (12, 15), (23, 11)], fill=PALETTE['s'])
    d.rectangle([11, 4, 13, 19], fill=PALETTE['B'])
    d.line([(12, 1), (12, 14)], fill=PALETTE['L'])
    d.polygon([(12, 0), (10, 2), (14, 2)], fill=PALETTE['L'])
    d.line([(11, 13), (13, 13)], fill=PALETTE['R'])
    d.rectangle([10, 18, 14, 19], fill=PALETTE['b'])
    return contour(im)


# --- C : arbalète à poulies, moderne --------------------------------------------------------

def icone_c(c, k):
    im, d = toile(85, 25)
    for y in (0, 18):
        d.ellipse([22, y, 28, y + 6], outline=c)                              # poulies
        d.point((25, y + 3), fill=k)
    d.line([(8, 10), (22, 2)], fill=c)                                        # branches droites
    d.line([(12, 10), (23, 5)], fill=c)
    d.line([(8, 15), (22, 22)], fill=c)
    d.line([(12, 15), (23, 19)], fill=c)
    d.line([(26, 1), (43, 11), (26, 23)], fill=k)                             # corde
    d.line([(25, 6), (25, 18)], fill=k)                                       # câble
    d.line([(1, 11), (6, 10), (6, 15), (1, 14), (1, 11)], fill=c)             # étrier
    d.line([(6, 10), (60, 10), (60, 14), (6, 14)], fill=c)                    # rail
    d.line([(3, 9), (40, 9)], fill=k)                                         # carreau
    d.line([(32, 9), (35, 7), (38, 9)], fill=k)
    d.rectangle([40, 2, 58, 6], outline=c)                                    # lunette
    d.line([(38, 3), (40, 3)], fill=k)
    d.line([(58, 4), (61, 4)], fill=k)
    d.line([(44, 6), (44, 9)], fill=c)
    d.line([(54, 6), (54, 9)], fill=c)
    d.line([(48, 14), (50, 22), (55, 22), (55, 14)], fill=c)                  # poignée
    d.line([(40, 14), (42, 18), (48, 17)], fill=c)
    d.line([(60, 11), (83, 9), (83, 20), (79, 20), (60, 14)], fill=c)         # crosse ajourée
    d.line([(65, 13), (79, 12), (79, 17), (65, 13)], fill=k)
    return im


def dessus_c():
    im, d = toile(23, 19)
    d.line([(10, 1), (12, 1)], fill=PALETTE['M'])
    d.line([(11, 6), (3, 8)], fill=PALETTE['m'], width=2)
    d.line([(11, 6), (19, 8)], fill=PALETTE['m'], width=2)
    d.line([(3, 9), (11, 12), (19, 9)], fill=PALETTE['s'])
    d.line([(3, 8), (19, 8)], fill=PALETTE['s'])
    for x in (1, 19):
        d.ellipse([x, 6, x + 2, 11], fill=PALETTE['M'])
        d.point((x + 1, 8), fill=PALETTE['L'])
    d.rectangle([10, 2, 12, 17], fill=PALETTE['m'])
    d.line([(11, 1), (11, 6)], fill=PALETTE['L'])
    d.rectangle([10, 9, 12, 14], fill=PALETTE['#'])                           # lunette
    d.line([(10, 9), (12, 9)], fill=PALETTE['L'])
    d.line([(9, 17), (13, 17)], fill=PALETTE['M'])
    return contour(im)


DESSINS = [
    ('A - Chasse en bois : arc en demi-lune', icone_a, dessus_a),
    ('B - Vue de dessus : grand arc, corde en V', icone_b, dessus_b),
    ('C - A poulies : deux roues, lunette', icone_c, dessus_c),
]


def au_sol(dessus):
    """Posée à terre, pointe à gauche : l'arc reste en travers."""
    return dessus.transpose(Image.Transpose.ROTATE_90)


def icones_du_jeu():
    atlas = Image.open(os.path.join(REFERENCE, 'bs_ui.png')).convert('RGBA')
    cadres = {}
    with open(os.path.join(REFERENCE, 'bs_ui.txt')) as f:
        for ligne in f:
            nom, _, valeurs = ligne.partition('=')
            if valeurs:
                cadres[nom.strip()] = [int(v) for v in valeurs.split()]
    for nom in ('hud_wep_r700_active', 'hud_wep_tranq_rifle_active', 'hud_wep_mp5_active'):
        x, y, w, h = cadres[nom]
        yield nom.replace('hud_wep_', '').replace('_active', ''), atlas.crop((x, y, x + w, y + h))


def agrandir(im, n):
    return im.resize((im.width * n, im.height * n), Image.Resampling.NEAREST)


def planche(sortie):
    actuel = dict(base.sprites())
    rangees = [('Actuelle (installée)',
                [actuel['hud_wep_ds_crossbow_' + e] for e in ('active', 'inactive', 'idle')],
                actuel['ds_xbow_hand'], actuel['world_ds_crossbow'])]
    for titre, icone, dessus in DESSINS:
        vue = dessus()
        rangees.append((titre, [icone(*t) for t in TEINTES], vue, au_sol(vue)))

    pas = 252
    jeu = list(icones_du_jeu())
    image = Image.new('RGBA', (1320, 40 + pas * len(rangees) + 190), rvb('17150f'))
    d = ImageDraw.Draw(image)
    police = ImageFont.truetype('DejaVuSans.ttf', 17)

    def case(x, y, w, h, fond, contenu, n):
        d.rectangle([x, y, x + w - 1, y + h - 1], fill=fond)
        grand = agrandir(contenu, n)
        image.alpha_composite(grand, (x + (w - grand.width) // 2, y + (h - grand.height) // 2))

    d.text((12, 10), 'Icône de menu (x6, et x2 dans les trois teintes)', fill='white', font=police)
    d.text((650, 10), 'En main, vue de dessus (x8)', fill='white', font=police)
    d.text((940, 10), 'Au sol (x8)', fill='white', font=police)
    for i, (titre, icones, main, sol) in enumerate(rangees):
        y = 40 + i * pas
        d.text((12, y + 4), titre, fill=rvb('dbe594'), font=police)
        case(12, y + 30, 530, 160, FOND, icones[0], 6)
        for j, icone in enumerate(icones):
            case(12 + j * 178, y + 192, 174, 54, FOND if j == 0 else rvb('2a2a22'), icone, 2 if j else 1)
        case(650, y + 30, 270, 216, SOL, main, 8)
        case(940, y + 30, 370, 216, SOL, sol, 8)
    y = 40 + pas * len(rangees)
    d.text((12, y + 8), 'Icônes du jeu, pour la continuité de style (x4)', fill='white', font=police)
    for j, (nom, icone) in enumerate(jeu):
        case(12 + j * 430, y + 36, 420, 120, FOND, icone, 4)
        d.text((12 + j * 430, y + 162), nom, fill='white', font=police)
    image.save(sortie)


if __name__ == '__main__':
    planche(sys.argv[1])
    print(sys.argv[1])
