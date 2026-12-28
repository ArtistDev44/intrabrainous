#!/usr/bin/env python3
"""La B2 telle que codée dans files/scripts/minimap.lua, et trois épures de plus en plus
poussées. RIEN n'est installé. Mêmes murs, ennemis et fonds que minimap_designs.py.

Usage : minimap_designs_b2.py [SORTIE.png]"""
import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw

from minimap_designs import (COEUR, M, MURS, NOIR, PPT, REF, ROUGE, S, TEXTE, TUILES, VERT, W, H,
                             Couche, alpha, ecran, main, police, texte)
from minimap_designs_b import disque_masque

CX = CY = M + S / 2
R = S / 2
MUR = (184, 181, 171)


def pos(a, r):
    return CX + math.cos(a) * r, CY + math.sin(a) * r


def place(dx, dy, bord=R):
    """minimap.place : à sa place si à portée, sinon au bord."""
    if math.hypot(dx, dy) * PPT <= R - 5:
        return ecran(dx, dy) + (True,)
    return pos(math.atan2(dy, dx), bord) + (False,)


def voile(c, a, plein):
    m = disque_masque(1 - plein).point(lambda v: v * a // 255)
    v = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    v.putalpha(m)
    c.im.alpha_composite(v)


def murs(c, couleur, a, plein, ombres, ombre_a):
    """L'image des murs sur le disque fondu, avec ses ombres décalées."""
    m = Image.new('L', (TUILES, TUILES))
    for x, y in MURS:
        m.putpixel((x, y), a)
    fondu = disque_masque(1 - plein)

    def poser(col, force, dx, dy):
        masque = Image.new('L', (W, H))
        masque.paste(m.resize((S, S), Image.NEAREST), (M + dx, M + dy))
        masque = ImageChops.multiply(masque, fondu).point(lambda v: v * force // 255)
        calque = Image.new('RGBA', (W, H), alpha(col))
        calque.putalpha(masque)
        c.im.alpha_composite(calque)
    for dx, dy in ombres:
        poser(NOIR, ombre_a, dx, dy)
    poser(couleur, 255, 0, 0)


def secteurs(s):
    out = [0] * 8
    for dx, dy in s['ennemis']:
        if math.hypot(dx, dy) * PPT > R - 5:
            out[math.floor(math.atan2(dy, dx) / (math.pi / 4) + .5) % 8] += 1
    return out


def point(d, x, y, r=3, coeur=True):
    d.ellipse([x - r - 1, y - r - 1, x + r + 1, y + r + 1], fill=alpha(NOIR))
    d.ellipse([x - r, y - r, x + r, y + r], fill=alpha(ROUGE))
    if coeur:
        d.rectangle([x - 1, y - 1, x, y], fill=alpha(COEUR))


def joueur(d, angle, r, c):
    for rr, col in ((r + 3, NOIR), (r, c)):
        d.polygon([(CX + math.cos(angle + a) * rr, CY + math.sin(angle + a) * rr) for a in (0, 2.5, -2.5)],
                  fill=alpha(col))


def losange(d, x, y, r, c, bord=NOIR):
    for rr, col in ((r + 2, bord), (r, c)):
        d.polygon([(x, y - rr), (x + rr, y), (x, y + rr), (x - rr, y)], fill=alpha(col))


def losange_creux(d, x, y, r, c):
    pts = [(x, y - r), (x + r, y), (x, y + r), (x - r, y), (x, y - r)]
    d.line(pts, fill=alpha(NOIR), width=5)
    d.line(pts, fill=alpha(c), width=2)


def arc(d, r, a, demi, c, e):
    """Arc centré sur le rayon r, comme g.arc('line')."""
    ro = r + e / 2
    d.arc([CX - ro, CY - ro, CX + ro, CY + ro], math.degrees(a) - demi, math.degrees(a) + demi,
          fill=c, width=e)


def distance(d, s, x, y, c=TEXTE):
    texte(d, (x + (10 if x < CX else -10), y - 9), '%d m' % s['obj'][2], police(16), c,
          'ld' if x < CX else 'rd')


# ---------------------------------------------------------------- B2 telle que codée
def codee(base, s):
    c = Couche(base)
    voile(c, 150, .68)
    murs(c, MUR, 215, .78, ((1, 1), (-1, 0), (0, -1)), 145)

    def f(d):
        for dx, dy in s['ennemis']:
            x, y, pres = place(dx, dy)
            if pres:
                point(d, x, y)
        for t in s['tourelles']:
            x, y = ecran(*t)
            d.rectangle([x - 5, y - 5, x + 5, y + 5], fill=alpha(NOIR, 220))
            d.rectangle([x - 3, y - 3, x + 3, y + 3], fill=alpha(TEXTE))
            d.rectangle([x - 2, y - 2, x + 2, y + 2], fill=alpha(NOIR))
            d.rectangle([x, y - 7, x, y], fill=alpha(TEXTE))
        x, y, _ = place(*s['base'])
        for g, col in ((2, NOIR), (0, TEXTE)):
            r = 6 + g
            d.polygon([(x, y - r), (x + r, y + g / 2), (x - r, y + g / 2)], fill=alpha(col))
            d.rectangle([x - 4 - g, y, x + 3 + g, y + 4 + g], fill=alpha(col))
        joueur(d, s['angle'], 8, VERT)
        for k in range(4):
            a = k * math.pi / 2
            d.line([pos(a, R - 5), pos(a, R + 1)], fill=alpha(NOIR), width=4)
            d.line([pos(a, R - 4), pos(a, R)], fill=alpha(TEXTE, 200), width=2)
        for i, n in enumerate(secteurs(s)):
            k = 0 if not n else 1 if n < 5 else 2 if n < 15 else 3
            for j in range(k):
                point(d, *pos(i * math.pi / 4 + (j - (k - 1) / 2) * .085, R + 3))
        for a in s['attaques']:
            arc(d, R + 10.5, a, 17, alpha(NOIR, 220), 5)
            arc(d, R + 10.5, a, 16, alpha(ROUGE), 3)
            arc(d, R + 10.5, a, 14, alpha(COEUR), 1)
        x, y, _ = place(*s['obj'][:2])
        losange(d, x, y, 6, TEXTE)
        distance(d, s, x, y)
        if s['boss']:
            x, y, _ = place(*s['boss'])
            d.ellipse([x - 11, y - 11, x + 11, y + 11], fill=alpha(NOIR, 220), outline=alpha(TEXTE), width=2)
            d.polygon([(x - 7, y - 6), (x - 2, y - 3), (x, y - 5), (x + 2, y - 3), (x + 7, y - 6),
                       (x + 5, y + 2), (x, y + 7), (x - 5, y + 2)], fill=alpha(ROUGE))
            d.rectangle([x - 1, y - 1, x, y], fill=alpha(TEXTE))
    c.poser(f)
    return c.im


def boss_losange(d, x, y):
    """Le seul gros losange rouge, bordé de clair."""
    losange(d, x, y, 9, TEXTE)
    losange(d, x, y, 6, ROUGE, ROUGE)
    d.rectangle([x - 1, y - 1, x, y], fill=alpha(COEUR))


def croix(d, x, y):
    """Tourelle : un simple +."""
    for c, e in ((NOIR, 4), (TEXTE, 2)):
        d.line([x - 4, y, x + 4, y], fill=alpha(c), width=e)
        d.line([x, y - 4, x, y + 4], fill=alpha(c), width=e)


def base_carre(d, x, y):
    """Base : un carré creux."""
    d.rectangle([x - 6, y - 6, x + 6, y + 6], outline=alpha(NOIR), width=4)
    d.rectangle([x - 5, y - 5, x + 5, y + 5], outline=alpha(TEXTE), width=2)


# ---------------------------------------------------------------- 1 : net
def v1(base, s):
    c = Couche(base)
    voile(c, 140, .66)
    murs(c, MUR, 200, .76, ((1, 1), (-1, 0), (0, -1)), 140)

    def f(d):
        for dx, dy in s['ennemis']:
            x, y, pres = place(dx, dy)
            if pres:
                point(d, x, y)
        for t in s['tourelles']:
            croix(d, *ecran(*t))
        base_carre(d, *place(*s['base'])[:2])
        joueur(d, s['angle'], 8, TEXTE)
        for i, n in enumerate(secteurs(s)):              # un seul point, plus gros si plus nombreux
            if n:
                point(d, *pos(i * math.pi / 4, R + 3), 3 if n < 5 else 4 if n < 15 else 6)
        for a in s['attaques']:
            arc(d, R + 13, a, 15, alpha(NOIR, 220), 4)
            arc(d, R + 13, a, 14, alpha(ROUGE), 2)
        x, y, _ = place(*s['obj'][:2])
        losange(d, x, y, 6, VERT)
        distance(d, s, x, y, VERT)
        if s['boss']:
            boss_losange(d, *place(*s['boss'])[:2])
    c.poser(f)
    return c.im


# ---------------------------------------------------------------- 2 : épuré
def v2(base, s):
    c = Couche(base)
    voile(c, 130, .6)
    murs(c, MUR, 165, .66, ((1, 1),), 170)

    def f(d):
        for dx, dy in s['ennemis']:
            x, y, pres = place(dx, dy)
            if pres:
                point(d, x, y, 2.5)
        for t in s['tourelles']:
            croix(d, *ecran(*t))
        base_carre(d, *place(*s['base'])[:2])
        joueur(d, s['angle'], 7, TEXTE)
        hors = secteurs(s)
        attaques = {round(a / (math.pi / 4)) % 8 for a in s['attaques']}
        for i in range(8):                               # une seule alerte : un trait d'arc
            n = hors[i]
            if n or i in attaques:
                e = 2 if n < 5 else 3 if n < 15 else 5
                demi = 15 if i in attaques else 8
                arc(d, R + 4, i * math.pi / 4, demi + 1, alpha(NOIR, 220), e + 2)
                arc(d, R + 4, i * math.pi / 4, demi, alpha(ROUGE), e)
        x, y, _ = place(*s['obj'][:2])
        losange(d, x, y, 6, VERT)
        if s['boss']:
            boss_losange(d, *place(*s['boss'])[:2])
    c.poser(f)
    return c.im


# ---------------------------------------------------------------- 3 : essentiel
def v3(base, s):
    c = Couche(base)                                     # plus de voile : les murs portent leur contour
    autour = [(dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if dx or dy]
    murs(c, TEXTE, 150, .6, autour, 110)

    def f(d):
        for dx, dy in s['ennemis']:
            x, y, pres = place(dx, dy)
            if pres:
                point(d, x, y, 2.5)
        joueur(d, s['angle'], 6, TEXTE)
        for i, n in enumerate(secteurs(s)):              # hors champ : un point à demi effacé au bord
            if n:
                point(d, *pos(i * math.pi / 4, R), 2 if n < 5 else 3 if n < 15 else 5, coeur=n >= 15)
        x, y, pres = place(*s['base'])
        if not pres:                                     # la base : seulement quand on en est loin
            base_carre(d, x, y)
        x, y, _ = place(*s['obj'][:2])
        losange_creux(d, x, y, 7, VERT)
        if s['boss']:
            boss_losange(d, *place(*s['boss'])[:2])
    c.poser(f)
    return c.im


DESIGNS = [
    ('B2 (dans le mod)', codee, ['Telle que codée : voile, 4 repères, 1 à 3 points,',
                                 'arcs d\'attaque, tourelles, maison, distance.']),
    ('1 - Nette', v1, ['Sans les 4 repères. Tourelle = +, base = carré.',
                       'Hors champ : un seul point, plus ou moins gros.',
                       'Arc d\'attaque fin. Distance gardée.']),
    ('2 - Épurée', v2, ['Murs et voile plus légers, sans distance.',
                        'Une seule alerte par direction : un arc,',
                        'épais = nombreux, long = attaque.']),
    ('3 - Essentielle', v3, ['Aucun voile, murs cernés. Ni tourelles,',
                             'base seulement si loin, ni arcs, ni texte.',
                             'Objectif en losange creux.']),
]

if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(REF, 'apercu_minimap_B2.png'),
         DESIGNS, 'DEAD SIGNAL - mini-carte B2 : trois épures de plus', avec_legende=False)
