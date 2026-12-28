#!/usr/bin/env python3
"""DEAD SIGNAL : sprites et sons de l'arbalète (scripts/crossbow.lua).

Dessins et sons originaux, entièrement calculés ici : aucun pixel ni échantillon du jeu n'est
lu ou copié. Les icônes d'interface reprennent seulement les formats du jeu (profil au trait,
canon à gauche, trois teintes : active, inactive, au repos).

Produit files/textures/weapons/ds_crossbow.png et .txt, puis files/sounds/weapons/ds_xbow_*.ogg.

Usage : generate_crossbow.py
Prérequis : Pillow, numpy, ffmpeg avec libvorbis.
"""
import os
import subprocess
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageOps

MOD = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
TEXTURES = os.path.join(MOD, 'files', 'textures', 'weapons')
SONS = os.path.join(MOD, 'files', 'sounds', 'weapons')
RATE = 44100


def rvb(code, a=255):
    return tuple(int(code[i:i + 2], 16) for i in (0, 2, 4)) + (a,)


VIDE = (0, 0, 0, 0)
# Matières des sprites du monde.
PALETTE = {
    '#': rvb('15101a'),  # contour
    'b': rvb('5b3218'), 'B': rvb('8c5426'), 'C': rvb('b87a3a'),  # bois
    'm': rvb('4a545c'), 'M': rvb('8a9aa0'), 'L': rvb('cfe6e4'),  # acier
    's': rvb('d9cdb0'),  # corde
    'r': rvb('8e2420'), 'R': rvb('c23c2c'),  # empennage
}


def grille(lignes):
    largeur = max(len(l) for l in lignes)
    im = Image.new('RGBA', (largeur, len(lignes)), VIDE)
    for y, ligne in enumerate(lignes):
        for x, c in enumerate(ligne):
            if c not in ' .':
                im.putpixel((x, y), PALETTE[c])
    return im


# Compound noir usiné. Rampe d'acier relevée sur les armes du jeu (contour sombre, reflets
# blanc cyan) pour que l'arbalète se fonde avec elles.
ACIERS = {k: rvb(v) for k, v in {
    '#': '100018', '1': '282c3c', '2': '465456', '3': '88a3bc', '4': 'afe9df', 'w': 'ffffff',
    'o': 'f08a28', 'y': 'ffc24a', 's': 'd7d8c4', 'S': '9f9e91', 'L': '4fb8d0',
}.items()}
# Vue de dessus : 35x35, fût sur la colonne MILIEU, tir vers le haut.
LARGE, HAUT, MILIEU = 35, 35, 17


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
                    sortie.putpixel((x, y), ACIERS['#'])
                    break
    return sortie


def _trait(d, pts, c):
    d.line(pts, fill=ACIERS[c])


def _pave(d, x0, y0, x1, y1, c):
    d.rectangle([x0, y0, x1, y1], fill=ACIERS[c])


def _points(d, pts, c):
    d.point(pts, fill=ACIERS[c])


def _plein(d, pts, c):
    d.polygon(pts, fill=ACIERS[c], outline=ACIERS[c])


def miroir(demi):
    """Moitié gauche (colonne du milieu comprise) reflétée."""
    im = Image.new('RGBA', (demi.width * 2 - 1, demi.height), VIDE)
    im.paste(demi, (0, 0))
    gauche = demi.crop((0, 0, demi.width - 1, demi.height))
    im.paste(gauche.transpose(Image.Transpose.FLIP_LEFT_RIGHT), (demi.width, 0))
    return im


def _poulie(d, cx, cy):
    boite = [cx - 3, cy - 3, cx + 3, cy + 3]
    d.ellipse(boite, fill=ACIERS['1'])
    d.arc(boite, 0, 360, fill=ACIERS['3'])
    d.arc(boite, 150, 280, fill=ACIERS['4'])
    _points(d, [(cx - 1, cy - 1), (cx + 1, cy + 1), (cx - 1, cy + 1), (cx + 1, cy - 1)], '2')
    _points(d, [(cx, cy)], 'o')


