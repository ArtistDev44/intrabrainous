#!/usr/bin/env python3
"""Icône d'arbalète repartie de zéro : le profil d'une vraie arbalète, tracé en grand (dix fois
l'icône), réduit par couverture, puis détouré comme les icônes d'armes du jeu. RIEN n'est
installé.

Usage : crossbow_designs_v5.py SORTIE.png
"""
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFont

from generate_crossbow import VIDE, rvb
from crossbow_designs import FOND, TEINTES, agrandir, icones_du_jeu

L, H, E = 85, 27, 10      # icône, et facteur du tracé


def masque(formes, trous=()):
    """Polygones en coordonnées d'icône (flottantes) -> pixels couverts à moitié au moins."""
    g = Image.new('L', (L * E, H * E), 0)
    d = ImageDraw.Draw(g)
    for f in formes:
        d.polygon([(x * E, y * E) for x, y in f], fill=255)
    for f in trous:
        d.polygon([(x * E, y * E) for x, y in f], fill=0)
    return g.resize((L, H), Image.Resampling.BOX).point(lambda v: 255 if v >= 115 else 0)


def rect(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def detourer(pieces, c, k):
    """Chaque pièce est cernée d'un trait d'un pixel ; les suivantes passent devant. Le trait
    est clair sur les bords tournés vers le haut et la gauche, foncé ailleurs."""
    im = Image.new('RGBA', (L, H), VIDE)
    for m in pieces:
        p = m.load()

        def plein(x, y):
            return 0 <= x < L and 0 <= y < H and p[x, y]

        for y in range(H):
            for x in range(L):
                if not p[x, y]:
                    continue
                bord = not all(plein(x + a, y + b) for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)))
                if not bord:
                    im.putpixel((x, y), VIDE)
                else:
                    clair = not plein(x, y - 1) or not plein(x - 1, y)
                    sombre = not plein(x, y + 1)
                    im.putpixel((x, y), k if clair and not sombre else c)
    return im


def arbalete():
    """Profil d'une arbalète de chasse moderne, tir à gauche."""
    etrier = masque([[(2, 11), (10, 11), (10, 20), (2, 20), (0.5, 17.5), (0.5, 13.5)]],
                    [[(3, 13), (8, 13), (8, 18), (3, 18), (2.2, 16.5), (2.2, 14.5)]])
    rail = masque([rect(9, 10, 50, 13.5)])
    # fût : s'épaissit vers la main avant puis rejoint la détente
    fut = masque([[(10, 13), (50, 13), (50, 17), (43, 17), (40, 19.5), (27, 19.5), (23, 16),
                   (10, 16)]])
    # bloc de branche et poulie, inclinés : la branche se lit sans faire de cercle géant
    branche = masque([[(8, 9), (12, 4), (16, 2), (18.5, 4), (15, 7), (14, 11), (14, 16),
                       (8, 16)]])
    poulie = masque([[(14.5, 0), (19, 0), (21.5, 2.5), (21.5, 4.5), (19, 7), (14.5, 7),
                      (12.5, 4.5), (12.5, 2.5)]])
    boitier = masque([[(44, 9), (60, 9), (62, 12), (62, 17), (57, 19), (45, 19), (44, 17)]])
    embase = masque([rect(41, 7, 58, 10)])
    lunette = masque([[(33, 1.5), (39, 1.5), (41, 3), (53, 3), (55, 1.5), (61, 1.5), (61, 8),
                       (55, 8), (53, 6.5), (41, 6.5), (39, 8), (33, 8)]])
    tourelle = masque([rect(45, 0.5, 49, 4)])
    pontet = masque([[(44, 17), (55, 17), (55, 23), (46, 23), (44, 20)]],
                    [[(46, 19), (53, 19), (53, 21), (47, 21)]])
    poignee = masque([[(53, 17), (59, 17), (63.5, 26), (58, 27), (54, 20)]])
    # crosse ajourée
    crosse = masque([[(60, 11), (70, 11), (73, 9.5), (84, 9.5), (84, 23), (79, 23), (73, 17),
                      (60, 16)]],
                    [[(71, 13.5), (80.5, 13.5), (80.5, 19.5), (76.5, 17.5)]])
    return [etrier, rail, fut, branche, boitier, crosse, pontet, poignee, embase, lunette,
            tourelle, poulie]


def icone(c, k):
    im = detourer(arbalete(), c, k)
    d = ImageDraw.Draw(im)
    d.line([(20, 3), (45, 9)], fill=c)                       # corde jusqu'à la noix
    d.line([(6, 9), (33, 9)], fill=k)                        # carreau, sur le rail
    d.line([(2, 9), (5, 7)], fill=k)                         # pointe
    d.line([(2, 9), (5, 11)], fill=k)
    d.line([(5, 7), (5, 11)], fill=k)
    d.point([(16, 3), (17, 3), (16, 4), (17, 4)], fill=k)    # axe de la poulie
    for x in (26, 30, 34):                                   # évidements du fût
        d.line([(x, 15), (x + 1, 15)], fill=c)
    d.line([(50, 20), (50, 21)], fill=k)                     # détente
    return im


def planche(sortie):
    jeu = list(icones_du_jeu())
    image = Image.new('RGBA', (1060, 690), rvb('17150f'))
    d = ImageDraw.Draw(image)
    police = ImageFont.truetype('DejaVuSans.ttf', 17)

    def case(x, y, w, h, fond, contenu, n):
        d.rectangle([x, y, x + w - 1, y + h - 1], fill=fond)
        g = agrandir(contenu, n)
        image.alpha_composite(g, (x + (w - g.width) // 2, y + (h - g.height) // 2))

    d.text((12, 8), 'Nouvelle icône (x12)', fill='white', font=police)
    case(12, 34, 1036, 350, FOND, icone(*TEINTES[0]), 12)
    d.text((12, 396), 'Les trois teintes (x4), à côté des icônes du jeu (x4)', fill='white',
           font=police)
    for j, t in enumerate(TEINTES):
        case(12 + j * 348, 422, 340, 120, FOND if j == 0 else rvb('2a2a22'), icone(*t), 4)
    for j, (_, im) in enumerate(jeu):
        case(12 + j * 348, 552, 340, 120, FOND, im, 4)
    image.save(sortie)


if __name__ == '__main__':
    planche(sys.argv[1])
    print(sys.argv[1])
