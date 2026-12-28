#!/usr/bin/env python3
"""Zombie Mode - Intrabrainous : preview.png, l'image de présentation du mod, 1024 x 1024.

Sean et Steve viennent du tableau du menu du jeu (bs_cutscene_art), agrandi au grain fin sans rien
redessiner de leurs visages ; la horde est faite des personnages et des portraits du jeu ; la brume, le sol
et les lettres sont dessinés ici. Choisie et approuvée par l'auteur du mod le 25/12/2026.

L'image DÉRIVE d'images du jeu : elle est déclarée DERIVED_GAME et ne passe le contrôle de
tools/provenance.py que par une exception attachée à son empreinte exacte. Lit _reference/ (jeu extrait,
jamais redistribué).   Usage : python3 tools/apercu.py [sortie.png]
"""
import math
import sys
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

RACINE = Path(__file__).resolve().parents[2]
PLANCHES = RACINE / '_reference' / 'game_extracted' / 'textures' / 'spritesheets'
N = 342


def planche(nom, x, y, l, h):
    return np.asarray(Image.open(PLANCHES / f'{nom}.png').convert('RGBA').crop((x, y, x + l, y + h))).copy()


def bruit(h, l, ex, ey, graine, n=3):
    """Bruit lisse entre 0 et 1 ; ex plus grand que ey donne des coups de pinceau couchés."""
    alea = np.random.default_rng(graine)
    s, t, a = 0, 0, 1.
    for _ in range(n):
        g = alea.random((int(h / ey) + 3, int(l / ex) + 3)).astype(np.float32)
        y, x = np.arange(h) / ey, np.arange(l) / ex
        i, j = y.astype(int), x.astype(int)
        fy, fx = (y - i)[:, None], (x - j)[None]
        fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
        v = ((g[i][:, j] * (1 - fx) + g[i][:, j + 1] * fx) * (1 - fy)
             + (g[i + 1][:, j] * (1 - fx) + g[i + 1][:, j + 1] * fx) * fy)
        s, t, a = s + v * a, t + a, a * .5
        ex, ey = max(1, ex / 2), max(1, ey / 2)
    return s / t


def lum(a):
    return a[..., 0] * .30 + a[..., 1] * .59 + a[..., 2] * .11


def polygone(h, l, points):
    im = Image.new('L', (l, h))
    ImageDraw.Draw(im).polygon([tuple(p) for p in points], 255)
    return np.asarray(im) > 0


def ovale(h, l, cx, cy, rx, ry):
    y, x = np.mgrid[:h, :l]
    return ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2


def decaler(m, dx, dy, vide=0):
    o = np.full_like(m, vide)
    h, l = m.shape[:2]
    o[max(0, dy):min(h, h + dy), max(0, dx):min(l, l + dx)] = \
        m[max(0, -dy):min(h, h - dy), max(0, -dx):min(l, l - dx)]
    return o


def ilots(m, mini):
    """Ne garde que les morceaux d'au moins « mini » pixels."""
    vu, out = np.zeros_like(m), np.zeros_like(m)
    h, l = m.shape
    for y0, x0 in zip(*np.nonzero(m)):
        if vu[y0, x0]:
            continue
        file, morceau = deque([(y0, x0)]), []
        vu[y0, x0] = True
        while file:
            y, x = file.popleft()
            morceau.append((y, x))
            for a, b in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                if 0 <= a < h and 0 <= b < l and m[a, b] and not vu[a, b]:
                    vu[a, b] = True
                    file.append((a, b))
        if len(morceau) >= mini:
            for y, x in morceau:
                out[y, x] = True
    return out


def rampe(v, teintes):
    """Applique une suite de teintes franches, comme les tableaux du jeu : pas de dégradé."""
    t = np.asarray(teintes, np.uint8)
    return t[np.clip((v * len(t)).astype(int), 0, len(t) - 1)]


def coller(toile, a, x, y, miroir=False):
    if miroir:
        a = a[:, ::-1]
    h, l = a.shape[:2]
    H, L = toile.shape[:2]
    x0, y0, x1, y1 = max(0, x), max(0, y), min(L, x + l), min(H, y + h)
    if x0 < x1 and y0 < y1:
        s = a[y0 - y:y1 - y, x0 - x:x1 - x]
        m = s[..., 3] > 127
        toile[y0:y1, x0:x1][m] = s[..., :3][m]


def coller4(fond, a, x, y):
    """Pose un morceau détouré sur un autre morceau détouré."""
    h, l = a.shape[:2]
    y0, x0, y1, x1 = max(0, y), max(0, x), min(fond.shape[0], y + h), min(fond.shape[1], x + l)
    s = a[y0 - y:y1 - y, x0 - x:x1 - x]
    m = s[..., 3] > 127
    fond[y0:y1, x0:x1][m] = s[m]