def en_main(armee=True):
    """Armée : corde en V et carreau. Vide : corde droite, rainure nue."""
    M = MILIEU
    demi = Image.new('RGBA', (M + 1, HAUT), VIDE)
    d = ImageDraw.Draw(demi)
    _trait(d, [(17, 0), (14, 0), (13, 2), (13, 4)], '2')                       # étrier
    _trait(d, [(17, 0), (15, 0)], '4')
    _trait(d, [(13, 5), (9, 5), (5, 7), (3, 10)], '3')                         # branches fendues
    _trait(d, [(13, 6), (9, 6), (6, 8), (4, 10)], '1')
    _trait(d, [(13, 8), (10, 9), (7, 10), (5, 12)], '2')
    _trait(d, [(13, 9), (10, 10), (8, 11), (5, 13)], '1')
    _points(d, [(9, 5), (10, 5), (11, 5)], '4')
    _points(d, [(9, 7)], '2')                                                  # entretoise
    _trait(d, [(4, 11), (16, 11)], 'S')                                        # câbles
    _poulie(d, 3, 12)
    _plein(d, [(17, 3), (14, 4), (12, 6), (12, 9), (14, 11), (17, 11)], '2')   # bloc central
    _trait(d, [(17, 3), (14, 4), (12, 6)], '3')
    _pave(d, 13, 7, 13, 8, '#')
    _points(d, [(14, 5), (15, 9)], '4')
    _pave(d, 14, 10, 17, 23, '1')                                              # fût, rail cranté
    _trait(d, [(14, 10), (14, 23)], '2')
    for y in range(12, 23, 2):
        _points(d, [(14, y)], '3')
    _trait(d, [(16, 10), (16, 23)], '2')
    im = contour(miroir(demi))
    d = ImageDraw.Draw(im)
    noix, ax, ay = 22, 3, 15
    corde = [(ax, ay), (M, noix), (LARGE - 1 - ax, ay)] if armee else [(ax, ay), (LARGE - 1 - ax, ay)]
    d.line(corde, fill=ACIERS['s'])
    y = noix if armee else ay
    pli = 1 if armee else 0
    _trait(d, [(M - 2, y - pli), (M, y), (M + 2, y - pli)], 'o')
    _pave(d, 15, 23, 19, 26, '2')                                              # noix
    _trait(d, [(15, 23), (19, 23)], '3')
    _points(d, [(M, 24)], '4')
    arriere = Image.new('RGBA', (LARGE, HAUT), VIDE)
    g = ImageDraw.Draw(arriere)
    _plein(g, [(20, 24), (22, 25), (23, 28), (21, 29), (19, 26)], '1')         # poignée pistolet
    _trait(g, [(21, 25), (22, 28)], '2')
    _pave(g, 16, 26, 18, 30, '3')                                              # tube télescopique
    _trait(g, [(18, 26), (18, 30)], '2')
    _trait(g, [(16, 26), (16, 30)], '4')
    _plein(g, [(13, 30), (21, 30), (22, 34), (12, 34)], '1')                   # crosse
    _trait(g, [(13, 30), (21, 30)], '3')
    _trait(g, [(14, 32), (20, 32)], '2')
    _points(g, [(12, 34), (22, 34)], '2')
    im.alpha_composite(contour(arriere))
    d = ImageDraw.Draw(im)
    if armee:
        _pave(d, M - 1, 5, M + 1, 21, '#')                                     # carreau
        _trait(d, [(M, 5), (M, 21)], '2')
        _trait(d, [(M, 5), (M, 9)], '3')
        _points(d, [(M, 2)], 'w')
        _trait(d, [(M - 1, 4), (M, 3), (M + 1, 4)], '4')
        _points(d, [(M - 1, 3), (M + 1, 3), (M - 2, 5), (M + 2, 5)], '#')
        _points(d, [(M, 4), (M, 5)], '3')
        for x in (M - 1, M + 1):
            _trait(d, [(x, 17), (x, 20)], 'o')
            _points(d, [(x, 17)], 'y')
    else:
        _trait(d, [(M, 8), (M, 21)], '#')
    return im


def au_sol():
    """Posée à terre : de profil, tir à droite, comme les armes du jeu."""
    im = Image.new('RGBA', (40, 15), VIDE)
    d = ImageDraw.Draw(im)
    _plein(d, [(1, 6), (5, 6), (5, 9), (3, 11), (1, 11)], '2')                 # crosse
    _trait(d, [(1, 6), (5, 6)], '3')
    _trait(d, [(1, 7), (1, 11)], '2')
    _trait(d, [(6, 7), (13, 7)], '3')
    _trait(d, [(6, 8), (13, 8)], '2')
    _plein(d, [(13, 9), (16, 9), (15, 13), (13, 13), (14, 10)], '1')           # poignée
    _points(d, [(14, 11)], '2')
    _points(d, [(17, 10), (18, 10), (18, 9)], '2')
    _pave(d, 12, 7, 31, 8, '2')
    _trait(d, [(12, 7), (31, 7)], '3')
    _trait(d, [(16, 8), (31, 8)], '1')
    for x in range(19, 29, 2):
        _points(d, [(x, 8)], '3')
    _pave(d, 31, 4, 32, 11, '2')                                               # branches de chant
    _trait(d, [(31, 4), (31, 11)], '3')
    for y in (3, 11):
        d.ellipse([28, y - 1, 31, y + 2], fill=ACIERS['1'], outline=ACIERS['3'])
        _points(d, [(29, y)], 'o')
    _trait(d, [(33, 6), (37, 5), (38, 7), (37, 10), (33, 9)], '2')             # étrier
    _points(d, [(37, 5), (38, 6)], '3')
    _pave(d, 17, 4, 22, 5, '2')                                                # viseur
    _trait(d, [(17, 4), (22, 4)], '3')
    _points(d, [(22, 5)], 'L')
    _points(d, [(18, 6), (21, 6)], '1')
    s = contour(im)
    d = ImageDraw.Draw(s)
    _trait(d, [(28, 3), (17, 6), (28, 11)], 'S')
    _trait(d, [(17, 6), (34, 6)], '2')
    _trait(d, [(35, 6), (36, 6)], '4')
    _points(d, [(37, 6)], 'w')
    _trait(d, [(18, 5), (20, 5)], 'o')
    return s


