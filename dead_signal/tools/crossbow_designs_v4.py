#!/usr/bin/env python3
"""Trois directions pour le rendu de l'arbalète : icône, vue en main, au sol. RIEN n'est
installé : le script écrit une planche comparative.

Usage : crossbow_designs_v4.py SORTIE.png
"""
import sys

from PIL import Image, ImageDraw, ImageFont

import generate_crossbow as base
from generate_crossbow import ACIERS, PALETTE, VIDE, contour, miroir, rvb
from crossbow_designs import FOND, SOL, TEINTES, agrandir, icones_du_jeu, toile

A = ACIERS
NOIR = A['#']
BOIS_F, BOIS, BOIS_C = PALETTE['b'], PALETTE['B'], PALETTE['C']
CORDE = A['s']
TOILE, TOILE_F = rvb('8d8f6a'), rvb('5c5f45')
ROUILLE, ROUILLE_C = rvb('8a4526'), rvb('b8683a')


# --- Icônes : profil au trait, tir à gauche, deux tons comme les armes du jeu --------------
def icone_profil(c, k):
    """A : vrai profil. L'arc est vu par la tranche, comme on voit un fusil du jeu."""
    im, d = toile(85, 29)
    d.line([(1, 11), (5, 9), (5, 13), (1, 11)], fill=k)                       # pointe
    d.line([(6, 11), (38, 11)], fill=k)                                       # carreau
    d.line([(8, 13), (8, 17), (3, 17), (3, 21), (9, 21), (11, 17)], fill=c)   # étrier
    d.polygon([(9, 3), (12, 3), (14, 8), (14, 19), (12, 24), (9, 24), (11, 18),
               (11, 9)], outline=c)                                           # branche, tranche
    d.ellipse([8, 1, 13, 6], outline=k)                                       # poulies
    d.ellipse([8, 21, 13, 26], outline=k)
    d.line([(13, 4), (44, 11)], fill=c)                                       # câble
    d.line([(14, 13), (46, 13)], fill=k)                                      # rail
    d.line([(14, 16), (38, 16), (42, 18), (48, 18)], fill=c)                  # fût
    for x in range(20, 36, 4):
        d.line([(x, 14), (x, 15)], fill=c)
    d.polygon([(46, 12), (58, 12), (60, 15), (58, 19), (48, 19)], outline=c)  # boîtier
    d.rectangle([44, 7, 56, 9], outline=c)                                    # lunette
    d.rectangle([40, 6, 44, 10], outline=k)
    d.rectangle([56, 6, 59, 10], outline=k)
    d.line([(47, 10), (47, 11)], fill=c)
    d.line([(53, 10), (53, 11)], fill=c)
    d.line([(46, 20), (48, 23), (53, 23), (55, 20)], fill=c)                  # pontet
    d.polygon([(55, 19), (59, 19), (63, 27), (58, 27)], outline=c)            # poignée
    d.line([(60, 13), (70, 13)], fill=k)                                      # tube
    d.line([(60, 16), (70, 16)], fill=c)
    d.polygon([(70, 11), (82, 10), (83, 22), (78, 22), (70, 17)], outline=c)  # crosse
    d.line([(71, 11), (81, 10)], fill=k)
    d.line([(81, 12), (81, 20)], fill=k)
    return im


def icone_chasse(c, k):
    """B : chasse, crosse en bois d'une pièce, arc recourbé vu de trois quarts."""
    im, d = toile(85, 29)
    d.line([(2, 12), (6, 10), (6, 14), (2, 12)], fill=k)
    d.line([(7, 12), (40, 12)], fill=k)
    d.line([(9, 15), (4, 15), (4, 19), (10, 19), (11, 16)], fill=c)           # étrier
    # branche haute, proche : épaisse, recourbée au bout
    d.line([(14, 13), (14, 9), (17, 5), (22, 2), (27, 1), (29, 0)], fill=k)
    d.line([(17, 13), (17, 10), (19, 7), (23, 4), (27, 3), (29, 0)], fill=c)
    # branche basse, lointaine : courte
    d.line([(14, 17), (15, 21), (19, 24), (23, 25), (25, 27)], fill=c)
    d.line([(17, 17), (18, 19), (21, 22), (24, 23), (25, 27)], fill=c)
    d.line([(29, 1), (42, 12)], fill=c)                                       # corde
    d.line([(25, 26), (40, 17)], fill=c)
    d.rectangle([13, 13, 18, 17], outline=k)                                  # ligature
    d.line([(19, 14), (48, 14)], fill=k)
    # monture : un seul galbe, comme la crosse de l'AK du jeu
    d.line([(19, 17), (44, 17), (47, 19), (54, 19), (57, 17), (61, 17), (64, 19), (70, 21),
            (80, 24), (83, 23), (83, 13), (80, 12), (68, 14), (62, 13), (59, 11), (48, 11),
            (48, 14)], fill=c)
    d.line([(68, 14), (80, 12), (82, 13)], fill=k)
    d.line([(66, 17), (78, 20)], fill=k)                                      # veinage
    d.line([(49, 20), (50, 23), (55, 23), (57, 19)], fill=c)                  # pontet
    d.line([(53, 20), (53, 21)], fill=k)
    d.line([(52, 10), (52, 8), (54, 8)], fill=c)                              # hausse
    d.line([(20, 11), (20, 10)], fill=c)
    return im


