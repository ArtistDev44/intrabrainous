#!/usr/bin/env python3
"""Planche comparative de la mini-carte : l'actuelle et trois propositions. RIEN n'est
installé. Murs relevés sur la capture de l'actuelle (un carré = une tuile), dessin à
l'échelle 1080p (cadre de 237 px, outline = 2) avec les seules primitives que LÖVE offre
au mod : rectangle, polygon, circle, line, arc, image des murs, mesh, texte Pixellari.

Usage : minimap_designs.py [SORTIE.png]"""
import math
import os
import random
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFont

REF = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '_reference')
CAPTURE = os.path.join(REF, 'capture_minimap_actuelle.png')
POLICE = os.path.join(REF, 'game_extracted', 'fonts', 'Pixellari.ttf')

S, O, TUILES = 237, 2, 90          # côté, outline, tuiles montrées
PPT = S / TUILES                   # px écran par tuile
M = 27                             # marge du cadre à 1080p
W, H = 300, 320                    # vignette de jeu (taille réelle)

VERT = (128, 214, 140)
TEXTE = (216, 212, 201)
ROUGE = (232, 52, 44)
NOIR = (8, 8, 10)
CYAN = (120, 220, 255)
COEUR = (255, 226, 205)   # cœur clair des ennemis proposés : lisible même sans le rouge


def police(n):
    return ImageFont.truetype(POLICE, n)


# ---------------------------------------------------------------- données communes
def murs():
    im = Image.open(CAPTURE).convert('RGB')
    pas = 235 / TUILES
    out = set()
    for ty in range(TUILES):
        for tx in range(TUILES):
            x0, y0 = 28 + tx * pas, 28 + ty * pas
            px = [im.getpixel((x, y))
                  for y in range(int(y0 + .3), int(y0 + pas + .7))
                  for x in range(int(x0 + .3), int(x0 + pas + .7))]
            if sum(min(p) > 170 for p in px) / len(px) > 0.42:
                out.add((tx, ty))
    return out


MURS = murs()


def scene(horde):
    """Positions en tuiles relatives au joueur (le centre)."""
    s = {'angle': 0.0, 'attaques': [0.0], 'obj': (-70, -38, 61), 'boss': None,
         'tourelles': [(9, -9), (9, 14)], 'base': (-30, -3),
         'ennemis': [(31, -9), (24, -2), (34, 14)]}
    if horde:
        r = random.Random(7)
        e = []
        for cx, cy, n, sx, sy in ((31, -4, 34, 6, 9), (26, 24, 16, 8, 4), (8, 33, 12, 9, 4),
                                  (-22, -34, 9, 7, 5)):
            e += [(cx + r.gauss(0, sx / 1.6), cy + r.gauss(0, sy / 1.6)) for _ in range(n)]
        e += [(70 + r.gauss(0, 5), r.gauss(0, 14)) for _ in range(22)]    # hors champ, est
        e += [(r.gauss(0, 10), 66 + r.gauss(0, 5)) for _ in range(9)]     # hors champ, sud
        s.update(ennemis=e, boss=(64, -30), attaques=[0.0, math.pi / 2])
    return s


# ---------------------------------------------------------------- fonds « jeu »
def fond(vision, graine):
    """Sol carrelé refait avec des morceaux de la marge de la capture (vision nocturne),
    ou le même sol sous un lampadaire (éclairé, pire cas de contraste)."""
    cap = Image.open(CAPTURE).convert('RGB')
    r = random.Random(graine)
    bandes = [(0, 0, 24, 290), (267, 0, 290, 290), (0, 268, 290, 290)]
    im = Image.new('RGB', (W, H))
    for y in range(0, H, 20):
        for x in range(0, W, 20):
            x0, y0, x1, y1 = r.choice(bandes)
            a, b = r.randint(x0, x1 - 20), r.randint(y0, y1 - 20)
            p = cap.crop((a, b, a + 20, b + 20))
            if r.random() < .5:
                p = p.transpose(Image.FLIP_LEFT_RIGHT)
            im.paste(p, (x, y))
    if vision == 'eclaire':
        lum = im.convert('L')
        im = Image.merge('RGB', [lum.point(lambda v, k=k: min(255, int(v * k + b)))
                                 for k, b in ((2.6, 52), (2.1, 38), (1.6, 26))])
    return im


def alpha(c, a=255):
    return (c[0], c[1], c[2], int(a))