# Carreau en vol, pointe en haut, et carreau planté (la pointe a disparu dans la cible).
CARREAU_VOL = [
    '.L.',
    'LML',
    '#M#',
    '.C.',
    '.C.',
    '.C.',
    '.C.',
    '.B.',
    '.B.',
    '.B.',
    'RBR',
    'RBR',
    'rbr',
    'r.r',
]
CARREAU_PLANTE = [
    '.#.',
    '.C.',
    '.C.',
    '.B.',
    '.B.',
    'RBR',
    'RBR',
    'rbr',
    'r.r',
]

# Pièces du profil (68x31, tir à gauche), au trait d'un pixel et en deux tons, comme les
# icônes d'armes du jeu : c = foncé, k = clair. (ox, oy) décale le dessin.
def _droite(d, pts, ox, oy, **kw):
    d.line([(x + ox, y + oy) for x, y in pts], **kw)


def _boite(d, x0, y0, x1, y1, ox, oy, **kw):
    d.rectangle([x0 + ox, y0 + oy, x1 + ox, y1 + oy], **kw)


def _forme(d, pts, ox, oy, **kw):
    d.polygon([(x + ox, y + oy) for x, y in pts], **kw)


def _rond(d, x0, y0, x1, y1, ox, oy, **kw):
    d.ellipse([x0 + ox, y0 + oy, x1 + ox, y1 + oy], **kw)


MIROIRS = (lambda v: v, lambda v: 29 - v)    # moitié haute et moitié basse de l'arc


def _corde(d, c, k, ox=0, oy=0):
    for y in MIROIRS:
        _droite(d, [(27, y(3)), (38, y(14))], ox, oy, fill=c)


def _carreau(d, c, k, ox=0, oy=0):
    _forme(d, [(1, 14), (6, 12), (5, 14), (6, 16)], ox, oy, fill=k, outline=k)
    _droite(d, [(6, 14), (34, 14)], ox, oy, fill=k)


def _fut(d, c, k, ox=0, oy=0):
    """Rail et étrier."""
    _droite(d, [(8, 13), (9, 13)], ox, oy, fill=c)
    _droite(d, [(9, 16), (50, 16)], ox, oy, fill=c)
    _droite(d, [(9, 13), (9, 16)], ox, oy, fill=c)
    _droite(d, [(9, 15), (36, 15)], ox, oy, fill=c)
    _droite(d, [(8, 11), (5, 11), (3, 13)], ox, oy, fill=c)
    _droite(d, [(3, 16), (5, 18), (8, 18)], ox, oy, fill=c)


def _branches(d, c, k, ox=0, oy=0):
    for y, haut in zip(MIROIRS, (True, False)):
        _droite(d, [(12, y(12)), (15, y(7)), (19, y(4)), (25, y(2))], ox, oy,
                fill=k if haut else c)
        _droite(d, [(15, y(12)), (18, y(8)), (21, y(6)), (25, y(5))], ox, oy, fill=c)
        _droite(d, [(12, y(12)), (15, y(12))], ox, oy, fill=c)
    _boite(d, 11, 12, 15, 13, ox, oy, fill=k)


def _poulies(d, c, k, ox=0, oy=0):
    for y in MIROIRS:
        haut, bas = sorted((y(1), y(6)))
        _rond(d, 24, haut, 29, bas, ox, oy, fill=VIDE, outline=c)
        haut, bas = sorted((y(3), y(4)))
        _boite(d, 26, haut, 27, bas, ox, oy, fill=k)


def _boitier(d, c, k, ox=0, oy=0):
    _forme(d, [(35, 13), (50, 13), (52, 15), (50, 19), (37, 19), (35, 17)], ox, oy,
           fill=VIDE, outline=c)
    _droite(d, [(36, 13), (49, 13)], ox, oy, fill=k)
    _boite(d, 38, 17, 41, 18, ox, oy, fill=k)


def _poignee(d, c, k, ox=0, oy=0):
    _droite(d, [(40, 19), (40, 22), (44, 22)], ox, oy, fill=c)                    # pontet
    _droite(d, [(42, 19), (42, 20)], ox, oy, fill=k)
    _forme(d, [(45, 19), (49, 19), (52, 28), (48, 29)], ox, oy, fill=VIDE, outline=c)
    _droite(d, [(46, 20), (49, 28)], ox, oy, fill=k)
    _droite(d, [(47, 20), (48, 23)], ox, oy, fill=k)