def icone_bricolee(c, k):
    """C : de fortune. Lame de ressort, tube d'acier, crosse soudée, ruban adhésif."""
    im, d = toile(85, 29)
    d.line([(1, 11), (4, 9), (4, 13), (1, 11)], fill=k)
    d.line([(5, 11), (40, 11)], fill=k)
    # lame de ressort : trois feuilles étagées
    d.line([(11, 1), (14, 1), (16, 6), (16, 22), (14, 27), (11, 27)], fill=c)
    d.line([(11, 1), (13, 7), (13, 21), (11, 27)], fill=k)
    d.line([(17, 8), (18, 11), (18, 18), (17, 21)], fill=c)
    d.line([(12, 1), (42, 11)], fill=c)                                       # corde
    d.rectangle([12, 12, 20, 16], outline=c)                                  # bride boulonnée
    d.point([(14, 14), (18, 14)], fill=k)
    d.line([(21, 13), (62, 13)], fill=k)                                      # tube
    d.line([(21, 16), (62, 16)], fill=c)
    for x in (27, 30, 33):                                                    # ruban
        d.line([(x, 17), (x + 3, 12)], fill=k)
    d.rectangle([44, 11, 52, 12], outline=c)                                  # noix
    d.line([(45, 17), (45, 21), (52, 21), (53, 17)], fill=c)
    d.line([(49, 17), (48, 19)], fill=k)
    d.polygon([(54, 17), (59, 17), (61, 26), (56, 26)], outline=c)            # poignée bois
    d.line([(56, 20), (60, 20)], fill=k)
    d.line([(56, 23), (60, 23)], fill=k)
    d.line([(62, 14), (68, 11), (83, 11), (83, 22), (80, 22), (80, 14), (70, 14),
            (80, 21)], fill=c)                                                # crosse fil
    d.line([(68, 11), (83, 11)], fill=k)
    return im


# --- En main : vue de dessus 35x35, tir vers le haut ---------------------------------------
M = 17


def _calque():
    return Image.new('RGBA', (35, 35), VIDE)


def _carreau(d, pointe=2, fin=20, plume=A['o']):
    d.rectangle([M - 1, pointe + 2, M + 1, fin], fill=NOIR)
    d.line([(M, pointe + 2), (M, fin)], fill=CORDE)
    d.point([(M, pointe)], fill=A['w'])
    d.line([(M - 1, pointe + 2), (M, pointe + 1), (M + 1, pointe + 2)], fill=A['4'])
    d.line([(M - 1, fin - 3), (M - 1, fin)], fill=plume)
    d.line([(M + 1, fin - 3), (M + 1, fin)], fill=plume)


def main_profil():
    """A : compacte, branches courtes et serrées, silhouette de carabine."""
    demi = Image.new('RGBA', (M + 1, 35), VIDE)
    d = ImageDraw.Draw(demi)
    d.line([(17, 1), (14, 1), (14, 4)], fill=A['2'])                          # étrier
    d.polygon([(17, 5), (10, 6), (7, 9), (7, 12), (10, 9), (17, 9)], fill=A['2'])
    d.line([(17, 5), (10, 6), (7, 9)], fill=A['3'])
    d.ellipse([5, 9, 9, 13], fill=A['1'], outline=A['3'])
    d.rectangle([15, 9, 17, 24], fill=A['1'])
    d.line([(15, 9), (15, 24)], fill=A['3'])
    d.polygon([(17, 17), (13, 19), (13, 24), (17, 25)], fill=A['2'])
    d.line([(13, 19), (13, 24)], fill=A['3'])
    d.polygon([(17, 26), (15, 27), (14, 34), (17, 34)], fill=A['1'])
    d.line([(15, 27), (14, 34)], fill=A['2'])
    im = contour(miroir(demi))
    d = ImageDraw.Draw(im)
    d.line([(7, 12), (M, 21), (27, 12)], fill=CORDE)
    _carreau(d)
    d.rectangle([15, 22, 19, 26], fill=NOIR)                                  # lunette
    d.line([(16, 22), (18, 22)], fill=A['L'])
    d.line([(16, 26), (18, 26)], fill=A['3'])
    return im