def reduire(a, f):
    """Réduit un personnage en gardant des aplats : moyenne, puis retour à ses propres teintes."""
    h, l = a.shape[:2]
    t = (max(1, round(l * f)), max(1, round(h * f)))
    p = a.astype(np.float32)
    p[..., :3] *= p[..., 3:] / 255
    q = np.stack([np.asarray(Image.fromarray(p[..., k]).resize(t, Image.BOX)) for k in range(4)], -1)
    q[..., :3] /= np.maximum(q[..., 3:], 1) / 255
    teintes = np.unique(a[a[..., 3] > 127][:, :3], axis=0).astype(np.float32)
    if len(teintes) > 200:
        teintes = teintes[:: len(teintes) // 200]
    o = np.zeros((t[1], t[0], 4), np.uint8)
    m = q[..., 3] > 127
    d = ((q[m][:, None, :3] - teintes[None]) ** 2).sum(-1)
    o[m] = np.concatenate([teintes[d.argmin(1)], np.full((m.sum(), 1), 255.)], 1)
    return o


def detourer(boite, points, horizon, moins=()):
    """Extrait un personnage d'un tableau de fin (baie vitrée claire, sol bleu-vert)."""
    x, y, l, h = boite
    a = planche('bs_cutscene_art', x, y, l, h)
    c = a[..., :3].astype(int)
    r, g, b = c[..., 0], c[..., 1], c[..., 2]
    v = lum(c)
    haut = np.arange(h)[:, None] < horizon
    seuil = (np.arange(h)[:, None] > horizon - 3) & (np.arange(h)[:, None] < horizon + 17)
    fond = np.where(haut, (v > 112) | ((b > r + 6) & (v > 88)), ((g > r + 9) & (b > r + 9)) | (v > 112))
    fond |= seuil & ((g > r + 3) | (v < 3))
    m = polygone(h, l, points) & ~fond
    for q in moins:
        m &= ~polygone(h, l, q)
    m = ilots(m, 60)
    m = ~ilots(~m, 14)
    a[..., 3] = m * 255
    return a


def personnages():
    t = lambda pts: [(x / 3, y / 3) for x, y in pts]     # points relevés sur un agrandissement x3
    bras = detourer((110, 474, 300, 226), t([
        (505, 60), (530, 28), (595, 32), (612, 80), (602, 132), (640, 156), (690, 155), (722, 138), (768, 160),
        (765, 186), (745, 190), (700, 222), (640, 248), (602, 238), (606, 290), (636, 400), (634, 500), (630, 600),
        (682, 640), (682, 672), (560, 672), (562, 560), (556, 436), (524, 520), (524, 604), (470, 636), (448, 622),
        (466, 560), (486, 480), (488, 300), (484, 150), (512, 104)]), 150,
        [t([(722, 130), (900, 170), (900, 200), (745, 176), (738, 200), (728, 196), (730, 170), (720, 160)])])
    dos = detourer((879, 90, 100, 220), t([
        (134, 60), (160, 26), (205, 30), (214, 90), (206, 104), (262, 122), (284, 190), (294, 280), (286, 350),
        (262, 366), (258, 330), (250, 340), (262, 560), (254, 628), (214, 628), (208, 560), (196, 380), (180, 380),
        (160, 520), (158, 612), (114, 612), (112, 500), (118, 400), (120, 356), (96, 350), (88, 280), (96, 190),
        (120, 128), (164, 104)]), 150, [t([(244, 225), (262, 225), (258, 336), (248, 336)])])
    soldat = detourer((180, 90, 100, 220), t([
        (116, 50), (150, 20), (188, 32), (192, 84), (178, 112), (170, 120), (204, 190), (208, 262), (190, 266),
        (204, 300), (204, 340), (186, 352), (152, 390), (150, 480), (146, 560), (200, 624), (196, 636), (90, 636),
        (88, 520), (84, 300), (70, 190), (74, 130), (104, 104)]), 150)
    # l'homme penché sur la table du menu : bras écartés vers l'avant
    table = planche('bs_main_menu', 170, 716, 150, 154)
    m = polygone(154, 150, [(38, 131), (0, 131), (0, 0), (149, 0), (149, 40), (132, 128), (142, 140), (138, 146), (116, 142),
                            (116, 131), (38, 131)]) | polygone(154, 150, [(0, 131), (18, 131), (20, 139), (6, 147), (0, 143)])
    peau = (table[..., 0].astype(int) > table[..., 1] + 30) & (table[..., 0] > 95)
    bas = np.arange(154)[:, None] >= 131
    m &= ~bas | peau
    m &= ~polygone(154, 150, [(138, 50), (149, 50), (149, 64), (138, 64)])
    m &= ~(polygone(154, 150, [(104, 142), (149, 142), (149, 153), (104, 153)]))
    m[:4] = False
    table[..., 3] = np.where(ilots(m & (table[..., 3] > 0), 20), 255, 0)
    mains = table[131:].copy()          # le bord de la table coupait les poignets
    table[131:] = 0
    coller4(table, mains, 0, 128)
    return dict(bras=bras, dos=dos, soldat=soldat, penche=table)


def portrait(x, y):
    """Un visage du jeu, sans son fond uni."""
    a = planche('bs_portraits', x, y, 78, 87)
    fond = np.abs(a[..., :3].astype(int) - (19, 20, 28)).sum(-1) < 14
    bord = np.zeros((89, 80), bool)
    bord[1:-1, 1:-1] = fond
    bord[0], bord[:80, 0], bord[:80, -1] = True, True, True
    vu, file = np.zeros_like(bord), deque([(0, 0)])
    vu[0, 0] = True
    while file:
        i, j = file.popleft()
        for p, q in ((i + 1, j), (i - 1, j), (i, j + 1), (i, j - 1)):
            if 0 <= p < 89 and 0 <= q < 80 and bord[p, q] and not vu[p, q]:
                vu[p, q] = True
                file.append((p, q))
    m = ilots(~vu[1:-1, 1:-1], 30)
    # épaules et cheveux noirs se confondent avec le fond : on les rend au personnage
    m |= polygone(87, 78, [(0, 87), (0, 79), (13, 70), (24, 64), (56, 64), (66, 70), (78, 78), (78, 87)])
    if (x, y) in ((237, 176), (553, 176)):
        m |= ovale(87, 78, 42 if x == 237 else 40, 30, 23, 27) < 1
    if x == 237:
        m |= polygone(87, 78, [(40, 20), (62, 18), (68, 40), (70, 70), (50, 80)])
    a[..., 3] = np.where(ilots(m, 30), 255, 0)
    return a


# mêmes ombres violettes que le jeu, chair qui vire au gris-vert
ETOFFES = dict(
    chemise=[(24, 22, 30), (40, 37, 45), (60, 56, 62), (84, 79, 80), (110, 104, 98), (134, 126, 112)],
    olive=[(15, 16, 18), (25, 28, 26), (38, 43, 34), (54, 60, 43), (72, 77, 54), (90, 92, 66)],
    bleu=[(14, 15, 26), (22, 25, 41), (32, 38, 58), (46, 55, 76), (64, 75, 94), (84, 95, 108)],
    rouille=[(20, 13, 19), (38, 21, 27), (60, 31, 34), (84, 45, 42), (108, 62, 52), (130, 82, 64)],
)
CHAIR = [(16, 14, 22), (24, 21, 31), (36, 32, 41), (50, 47, 52), (66, 65, 60), (84, 87, 70), (104, 110, 82),
         (126, 132, 96), (150, 155, 112), (178, 180, 134), (204, 202, 160)]


def oeil(a, x, y, g=1.):
    """Orbite creusée, œil laiteux qui prend la lumière."""
    h, l = a.shape[:2]
    d = a[..., 3] > 0
    o = ovale(h, l, x + .5, y + .5, 6.2 * g, 4.2 * g)
    a[(o < 1) & d, :3] = np.maximum(a[..., :3] * .45, (14, 11, 18))[(o < 1) & d]
    a[(o < .48) & d, :3] = (15, 10, 17)
    if g >= .8:
        a[y - 1:y + 2, x - 1:x + 3, :3] = (118, 122, 84)
        a[y:y + 2, x:x + 2, :3] = (238, 240, 196)
        a[y, x - 2, :3] = a[y, x + 3, :3] = (70, 60, 52)
    elif g >= .4:
        a[y, x:x + 2, :3] = (232, 232, 182)
        a[y + 1, x:x + 2, :3] = (110, 108, 78)
    else:
        a[y, x, :3] = (232, 228, 176)


def infecter(a, graine, peau=None, plaies=.30, habit=None, taille=None):
    """Chair grise et verte, plaies ouvertes, vêtements passés et troués."""
    a = a.copy()
    h, l = a.shape[:2]
    c = a[..., :3].astype(int)
    v = lum(c) / 255
    if peau is None:
        peau = (c[..., 0] > c[..., 1] + 24) & (v > .22)
    dedans = a[..., 3] > 0
    nerf = (bruit(h, l, 5, 5, graine) - .5) * .10
    a[peau & dedans, :3] = rampe(np.clip(v * 1.18 + nerf, 0, .99), CHAIR)[peau & dedans]
    tissu = dedans & ~peau
    gris = np.stack([v * 255] * 3, -1)
    a[tissu, :3] = np.clip(c * .62 + gris * .30, 0, 255)[tissu]
    if habit:       # vêtement repeint : la même étoffe, d'une autre couleur
        haut = tissu & (np.arange(h)[:, None] < (taille or h)) & (np.arange(h)[:, None] > h * .13)
        plis = np.clip(v * 2.3 + (bruit(h, l, 7, 16, graine + 6, 2) - .5) * .75, 0, .99)
        a[haut, :3] = rampe(plis, habit)[haut]
    # lividités, puis plaies : bord sombre, chair vive, un éclat
    n = bruit(h, l, 9, 7, graine + 2, 2)
    s = 1 - plaies * .9
    for bas, haut, tons in ((s - .06, s, [(40, 20, 30), (62, 34, 40)]), (s, 9, [(70, 16, 24), (104, 26, 30), (142, 50, 44)])):
        z = (n > bas) & (n <= haut) & dedans & (v > .10)
        a[z, :3] = rampe(np.clip(v * 1.5, 0, .99), tons)[z]
    trous = (bruit(h, l, 6, 9, graine + 3, 2) > .84) & tissu
    a[trous, :3] = (15, 11, 17)
    # bords mordus
    voisin = decaler(dedans, 1, 0) & decaler(dedans, -1, 0) & decaler(dedans, 0, 1) & decaler(dedans, 0, -1)
    a[dedans & ~voisin & (bruit(h, l, 4, 4, graine + 4) > .60), 3] = 0
    return a


def eclairer(a, dx, dy, tons, sombre=.5, epais=3, graine=0, doux=0.):
    """Contre-jour : le corps s'assombrit, le bord tourné vers la lampe s'allume par paliers."""
    a = a.copy()
    d = a[..., 3] > 0
    h, l = d.shape
    c = a[..., :3].astype(np.float32)
    n = bruit(h, l, 6, 4, graine + 9)
    f = np.full((h, l), sombre, np.float32)
    if doux:        # un peu de lumière gagne le côté exposé
        u = (np.mgrid[:h, :l][1] / max(1, l - 1) - .5) * np.sign(dx) + .5
        f = f + np.floor((u + (n - .5) * .5) * 4) / 4 * doux
    c = c * f[..., None]
    c = np.maximum(c, np.array((10, 9, 14), np.float32))
    lisere = np.zeros((h, l), int)
    for k in range(1, epais + 1):
        lisere += (d & ~decaler(d, -round(dx * k), -round(dy * k)))
    force = lisere + (n > .62) - (n < .36)
    for k, ton in enumerate(tons):       # du plus sourd au plus vif
        z = d & (lisere > 0) & (force > k)
        c[z] = c[z] * .25 + np.array(ton, np.float32) * .75
    a[..., :3] = np.clip(c, 0, 255)
    return a


VISAGES = dict(     # nom : coin dans la planche, yeux, bouche
    chauve=((0, 0), (30, 35), (53, 33), (43, 60, 10, 11)),
    femme=((158, 88), (26, 34), (47, 37), (31, 56, 8, 8)),
    dur=((0, 176), (27, 33), (52, 31), (43, 55, 9, 9)),
    long=((237, 176), (23, 33), (38, 33), (33, 55, 7, 9)),
    gros=((316, 176), (25, 42), (41, 40), (37, 64, 9, 10)),
    barbu=((553, 176), (28, 38), (52, 38), (40, 63, 10, 10)),
    vieux=((237, 264), (28, 36), (50, 36), (39, 59, 10, 10)),
    front=((395, 264), (30, 42), (49, 42), (39, 62, 10, 10)),
)


def petite_tete(nom, graine, f):
    """Le même visage, vu de plus loin : yeux et bouche redessinés à la taille des pixels."""
    coin, o1, o2, b = VISAGES[nom]
    a = portrait(*coin)
    c = a[..., :3].astype(int)
    froid = c[..., 2] > c[..., 0] + 60
    c[froid] = np.stack([lum(c)[froid] * .8 + 20] * 3, -1)
    a[..., :3] = np.clip(c, 0, 255)
    a[60:, :, 3] = np.where(np.abs(np.arange(78) - b[0]) < 17, a[60:, :, 3], 0)       # le cou seul
    a = reduire(infecter(a, graine, peau=lum(c) > 30, plaies=.27), f)
    h, l = a.shape[:2]
    x, y, rx, ry = (round(v * f) for v in b)
    rx, ry = max(2, rx), max(2, ry)
    d = a[..., 3] > 0
    o = ovale(h, l, x, y, rx, ry)
    a[(o < 2.4) & d, :3] = np.maximum(a[..., :3] * (.95, .35, .42), (34, 10, 18))[(o < 2.4) & d]
    a[(o <= 1.05) & d, :3] = (13, 7, 13)
    for i in range(x - rx + 1, x + rx, 2):
        if d[max(0, y - ry + 1), i]:
            a[max(0, y - ry + 1), i, :3] = (176, 164, 126)
    for q in (o1, o2):
        oeil(a, round(q[0] * f), round(q[1] * f), .45 if f > .33 else .3)
    return a


def _alphabet(e=.170, b=.150, c=.075):
    """Capitales très étroites et grasses, hauteur 1, dessinées ici (aucune police)."""
    L = .46
    m = .5 - b / 2

    def bloc(x0, y0, x1, y1, hg=0, hd=0, bd=0, bg=0):
        return [(x0 + hg, y0), (x1 - hd, y0), (x1, y0 + hd), (x1, y1 - bd),
                (x1 - bd, y1), (x0 + bg, y1), (x0, y1 - bg), (x0, y0 + hg)]
    i, o = c * .4, c * 1.9            # le O bien rond : il ne se lit pas D
    return {
        'O': (L, [bloc(0, 0, L, 1, o, o, o, o)], [bloc(e, b, L - e, 1 - b, i * 1.6, i * 1.6, i * 1.6, i * 1.6)]),
        'D': (L, [bloc(0, 0, L, 1, 0, c, c, 0)], [bloc(e, b, L - e, 1 - b, 0, i, i, 0)]),
        'U': (L, [bloc(0, 0, L, 1, 0, 0, c, c)], [bloc(e, -1, L - e, 1 - b, 0, 0, i, i)]),
        'I': (e, [bloc(0, 0, e, 1)], []),
        'T': (.44, [bloc(0, 0, .44, b), bloc(.22 - e / 2, 0, .22 + e / 2, 1)], []),
        'E': (.38, [bloc(0, 0, e, 1), bloc(0, 0, .38, b), bloc(0, m, .34, m + b), bloc(0, 1 - b, .38, 1)], []),
        'Z': (.42, [bloc(0, 0, .42, b), bloc(0, 1 - b, .42, 1),
                    [(.42 - e * 1.12, b * .9), (.42, b * .9), (e * 1.12, 1 - b * .9), (0, 1 - b * .9)]], []),
        'N': (.50, [bloc(0, 0, e, 1), bloc(.50 - e, 0, .50, 1),
                    [(0, 0), (e * 1.02, 0), (.50, 1), (.50 - e * 1.02, 1)]], []),
        'M': (.64, [bloc(0, 0, e, 1), bloc(.64 - e, 0, .64, 1),
                    [(0, 0), (e, 0), (.32, .48), (.64 - e, 0), (.64, 0), (.37, .82), (.27, .82)]], []),
        'A': (.48, [bloc(0, 0, .48, 1, c * 1.5, c * 1.5)],
              [bloc(e, b, .48 - e, .55, i, i), bloc(e, .55 + b * .9, .48 - e, 2)]),
        'B': (L, [bloc(0, 0, L - .01, .5, 0, c, c * .5, 0), bloc(0, .5, L, 1, 0, c * .5, c, 0)],
              [bloc(e, b, L - e, m + .01, 0, i, i, 0), bloc(e, m + b - .01, L - e, 1 - b, 0, i, i, 0)]),
        'R': (.48, [bloc(0, 0, .47, .58, 0, c, c, 0), bloc(0, 0, e, 1),
                    [(.17, .50), (.17 + e * 1.2, .50), (.50, 1), (.50 - e * 1.12, 1)]],
              [bloc(e, b, .47 - e, .58 - b, 0, i, i, 0)]),
        'S': (.45, [bloc(0, 0, .45, .575, c, c, 0, c), bloc(0, .425, .45, 1, 0, c, c, c)],
              [bloc(e, b, .8, .425, i, 0, 0, 0), bloc(-.2, .575, .45 - e, 1 - b, 0, 0, i, 0),
               bloc(.45 - e, .30, .8, .425), bloc(-.2, .575, e, .70)]),
    }


ALPHABET = _alphabet()


def mot(texte, largeur, hauteur, ecart=.075, blanc=.26):
    """Masque d'un mot, étiré pour remplir exactement largeur x hauteur."""
    e = 6
    total = sum(ALPHABET[c][0] if c != ' ' else blanc for c in texte) + ecart * (len(texte) - 1)
    im, x = Image.new('L', (largeur * e, hauteur * e)), 0
    for c in texte:
        if c == ' ':
            x += blanc + ecart
            continue
        l, plein, vide = ALPHABET[c]
        lettre = Image.new('L', im.size)
        d = ImageDraw.Draw(lettre)
        for polys, ton in ((plein, 255), (vide, 0)):
            for poly in polys:
                d.polygon([((x + px) / total * im.width, py * im.height) for px, py in poly], ton)
        im.paste(255, mask=lettre)
        x += l + ecart
    return np.asarray(im.resize((largeur, hauteur), Image.BOX)) > 127


def agrandir(a, z, boite=None):
    """Agrandit z fois (réel) un morceau RVB. Chaque pixel fin prend l'une des teintes voisines
    du tableau : les courbes deviennent lisses sans flou ni teinte inventée.
    boite = (x0, y0, x1, y1) dans l'image d'origine, réels admis."""
    h, l = a.shape[:2]
    x0, y0, x1, y1 = boite or (0, 0, l, h)
    L, H = round((x1 - x0) * z), round((y1 - y0) * z)
    im = Image.fromarray(a[..., :3])
    cible = np.asarray(im.resize((L, H), Image.BICUBIC, box=(x0, y0, x1, y1))).astype(np.float32)
    cx = np.clip(((np.arange(L) + .5) / z + x0).astype(int), 0, l - 1)
    cy = np.clip(((np.arange(H) + .5) / z + y0).astype(int), 0, h - 1)
    src = a[..., :3].astype(np.float32)
    mieux, out = np.full((H, L), 1e9, np.float32), np.zeros((H, L, 3), np.float32)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            t = src[np.clip(cy + dy, 0, h - 1)][:, np.clip(cx + dx, 0, l - 1)]
            d = ((t - cible) ** 2 * (.30, .59, .11)).sum(-1)
            m = d < mieux
            mieux[m], out[m] = d[m], t[m]
    return out.astype(np.uint8)


def masque(m, z, boite):
    """Le même agrandissement pour un détourage."""
    L, H = round((boite[2] - boite[0]) * z), round((boite[3] - boite[1]) * z)
    im = Image.fromarray(m.astype(np.uint8) * 255).resize((L, H), Image.BICUBIC, box=boite)
    return np.asarray(im) > 127


X0, Y0 = 155, 4         # coin de la toile dans le tableau d'origine


def pts(*l):
    """Points relevés sur un agrandissement x3 du tableau (coin 120, 20) -> toile."""
    return [(x / 3 + 120 - X0, y / 3 + 20 - Y0) for x, y in l]


HEROS = pts((305, 160), (300, 140), (320, 108), (345, 92), (385, 80), (440, 74), (485, 88), (500, 125), (511, 175),
            (497, 200), (494, 238), (522, 262), (572, 288), (612, 322), (634, 362), (645, 392), (656, 384), (652, 330),
            (649, 262), (657, 210), (688, 168), (735, 155), (782, 170), (804, 203), (810, 260), (803, 330), (796, 382),
            (804, 408), (832, 428), (882, 453), (914, 488), (921, 540), (916, 600), (930, 646), (958, 682), (976, 670),
            (986, 678), (978, 702), (1012, 735), (1060, 762), (1160, 828), (1160, 1020), (60, 1020), (100, 760),
            (120, 730), (180, 618), (200, 610), (220, 624), (240, 617), (258, 622), (288, 586), (326, 535), (352, 460),
            (359, 420), (382, 340), (406, 312), (418, 296), (396, 304), (380, 280), (362, 264), (356, 236), (344, 214),
            (342, 190), (320, 178))


W = 1024
CONTOUR = [(x + 155, y + 4) for x, y in HEROS]
LUNE = [(44, 40, 92), (96, 60, 150), (214, 74, 160)]


def detourage():
    """Contour des héros : sans le ciel resté au bord, cheveux de Sean en mèches."""
    t = planche('bs_cutscene_art', 0, 1498, 640, 360)[..., :3].astype(int); m = polygone(360, 640, CONTOUR)
    ciel = (t[..., 2] > t[..., 1] + 5) & (t[..., 0] < 62) & (t[..., 1] < 34) & (t[..., 2] < 66)
    y, x = np.mgrid[:360, :640]; steve = (x > 338) & (y < 185)
    for _ in range(5):                             # on ronge depuis l'extérieur, un pixel à la fois
        bord = m & ~(decaler(m, 1, 0) & decaler(m, -1, 0) & decaler(m, 0, 1) & decaler(m, 0, -1))
        m &= ~(bord & ciel & steve)
    return ilots(m, 200)


def meches(z, x0, y0, h):
    """Mèches de cheveux au grain fin, sur l'arrière du crâne : (polygones) dans la toile."""
    im = Image.new('L', (W, h)); d = ImageDraw.Draw(im); alea = np.random.default_rng(12)
    arc = [(246, 47), (258, 44), (270, 44), (281, 48), (288, 56), (291, 66), (290, 78), (287, 90)]
    s = np.linspace(0, len(arc) - 1, 46); xs, ys = (np.interp(s, range(len(arc)), [p[k] for p in arc]) for k in (0, 1))
    for i in range(1, 45):
        nx, ny = ys[i + 1] - ys[i - 1], -(xs[i + 1] - xs[i - 1]); q = math.hypot(nx, ny); nx, ny = nx / q, ny / q
        l, b = alea.uniform(.3, 1.5), alea.uniform(1.4, 2.6)
        tx, ty = -ny, nx                           # la pointe part vers la nuque
        p = [(xs[i] - tx * b - nx * 3, ys[i] - ty * b - ny * 3), (xs[i] + tx * b - nx * 3, ys[i] + ty * b - ny * 3),
             (xs[i] + nx * l + tx * l * 2.4, ys[i] + ny * l + ty * l * 2.4)]
        d.polygon([((a - x0) * z, (c - y0) * z) for a, c in p], 255)
    return np.asarray(im) > 0


def heros(toile, z, x0, y0):
    """Sean et Steve, z fois le tableau, coin du tableau (x0, y0) en haut à gauche de la toile."""
    t = planche('bs_cutscene_art', 0, 1498, 640, 360)[..., :3]
    boite = (x0, y0, x0 + W / z, min(264, y0 + W / z))
    a = agrandir(t, z, boite)
    m = masque(detourage(), z, boite); h = len(a); k = meches(z, x0, y0, h) & ~m
    yy = np.arange(h)[:, None] / z + y0; xx = np.arange(W)[None] / z + x0
    toile[:h][k] = (14, 12, 17)
    # la nuque et le dessus du crâne : bord rongé en fines mèches
    dents = (bruit(h, W, 7, 3.5, 77, 2) > .60) & (yy < 92) & (xx > 246) & (xx < 300)
    fin = m & ~(np.asarray(Image.fromarray(m.astype(np.uint8) * 255).filter(ImageFilter.MinFilter(9))) > 0)
    toile[:h][m & ~(dents & fin)] = a[m & ~(dents & fin)]


def silhouettes(tons, graine=5):
    """Des infectés entiers, dessinés à partir des personnages du jeu : debout, penchés, bras tendus."""
    p = personnages(); noms, etoffes = list(VISAGES), list(ETOFFES); out = []
    for k in range(16):
        pose = ('dos', 'bras', 'soldat', 'dos')[k % 4]
        a = infecter(p[pose], graine + k, habit=ETOFFES[etoffes[k % 4]], taille=100)
        out.append((pose, a, noms[k % 8], k))
    return out


def horde(toile, rangs, brume, tons, graine, trous=()):
    """rangs : (pieds, hauteur, pas, voile). Du fond vers l'avant ; voile = part de brume."""
    alea = np.random.default_rng(graine); corps = silhouettes(tons)
    for n, (pieds, haut, pas, voile) in enumerate(rangs):
        x = -haut * .3 + alea.uniform(0, pas)
        while x < W + 10:
            pose, a, visage, k = corps[int(alea.integers(len(corps)))]
            f = haut * alea.uniform(.90, 1.10) / 214
            q = reduire(a, f)
            if pose == 'dos':                      # vu de dos dans le tableau : on lui rend un visage
                q[:round(28 * f), :, 3] = 0
                coller4(q, petite_tete(visage, k, .42 * f), round(35 * f), round(5 * f))
            if alea.random() < .5:
                q = q[:, ::-1].copy()
            yeux = (q[..., 0] > 200) & (q[..., 1] > 200) & (q[..., 3] > 0)
            b = eclairer(q, 1 if x < W / 2 else -1, -.6, tons, .62, 2 if haut > 90 else 1, k, .2)
            c = b[..., :3].astype(np.float32) * (1 - voile) + np.array(brume, np.float32) * voile
            b[..., :3] = c; b[yeux, :3] = (250, 236, 170)
            b = np.asarray(Image.fromarray(b).rotate(alea.uniform(-13, 13), Image.NEAREST, expand=True))
            px = int(x)
            if not any(g < px + b.shape[1] / 2 < d for g, d in trous):
                coller(toile, b, px, int(pieds + alea.integers(-haut // 9, haut // 9 + 1)) - b.shape[0])
            x += pas * alea.uniform(.7, 1.3)


def nappe(toile, y0, y1, ton, force, graine, ex=190, ey=26, bas=None):
    """Fumée ou brume : grandes touches couchées, trois paliers francs, plus denses au milieu."""
    y = np.arange(W)[:, None]; v = bruit(W, W, ex, ey, graine, 4)
    bande = np.clip(1 - np.abs((y - (y0 + y1) / 2) / ((y1 - y0) / 2)) ** 2, 0, 1)
    k = np.floor(np.clip((v - .30) * 2.6, 0, 1) * bande * 5 + .5) / 5 * force
    toile[:] = toile * (1 - k[..., None]) + np.array(ton, np.float32) * k[..., None]


def sol(toile, y0, loin, pres, graine):
    """L'avenue : touches couchées qui s'élargissent vers nous, reflets près de l'horizon."""
    h = W - y0; y = np.arange(h)[:, None] / h; out = np.zeros((h, W, 3), np.float32)
    v = np.concatenate([bruit(h, W, 60, 4, graine)[:h // 4], bruit(h, W, 110, 9, graine + 1)[h // 4:]])
    t = np.ceil(np.clip((1 - y * 2.2) + (v - .5) * .9, 0, 1) * 6) / 6
    out[:] = np.array(pres) * (1 - t[..., None]) + np.array(loin) * t[..., None]
    toile[y0:] = out


def assombrir(toile, y0, y1, bas, graine):
    """Le bas s'éteint en quelques paliers francs, aux bords ondulés comme des coups de pinceau."""
    y = np.arange(W)[:, None]; u = np.clip((y - y0) / (y1 - y0), 0, 1)
    t = np.clip(u + (bruit(W, W, 120, 60, graine, 2) - .5) * 1.1 * np.minimum(u * 4, 1) * (1 - u), 0, 1)
    toile[:] = toile * (1 - (1 - bas) * np.floor(t * 5 + .3) / 5)[..., None]


def titrer(toile, y=790, h1=130, h2=70, marge=42, graine=15):
    """Le même titre qu'avant, au grain fin."""
    l = W - 2 * marge; tons = ((226, 38, 58), (196, 26, 46), (148, 12, 40))
    for y0, h, texte, ec in ((y, h1, 'ZOMBIE MODE', .075), (y + h1 + 12, h2, 'INTRABRAINOUS', .10)):
        m = np.zeros((W, W), bool); m[y0:y0 + h, marge:marge + l] = mot(texte, l, h, ec)
        alea = np.random.default_rng(graine + h); yy, xx = np.mgrid[:W, :W]; coupe = np.zeros_like(m)
        for _ in range(8 if h > 90 else 6):
            cx, cy, a = alea.uniform(marge, W - marge), alea.uniform(y0 + 10, y0 + h - 10), -alea.uniform(.35, .75)
            u = (xx - cx) * math.cos(a) + (yy - cy) * math.sin(a); v = -(xx - cx) * math.sin(a) + (yy - cy) * math.cos(a)
            coupe |= np.abs(v) < np.maximum(0, 1 - (np.abs(u) / alea.uniform(36, 80)) ** 2) * (3.4 if h > 90 else 2.2)
        bord = np.asarray(Image.fromarray(m.astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(13))) > 0
        toile[bord] = (9, 7, 12)
        k = ((np.arange(W) - y0) / h)[:, None]
        ton = np.where(k < .62, 0, np.where(k < .72, 1, 2)); c = np.array(tons, np.float32)[np.broadcast_to(ton, (W, W))]
        toile[m] = c[m]; toile[m & coupe] = c[m & coupe] * .28


def masse(toile, y0, y1, ton, graine):
    """La foule trop lointaine pour être comptée : une ligne de têtes et d'épaules serrées."""
    alea = np.random.default_rng(graine); im = Image.new('L', (W, W)); d = ImageDraw.Draw(im); x = -4
    while x < W:
        h, l = alea.uniform(.65, 1) * (y1 - y0), alea.uniform(6, 9); y = y1 - h
        d.ellipse([x + l * .28, y, x + l * .72, y + l * .6], 255); d.rectangle([x, y + l * .6, x + l, y1], 255)
        if alea.random() < .3:
            d.line([x + l * .5, y + l * .8, x + l * alea.uniform(-.8, 1.8), y - l * .5], 255, 2)
        x += l * alea.uniform(.6, 1.1)
    toile[np.asarray(im) > 0] = ton


def composer():
    """La nuit bleue et rose de l'affiche du jeu ; la horde sort de la brume devant la ville éteinte."""
    z = 3.2; fond = planche('bs_cutscene_art', 0, 1498, 640, 360)[..., :3]
    # les deux bords du tableau, sans les héros ; la jonction passe derrière la cagoule
    g, d = fond[:262, 4:334].copy(), np.concatenate([np.zeros((262, 196, 3), np.uint8), fond[:262, 506:640]], 1)
    saut = 196 + ((bruit(262, 1, 1, 2, 8, 3)[:, 0] - .5) * 34).astype(int)
    decor = d.copy()
    for y in range(262):
        s = min(saut[y], 202); decor[y, :s] = g[y, :s]
        if s < 196:
            decor[y, s:196] = fond[y, 506:506 + 196 - s][::-1]
    t = np.zeros((W, W, 3), np.float32); v = agrandir(decor, z, (0, 102, W / z, 262)); t[:len(v)] = v * 1.3
    sol(t, 505, (46, 41, 84), (12, 11, 20), 7)
    nappe(t, 380, 560, (84, 72, 146), .66, 41, 230, 26); masse(t, 488, 512, (44, 38, 80), 3)
    horde(t, ((534, 40, 11, .42), (556, 52, 17, .28), (586, 68, 26, .15), (628, 92, 44, .04)), (66, 58, 118), LUNE, 31)
    nappe(t, 520, 680, (60, 52, 108), .5, 43, 220, 28)
    heros(t, z, 163, 20); assombrir(t, 745, 800, .05, 7); t[790:] = (9, 7, 12); titrer(t); return Image.fromarray(np.clip(t, 0, 255).astype(np.uint8))


if __name__ == '__main__':
    sortie = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1] / 'preview.png'
    composer().save(sortie, optimize=True)
    print('%s : %d Ko' % (sortie, sortie.stat().st_size // 1024))