def _tige(d, c, k, ox=0, oy=0):
    _droite(d, [(51, 14), (58, 14)], ox, oy, fill=k)
    _droite(d, [(51, 17), (58, 17)], ox, oy, fill=c)
    for x in (53, 55):
        _droite(d, [(x, 14), (x, 17)], ox, oy, fill=c)


def _crosse(d, c, k, ox=0, oy=0):
    """Crosse ajourée sur son tube cranté."""
    _tige(d, c, k, ox, oy)
    _forme(d, [(58, 12), (66, 11), (67, 13), (67, 24), (63, 24), (58, 18)], ox, oy,
           fill=VIDE, outline=c)
    _droite(d, [(59, 12), (65, 11)], ox, oy, fill=k)
    _droite(d, [(61, 15), (64, 15), (64, 19), (61, 15)], ox, oy, fill=c)
    _boite(d, 65, 13, 66, 22, ox, oy, fill=k)


def _viseur(d, c, k, ox=0, oy=0):
    """Un seul cran de hausse à l'arrière du boîtier."""
    _droite(d, [(45, 12), (48, 12)], ox, oy, fill=c)
    d.point([(45 + ox, 11 + oy), (48 + ox, 11 + oy)], fill=k)


PIECES = (_corde, _carreau, _fut, _branches, _poulies, _boitier, _poignee, _crosse, _viseur)


def icone(c, k):
    """Profil au trait : branches à cames, point rouge, poignée, crosse ajourée. Même cadre et
    même origine que les vignettes des accessoires : le jeu les superpose au pixel près pour
    dessiner l'arme montée (weapon.lua, _prepareWeaponIcon)."""
    im = Image.new('RGBA', VIGNETTE, VIDE)
    d = ImageDraw.Draw(im)
    for piece in PIECES:
        piece(d, c, k, *MARGE)
    return im


def calibre(corps, pointe, plume):
    """Carreau dressé de 9x26, format des icônes de munitions."""
    im = Image.new('RGBA', (9, 26), VIDE)
    d = ImageDraw.Draw(im)
    d.polygon([(4, 0), (7, 6), (1, 6)], fill=pointe, outline=PALETTE['#'])
    d.rectangle([3, 7, 5, 24], fill=corps, outline=PALETTE['#'])
    d.polygon([(2, 16), (0, 20), (0, 25), (2, 22)], fill=plume, outline=PALETTE['#'])
    d.polygon([(6, 16), (8, 20), (8, 25), (6, 22)], fill=plume, outline=PALETTE['#'])
    return im


def lot(largeur, hauteur, positions):
    """Carreaux couchés, pour la boîte et le tas de munitions au sol."""
    im = Image.new('RGBA', (largeur, hauteur), VIDE)
    carreau = grille(CARREAU_VOL).transpose(Image.Transpose.ROTATE_90)
    for x, y in positions:
        im.alpha_composite(carreau, (x, y))
    return im


# --- Accessoires (scripts/crossbow_mods.lua) ------------------------------------------------
# Calques posés sur l'arbalète en main, au même ancrage. La corde détendue est 7 px plus
# haut : ses accessoires ont un second calque, « _empty ».