class Couche:
    """Un dessin translucide à la fois, comme love.graphics en mode 'alpha'."""

    def __init__(self, base):
        self.im = base.convert('RGBA')

    def poser(self, f, masque=None):
        c = Image.new('RGBA', self.im.size)
        d = ImageDraw.Draw(c)
        d.fontmode = '1'
        f(d)
        if masque is not None:
            c.putalpha(ImageChops.multiply(c.getchannel('A'), masque))
        self.im.alpha_composite(c)


def texte(d, xy, t, f, c=TEXTE, ancre='la'):
    d.text(xy, t, font=f, fill=alpha(c), stroke_width=2, stroke_fill=alpha(NOIR, 235), anchor=ancre)


def image_murs(couleur, a=255, dx=0, dy=0):
    """L'image des murs (1 px par tuile) agrandie en nearest, comme dans minimap.lua."""
    m = Image.new('L', (TUILES, TUILES))
    for x, y in MURS:
        m.putpixel((x, y), a)
    c = Image.new('RGBA', (W, H))
    c.paste(Image.new('RGBA', (S, S), alpha(couleur)), (M + dx, M + dy), m.resize((S, S), Image.NEAREST))
    return c


def ecran(dx, dy):
    return M + S / 2 + dx * PPT, M + S / 2 + dy * PPT


def dedans(dx, dy):
    return max(abs(dx), abs(dy)) <= TUILES / 2


def fleche(d, c, r, angle=0.0, centre=None):
    cx, cy = centre or ecran(0, 0)
    d.polygon([(cx + math.cos(angle + a) * r, cy + math.sin(angle + a) * r) for a in (0, 2.5, -2.5)], fill=c)


def disque(d, x, y, r, c):
    d.ellipse([x - r, y - r, x + r, y + r], fill=c)


def losange(d, x, y, r, c, bord=NOIR):
    for rr, col in ((r + 2, bord), (r, c)):
        d.polygon([(x, y - rr), (x + rr, y), (x, y + rr), (x - rr, y)], fill=alpha(col))


def carre(d, x, y, r, c, bord=NOIR):
    d.rectangle([x - r - 1, y - r - 1, x + r + 1, y + r + 1], fill=alpha(bord))
    d.rectangle([x - r, y - r, x + r, y + r], fill=alpha(c))


def tourelle(d, x, y):
    """Carré évidé et canon : forme propre, lisible sans la couleur."""
    d.rectangle([x - 6, y - 6, x + 6, y + 6], fill=alpha(NOIR))
    d.rectangle([x - 4, y - 4, x + 4, y + 4], outline=alpha(VERT), width=2)
    d.line([x, y, x, y - 8], fill=alpha(VERT), width=2)


def maison(d, x, y, k=1.0):
    def pts(g):
        return [(x, y - (8 + g) * k), (x + (8 + g) * k, y - 1 * k), (x + (6 + g) * k, y - 1 * k),
                (x + (6 + g) * k, y + (6 + g) * k), (x - (6 + g) * k, y + (6 + g) * k),
                (x - (6 + g) * k, y - 1 * k), (x - (8 + g) * k, y - 1 * k)]
    d.polygon(pts(2), fill=alpha(NOIR))
    d.polygon(pts(0), fill=alpha(VERT))


def boss(d, x, y, r=9):
    """Losange cornu rouge à cœur clair, cerclé : le seul à avoir cette forme."""
    disque(d, x, y, r + 5, alpha(NOIR, 220))
    d.ellipse([x - r - 4, y - r - 4, x + r + 4, y + r + 4], outline=alpha(TEXTE), width=2)
    d.polygon([(x - r, y - r), (x - 3, y - 4), (x, y - r + 3), (x + 3, y - 4), (x + r, y - r),
               (x + r - 2, y + 2), (x, y + r), (x - r + 2, y + 2)], fill=alpha(ROUGE))
    disque(d, x, y, 2, alpha(TEXTE))


def bord(dx, dy, retrait):
    """Comme minimap.clamp."""
    demi = S / 2 - retrait
    x, y = dx * PPT, dy * PPT
    loin = max(abs(x), abs(y))
    if loin > demi:
        x, y = x * demi / loin, y * demi / loin
    return M + S / 2 + x, M + S / 2 + y