def main_chasse():
    """B : grand arc recourbé, monture et crosse en bois."""
    demi = Image.new('RGBA', (M + 1, 35), VIDE)
    d = ImageDraw.Draw(demi)
    d.line([(17, 0), (14, 1), (14, 4), (17, 5)], fill=A['2'])
    d.line([(17, 6), (11, 6), (6, 8), (3, 11), (1, 11)], fill=A['2'], width=2)
    d.line([(17, 5), (11, 5), (6, 7), (3, 10), (1, 10)], fill=A['3'])
    d.polygon([(17, 8), (15, 9), (15, 22), (13, 27), (12, 34), (17, 34)], fill=BOIS)
    d.line([(15, 9), (15, 22), (13, 27), (12, 34)], fill=BOIS_C)
    d.line([(17, 27), (16, 34)], fill=BOIS_F)
    d.line([(12, 33), (17, 33)], fill=NOIR)
    im = contour(miroir(demi))
    d = ImageDraw.Draw(im)
    d.line([(1, 12), (M, 21), (33, 12)], fill=CORDE)
    for y in (6, 7):
        d.line([(15, y), (19, y)], fill=CORDE if y == 7 else A['S'])          # ligature
    _carreau(d, plume=PALETTE['R'])
    d.rectangle([16, 21, 18, 23], fill=A['2'])
    d.point((M, 25), fill=A['4'])
    return im


def main_bricolee():
    """C : lame de ressort rouillée, tube, ruban."""
    demi = Image.new('RGBA', (M + 1, 35), VIDE)
    d = ImageDraw.Draw(demi)
    d.polygon([(17, 5), (8, 6), (2, 10), (2, 12), (9, 9), (17, 9)], fill=ROUILLE)
    d.line([(17, 5), (8, 6), (2, 10)], fill=ROUILLE_C)
    d.line([(17, 8), (10, 8)], fill=A['1'])                                   # 2e feuille
    d.point([(3, 11)], fill=NOIR)
    d.rectangle([14, 4, 17, 10], fill=A['2'])                                 # bride
    d.line([(14, 4), (17, 4)], fill=A['3'])
    d.point([(15, 6), (15, 9)], fill=A['w'])
    d.rectangle([15, 11, 17, 28], fill=A['2'])                                # tube
    d.line([(15, 11), (15, 28)], fill=A['3'])
    im = contour(miroir(demi))
    d = ImageDraw.Draw(im)
    d.line([(2, 12), (M, 22), (32, 12)], fill=CORDE)
    _carreau(d, fin=21, plume=TOILE)
    for y in (13, 16):                                                        # ruban
        d.line([(14, y + 1), (20, y - 1)], fill=TOILE)
        d.line([(14, y + 2), (20, y)], fill=TOILE_F)
    d.rectangle([14, 23, 20, 25], fill=A['1'], outline=NOIR)                  # noix
    d.polygon([(20, 25), (23, 28), (21, 30), (19, 27)], fill=BOIS, outline=NOIR)
    crosse = _calque()
    g = ImageDraw.Draw(crosse)
    g.line([(16, 28), (13, 33), (21, 33), (18, 28)], fill=A['2'], width=2)     # crosse fil
    g.line([(13, 33), (21, 33)], fill=A['3'])
    im.alpha_composite(contour(crosse))
    return im


DESSINS = [
    ('A - Profil vrai : longue et fine, comme les fusils du jeu', icone_profil, main_profil),
    ('B - Chasse : bois et arc recourbé', icone_chasse, main_chasse),
    ('C - De fortune : lame de ressort, tube, ruban', icone_bricolee, main_bricolee),
]


def planche(sortie):
    actuel = dict(base.sprites())
    rangees = [('Actuelle', [actuel['hud_wep_ds_crossbow_' + e]
                             for e in ('active', 'inactive', 'idle')], actuel['ds_xbow_hand'])]
    for titre, icone, main in DESSINS:
        rangees.append((titre, [icone(*t) for t in TEINTES], main()))
    pas = 230
    image = Image.new('RGBA', (1180, 20 + pas * len(rangees) + 150), rvb('17150f'))
    d = ImageDraw.Draw(image)
    police = ImageFont.truetype('DejaVuSans.ttf', 17)

    def case(x, y, w, h, fond, contenu, n):
        d.rectangle([x, y, x + w - 1, y + h - 1], fill=fond)
        grand = agrandir(contenu, n)
        image.alpha_composite(grand, (x + (w - grand.width) // 2, y + (h - grand.height) // 2))

    for i, (titre, icones, main) in enumerate(rangees):
        y = 20 + i * pas
        d.text((12, y), titre, fill=rvb('dbe594'), font=police)
        case(12, y + 26, 520, 190, FOND, icones[0], 6)
        case(542, y + 26, 200, 92, FOND, icones[0], 2)
        case(542, y + 124, 200, 92, rvb('2a2a22'), icones[2], 2)
        case(752, y + 26, 220, 190, SOL, main, 5)
        # au sol : la vue de dessus couchée, tir à gauche
        case(982, y + 26, 186, 190, SOL, main.transpose(Image.Transpose.ROTATE_90), 2)
    y = 20 + pas * len(rangees)
    d.text((12, y), 'Icônes du jeu (x4)', fill='white', font=police)
    for j, (_, icone) in enumerate(icones_du_jeu()):
        case(12 + j * 390, y + 26, 380, 110, FOND, icone, 4)
    image.save(sortie)


if __name__ == '__main__':
    planche(sys.argv[1])
    print(sys.argv[1])