def calques():
    M = MILIEU

    def calque(dessin):
        im = Image.new('RGBA', (LARGE, HAUT), VIDE)
        dessin(ImageDraw.Draw(im))
        return im

    def deux_cotes(d, pts, couleur):
        d.line(pts, fill=couleur)
        d.line([(LARGE - 1 - x, y) for x, y in pts], fill=couleur)

    def blocs(d, x, y, couleur, liseré):
        for cx in (x, LARGE - 1 - x):
            d.rectangle([cx - 1, y - 1, cx + 1, y + 1], fill=couleur, outline=liseré)

    noir, clair = ACIERS['#'], ACIERS['4']
    orange, rouge = rvb('e8a23c'), rvb('c23c2c')

    def point_rouge(d):
        _pave(d, 14, 14, 20, 20, '#')
        _pave(d, 15, 15, 19, 19, '2')
        _trait(d, [(15, 15), (19, 15)], '4')
        _trait(d, [(15, 15), (15, 19)], '3')
        _trait(d, [(19, 16), (19, 19)], '1')
        _pave(d, 16, 16, 18, 17, '#')
        d.point([(M, 16), (M, 17)], fill=rvb('ff6a50'))

    def lunette(d):
        _pave(d, 14, 13, 20, 20, '#')
        _pave(d, 15, 14, 19, 14, '3')                                          # objectif
        _points(d, [(16, 14), (17, 14)], 'L')
        _pave(d, 16, 15, 18, 19, '2')
        _trait(d, [(16, 15), (16, 19)], '3')
        _trait(d, [(18, 15), (18, 19)], '1')
        _pave(d, 19, 16, 20, 17, '2')                                          # tourelle
        _points(d, [(20, 16)], '4')
        _pave(d, 15, 20, 19, 21, '1')
        _trait(d, [(15, 21), (19, 21)], '2')
        _points(d, [(M, 17)], '4')

    def corde_renforcee(d):
        deux_cotes(d, [(6, 17), (11, 19)], orange)
        deux_cotes(d, [(6, 16), (11, 18)], orange)

    def corde_renforcee_vide(d):
        deux_cotes(d, [(7, 15), (12, 15)], orange)
        deux_cotes(d, [(7, 14), (12, 14)], orange)

    def amortisseurs(d):
        blocs(d, 9, 18, rouge, noir)

    def amortisseurs_vides(d):
        blocs(d, 9, 15, rouge, noir)

    def poulies(d):
        for cx in (3, LARGE - 4):
            d.ellipse([cx - 3, 9, cx + 3, 15], outline=rvb('d8a840'))
            d.rectangle([cx - 1, 11, cx + 1, 13], fill=rvb('d8a840'))
            d.point((cx, 12), fill=clair)

    def composites(d):
        deux_cotes(d, [(13, 5), (9, 5), (5, 7), (3, 9)], rvb('7fb068'))
        deux_cotes(d, [(13, 8), (10, 9), (7, 10), (6, 11)], rvb('5a8a48'))

    def rembourree(d):
        d.polygon([(13, 29), (21, 29), (23, 34), (11, 34)], fill=rvb('8c5426'), outline=noir)
        d.line([(14, 30), (20, 30)], fill=rvb('b87a3a'))
        d.line([(13, 32), (21, 32)], fill=rvb('5b3218'))

    def squelette(d):
        d.polygon([(13, 30), (21, 30), (22, 34), (12, 34)], fill=VIDE, outline=ACIERS['3'])
        d.line([(M, 30), (M, 34)], fill=ACIERS['3'])
        for x in (14, 15, 19, 20):
            d.line([(x, 31), (x, 33)], fill=noir)

    def chasse(d):
        d.polygon([(M, 1), (M + 3, 6), (M + 1, 5), (M, 6), (M - 1, 5), (M - 3, 6)],
                  fill=clair, outline=noir)
        d.point((M, 3), fill=ACIERS['3'])

    def aciers(d):
        d.rectangle([M - 1, 6, M + 1, 16], fill=rvb('3d6fd0'), outline=noir)
        d.line([(M, 6), (M, 16)], fill=rvb('7fb4ff'))
        for y in (9, 13):
            d.line([(M - 1, y), (M + 1, y)], fill=ACIERS['2'])

    return [(nom, calque(f)) for nom, f in (
        ('ds_xbow_reddot', point_rouge), ('ds_xbow_scope', lunette),
        ('ds_xbow_heavy_string', corde_renforcee), ('ds_xbow_dampers', amortisseurs),
        ('ds_xbow_cam_limbs', poulies), ('ds_xbow_composite_limbs', composites),
        ('ds_xbow_padded_stock', rembourree), ('ds_xbow_skeleton_stock', squelette),
        ('ds_xbow_broadhead', chasse), ('ds_xbow_steel_bolts', aciers),
        ('ds_xbow_heavy_string_empty', corde_renforcee_vide),
        ('ds_xbow_dampers_empty', amortisseurs_vides))]


# Vignettes du menu, comme celles du jeu : l'arme entière en teinte sombre et la pièce posée
# en clair. Teintes (arme, arme, pièce, pièce) : posée, au repos, survolée.
ETATS = {
    'active': ('1a596c', '318b99', '62b1bc', '94dbe5'),
    'inactive': ('2c3438', '1d5f5b', '27807b', '3aa59c'),
    'hover': ('1d505f', '277480', 'b72626', 'e77428'),
}
VIGNETTE = (99, 35)
MARGE = (15, 2)


def _point_rouge(d, c, k, ox, oy):
    """Petit capot arrondi sur sa semelle, point au centre."""
    _droite(d, [(37, 12), (48, 12)], ox, oy, fill=c)
    _droite(d, [(39, 11), (46, 11)], ox, oy, fill=k)
    _droite(d, [(39, 10), (39, 7), (41, 5), (44, 5), (46, 7), (46, 10)], ox, oy, fill=c)
    _boite(d, 42, 8, 43, 9, ox, oy, fill=k)


def _longue_vue(d, c, k, ox, oy):
    """Lunette courte : tube, objectif, tourelle, deux colliers."""
    _forme(d, [(37, 6), (49, 6), (49, 9), (37, 9)], ox, oy, fill=VIDE, outline=c)
    _forme(d, [(34, 5), (37, 5), (37, 10), (34, 10)], ox, oy, fill=VIDE, outline=c)
    _droite(d, [(38, 7), (47, 7)], ox, oy, fill=k)
    _droite(d, [(42, 4), (43, 4)], ox, oy, fill=k)
    _droite(d, [(42, 5), (43, 5)], ox, oy, fill=c)
    for x in (39, 45):
        _boite(d, x, 10, x + 1, 12, ox, oy, fill=c)