def secteurs(s, n):
    """Ennemis hors champ comptés par direction."""
    out = [0] * n
    for dx, dy in s['ennemis']:
        if not dedans(dx, dy):
            out[round(math.atan2(dy, dx) / (2 * math.pi / n)) % n] += 1
    return out


def masque_cadre():
    m = Image.new('L', (W, H))
    ImageDraw.Draw(m).rectangle([M, M, M + S - 1, M + S - 1], fill=255)
    return m


# ---------------------------------------------------------------- actuelle
def actuelle(base, s):
    c = Couche(base)
    c.poser(lambda d: d.rectangle([M, M, M + S - 1, M + S - 1], fill=(0, 0, 0, 235)))
    c.im.alpha_composite(image_murs((255, 255, 255)))     # blancs en jeu (voir rapport)
    m = masque_cadre()
    ennemis = s['ennemis'] + ([s['boss']] if s['boss'] else [])

    def f(d):
        for dx, dy in ennemis:
            if dedans(dx, dy):
                x, y = ecran(dx, dy)
                disque(d, x, y, 7, alpha(NOIR))
                disque(d, x, y, 5, alpha(ROUGE))
        fleche(d, alpha(NOIR), 14, s['angle'])
        fleche(d, alpha(CYAN), 10, s['angle'])
        for a in s['attaques']:
            ux, uy = math.cos(a), math.sin(a)
            x, y = M + S / 2 + ux * (S / 2 - 6), M + S / 2 + uy * (S / 2 - 6)
            d.polygon([(x - ux * 22, y - uy * 22), (x - uy * 16, y + ux * 16),
                       (x + uy * 16, y - ux * 16)], fill=alpha(ROUGE, 220))
        dx, dy = s['obj'][:2]
        losange(d, *bord(dx, dy, 14), 12, VERT)
    c.poser(f, m)
    c.poser(lambda d: d.rectangle([M, M, M + S - 1, M + S - 1], outline=(110, 110, 114, 255)))
    return c.im


# ---------------------------------------------------------------- A : tactique
def design_a(base, s):
    c = Couche(base)
    k = 14
    x0, y0, x1, y1 = M, M, M + S, M + S
    forme = [(x0 + k, y0), (x1, y0), (x1, y1 - k), (x1 - k, y1), (x0, y1), (x0, y0 + k)]
    c.poser(lambda d: d.polygon(forme, fill=(11, 20, 17, 212)))
    m = masque_cadre()

    def grille(d):
        for i in range(1, 6):
            p = M + i * S / 6
            d.line([p, y0, p, y1], fill=alpha(VERT, 22))
            d.line([x0, p, x1, p], fill=alpha(VERT, 22))
    c.poser(grille, m)
    c.im.alpha_composite(image_murs((158, 176, 160)))

    def f(d):
        for dx, dy in s['ennemis']:
            if dedans(dx, dy):
                x, y = ecran(dx, dy)
                carre(d, x, y, 3, ROUGE)
                d.rectangle([x - 1, y - 1, x, y], fill=alpha(COEUR))
        for tx, ty in s['tourelles']:
            tourelle(d, *ecran(tx, ty))
        maison(d, *ecran(*s['base']))
        fleche(d, alpha(NOIR), 14, s['angle'])
        fleche(d, alpha(TEXTE), 10, s['angle'])
        dx, dy = s['obj'][:2]
        losange(d, *bord(dx, dy, 13), 8, VERT)
        if s['boss']:
            boss(d, *bord(*s['boss'], 17))
    c.poser(f, m)

    def cadre(d):
        d.line(forme + [forme[0]], fill=alpha(VERT, 70), width=1)
        for px, py, sx, sy in ((x0, y0, 1, 1), (x1, y0, -1, 1), (x1, y1, -1, -1), (x0, y1, 1, -1)):
            coupe = k if (sx == sy) and ((px, py) in ((x0, y0), (x1, y1))) else 0
            d.line([(px, py + sy * (coupe + 18)), (px, py + sy * coupe), (px + sx * coupe, py),
                    (px + sx * (coupe + 18), py)], fill=alpha(VERT), width=3)
        # hors champ : barres sur le bord, plus longues quand ils sont plus nombreux
        for i, n in enumerate(secteurs(s, 16)):
            if n:
                a = i * math.pi / 8
                px, py = bord(math.cos(a) * 99, math.sin(a) * 99, -4)
                l = min(34, 6 + n * 2)
                tx, ty = -math.sin(a), math.cos(a)
                if abs(math.cos(a)) >= abs(math.sin(a)):
                    tx, ty = 0, 1
                else:
                    tx, ty = 1, 0
                d.line([px - tx * l / 2, py - ty * l / 2, px + tx * l / 2, py + ty * l / 2],
                       fill=alpha(NOIR), width=7)
                d.line([px - tx * l / 2, py - ty * l / 2, px + tx * l / 2, py + ty * l / 2],
                       fill=alpha(ROUGE), width=4)
        for a in s['attaques']:                      # côté attaqué : double chevron hors cadre
            ux, uy = math.cos(a), math.sin(a)
            for r in (S / 2 + 12, S / 2 + 20):
                px, py = M + S / 2 + ux * r, M + S / 2 + uy * r
                d.line([(px + ux * 6 - uy * 9, py + uy * 6 + ux * 9), (px, py),
                        (px + ux * 6 + uy * 9, py + uy * 6 - ux * 9)], fill=alpha(ROUGE), width=3)
        f18 = police(18)
        texte(d, (x0, y1 + 10), '%d' % len(s['ennemis']), police(24), ROUGE)
        larg = d.textlength('%d' % len(s['ennemis']), font=police(24))
        texte(d, (x0 + larg + 7, y1 + 14), 'HOSTILES', f18, TEXTE)
        losange(d, x1 - 52, y1 + 21, 5, VERT)
        texte(d, (x1, y1 + 14), '%d m' % s['obj'][2], f18, VERT, 'ra')
    c.poser(cadre)
    return c.im


