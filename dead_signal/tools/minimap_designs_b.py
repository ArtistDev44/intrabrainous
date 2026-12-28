#!/usr/bin/env python3
"""Planche de la mini-carte « radar rond » (B) et trois variantes plus discrètes.
RIEN n'est installé. Mêmes murs, ennemis et fonds que minimap_designs.py.

Usage : minimap_designs_b.py [SORTIE.png]"""
import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw

from minimap_designs import (COEUR, M, NOIR, PPT, REF, ROUGE, S, TEXTE, VERT, W, H, Couche,
                             alpha, design_b, ecran, image_murs, main, police, texte)

CX = CY = M + S / 2
R = S / 2
CERCLE = [CX - R, CY - R, CX + R, CY + R]


def disque_masque(fondu=0.0):
    """Disque des murs ; fondu = part du rayon qui s'efface (mesh à alpha par sommet)."""
    m = Image.new('L', (W, H))
    d = ImageDraw.Draw(m)
    if not fondu:
        d.ellipse(CERCLE, fill=255)
        return m
    for i in range(int(R), 0, -1):
        d.ellipse([CX - i, CY - i, CX + i, CY + i], fill=int(255 * min(1, (1 - i / R) / fondu)))
    return m


def murs(c, couleur, a, masque, ombre=0):
    calques = [image_murs(NOIR, ombre, dx, dy) for dx, dy in ((1, 1), (-1, 0), (0, -1))] if ombre else []
    for m in calques + [image_murs(couleur, a)]:
        m.putalpha(ImageChops.multiply(m.getchannel('A'), masque))
        c.im.alpha_composite(m)


def vu(dx, dy):
    return math.hypot(dx, dy) * PPT <= R - 5


def pos(a, r):
    return CX + math.cos(a) * r, CY + math.sin(a) * r


def hors(s, n=12):
    out = [0] * n
    for dx, dy in s['ennemis']:
        if not vu(dx, dy):
            out[round(math.atan2(dy, dx) / (2 * math.pi / n)) % n] += 1
    return out


def arc(d, r, centre, demi, couleur, e):
    d.arc([CX - r, CY - r, CX + r, CY + r], centre - demi, centre + demi, fill=couleur, width=e)


# ---- petits symboles, mêmes formes que la première planche, en plus fin
def ennemi(d, x, y, r=3):
    d.ellipse([x - r - 1, y - r - 1, x + r + 1, y + r + 1], fill=alpha(NOIR))
    d.ellipse([x - r, y - r, x + r, y + r], fill=alpha(ROUGE))
    d.rectangle([x - 1, y - 1, x, y], fill=alpha(COEUR))


def joueur(d, angle, c):
    for r, col in ((11, NOIR), (8, c)):
        d.polygon([(CX + math.cos(angle + a) * r, CY + math.sin(angle + a) * r) for a in (0, 2.5, -2.5)],
                  fill=alpha(col))


def objectif(d, x, y, c=VERT):
    for r, col in ((8, NOIR), (6, c)):
        d.polygon([(x, y - r), (x + r, y), (x, y + r), (x - r, y)], fill=alpha(col))


def base_(d, x, y, c=VERT):
    for g, col in ((2, NOIR), (0, c)):
        d.polygon([(x, y - 6 - g), (x + 6 + g, y), (x + 4 + g, y), (x + 4 + g, y + 5 + g),
                   (x - 4 - g, y + 5 + g), (x - 4 - g, y), (x - 6 - g, y)], fill=alpha(col))


def tourelle(d, x, y, c=VERT):
    d.rectangle([x - 5, y - 5, x + 5, y + 5], fill=alpha(NOIR, 220))
    d.rectangle([x - 3, y - 3, x + 3, y + 3], outline=alpha(c))
    d.line([x, y, x, y - 6], fill=alpha(c))


def boss(d, x, y):
    """Le losange cornu, seul à être cerclé."""
    d.ellipse([x - 11, y - 11, x + 11, y + 11], fill=alpha(NOIR, 220), outline=alpha(TEXTE), width=2)
    d.polygon([(x - 7, y - 6), (x - 2, y - 3), (x, y - 5), (x + 2, y - 3), (x + 7, y - 6),
               (x + 5, y + 2), (x, y + 7), (x - 5, y + 2)], fill=alpha(ROUGE))
    d.rectangle([x - 1, y - 1, x, y], fill=alpha(TEXTE))


def contenu(c, s, masque, symbole, jc):
    def f(d):
        for dx, dy in s['ennemis']:
            if vu(dx, dy):
                ennemi(d, *ecran(dx, dy))
        for t in s['tourelles']:
            tourelle(d, *ecran(*t), symbole)
        base_(d, *ecran(*s['base']), symbole)
        joueur(d, s['angle'], jc)
    c.poser(f, masque)


def marques(d, s, symbole=VERT, distance=True):
    """Objectif et boss sur le bord (ou à leur place s'ils sont à portée)."""
    dx, dy, metres = s['obj']
    x, y = pos(math.atan2(dy, dx), R) if not vu(dx, dy) else ecran(dx, dy)
    objectif(d, x, y, symbole)
    if distance:
        texte(d, (x + (10 if x < CX else -10), y - 9), '%d m' % metres, police(16), symbole,
              'ld' if x < CX else 'rd')
    if s['boss']:
        bx, by = s['boss']
        boss(d, *(ecran(bx, by) if vu(bx, by) else pos(math.atan2(by, bx), R)))