def _corde_grosse(d, c, k, ox, oy):
    """Corde doublée, avec deux surliures par brin."""
    for y in MIROIRS:
        _droite(d, [(27, y(3)), (38, y(14))], ox, oy, fill=c)
        _droite(d, [(28, y(3)), (39, y(14))], ox, oy, fill=k)
        for x, v in ((31, 7), (34, 10)):
            _droite(d, [(x + 1, y(v - 1)), (x - 1, y(v + 1))], ox, oy, fill=k)


def _butees(d, c, k, ox, oy):
    """Deux petites butées sur tiges, contre la corde."""
    for y in MIROIRS:
        _droite(d, [(33, y(12)), (33, y(9))], ox, oy, fill=c)
        haut, bas = sorted((y(6), y(9)))
        _forme(d, [(31, haut), (35, haut), (35, bas), (31, bas)], ox, oy, fill=VIDE, outline=c)
        _droite(d, [(32, y(7)), (34, y(7))], ox, oy, fill=k)


def _grandes_poulies(d, c, k, ox, oy):
    """Branches à cames : poulies un peu plus grandes, un câble de l'une à l'autre."""
    _branches(d, c, k, ox, oy)
    for h in (0, 22):
        _rond(d, 23, h, 30, h + 7, ox, oy, fill=VIDE, outline=c)
        _boite(d, 26, h + 3, 27, h + 4, ox, oy, fill=k)
        _droite(d, [(25, h + 1), (28, h + 1)], ox, oy, fill=k)
    _droite(d, [(26, 8), (26, 21)], ox, oy, fill=k)


def _lamelles(d, c, k, ox, oy):
    """Branches en lamelles : un liseré de chaque côté et une bride près de la racine."""
    _branches(d, c, k, ox, oy)
    _poulies(d, c, k, ox, oy)
    for y in MIROIRS:
        _droite(d, [(11, y(12)), (14, y(6)), (19, y(3)), (24, y(1))], ox, oy, fill=c)
        _droite(d, [(14, y(11)), (17, y(7)), (21, y(5)), (24, y(4))], ox, oy, fill=k)
        _forme(d, [(13, y(9)), (15, y(7)), (18, y(9)), (16, y(11))], ox, oy,
               fill=VIDE, outline=k)


def _rembourree(d, c, k, ox, oy):
    """Appui-joue sur la crosse et plaque de couche."""
    _crosse(d, c, k, ox, oy)
    _forme(d, [(54, 11), (56, 8), (63, 8), (65, 11)], ox, oy, fill=VIDE, outline=c)
    for x in (58, 61):
        _droite(d, [(x, 9), (x, 10)], ox, oy, fill=k)
    _droite(d, [(68, 13), (68, 24)], ox, oy, fill=k)


def _ajouree(d, c, k, ox, oy):
    """Cadre triangulaire vide et sa traverse."""
    _tige(d, c, k, ox, oy)
    _droite(d, [(58, 14), (67, 11), (67, 24), (64, 24), (58, 17)], ox, oy, fill=c)
    _droite(d, [(65, 13), (65, 22)], ox, oy, fill=k)
    _droite(d, [(60, 16), (65, 16)], ox, oy, fill=c)


def _plumes(d, c, k, ox, oy):
    _forme(d, [(29, 13), (31, 11), (35, 11), (34, 13)], ox, oy, fill=k, outline=c)


def _chasse_large(d, c, k, ox, oy):
    """Carreau à petite pointe en lames."""
    _forme(d, [(-2, 14), (6, 10), (4, 13), (7, 14), (4, 15), (6, 18)], ox, oy,
           fill=c, outline=k)
    _droite(d, [(6, 14), (34, 14)], ox, oy, fill=k)
    _plumes(d, c, k, ox, oy)


def _acier(d, c, k, ox, oy):
    """Carreau à ogive, deux bagues."""
    _forme(d, [(0, 14), (3, 12), (7, 13), (7, 15), (3, 16)], ox, oy, fill=k, outline=c)
    _droite(d, [(7, 14), (34, 14)], ox, oy, fill=k)
    for x in (13, 21):
        _boite(d, x, 12, x + 1, 16, ox, oy, fill=k)
    _plumes(d, c, k, ox, oy)


# nom : (pièces de l'arme que l'accessoire remplace, son dessin)
VIGNETTES = {
    'ds_xbow_reddot': ((_viseur,), _point_rouge),
    'ds_xbow_scope': ((_viseur,), _longue_vue),
    'ds_xbow_heavy_string': ((_corde,), _corde_grosse),
    'ds_xbow_dampers': ((), _butees),
    'ds_xbow_cam_limbs': ((_branches, _poulies), _grandes_poulies),
    'ds_xbow_composite_limbs': ((_branches, _poulies), _lamelles),
    'ds_xbow_padded_stock': ((_crosse,), _rembourree),
    'ds_xbow_skeleton_stock': ((_crosse,), _ajouree),
    'ds_xbow_broadhead': ((_carreau,), _chasse_large),
    'ds_xbow_steel_bolts': ((_carreau,), _acier),
}