# ---------------------------------------------------------------- B : radar rond
def design_b(base, s):
    c = Couche(base)
    cx, cy, R = M + S / 2, M + S / 2, S / 2
    cercle = [cx - R, cy - R, cx + R, cy + R]
    rond = Image.new('L', (W, H))
    ImageDraw.Draw(rond).ellipse([cx - R, cy - R, cx + R, cy + R], fill=255)
    c.poser(lambda d: d.ellipse(cercle, fill=(7, 24, 28, 215)))

    def anneaux(d):
        for r in (R / 3, 2 * R / 3):
            d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=alpha(VERT, 55))
        d.line([cx, cy - R, cx, cy + R], fill=alpha(VERT, 30))
        d.line([cx - R, cy, cx + R, cy], fill=alpha(VERT, 30))
        demi = 32
        d.pieslice(cercle, math.degrees(s['angle']) - demi, math.degrees(s['angle']) + demi,
                   fill=alpha(VERT, 28))               # cône de vue
    c.poser(anneaux)
    mur = image_murs((132, 178, 160))                   # en jeu : mesh texturé en disque
    mur.putalpha(ImageChops.multiply(mur.getchannel('A'), rond))
    c.im.alpha_composite(mur)

    def vu(dx, dy):
        return math.hypot(dx, dy) * PPT <= R - 5

    def au_bord(dx, dy, r):
        a = math.atan2(dy, dx)
        return cx + math.cos(a) * r, cy + math.sin(a) * r

    def f(d):
        for dx, dy in s['ennemis']:
            if vu(dx, dy):
                x, y = ecran(dx, dy)
                disque(d, x, y, 5, alpha(NOIR))
                disque(d, x, y, 3.5, alpha(ROUGE))
                d.rectangle([x - 1, y - 1, x, y], fill=alpha(COEUR))
        for t in s['tourelles']:
            tourelle(d, *ecran(*t))
        maison(d, *ecran(*s['base']))
        fleche(d, alpha(NOIR), 14, s['angle'])
        fleche(d, alpha(TEXTE), 10, s['angle'])
    c.poser(f, rond)

    def jante(d):
        d.ellipse([cx - R - 3, cy - R - 3, cx + R + 3, cy + R + 3], outline=alpha(NOIR), width=3)
        d.ellipse(cercle, outline=alpha(VERT, 190), width=2)
        hors = [0] * 12
        for dx, dy in s['ennemis']:
            if not vu(dx, dy):
                hors[round(math.atan2(dy, dx) / (math.pi / 6)) % 12] += 1
        for i, n in enumerate(hors):                     # arcs : épaisseur = nombre
            if n:
                e = min(12, 3 + n // 2)
                r = R + 4 + e
                d.arc([cx - r, cy - r, cx + r, cy + r], i * 30 - 12, i * 30 + 12,
                      fill=alpha(ROUGE), width=e)
        for a in s['attaques']:
            ux, uy = math.cos(a), math.sin(a)
            px, py = cx + ux * (R - 14), cy + uy * (R - 14)
            d.polygon([(px - ux * 16, py - uy * 16), (px - uy * 11, py + ux * 11),
                       (px + uy * 11, py - ux * 11)], fill=alpha(ROUGE, 220))
        texte(d, (cx, cy - R + 4), 'N', police(16), VERT, 'ma')
        dx, dy = s['obj'][:2]
        ox, oy = au_bord(dx, dy, R)
        losange(d, ox, oy, 8, VERT)
        texte(d, (ox + 4, oy - 12), '%d m' % s['obj'][2], police(16), VERT, 'ld')
        if s['boss']:
            boss(d, *au_bord(*s['boss'], R))
        texte(d, (cx, cy + R + 22), '%d' % len(s['ennemis']), police(24), ROUGE, 'ma')
    c.poser(jante)
    return c.im


# ---------------------------------------------------------------- C : sans fond
def design_c(base, s):
    c = Couche(base)
    cx, cy, R = M + S / 2, M + S / 2, S / 2
    fondu = Image.new('L', (W, H))                       # en jeu : mesh à alpha par sommet
    p = fondu.load()
    for y in range(M, M + S):
        for x in range(M, M + S):
            t = max(abs(x + .5 - cx), abs(y + .5 - cy)) / R
            p[x, y] = int(255 * min(1, max(0, (1 - t) / 0.22)))
    voile = Image.new('RGBA', (W, H), (0, 0, 0, 105))
    voile.putalpha(ImageChops.multiply(voile.getchannel('A'), fondu))
    c.im.alpha_composite(voile)
    for calque in [image_murs(NOIR, 235, dx, dy) for dx, dy in ((-2, 0), (2, 0), (0, -2), (0, 2), (2, 2))] \
            + [image_murs(TEXTE)]:
        calque.putalpha(ImageChops.multiply(calque.getchannel('A'), fondu))
        c.im.alpha_composite(calque)

    # regroupement : au-delà de 3 ennemis dans une case de 14 tuiles, un seul bloc chiffré
    cases = {}
    for dx, dy in s['ennemis']:
        if dedans(dx, dy):
            cases.setdefault((math.floor(dx / 14), math.floor(dy / 14)), []).append((dx, dy))

    def f(d):
        for groupe in cases.values():
            if len(groupe) < 4:
                for e in groupe:
                    x, y = ecran(*e)
                    carre(d, x, y, 3, ROUGE)
                    d.rectangle([x - 1, y - 1, x, y], fill=alpha(COEUR))
            else:
                x, y = ecran(sum(e[0] for e in groupe) / len(groupe),
                             sum(e[1] for e in groupe) / len(groupe))
                r = min(11, 6 + len(groupe) // 3)
                carre(d, x, y, r, ROUGE, COEUR)
                texte(d, (x + 1, y), str(len(groupe)), police(16), TEXTE, 'mm')
        for t in s['tourelles']:
            tourelle(d, *ecran(*t))
        maison(d, *ecran(*s['base']))
        fleche(d, alpha(NOIR), 15, s['angle'])
        fleche(d, alpha(VERT), 11, s['angle'])
        for i, n in enumerate(secteurs(s, 8)):           # hors champ : chevron chiffré
            if n:
                a = i * math.pi / 4
                ux, uy = math.cos(a), math.sin(a)
                px, py = bord(ux * 99, uy * 99, 6)
                pts = [(px - ux * 9 - uy * 9, py - uy * 9 + ux * 9), (px, py),
                       (px - ux * 9 + uy * 9, py - uy * 9 - ux * 9)]
                d.line(pts, fill=alpha(NOIR), width=8)
                d.line(pts, fill=alpha(ROUGE), width=4)
                texte(d, (px - ux * 22, py - uy * 22), str(n), police(18), TEXTE, 'mm')
        for a in s['attaques']:                          # côté attaqué : trait sur ce bord
            ux, uy = math.cos(a), math.sin(a)
            px, py = cx + ux * (R + 7), cy + uy * (R + 7)
            d.line([px - uy * 55, py + ux * 55, px + uy * 55, py - ux * 55], fill=alpha(NOIR), width=7)
            d.line([px - uy * 55, py + ux * 55, px + uy * 55, py - ux * 55], fill=alpha(ROUGE), width=3)
        dx, dy = s['obj'][:2]
        ox, oy = bord(dx, dy, 10)
        losange(d, ox, oy, 8, VERT)
        texte(d, (ox + 13, oy), '%d m' % s['obj'][2], police(18), VERT, 'lm')
        if s['boss']:
            bx, by = bord(*s['boss'], 16)
            boss(d, bx, by)
            texte(d, (bx - 17, by), 'BOSS', police(18), TEXTE, 'rm')
    c.poser(f)
    return c.im


# ---------------------------------------------------------------- planche
DESIGNS = [
    ('Actuelle', actuelle, ['Carré noir opaque, liseré gris, points ronds.',
                            'Boss = un point comme un autre ;',
                            'base et tourelles absentes.']),
    ('A - Tactique', design_a, ['Panneau translucide, coins verts (ANTIDOTE).',
                                'Barres au bord = hors champ.',
                                'Compteur et distance sous le cadre.']),
    ('B - Radar rond', design_b, ['Disque, portée, cône de vue.',
                                  'Arcs rouges sur la jante : plus épais =',
                                  'plus nombreux. Disque fait en mesh.']),
    ('C - Calque sans fond', design_c, ['Aucun cadre, bords fondus.',
                                        'Horde regroupée en blocs chiffrés.',
                                        'La plus légère, la moins contrastée.']),
]


def vision_verte(im):
    """Pire cas : toute l'image passée au vert monochrome (forme et luminance seules)."""
    lum = im.convert('L')
    return Image.merge('RGB', [lum.point(lambda v, k=k: int(v * k)) for k in (0.22, 1.0, 0.3)])


def legende(d, x, y):
    f = police(20)
    items = [(lambda px, py: carre(d, px, py, 3, ROUGE), 'ennemi'),
             (lambda px, py: boss(d, px, py), 'boss'),
             (lambda px, py: losange(d, px, py, 8, VERT), 'objectif'),
             (lambda px, py: tourelle(d, px, py), 'tourelle'),
             (lambda px, py: maison(d, px, py), 'base')]
    for dessin, nom in items:
        dessin(x, y)
        d.text((x + 20, y), nom, font=f, fill=TEXTE, anchor='lm')
        x += 70 + d.textlength(nom, font=f)


def main(sortie, designs=None, titre_planche=None, avec_legende=True):
    designs = designs or DESIGNS
    colw, gauche = 500, 20
    rangs = [
        ('Taille réelle (1080p), vision nocturne, situation normale', False, 'nuit', 1, None),
        ('Agrandi x1,6', False, 'nuit', 1.6, None),
        ('Horde : %d ennemis, boss, deux côtés attaqués, hors champ (x1,6, rue éclairée)'
         % len(scene(True)['ennemis']), True, 'eclaire', 1.6, None),
        ('Horde, taille réelle, image entièrement verte (pire cas : on ne lit que forme et clarté)',
         True, 'nuit', 1, vision_verte),
    ]
    haut = 190 + sum(int(H * r[3]) + 52 for r in rangs) + 60
    planche = Image.new('RGB', (gauche * 2 + colw * 4, haut), (18, 20, 22))
    d = ImageDraw.Draw(planche)
    d.fontmode = '1'
    d.text((gauche, 22), titre_planche or 'DEAD SIGNAL — mini-carte : l\'actuelle et trois propositions'.replace('—', '-'),
           font=police(36), fill=TEXTE)
    for i, (nom, _, notes) in enumerate(designs):
        x = gauche + i * colw
        d.text((x, 80), nom, font=police(30), fill=VERT)
        for j, ligne in enumerate(notes):
            d.text((x, 118 + j * 22), ligne, font=police(18), fill=(170, 168, 160))
    y = 196
    for titre, horde, vision, zoom, filtre in rangs:
        d.text((gauche, y), titre, font=police(22), fill=TEXTE)
        y += 34
        for i, (_, dessin, _) in enumerate(designs):
            im = dessin(fond(vision, 3), scene(horde)).convert('RGB')
            if filtre:
                im = filtre(im)
            if zoom != 1:
                im = im.resize((int(W * zoom), int(H * zoom)), Image.NEAREST)
            planche.paste(im, (gauche + i * colw, y))
        y += int(H * zoom) + 18
    if avec_legende:
        legende(d, gauche + 14, y + 20)
    planche.save(sortie)
    print(sortie, planche.size)


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(REF, 'apercu_minimap.png'))