# ---------------------------------------------------------------- B1 : allégé
def b1(base, s):
    c = Couche(base)
    m = disque_masque()
    c.poser(lambda d: d.ellipse(CERCLE, fill=(8, 18, 18, 165)))
    murs(c, (150, 172, 158), 215, m)
    contenu(c, s, m, VERT, TEXTE)

    def f(d):
        d.ellipse(CERCLE, outline=alpha(VERT, 110), width=1)
        for i, n in enumerate(hors(s)):              # filet rouge, long comme le nombre
            if n:
                demi = min(13, 3 + n * 0.8)
                arc(d, R + 6, i * 30, demi + 1.5, alpha(NOIR, 200), 5)
                arc(d, R + 5, i * 30, demi, alpha(ROUGE), 3)
        for a in s['attaques']:                      # côté attaqué : petit chevron dehors
            pts = [pos(a - 0.07, R + 19), pos(a, R + 11), pos(a + 0.07, R + 19)]
            d.line(pts, fill=alpha(NOIR), width=6)
            d.line(pts, fill=alpha(ROUGE), width=4)
            d.line(pts, fill=alpha(COEUR), width=1)
        marques(d, s)
    c.poser(f)
    return c.im


# ---------------------------------------------------------------- B2 : sans jante
def b2(base, s):
    c = Couche(base)
    voile = Image.new('RGBA', (W, H), (0, 0, 0, 135))
    voile.putalpha(ImageChops.multiply(voile.getchannel('A'), disque_masque(0.35)))
    c.im.alpha_composite(voile)
    m = disque_masque(0.28)
    murs(c, TEXTE, 200, m, ombre=190)
    contenu(c, s, disque_masque(), TEXTE, VERT)

    def f(d):
        for k in range(4):                           # quatre repères, pas de cercle
            a = k * math.pi / 2
            d.line([pos(a, R - 5), pos(a, R + 1)], fill=alpha(NOIR), width=4)
            d.line([pos(a, R - 4), pos(a, R)], fill=alpha(TEXTE, 200), width=2)
        for i, n in enumerate(hors(s, 8)):           # 1 à 3 points : peu, beaucoup, masse
            if n:
                k = 1 if n < 5 else 2 if n < 15 else 3
                for j in range(k):
                    ennemi(d, *pos(i * math.pi / 4 + (j - (k - 1) / 2) * 0.085, R + 3), 3)
        for a in s['attaques']:
            arc(d, R + 13, math.degrees(a), 17, alpha(NOIR, 220), 5)
            arc(d, R + 12, math.degrees(a), 16, alpha(ROUGE), 3)
            arc(d, R + 11, math.degrees(a), 14, alpha(COEUR), 1)
        marques(d, s, TEXTE)
    c.poser(f)
    return c.im


# ---------------------------------------------------------------- B3 : la jante est l'alerte
def b3(base, s):
    c = Couche(base)
    m = disque_masque()
    c.poser(lambda d: d.ellipse(CERCLE, fill=(12, 14, 14, 195)))
    c.poser(lambda d: d.ellipse([CX - R / 2, CY - R / 2, CX + R / 2, CY + R / 2], outline=alpha(TEXTE, 24)))
    murs(c, (112, 118, 112), 255, m)
    contenu(c, s, m, VERT, TEXTE)

    def f(d):
        d.ellipse([CX - R - 3, CY - R - 3, CX + R + 3, CY + R + 3], outline=alpha(NOIR, 200), width=2)
        d.ellipse([CX - R - 1, CY - R - 1, CX + R + 1, CY + R + 1], outline=alpha((120, 124, 118), 220), width=3)
        for i, n in enumerate(hors(s)):              # la jante elle-même rougit, plus épaisse
            if n:
                e = 3 if n < 5 else 5 if n < 15 else 7
                arc(d, R + 1 + (e - 3) / 2, i * 30, 15, alpha(ROUGE), e)
        for a in s['attaques']:                      # côté attaqué : encoche claire dans la jante
            d.polygon([pos(a - 0.09, R + 17), pos(a, R + 7), pos(a + 0.09, R + 17)],
                      fill=alpha(TEXTE), outline=alpha(NOIR))
        marques(d, s, VERT, distance=False)
        n = len(s['ennemis'])
        dist = '%d m' % s['obj'][2]
        texte(d, (CX, CY + R + 19), dist if n < 10 else '%s   %d' % (dist, n), police(16), TEXTE, 'ma')
    c.poser(f)
    return c.im


DESIGNS = [
    ('B (actuel choix)', design_b, ['Référence : anneaux, croix, cône, N,',
                                    'arcs épais et grand compteur.']),
    ('B1 - Allégé', b1, ['Disque à 65 %, filet de jante 1 px.',
                         'Ni anneaux, ni croix, ni cône, ni N, ni compteur.',
                         'Hors champ : filet rouge, plus long = plus.']),
    ('B2 - Sans jante', b2, ['Voile fondu, aucun cercle : 4 repères.',
                             'Hors champ : 1, 2 ou 3 points.',
                             'La plus discrète.']),
    ('B3 - Jante-alerte', b3, ['Gris sobre, un seul anneau très faible.',
                               'La jante rougit et s\'épaissit d\'elle-même.',
                               'Une ligne : distance, et nombre si 10 ou plus.']),
]

if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(REF, 'apercu_minimap_B.png'),
         DESIGNS, 'DEAD SIGNAL - mini-carte : radar rond (B), trois variantes plus discrètes')