def vignette(nom, etat):
    arme_c, arme_k, piece_c, piece_k = (rvb(code) for code in ETATS[etat])
    im = Image.new('RGBA', VIGNETTE, VIDE)
    d = ImageDraw.Draw(im)
    remplacees, dessin = VIGNETTES[nom]
    for piece in PIECES:
        if piece not in remplacees:
            piece(d, arme_c, arme_k, *MARGE)
    dessin(d, piece_c, piece_k, *MARGE)
    return im


# Icônes des trois emplacements propres à l'arbalète, au format de ceux du jeu : objet en
# volume, de biais, trois tons (bord, corps, reflet).
TONS = {'active': ('bf0a1b', 'f96a0c', 'cfa72b'), 'idle': ('2c3438', '1d5f5b', '27807b')}


def _tube(d, pts, ton, epaisseur=3):
    bord, corps, reflet = ton
    d.line(pts, fill=bord, width=epaisseur + 2, joint='curve')
    d.line(pts, fill=corps, width=epaisseur, joint='curve')
    d.line([(x, y - 1) for x, y in pts], fill=reflet, width=1)


def _roue(d, x, y, r, ton):
    bord, corps, reflet = ton
    d.ellipse([x - r, y - r, x + r, y + r], fill=corps, outline=bord)
    d.arc([x - r + 1, y - r + 1, x + r - 1, y + r - 1], 150, 290, fill=reflet)
    d.ellipse([x - 1, y - 1, x + 1, y + 1], fill=bord)


def emplacement(nom, etat):
    ton = tuple(rvb(code) for code in TONS[etat])
    bord, corps, reflet = ton
    im = Image.new('RGBA', (44, 30), VIDE)
    d = ImageDraw.Draw(im)
    if nom == 'string':
        # corde torsadée, une boucle à chaque bout, surliage au milieu
        _tube(d, [(8, 22), (36, 7)], ton, 2)
        for x, y in ((6, 23), (38, 6)):
            d.ellipse([x - 5, y - 4, x + 5, y + 4], outline=bord, width=3)
            d.ellipse([x - 4, y - 3, x + 4, y + 3], outline=corps)
        for i in range(5):
            x, y = 17 + 2 * i, 17 - i
            d.line([(x - 2, y - 3), (x + 2, y + 3)], fill=bord if i % 2 else reflet, width=2)
    elif nom == 'limbs':
        _tube(d, [(8, 25), (9, 17), (15, 10), (25, 6), (36, 5)], ton, 4)
        _tube(d, [(15, 25), (17, 19), (22, 15), (30, 12), (38, 12)], ton, 2)
        _roue(d, 37, 7, 6, ton)
        _roue(d, 10, 23, 6, ton)
    else:
        for dx, dy in ((0, 0), (5, 5), (10, 10)):
            _tube(d, [(6 + dx, 14 + dy), (29 + dx, 3 + dy)], ton, 1)
            d.polygon([(2 + dx, 16 + dy), (6 + dx, 11 + dy), (9 + dx, 15 + dy)], fill=reflet,
                      outline=bord)
            d.polygon([(25 + dx, 4 + dy), (30 + dx, dy), (33 + dx, 1 + dy), (29 + dx, 6 + dy)],
                      fill=corps, outline=bord)
    return im


def accessoires():
    liste = calques()
    for nom in VIGNETTES:
        liste += [('hud_%s_%s' % (nom, etat), vignette(nom, etat)) for etat in ETATS]
    liste += [('ds_xbow_slot_%s_%s' % (nom, etat), emplacement(nom, etat))
              for nom in ('string', 'limbs', 'bolts') for etat in TONS]
    return liste


def sprites():
    boite = lot(18, 12, [(2, 1), (3, 4), (1, 7)])
    d = ImageDraw.Draw(boite)
    d.rectangle([7, 0, 9, 11], fill=PALETTE['b'], outline=PALETTE['#'])  # lien de cuir
    return [
        ('hud_wep_ds_crossbow_active', icone(rvb('ccaf55'), rvb('dbe594'))),
        ('hud_wep_ds_crossbow_inactive', icone(rvb('b72626'), rvb('e77428'))),
        ('hud_wep_ds_crossbow_idle', icone(rvb('1a596c'), rvb('318b99'))),
        ('caliber_ds_bolt', calibre(rvb('b87a3a'), rvb('cfe6e4'), rvb('c23c2c'))),
        ('caliber_ds_bolt_idle', calibre(rvb('318b99'), rvb('318b99'), rvb('1a596c'))),
        ('world_ds_crossbow', au_sol()),
        ('ds_bolt_box', boite),
        ('ds_bolt_pile', lot(14, 7, [(0, 0), (0, 4)])),
        ('ds_xbow_hand', en_main()),
        ('ds_xbow_hand_empty', en_main(False)),
        ('ds_bolt_flight', grille(CARREAU_VOL)),
        ('ds_bolt_stuck', grille(CARREAU_PLANTE)),
    ] + accessoires()


def ecrire_textures():
    os.makedirs(TEXTURES, exist_ok=True)
    # Un pixel transparent autour de chaque dessin, dans la frame (tools/validate_assets.py).
    liste = [(nom, ImageOps.expand(im, 1, VIDE)) for nom, im in sprites()]
    atlas = Image.new('RGBA', (512, 512), VIDE)
    lignes, x, y, rangee = [], 1, 1, 0
    for nom, im in liste:
        if x + im.width + 1 > atlas.width:
            x, y, rangee = 1, y + rangee + 2, 0
        atlas.alpha_composite(im, (x, y))
        lignes.append('%s = %d %d %d %d' % (nom, x, y, im.width, im.height))
        x += im.width + 2
        rangee = max(rangee, im.height)
    assert y + rangee < atlas.height
    atlas.save(os.path.join(TEXTURES, 'ds_crossbow.png'))
    with open(os.path.join(TEXTURES, 'ds_crossbow.txt'), 'w', newline='\n') as f:
        f.write('\n'.join(lignes) + '\n')


# --- Sons ----------------------------------------------------------------------------------

def t(duree):
    return np.arange(int(duree * RATE)) / RATE


def bruit(n, graine, lissage=1):
    x = np.random.default_rng(graine).uniform(-1, 1, n)
    return np.convolve(x, np.ones(lissage) / lissage, 'same') if lissage > 1 else x


def choc(total, debut, frequence, chute, graine, gain):
    """Un claquement sec de bois ou de métal placé à « debut »."""
    x = t(total) - debut
    env = np.where(x >= 0, np.exp(-np.maximum(x, 0) * chute), 0.0)
    return gain * env * (0.6 * np.sin(2 * np.pi * frequence * x) + 0.4 * bruit(len(x), graine, 3))


def tir():
    """La corde claque, vibre en retombant, et le carreau siffle en partant."""
    x = t(0.42)
    f = 96 + 60 * np.exp(-x * 30)
    phase = 2 * np.pi * np.cumsum(f) / RATE
    corde = sum(np.sin(k * phase) / k for k in (1, 2, 3, 5)) * np.exp(-x * 15)
    souffle = bruit(len(x), 7, 9) * np.exp(-((x - 0.06) / 0.05) ** 2)
    return 0.55 * corde + 0.9 * souffle + choc(0.42, 0.0, 420, 90, 3, 0.7)


def armement():
    """La corde qu'on tire : le bois et les fibres grincent, puis la noix se referme."""
    x = t(0.85)
    cran = (np.sin(2 * np.pi * np.cumsum(14 + 26 * x) / RATE) > 0.86).astype(float)
    grincement = bruit(len(x), 11, 14) * (0.35 + cran) * np.minimum(x / 0.1, 1) * (x < 0.68)
    tension = 0.12 * np.sin(2 * np.pi * np.cumsum(150 + 180 * x) / RATE) * (x < 0.68)
    return 1.3 * grincement + tension + choc(0.85, 0.70, 900, 70, 12, 0.8)


def encochage():
    """Le carreau glisse dans la rainure et se cale."""
    x = t(0.3)
    glisse = bruit(len(x), 21, 5) * np.exp(-((x - 0.07) / 0.045) ** 2)
    return 0.55 * glisse + choc(0.3, 0.16, 1500, 110, 22, 0.55)


def verrou():
    """L'arme remise à l'épaule : deux petits chocs de bois."""
    return choc(0.25, 0.01, 640, 75, 31, 0.6) + choc(0.25, 0.09, 380, 60, 32, 0.45)


SONS_A_ECRIRE = {
    'ds_xbow_fire': (tir, 0.8),
    'ds_xbow_draw': (armement, 0.65),
    'ds_xbow_nock': (encochage, 0.6),
    'ds_xbow_latch': (verrou, 0.55),
}


def ecrire_sons():
    os.makedirs(SONS, exist_ok=True)
    for nom, (fonction, crete) in SONS_A_ECRIRE.items():
        y = fonction()
        y = y * crete / np.max(np.abs(y))
        y[-200:] *= np.linspace(1, 0, 200)
        brut = os.path.join(SONS, nom + '.wav')
        with wave.open(brut, 'wb') as f:
            f.setnchannels(1)
            f.setsampwidth(2)
            f.setframerate(RATE)
            f.writeframes((y * 32767).astype('<i2').tobytes())
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', brut, '-c:a', 'libvorbis',
                        '-q:a', '4', '-map_metadata', '-1', '-fflags', '+bitexact',
                        '-flags:a', '+bitexact', os.path.join(SONS, nom + '.ogg')], check=True)
        os.remove(brut)


if __name__ == '__main__':
    ecrire_textures()
    ecrire_sons()
    print('arbalète :', TEXTURES, SONS)
