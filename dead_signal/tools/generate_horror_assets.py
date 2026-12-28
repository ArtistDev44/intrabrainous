#!/usr/bin/env python3
"""DEAD SIGNAL : mobilier d'horreur des bâtiments de campagne, cachettes d'infectés et traces, vus de dessus.

Produit files/textures/world/ds_horror.png et .txt. Dessin original, entièrement calculé ici : aucun pixel
du jeu n'est lu ni copié.

Chaque objet est un petit relief : des formes (tracées 4 fois plus fin puis réduites) reçoivent une
hauteur et une matière. L'éclairage, venu du haut, se calcule sur ce relief ; chaque matière est une
rampe de 6 tons (ombres froides, lumières chaudes), tramée là où il le faut, avec sa texture (veines
du bois, métal brossé, rouille, plis, crasse). Les ombres portées au sol sont les seuls pixels
translucides, avec le plastique et le verre.

Le dos des meubles est en haut de l'image, leur face vers le bas ; la carte les tourne.
Les tailles et les boîtes sont un contrat avec files/scripts/world_art.lua (HORROR_BOXES),
tools/map_sourdine/horreur.py et tests/ds_test_horror_assets.py.

Usage : generate_horror_assets.py [dossier de sortie] [--planche]
  --planche : écrit aussi campagne/maquettes/v6/assets_v2.png
"""
import math
import os
import random
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate_world_art as art  # noqa: E402

LARGEUR = 512
FIN = 4                                   # suréchantillonnage des formes


def _rampe(code):
    """6 tons : ombres tirées vers un violet froid, lumières vers un ivoire chaud."""
    base = np.array([int(code[i:i + 2], 16) for i in (0, 2, 4)], float)
    froid, chaud = np.array((27, 22, 36), float), np.array((238, 228, 200), float)
    tons = []
    for vers, q in ((froid, .68), (froid, .46), (froid, .23), (base, 0), (chaud, .18), (chaud, .38)):
        tons.append(base * (1 - q) + vers * q)
    return np.array(tons).round().astype(np.uint8)


# Palette désaturée, dans les tons du jeu (ardoise, mauve, sarcelle, brun).
MATIERES = {
    'chene': '5a4034', 'bois': '80593f', 'pin': 'a27c55', 'acajou': '5e3532',
    'metal': '777d82', 'acier': 'a3aaac', 'fonte': '464b52', 'rouille': '7d4a32', 'laiton': 'b0924f',
    'drap': 'b7b8ad', 'blanc': 'cdcabb', 'ecru': 'b0a68c', 'rouge': '89393a', 'bordeaux': '642c35',
    'bleu': '4d6378', 'bache': '486a80', 'sarcelle': '41696b', 'kaki': '626549', 'olive': '4b503b',
    'carton': '96764f', 'kraft': 'ae9065', 'pierre': '838080', 'ardoise': '34493f', 'email': 'c6c1ac',
    'jaune': 'bb9138', 'vert': '5b7a54', 'noir': '2b2a2f', 'cuir': '664b3c',
    'chair': 'a9896f', 'livide': '8b9079', 'cheveux': '43322a', 'gris': '8a847c',
    'sang': '6d2224', 'seche': '4a2220', 'tache': '8b7c5c', 'eau': '33565a', 'verre': '8fb4b4',
    'ichor': '2a5019', 'flamme': 'e39a3a', 'papier': 'c3bb9f', 'craie': 'c9ccc0', 'moisi': '5d6248',
}
NOMS = list(MATIERES)
RAMPES = np.stack([_rampe(MATIERES[n]) for n in NOMS])
CONTOUR = np.array((28, 24, 30), float)
BAYER = (np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) + .5) / 16 - .5


def bruit(h, w, rng, maille, octaves=2):
    """Bruit de valeurs dans [-1, 1] ; maille = (ly, lx) ou un nombre, en pixels."""
    ly, lx = maille if isinstance(maille, tuple) else (maille, maille)
    total, poids, amp = np.zeros((h, w)), 0, 1.0
    for o in range(octaves):
        gy, gx = max(1.0, ly / 2 ** o), max(1.0, lx / 2 ** o)
        ny, nx = int(h / gy) + 3, int(w / gx) + 3
        g = np.array([[rng.uniform(-1, 1) for _ in range(nx)] for _ in range(ny)])
        y, x = np.arange(h) / gy + rng.random(), np.arange(w) / gx + rng.random()
        yi, xi = y.astype(int), x.astype(int)
        fy, fx = (y - yi)[:, None], (x - xi)[None, :]
        fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
        v = (g[np.ix_(yi, xi)] * (1 - fy) * (1 - fx) + g[np.ix_(yi, xi + 1)] * (1 - fy) * fx
             + g[np.ix_(yi + 1, xi)] * fy * (1 - fx) + g[np.ix_(yi + 1, xi + 1)] * fy * fx)
        total += v * amp
        poids += amp
        amp *= .5
    return total / poids


def decale(a, dy, dx, vide=0):
    """a déplacé de (dy, dx), bords remplis par `vide`."""
    r = np.full_like(a, vide)
    h, w = a.shape
    r[max(0, dy):h + min(0, dy), max(0, dx):w + min(0, dx)] = a[max(0, -dy):h + min(0, -dy), max(0, -dx):w + min(0, -dx)]
    return r


def distance(m):
    """Distance (px) de chaque pixel du masque à son bord, octogonale."""
    d, cur, k = np.zeros(m.shape), m.copy(), 0
    while cur.any():
        d[cur] += 1
        nxt = cur & decale(cur, 1, 0, False) & decale(cur, -1, 0, False) & decale(cur, 0, 1, False) & decale(cur, 0, -1, False)
        if k % 2:
            nxt &= decale(cur, 1, 1, False) & decale(cur, -1, -1, False) & decale(cur, 1, -1, False) & decale(cur, -1, 1, False)
        cur, k = nxt, k + 1
    return d


class Toile:
    """Un relief. Coordonnées en pixels depuis le coin haut gauche ; les formes sont des masques fins."""

    def __init__(s, nom):
        s.w, s.h = CATALOGUE[nom][:2]
        s.alea = random.Random(nom)
        forme = (s.h, s.w)
        s.M = np.full(forme, -1)          # matière
        s.H = np.zeros(forme)             # hauteur
        s.T = np.zeros(forme)             # tons en plus ou en moins (texture)
        s.O = np.zeros(forme, int)        # numéro de pièce
        s.A = np.zeros(forme)             # opacité
        s.cerne = np.zeros(forme, bool)   # pixels à contour
        s.lueur = np.zeros(forme, bool)   # ignore l'éclairage
        s.voile = np.zeros(forme)         # part de plastique devant
        s.n = 0
        s.ombre = True                    # ombre portée au sol
        s.raccord = False                 # la trace touche les bords pour se prolonger
        s.Y, s.X = (np.mgrid[0:s.h * FIN, 0:s.w * FIN] + .5) / FIN
        s.y, s.x = np.mgrid[0:s.h, 0:s.w] + .5

    # ----- formes -----
    def rect(s, x, y, w, h, r=0):
        dx = np.maximum(np.maximum(x + r - s.X, s.X - (x + w - r)), 0)
        dy = np.maximum(np.maximum(y + r - s.Y, s.Y - (y + h - r)), 0)
        return (s.X >= x) & (s.X < x + w) & (s.Y >= y) & (s.Y < y + h) & (dx * dx + dy * dy <= r * r + 1e-9)

    def rond(s, cx, cy, rx, ry=None, angle=0):
        a = math.radians(angle)
        u, v = s.X - cx, s.Y - cy
        u, v = u * math.cos(a) + v * math.sin(a), v * math.cos(a) - u * math.sin(a)
        return (u / rx) ** 2 + (v / (ry or rx)) ** 2 <= 1

    def membre(s, x0, y0, x1, y1, r0, r1=None):
        """Fuseau aux bouts ronds, de rayon r0 à r1."""
        r1 = r0 if r1 is None else r1
        dx, dy = x1 - x0, y1 - y0
        t = np.clip(((s.X - x0) * dx + (s.Y - y0) * dy) / (dx * dx + dy * dy or 1), 0, 1)
        return np.hypot(s.X - x0 - t * dx, s.Y - y0 - t * dy) <= r0 + (r1 - r0) * t

    def chaine(s, pts, r0, r1=None):
        r1 = r0 if r1 is None else r1
        m, n = np.zeros(s.X.shape, bool), len(pts) - 1
        for i, ((x0, y0), (x1, y1)) in enumerate(zip(pts, pts[1:])):
            m |= s.membre(x0, y0, x1, y1, r0 + (r1 - r0) * i / n, r0 + (r1 - r0) * (i + 1) / n)
        return m

    def poly(s, *pts):
        im = Image.new('1', (s.w * FIN, s.h * FIN))
        ImageDraw.Draw(im).polygon([(x * FIN, y * FIN) for x, y in pts], fill=1)
        return np.array(im, bool)

    def bas(s, m):
        """Masque fin ramené aux pixels : plus de la moitié couverte."""
        if m.shape == (s.h, s.w):
            return m
        return m.reshape(s.h, FIN, s.w, FIN).mean((1, 3)) >= .5

    # ----- pose -----
    def pose(s, forme, mat, z=2.0, profil='biseau', r=2.0, cerne=True, sur=False, alpha=1.0):
        """Ajoute une pièce. profil : 'plat', 'biseau' (arête de r px), 'dome' (bombé de r), 'creux'.
        sur=True : z s'ajoute à la hauteur qui est déjà là."""
        m = s.bas(forme)
        if not m.any():
            return m
        h = np.full(m.shape, float(z))
        if profil != 'plat':
            d = distance(m)
            if profil == 'biseau':
                h += np.minimum(d, r)
            elif profil == 'dome':
                k = d / max(d.max(), 1)
                h += r * np.sqrt(np.clip(1 - (1 - k) ** 2, 0, 1))
            elif profil == 'creux':
                h -= np.minimum(d, r)
        if sur:
            h += s.H
        s.n += 1
        s.M[m], s.H[m], s.T[m], s.O[m] = NOMS.index(mat), h[m], 0, s.n
        s.A[m], s.cerne[m], s.lueur[m] = alpha, cerne, False
        return m

    def peint(s, forme, mat, t=0, lueur=False):
        """Change la matière sans toucher au relief : peinture, taches, marques."""
        m = s.bas(forme)
        neuf = m & (s.M < 0)
        s.A[neuf], s.cerne[neuf] = 1, False
        s.M[m], s.T[m] = NOMS.index(mat), t
        s.lueur[m] = lueur
        return m

    def ton(s, forme, d, h=0):
        m = s.bas(forme) & (s.M >= 0)
        s.T[m] += d
        s.H[m] += h

    def rainure(s, x0, y0, x1, y1, ep=.6):
        """Joint ou fente : un creux sombre bordé d'une arête claire."""
        s.ton(s.membre(x0 + .9, y0 + .9, x1 + .9, y1 + .9, ep), .9)
        s.ton(s.membre(x0, y0, x1, y1, ep), -1.8)

    def point(s, x, y, d):
        s.ton(s.rect(x, y, 1, 1), d)

    def rivet(s, x, y):
        s.point(x, y, 2.2)
        s.point(x + 1, y + 1, -2)

    # ----- matières -----
    def veines(s, m, vertical=False, force=1.0):
        m = s.bas(m)
        long, fin = 14, 1.6
        n = bruit(s.h, s.w, s.alea, (long, fin) if vertical else (fin, long))
        s.T[m] += np.where(n > .28, .9, np.where(n < -.3, -.9, 0))[m] * force
        for _ in range(max(1, int(m.sum() / 420))):           # nœuds
            ys, xs = np.nonzero(m)
            i = s.alea.randrange(len(ys))
            x, y = xs[i] + .5, ys[i] + .5
            rx, ry = (1.2, 2.4) if vertical else (2.4, 1.2)
            s.ton(s.rond(x, y, rx + 1, ry + 1) & s.fin(m), .7)
            s.ton(s.rond(x, y, rx, ry) & s.fin(m), -1.6)

    def fin(s, m):
        return np.repeat(np.repeat(m, FIN, 0), FIN, 1)

    def brosse(s, m, vertical=False):
        m = s.bas(m)
        n = bruit(s.h, s.w, s.alea, (9, 1) if vertical else (1, 9), 1)
        s.T[m] += (n * .7)[m]
        bande = np.sin((s.x * .8 + s.y * 1.1) / 7 + s.alea.random() * 6)
        s.T[m] += np.where(bande > .75, .8, 0)[m]

    def crasse(s, m=None, force=1.0, maille=6):
        m = (s.M >= 0) if m is None else s.bas(m)
        n = bruit(s.h, s.w, s.alea, maille, 3)
        s.T[m] -= np.where(n > .3, .6 * force, 0)[m] + np.where(n > .5, .5 * force, 0)[m]
        eclats = np.array([[s.alea.random() for _ in range(s.w)] for _ in range(s.h)])
        s.T[m & (eclats < .012 * force)] -= 1.0
        s.T[m & (eclats > 1 - .006 * force)] += .8

    def rouiller(s, m=None, part=.14, maille=5):
        m = (s.M >= 0) if m is None else s.bas(m)
        n = bruit(s.h, s.w, s.alea, maille, 3) + np.minimum(distance(m), 4) * .07
        if not m.any():
            return
        seuil = np.quantile(n[m], part)
        a = m & (n <= seuil)
        s.M[a], s.T[a] = NOMS.index('rouille'), 0
        s.T[a & (n <= seuil - .12)] = -1.4
        liseré = m & ~a & (decale(a, -1, 0, False) | decale(a, 0, -1, False))
        s.T[liseré] += 1.1

    def plis(s, m, n=7, amp=1.6, long=(8, 20), angle=None, etale=60):
        """Plis d'un tissu : crêtes et vallées fuselées."""
        m = s.bas(m)
        ys, xs = np.nonzero(m)
        for _ in range(n if len(ys) else 0):
            i = s.alea.randrange(len(ys))
            a = math.radians((angle if angle is not None else s.alea.uniform(0, 180)) + s.alea.uniform(-etale, etale) / 2)
            l, ep = s.alea.uniform(*long) / 2, s.alea.uniform(1.6, 3.2)
            dx, dy = math.cos(a), math.sin(a)
            u = (s.x - xs[i] - .5) * dx + (s.y - ys[i] - .5) * dy
            v = -(s.x - xs[i] - .5) * dy + (s.y - ys[i] - .5) * dx
            enveloppe = np.clip(1 - (u / l) ** 2, 0, 1)
            relief = amp * enveloppe * (np.exp(-(v / ep * 1.7) ** 2) - .55 * np.exp(-((v - ep) / ep * 1.7) ** 2))
            s.H[m] += relief[m]

    # ----- traces -----
    def sang(s, cx, cy, rx, ry=None, gouttes=14, mat='sang', trainee=0):
        """Flaque irrégulière : lobes, bord coagulé sombre, reflet, éclaboussures allongées."""
        ry = ry or rx
        angle = np.arctan2((s.Y - cy) / ry, (s.X - cx) / rx)
        ray = np.hypot((s.X - cx) / rx, (s.Y - cy) / ry)
        bord = np.ones_like(ray) * .86
        for k, a_max in ((2, .14), (3, .12), (5, .08), (9, .035)):
            bord += s.alea.uniform(.02, a_max) * np.sin(angle * k + s.alea.uniform(0, 6.3))
        m = s.bas(ray <= bord)
        for _ in range(gouttes):
            a, q = s.alea.uniform(0, 6.3), s.alea.uniform(1.05, 1.7)
            x, y = cx + math.cos(a) * rx * q, cy + math.sin(a) * ry * q
            r = s.alea.choice((.6, .6, .6, .9, 1.3))
            queue = s.alea.uniform(0, 1.6)
            m |= s.bas(s.membre(x, y, x - math.cos(a) * queue, y - math.sin(a) * queue, r, .35))
        d = distance(m)
        neuf = m & (s.M < 0)
        s.A[neuf], s.cerne[neuf] = 1, False
        s.M[m] = NOMS.index(mat)
        n = bruit(s.h, s.w, s.alea, 4)
        t = np.where(d <= 1, -1.3, np.where(d <= 2, -.6, 0)) + np.where(n > .35, .6, np.where(n < -.4, -.6, 0))
        s.T[m] = t[m]
        s.lueur[m] = True
        brillant = m & (d > 2.5) & (bruit(s.h, s.w, s.alea, 3) > .5)
        s.T[brillant] = 1
        for _ in range(int(rx / 4)):
            x, y = cx + s.alea.uniform(-.45, .25) * rx, cy + s.alea.uniform(-.45, .15) * ry
            s.peint(s.membre(x, y, x + s.alea.uniform(1, 3), y - .5, .5) & s.fin(m), mat, 2.3, True)
        return m

    # ----- rendu -----
    def rendu(s):
        plein = s.M >= 0
        H = np.where(plein, s.H, 0)
        p = np.pad(H, 1, mode='edge')
        gx = (p[1:-1, 2:] - p[1:-1, :-2]) / 2
        gy = (p[2:, 1:-1] - p[:-2, 1:-1]) / 2
        n = np.stack((-gx * .8, -gy * .8, np.ones_like(H)))
        n /= np.sqrt((n ** 2).sum(0))
        L = np.array((-.38, -.62, .69))
        L = L / np.linalg.norm(L)
        lum = (n * L[:, None, None]).sum(0) - L[2]
        ton = 3.0 + lum * 4.2 + s.T
        # ombres portées à l'intérieur de l'objet, depuis le haut gauche
        masque = np.zeros_like(plein)
        for k in range(1, 5):
            masque |= decale(H, k, (k + 1) // 2) > H + 1.1 * k + .4
        ton -= np.where(masque, 1.25, 0)
        # creux au pied des reliefs
        haut = np.zeros_like(H)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            haut += decale(H, dy, dx) > H + 1.6
        ton -= np.minimum(haut, 2) * .55
        ton = np.where(s.lueur, 3.0 + s.T, ton)
        trame = BAYER[np.arange(s.h)[:, None] % 4, np.arange(s.w)[None, :] % 4]
        idx = np.clip(np.floor(ton + .5 + trame * .3), 0, 5).astype(int)
        rgb = RAMPES[np.maximum(s.M, 0), idx].astype(float)
        v = s.voile[..., None]
        rgb = rgb * (1 - v) + RAMPES[NOMS.index('verre'), idx] * v
        # contour : franc en bas et à droite, plus doux en haut
        vide = ~plein
        for dy, dx, force in ((-1, 0, .82), (0, -1, .74), (0, 1, .6), (1, 0, .48)):
            bord = plein & s.cerne & decale(vide, dy, dx, True)
            rgb[bord] = rgb[bord] * (1 - force) + CONTOUR * force
        px = np.zeros((s.h, s.w, 4), np.uint8)
        px[..., :3] = rgb.round().clip(0, 255)
        px[..., 3] = np.where(plein, np.round(s.A * 255), 0)
        if s.ombre:
            leve = plein & (s.H >= 1) & (s.A >= 1)
            o1 = (decale(leve, 2, 1, False) | decale(leve, 1, 1, False) | decale(leve, 2, 0, False)) & vide
            autour = decale(leve, 0, 1, False) | decale(leve, 0, -1, False) | decale(leve, -1, 0, False)
            o2 = (decale(leve, 4, 2, False) | decale(leve, 3, 2, False) | autour) & vide & ~o1
            for m, a in ((o1, 100), (o2, 50)):
                px[m] = (14, 12, 20, a)
        if not s.raccord:                 # une éclaboussure ne s'arrête pas net au bord de l'image
            for bord in (px[0], px[-1], px[:, 0], px[:, -1]):
                bord[bord[:, 3] > 110] = 0
        px[px[..., 3] == 0] = 0
        return px


# ================================================================ catalogue
# nom : (largeur, hauteur, boîte de collision ou None, thème, légende)
CATALOGUE = {}
DESSINS = {}
DESSUS = {}          # ce qui recouvre un corps (draps, rideaux, portes) : ds_horror_over


def asset(nom, w, h, boite, theme, legende):
    def inscrit(f):
        nom_complet = 'ds_h_' + nom
        CATALOGUE[nom_complet] = (w, h, boite, theme, legende)
        DESSINS[nom_complet] = f
        return f
    return inscrit


def dessus(nom):
    def inscrit(f):
        DESSUS['ds_h_' + nom] = f
        return f
    return inscrit


# ---------------------------------------------------------------- briques
def bois(t, x, y, w, h, mat='bois', z=4, r=1.5, vertical=False, coin=1, **k):
    m = t.pose(t.rect(x, y, w, h, coin), mat, z, r=r, **k)
    t.veines(m, vertical)
    return m


def metal(t, forme, mat='metal', z=4, r=1.5, profil='biseau', vertical=False, **k):
    m = t.pose(forme, mat, z, profil, r, **k)
    t.brosse(m, vertical)
    return m


def chaise(t, x, y, dos):
    """Chaise vue de dessus, 16 px ; dos = côté du dossier ('h', 'b', 'g', 'd')."""
    for px, py in ((x + 1, y + 1), (x + 13, y + 1), (x + 1, y + 13), (x + 13, y + 13)):
        t.pose(t.rond(px + 1, py + 1, 2), 'chene', 2, 'dome', 1.5)
    bois(t, x + 1.5, y + 1.5, 13, 13, 'bois', 5, 2, coin=3)
    t.pose(t.rect(x + 4, y + 4, 8, 8, 3), 'bois', 5.5, 'creux', 1)
    bx, by, w, h = {'h': (x + 1, y - 1, 14, 4), 'b': (x + 1, y + 13, 14, 4),
                    'g': (x - 1, y + 1, 4, 14), 'd': (x + 13, y + 1, 4, 14)}[dos]
    bois(t, bx, by, w, h, 'chene', 9, 1.5, vertical=h > w, coin=2)


def bocal(t, x, y, mat, z):
    """Conserve vue de dessus : bord serti, couvercle en creux."""
    t.pose(t.rond(x, y, 3.6), mat, z, r=1)
    t.pose(t.rond(x, y, 2.3), 'acier', z + .5, 'creux', 1, cerne=False)
    t.point(int(x) - 1, int(y) - 1, 2)


def boite(t, x, y, w, h, mat, z, etiquette=True):
    m = t.pose(t.rect(x, y, w, h, .8), mat, z, r=1)
    if etiquette and w >= 5 and h >= 5:
        t.peint(t.rect(x + 1.5, y + 2, w - 3, 2), 'email')
        t.peint(t.rect(x + 2.5, y + h - 3, w - 5, 1), 'noir')
    return m


PRODUITS = ('rouge', 'bleu', 'jaune', 'kaki', 'email', 'sarcelle', 'carton', 'bordeaux')


def etageres(t, x, y, w, h, vide=0.0):
    """Meuble à deux tablettes : montants, fond sombre, boîtes et conserves."""
    bois(t, x, y, w, h, 'chene', 5, 2)
    for y0 in (y + 2, y + h // 2 + 1):
        t.pose(t.rect(x + 2, y0, w - 4, h // 2 - 3), 'chene', 2, 'plat', cerne=False)
        px = x + 3.0
        while px < x + w - 9:
            l = t.alea.choice((6, 7, 8))
            if t.alea.random() >= vide:
                c = t.alea.choice(PRODUITS)
                if t.alea.random() < .35:
                    bocal(t, px + 3.6, y0 + (h // 2 - 3) / 2, c, 8)
                else:
                    boite(t, px, y0 + t.alea.choice((0, 1)), l - .5, h // 2 - 3 - t.alea.choice((0, 1)), c,
                          t.alea.choice((7, 8, 9)))
            elif t.alea.random() < .2:
                t.pose(t.membre(px + 1, y0 + 2, px + 6, y0 + 6, 1.6), t.alea.choice(PRODUITS), 3, 'dome', 1.5)
            px += l
    for mx in (x, x + w / 2 - 1.5, x + w - 3):
        metal(t, t.rect(mx, y, 3, h, 1), 'fonte', 10, 1, vertical=True)
    t.crasse(force=.6)


def lettre_bits(t, x, y, texte, mat, gros=1, z=None):
    """Petite police 5 x 7 pour le tableau et les plaques."""
    for c in texte:
        for i, bit in enumerate(PETITES.get(c, '')):
            if bit == '1':
                t.peint(t.rect(x + i % 5 * gros, y + i // 5 * gros, gros, gros), mat, .4, True)
        x += 6 * gros


PETITES = {c: ''.join(l.split()) for c, l in {
    'A': '01110 10001 10001 11111 10001 10001 10001', 'C': '01111 10000 10000 10000 10000 10000 01111',
    'E': '11111 10000 10000 11110 10000 10000 11111', 'I': '11111 00100 00100 00100 00100 00100 11111',
    'N': '10001 11001 11001 10101 10011 10011 10001', 'O': '01110 10001 10001 10001 10001 10001 01110',
    'P': '11110 10001 10001 11110 10000 10000 10000', 'R': '11110 10001 10001 11110 10100 10010 10001',
    'S': '01111 10000 10000 01110 00001 00001 11110', 'T': '11111 00100 00100 00100 00100 00100 00100',
    'U': '10001 10001 10001 10001 10001 10001 01110', 'V': '10001 10001 10001 10001 10001 01010 00100',
    'Z': '11111 00001 00010 00100 01000 10000 11111', "'": '00100 00100 01000 00000 00000 00000 00000',
    '1': '00100 01100 00100 00100 00100 00100 01110', '4': '00010 00110 01010 10010 11111 00010 00010',
}.items()}


# Lettres tracées à la main : des traits dans un carré de 1 de large sur 1 de haut.
def _arc(cx, cy, rx, ry, a0, a1, n=8):
    return [(cx + rx * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
             cy + ry * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


GRANDES = {
    'A': [[(0, 1), (.45, 0), (1, 1)], [(.2, .65), (.8, .63)]],
    'B': [[(0, 0), (0, 1)], [(0, 0), (.65, 0), (.85, .22), (.6, .47), (0, .5)], [(.6, .47), (1, .72), (.7, 1), (0, 1)]],
    'C': [_arc(.55, .5, .55, .5, -45, -315)],
    'D': [[(0, 0), (0, 1)], [(0, 0), (.45, .02)] + _arc(.4, .5, .6, .48, -60, 60) + [(.45, .98), (0, 1)]],
    'E': [[(.95, 0), (0, .02), (0, 1), (1, .97)], [(0, .5), (.75, .48)]],
    'G': [_arc(.55, .5, .55, .5, -45, -300), [(.82, .93), (.98, .55), (.55, .55)]],
    'I': [[(.5, 0), (.5, 1)], [(.15, .02), (.85, 0)], [(.15, 1), (.85, .98)]],
    'L': [[(.05, 0), (0, 1), (.95, .96)]],
    'M': [[(0, 1), (.08, 0), (.5, .6), (.92, 0), (1, 1)]],
    'N': [[(0, 1), (.04, 0), (.96, 1), (1, 0)]],
    'O': [_arc(.5, .5, .5, .5, -90, 270, 14)],
    'P': [[(0, 1), (0, 0), (.7, 0), (.98, .26), (.7, .52), (0, .55)]],
    'R': [[(0, 1), (0, 0), (.7, 0), (.98, .25), (.7, .5), (0, .52)], [(.45, .52), (1, 1)]],
    'S': [[(1, .1), (.55, 0), (.05, .14), (.08, .38), (.5, .5), (.95, .64), (.95, .88), (.45, 1), (0, .9)]],
    'T': [[(0, .03), (1, 0)], [(.5, .02), (.5, 1)]],
    'U': [[(0, 0), (.02, .65), (.2, .95), (.55, 1), (.88, .88), (.98, .6), (1, 0)]],
    'V': [[(0, 0), (.5, 1), (1, 0)]],
    'Z': [[(0, .03), (1, 0), (0, 1), (1, .97)]],
    "'": [[(.55, 0), (.4, .25)]],
}


def ecrit(t, texte, x, y, larg, haut, pas, ep, jitter=0.0):
    """Masque fin du texte, lettre par lettre ; jitter = tremblé de la main, en pixels."""
    m = np.zeros(t.X.shape, bool)
    for c in texte:
        dy = t.alea.uniform(-1, 1) * jitter
        penche = t.alea.uniform(-1, 1) * jitter * .7
        for trait in GRANDES.get(c, []):
            pts = [(x + u * larg + penche * (1 - v) + t.alea.uniform(-.4, .4) * jitter,
                    y + v * haut + dy + t.alea.uniform(-.4, .4) * jitter) for u, v in trait]
            gros = ep * t.alea.uniform(.85, 1.2) if jitter else ep
            m |= t.chaine(pts, gros / 2, gros / 2 * (.75 if jitter else 1))
        x += pas * (.45 if c == "'" else 1)
    return m


def salit(t, m, x, y, rx, ry, mat='seche'):
    """Tache imprégnée dans une matière : sang sur un drap, un vêtement."""
    ang = np.arctan2(t.Y - y, t.X - x)
    ray = np.hypot((t.X - x) / rx, (t.Y - y) / ry)
    bord = np.ones_like(ray) * .85
    for k in (2, 3, 5, 7):
        bord += t.alea.uniform(.04, .12) * np.sin(ang * k + t.alea.uniform(0, 6))
    z = t.bas(ray <= bord) & t.bas(m)
    garde = t.T[z].copy()
    d = distance(z)
    trame = (np.indices(z.shape).sum(0) % 2 == 0)
    plein = z & ((d > 1) | trame | (mat != 'tache'))                     # bord fondu, bu par l'étoffe
    z = plein
    garde = t.T[z].copy()
    t.M[z] = NOMS.index(mat)
    t.T[z] = garde * .5 + np.where(d[z] <= 1, -.6, .1)
    coeur = z & t.bas(ray <= bord * .5)
    t.T[coeur] -= .7
    for _ in range(3):
        u, v = x + t.alea.uniform(-1.4, 1.4) * rx, y + t.alea.uniform(-1.3, 1.3) * ry
        p = t.bas(t.rond(u, v, t.alea.uniform(.6, 1.2))) & t.bas(m)
        t.M[p] = NOMS.index(mat)


# ---------------------------------------------------------------- boutique
@asset('counter', 96, 36, (92, 28), 'Boutique', 'comptoir, caisse ouverte')
def _(t):
    bois(t, 2, 4, 92, 28, 'bois', 5, 2)
    for x in (6, 35, 65):                                        # panneaux de façade (la tranche)
        t.pose(t.rect(x, 24.5, 25, 6, 1), 'chene', 4, 'creux', 1.5)
    bois(t, 2, 4, 92, 19, 'pin', 8, 2)                           # plateau
    t.rainure(34, 5, 34, 22, .4)
    metal(t, t.rect(7, 6, 25, 16, 2), 'fonte', 11, 2)            # caisse enregistreuse
    t.pose(t.rect(10, 7, 13, 5, 1), 'verre', 11, 'creux', 1)
    t.peint(t.membre(12, 10, 17, 8.5, .5), 'verre', 2.5, True)
    for j, y in enumerate((14, 17)):
        for i, x in enumerate(range(10, 25, 4)):
            t.pose(t.rect(x, y, 3, 2.4, 1), 'rouge' if (i, j) == (3, 1) else 'email', 15, r=1, cerne=False)
    metal(t, t.rect(25, 8, 5, 12, 1), 'laiton', 13, 1)
    bois(t, 9, 22, 21, 11, 'chene', 6, 1)                        # tiroir tiré
    for x in (11, 17, 23):
        t.pose(t.rect(x, 24, 5, 7), 'noir', 4, 'creux', 1, cerne=False)
    t.pose(t.rect(12, 24.5, 4, 5), 'vert', 7, r=1)
    t.pose(t.rect(13, 25.5, 4, 5), 'vert', 8, r=1)
    for x, y in ((19, 26), (21, 28), (20, 29), (41, 9), (47, 14), (44, 18), (53, 8), (39, 28)):
        t.pose(t.rond(x, y, 1.6), 'laiton', 10 if y < 22 else 2, 'dome', 1)
    j = t.pose(t.poly((66, 7), (84, 5.5), (86, 19), (68, 21)), 'papier', 9.5, r=1)
    t.peint(t.membre(69, 9, 80, 8, 1), 'noir', .5)
    for k in (12, 14.5, 17):
        t.peint(t.membre(69, k, 76, k - .6, .45), 'gris')
        t.peint(t.membre(78, k - .7, 83, k - 1.2, .45), 'gris')
    t.pose(t.rond(59, 17, 3.6), 'email', 11, r=1)                # tasse renversée et son café
    t.pose(t.rond(59, 17, 2.2), 'chene', 10, 'creux', 1)
    t.sang(55, 20, 5, 2.5, 3, 'tache')
    t.crasse(force=.7)
    t.sang(48, 23, 6, 4, 9)


@asset('shelf_full', 96, 30, (92, 24), 'Boutique', 'rayon garni')
def _(t):
    etageres(t, 2, 3, 92, 24, .05)


@asset('shelf_looted', 96, 30, (92, 24), 'Boutique', 'rayon pillé')
def _(t):
    etageres(t, 2, 3, 92, 24, .8)
    for x in (58, 62, 66):
        t.peint(t.membre(x, 14, x + 2, 25, .8), 'seche')


@asset('shelf_down', 112, 62, (96, 34), 'Boutique', 'rayon renversé, produits répandus')
def _(t):
    for _i in range(30):
        x, y = t.alea.uniform(6, 104), t.alea.choice((t.alea.uniform(4, 15), t.alea.uniform(45, 56)))
        if t.alea.random() < .3:
            bocal(t, x, y, t.alea.choice(PRODUITS), 2)
        else:
            a, l = t.alea.uniform(0, 3.14), t.alea.uniform(3, 6)
            c, s = math.cos(a) * l / 2, math.sin(a) * l / 2
            d, e = -math.sin(a) * 2.4, math.cos(a) * 2.4
            m = t.pose(t.poly((x - c - d, y - s - e), (x + c - d, y + s - e), (x + c + d, y + s + e), (x - c + d, y - s + e)),
                       t.alea.choice(PRODUITS), 2, r=1)
            t.peint(t.membre(x - c * .5, y - s * .5, x + c * .5, y + s * .5, .7) & t.fin(m), 'email')
    bois(t, 9, 15, 94, 33, 'bois', 6, 2)
    for x0 in (13, 43, 73):                                      # casiers
        t.pose(t.rect(x0, 19, 27, 25), 'chene', 2, 'creux', 2, cerne=False)
        bois(t, x0, 30, 27, 3, 'pin', 6, 1)
        for _k in range(3):
            u, v = x0 + t.alea.uniform(2, 20), t.alea.choice((21, 34)) + t.alea.uniform(0, 3)
            boite(t, u, v, 7, 6, t.alea.choice(PRODUITS), 5)
    for x0 in (10, 40, 70, 99):
        metal(t, t.rect(x0, 15, 4, 33, 1), 'fonte', 9, 1.5, vertical=True)
    bois(t, 9, 45, 94, 6, 'chene', 8, 2)
    t.crasse(force=.8)
    t.pose(t.poly((52, 14), (62, 30), (59, 31), (48, 15)), 'pin', 11, r=1)     # tablette brisée
    t.sang(86, 48, 7, 5, 8)


@asset('tobacco_rack', 64, 24, (60, 18), 'Boutique', 'présentoir du tabac Ferrand')
def _(t):
    bois(t, 2, 3, 60, 18, 'acajou', 5, 2)
    for y in (5, 13):
        t.pose(t.rect(4, y, 56, 6), 'noir', 2, 'creux', 1, cerne=False)
        x = 4.5
        while x < 55:
            if t.alea.random() > .22:
                c = t.alea.choice(('email', 'rouge', 'bleu', 'email', 'jaune', 'vert'))
                t.pose(t.rect(x, y, 5.2, 6, .8), c, 7 + t.alea.choice((0, 1)), r=1)
                t.peint(t.rect(x + 1, y + 1, 3, 1.6), 'bordeaux' if c == 'email' else 'email')
            x += 6
    metal(t, t.rect(2, 11, 60, 2.4, 1), 'laiton', 9, 1)
    t.crasse(force=.6)


@asset('awning', 96, 30, None, 'Façades', 'store de boutique déchiré')
def _(t):
    for i in range(12):
        x = 2 + i * 7.6
        c = 'ecru' if i % 2 == 0 else 'rouge'
        m = t.rect(x, 4, 8.2, 18)
        if i not in (7, 8):
            m |= t.rond(x + 4, 21.5, 4, 4.5)
        else:
            m &= ~t.poly((57, 24), (64, 10), (68, 17), (71, 8), (75, 25))
        t.pose(m, c, 3, 'dome', 3, cerne=False)
    s = t.M >= 0
    t.H[s] += (np.clip(1 - (t.y - 4) / 26, 0, 1) * 6)[s]          # la toile descend vers la rue
    t.plis(s, 14, 1.3, (8, 18), 90, 20)
    t.crasse(s, 1.3, 5)
    t.pose(t.poly((59, 20), (68, 17), (73, 28), (67, 29)), 'rouge', 3, r=2)     # lambeau qui pend
    metal(t, t.rect(1, 1, 94, 4, 1.5), 'fonte', 9, 1.5)
    for x in (3, 46, 89):
        metal(t, t.rect(x, 0.5, 4, 6, 1), 'acier', 10, 1)
    t.rouiller(t.M == NOMS.index('fonte'), .2, 3)


def eclat(t, pts, z=2):
    m = t.pose(t.poly(*pts), 'verre', z, 'plat', cerne=False, alpha=.75)
    t.T[m] = t.alea.choice((-1, 0, 1, 2))
    t.lueur[m] = True
    t.ton(t.membre(*pts[0], *pts[1], .4) & t.fin(m), 1.5)


@asset('shop_window', 96, 30, (92, 10), 'Façades', 'vitrine brisée')
def _(t):
    metal(t, t.rect(2, 9, 92, 12, 1), 'metal', 5, 2)
    for x0, x1 in ((5, 33), (36, 66), (69, 91)):
        m = t.pose(t.rect(x0, 12, x1 - x0, 6), 'verre', 4, 'creux', 1, cerne=False, alpha=.8)
        t.T[m] -= 1.6
        for u in (x0 + 4, x0 + 9, x0 + 17):
            t.ton(t.membre(u, 17, u + 5, 12, .9) & t.fin(m), 1.6)
    t.pose(t.poly((38, 9), (44, 14), (50, 10), (55, 15), (62, 9), (65, 21), (56, 17), (48, 21), (37, 19)),
           'noir', 1, 'plat', cerne=False)
    for x0, x1, y1 in ((36, 42, 17.5), (59, 66, 18)):
        eclat(t, ((x0, 12), (x1, 13), ((x0 + x1) / 2, y1)), 6)
    for _i in range(44):
        x, y = t.alea.gauss(51, 13), t.alea.choice((t.alea.uniform(1, 8), t.alea.uniform(22, 28)))
        a, l = t.alea.uniform(0, 6.3), t.alea.uniform(1, 3.6)
        eclat(t, ((x, y), (x + math.cos(a) * l, y + math.sin(a) * l),
                  (x + math.cos(a + 1.9) * l * .7, y + math.sin(a + 1.9) * l * .7)), 1)
    t.rouiller(t.M == NOMS.index('metal'), .15, 4)
    t.sang(61, 22, 3, 2, 6)


def plaque_emaillee(t, texte, fond, encre, mat_police=2.0, coups=2):
    """Enseigne émaillée usée : plaque bombée, rivets, éclats à la rouille, coulures."""
    w, h = t.w, t.h
    metal(t, t.rect(1, 1, w - 2, h - 2, 2), 'fonte', 3, 1)
    m = t.pose(t.rect(2.5, 2.5, w - 5, h - 5, 1.5), fond, 5, r=1, cerne=False)
    pas = min(10.0, (w - 14) / len(texte))
    larg, haut = pas - 3.4, h - 10
    x = (w - (len(texte) * pas - 3.4)) / 2
    t.peint(ecrit(t, texte, x, 5, larg, haut, pas, mat_police), encre)
    for u, v in ((4, 4), (w - 6, 4), (4, h - 6), (w - 6, h - 6)):
        t.pose(t.rond(u + 1, v + 1, 1.3), 'acier', 7, 'dome', 1)
    t.T[m] += (bruit(h, w, t.alea, (8, 2)) * .5)[m]               # coulures
    t.crasse(m, .7, 5)
    d = distance(m)
    n = bruit(h, w, t.alea, 4, 3)
    for _ in range(coups):                                        # éclats : au bord, jamais sur tout le mot
        cx = t.alea.choice((t.alea.uniform(2, 14), t.alea.uniform(w - 14, w - 3)))
        cy = t.alea.choice((3, h - 4))
        trou = m & (np.hypot((t.x - cx) / 6, (t.y - cy) / 4) + n * .5 < .8)
        t.M[trou], t.T[trou] = NOMS.index('rouille'), 0
        t.H[trou] -= 1
    t.rouiller(m & (d <= 1), .22, 3)


@asset('sign_tabac', 72, 20, None, 'Façades', 'enseigne TABAC')
def _(t):
    plaque_emaillee(t, 'TABAC', 'bordeaux', 'email')


@asset('sign_school', 72, 20, None, 'Façades', 'enseigne ECOLE')
def _(t):
    plaque_emaillee(t, 'ECOLE', 'bleu', 'email')


@asset('sign_urgences', 80, 20, None, 'Façades', 'enseigne URGENCES')
def _(t):
    plaque_emaillee(t, 'URGENCES', 'email', 'rouge', 1.9, 1)
    t.sang(75, 15, 3, 2.5, 6)


@asset('sign_military', 96, 20, None, 'Façades', 'panneau ZONE INTERDITE')
def _(t):
    plaque_emaillee(t, 'INTERDIT', 'jaune', 'noir', 2.0, 0)
    t.rouiller(t.rect(2, 15, 14, 4) | t.rect(78, 1, 16, 4), .35, 3)
    for x in (8, 87):                                            # impacts de balle
        t.pose(t.rond(x, 5, 1.8), 'acier', 7, 'creux', 2)
        t.peint(t.rond(x, 5, .8), 'noir', 0, True)


@asset('church_door', 96, 40, (92, 18), 'Façades', 'portail d’église barré de planches')
def _(t):
    m = t.pose(t.rect(2, 7, 92, 26, 2), 'pierre', 3, r=2)
    for x in range(14, 90, 13):
        t.rainure(x, 28, x, 33, .3)
    t.crasse(m, 1.2, 4)
    for x in (13, 48.5):                                          # deux vantaux
        bois(t, x, 9, 34.5, 23, 'acajou', 6, 2, vertical=True)
        for u in (x + 8.5, x + 17, x + 25.5):
            t.rainure(u, 10, u, 31, .3)
        for y in (12, 28):
            metal(t, t.rect(x + 1 if x < 40 else x + 11, y, 22.5, 2.2, 1), 'fonte', 9, 1)
        t.pose(t.rond(x + 30 if x < 40 else x + 4.5, 20, 2.2), 'laiton', 11, 'dome', 2)
        t.pose(t.rond(x + 30 if x < 40 else x + 4.5, 20, 1), 'noir', 14, 'plat', cerne=False)
    t.rainure(48, 9, 48, 31, .5)
    for x in (2, 82):                                             # piliers
        for y, h in ((4, 11), (15, 11), (26, 10)):
            p = t.pose(t.rect(x, y, 12, h, 2), 'pierre', 10, r=3)
            t.crasse(p, 1, 3)
    for x0, y0, x1, y1 in ((11, 11.5, 85, 28), (11, 28, 85, 11.5)):   # deux planches clouées en hâte
        p = t.pose(t.poly((x0, y0 - 1.9), (x1, y1 - 1.9), (x1, y1 + 1.9), (x0, y0 + 1.9)), 'pin', 13, r=1.2)
        t.veines(p)
        for u in (.04, .34, .62, .93):
            t.rivet(int(x0 + (x1 - x0) * u), int(y0 + (y1 - y0) * u))
    t.sang(48, 32, 7, 3, 6, 'seche')


# ---------------------------------------------------------------- appartement
def assiette(t, x, y):
    t.pose(t.rond(x, y, 6.2), 'blanc', 10, r=1.5)
    t.pose(t.rond(x, y, 4), 'email', 9, 'creux', 1, cerne=False)
    for _ in range(3):
        t.pose(t.rond(x + t.alea.uniform(-2.5, 2.5), y + t.alea.uniform(-2.5, 2.5), 1.6, 1.3),
               t.alea.choice(('moisi', 'tache', 'seche')), 10, 'dome', 1, cerne=False)


@asset('table_dinner', 84, 60, (56, 34), 'Appartement', 'table mise, repas interrompu')
def _(t):
    chaise(t, 20, 2, 'h')
    chaise(t, 1, 22, 'g')
    chaise(t, 66, 25, 'd')
    bois(t, 14, 13, 56, 34, 'pin', 8, 2)
    for y in (21.5, 30, 38.5):
        t.rainure(16, y, 68, y, .3)
    nappe = t.pose(t.poly((31, 13), (52, 13), (54, 49), (44, 47), (30, 50)), 'ecru', 8.8, r=1, cerne=False)
    t.plis(nappe, 7, 1.5, (8, 18), 80, 40)
    for y in (16, 42):
        t.peint(t.rect(30, y, 25, 2) & t.fin(nappe), 'rouge')
    for x, y in ((23, 21), (23, 39), (61, 29)):
        assiette(t, x, y)
        t.pose(t.membre(x + 8, y - 3, x + 8.5, y + 4, .8), 'acier', 10, 'dome', 1)
    t.pose(t.rond(42, 28, 7.5), 'fonte', 11, r=1.5)               # marmite
    t.pose(t.rond(42, 28, 5.4), 'seche', 9, 'creux', 1)
    t.pose(t.membre(46, 25, 52, 20, .9), 'acier', 14, 'dome', 1)
    for u in (33.5, 50.5):
        t.pose(t.rond(u, 28, 1.6), 'fonte', 12, 'dome', 1)
    t.pose(t.membre(47, 39, 55, 42, 2.8, 2.2), 'sarcelle', 9, 'dome', 2.4, alpha=.85)     # bouteille couchée
    t.pose(t.membre(55, 42, 59, 43.5, 1.2), 'sarcelle', 9, 'dome', 1)
    t.sang(62, 44, 4, 2.5, 3, 'tache')
    t.crasse(force=.6)
    t.sang(37, 41, 6, 4.5, 10)
    # la quatrième chaise est à terre
    for x0, y0, x1, y1 in ((40, 52, 56, 52), (40, 57, 56, 57)):
        t.pose(t.membre(x0, y0, x1, y1, 1.3), 'bois', 3, 'dome', 1.3)
    bois(t, 52, 49, 9, 10, 'bois', 5, 2, coin=2)
    bois(t, 37, 49.5, 4, 9.5, 'chene', 6, 1.5, vertical=True, coin=1.5)


def armoire(t, y):
    bois(t, 2, y, 48, 24, 'chene', 12, 3)
    bois(t, 3, y + 1, 46, 17, 'bois', 15, 2.5)                    # corniche
    t.pose(t.rect(7, y + 4, 38, 11, 1), 'bois', 14, 'creux', 1.5, cerne=False)
    t.veines(t.rect(8, y + 5, 36, 9))


@asset('wardrobe', 52, 30, (48, 24), 'Cachettes', 'armoire fermée')
def _(t):
    armoire(t, 3)
    for x in (4, 27):                                             # la façade : deux portes
        bois(t, x, 21, 21, 5.5, 'bois', 10, 1.5, vertical=True)
    t.rainure(26, 21, 26, 27, .4)
    for x in (22, 29):
        t.pose(t.rond(x + .5, 23.5, 1.4), 'laiton', 13, 'dome', 1.2)
    t.crasse(force=.9)
    for x in (31, 33.5, 36):
        t.ton(t.membre(x, 7, x - 3, 16, .45), -2)


@asset('wardrobe_ajar', 52, 46, (48, 24), 'Cachettes', 'armoire entrouverte, une main')
def _(t):
    armoire(t, 11)
    bois(t, 4, 29, 21, 5.5, 'bois', 10, 1.5, vertical=True)
    t.pose(t.rect(26, 26, 21, 9), 'noir', 1, 'plat', cerne=False)
    t.crasse(force=.6)
    t.sang(20, 39, 5, 3, 7)


@dessus('wardrobe_ajar')
def _(t):
    m = t.pose(t.poly((45, 29), (49.5, 30), (41, 44), (37.5, 42)), 'bois', 9, r=1.5)     # porte ouverte
    t.veines(m, True)
    t.pose(t.rond(39.5, 40, 1.4), 'laiton', 12, 'dome', 1.2)


def matelas(t, x, y, w, h, mat='drap'):
    m = t.pose(t.rect(x, y, w, h, 5), mat, 4, r=4)
    for v in np.arange(y + 8, y + h - 3, 11):
        for u in np.arange(x + 8, x + w - 3, 11):
            t.pose(t.rond(u, v, 1.5), mat, 6.5, 'creux', 2.5, cerne=False)
    t.plis(m, 9, 1.0, (6, 14))
    for d in (1.5, ):
        bord = t.rect(x + d, y + d, w - 2 * d, h - 2 * d, 4) & ~t.rect(x + d + 1, y + d + 1, w - 2 * d - 2, h - 2 * d - 2, 3.4)
        t.ton(bord, -.7, .6)
    return m


def oreiller(t, x, y, w, h, z=7.5, mat='blanc'):
    m = t.pose(t.rect(x, y, w, h, 4), mat, z, 'dome', 2.8)
    for u, v in ((x + 2, y + 3), (x + w - 2, y + 3)):             # deux plis de coin
        t.ton(t.membre(u, v, x + w / 2 + (u - x - w / 2) * .45, y + h * .55, .5) & t.fin(m), -.8)
    return m


@asset('mattress', 46, 70, None, 'Appartement', 'matelas au sol, taché')
def _(t):
    m = matelas(t, 3, 3, 40, 64, 'ecru')
    salit(t, m, 24, 40, 14, 19, 'tache')
    salit(t, m, 14, 56, 6, 5, 'tache')
    o = oreiller(t, 9, 6, 28, 13)
    salit(t, o, 18, 13, 8, 5, 'tache')
    t.crasse(force=1.1)
    salit(t, m, 22, 35, 9, 10, 'seche')
    t.sang(27, 41, 4, 5, 6)


def couverture(t, pts, mat, z, n=16):
    m = t.pose(t.poly(*pts), mat, z, r=3)
    t.plis(m, n, 2.0, (10, 26))
    return m


def lit(t, x=2):
    bois(t, x, 2, 42, 72, 'chene', 2, 1.5)
    matelas(t, x + 2, 8, 38, 63, 'drap')
    bois(t, x, 2, 42, 8, 'bois', 12, 3)                           # tête de lit
    t.pose(t.rect(x + 4, 3, 34, 4, 2), 'chene', 11, 'creux', 1)
    oreiller(t, x + 6, 11, 30, 13)
    c = couverture(t, ((x + 1, 29), (x + 17, 27), (x + 41, 38), (x + 42, 70), (x + 25, 72), (x + 1, 69)), 'bordeaux', 9)
    t.pose(t.poly((x + 1, 29), (x + 17, 27), (x + 39, 37), (x + 22, 39), (x + 7, 47)), 'drap', 12, r=2)     # revers
    t.plis(t.rect(x + 2, 29, 36, 14), 6, 1.2, (6, 14))
    bois(t, x, 68, 42, 5, 'bois', 11, 2)
    for u in (x, x + 37):
        for v in (2, 66):
            t.pose(t.rond(u + 2.5, v + 3, 2.6), 'chene', 14, 'dome', 2)
    return c


@asset('bed', 46, 74, (42, 68), 'Appartement', 'lit défait')
def _(t):
    c = lit(t)
    t.crasse(force=.6)
    salit(t, c, 28, 54, 8, 10, 'seche')


@asset('bed_barricade', 92, 84, (84, 44), 'Traces', 'lit renversé en barricade, commode contre')
def _(t):
    bois(t, 4, 20, 84, 8, 'chene', 8, 2)
    m = matelas(t, 9, 24, 74, 22, 'ecru')                          # le matelas dressé contre la porte
    salit(t, m, 62, 34, 9, 7, 'tache')
    for x in (2, 83):
        bois(t, x, 18, 7, 36, 'bois', 12, 3, vertical=True)
        t.pose(t.rond(x + 3.5, 52, 3), 'chene', 15, 'dome', 2)
    bois(t, 22, 43, 44, 22, 'chene', 11, 2)                        # commode
    bois(t, 22, 43, 44, 15, 'bois', 14, 2)
    for x in (25, 45):
        bois(t, x, 58.5, 18, 5.5, 'bois', 12, 1.5)
        metal(t, t.rect(x + 6, 60, 6, 2, 1), 'laiton', 15, 1)
    t.pose(t.rect(48, 46, 11, 8, 1), 'papier', 17, r=1)
    chaise(t, 62, 52, 'b')
    for x0, y0, x1, y1, mat in ((7, 33, 85, 27, 'pin'), (11, 15, 79, 43, 'bois')):
        dx, dy = x1 - x0, y1 - y0
        l = math.hypot(dx, dy)
        nx, ny = -dy / l * 3, dx / l * 3
        p = t.pose(t.poly((x0 + nx, y0 + ny), (x1 + nx, y1 + ny), (x1 - nx * .6, y1 - ny), (x0 - nx, y0 - ny * .6)), mat, 19, r=1.5)
        t.veines(p)
        for u in (.07, .5, .91):
            t.rivet(int(x0 + dx * u), int(y0 + dy * u))
    t.crasse(force=.8)
    for x in (37, 42, 47, 52):                                     # griffures venues du dehors
        t.peint(t.membre(x, 5, x - 5, 18, .7), 'chene')
    t.sang(31, 9, 5, 4, 8)


@asset('bathtub_curtain', 46, 78, (40, 70), 'Cachettes', 'baignoire sous son rideau, une ombre')
def _(t):
    t.pose(t.rect(3, 4, 40, 70, 13), 'blanc', 9, r=4)
    eau = t.pose(t.rect(8, 10, 30, 58, 11), 'eau', 2, 'creux', 2, cerne=True)
    metal(t, t.rect(19, 5, 8, 4, 2), 'acier', 13, 1.5)
    t.pose(t.membre(23, 8, 23, 12, 1.3), 'acier', 14, 'dome', 1.3)
    for x in (16, 30):
        t.pose(t.rond(x, 7, 2), 'acier', 13, 'dome', 1.6)
    t.crasse(t.M == NOMS.index('blanc'), 1.2, 4)


@dessus('bathtub_curtain')
def _(t):
    bords = [(27, 2), (44, 2), (44.5, 76), (31, 76), (27, 66), (31, 56), (26, 45), (30, 32), (25, 22), (29, 12)]
    m = t.pose(t.poly(*bords), 'email', 14, 'plat', alpha=.9)
    t.H[m] += (np.sin(t.x * 1.15 + np.sin(t.y / 9) * 1.4) * 1.7)[m]
    t.plis(m, 8, 1.1, (8, 20), 90, 30)
    t.T[m] -= .3
    t.crasse(m, 1, 5)
    salit(t, m, 34, 40, 5, 8, 'ichor')
    for x in (33, 36):
        t.peint(t.membre(x, 45, x + .5, 45 + t.alea.uniform(8, 18), .6), 'ichor')
    metal(t, t.rect(24, 1, 21.5, 3, 1.5), 'acier', 18, 1.2)


@asset('tv', 40, 30, (34, 20), 'Appartement', 'téléviseur encore allumé')
def _(t):
    bois(t, 2, 3, 36, 17, 'chene', 3, 1.5)                        # meuble
    bois(t, 5, 3, 30, 14, 'fonte', 9, 4)                          # dos du tube
    t.pose(t.rect(11, 3.5, 18, 6, 2), 'fonte', 13, 'dome', 3)
    for y in (5, 7):
        t.rainure(14, y, 26, y, .2)
    metal(t, t.rect(4, 14, 32, 6, 2), 'noir', 11, 1.5)
    m = t.peint(t.rect(8, 19.5, 24, 3.5, 1), 'verre', 1, True)
    t.T[m] += (bruit(t.h, t.w, t.alea, (1, 2), 1) * 1.6)[m]
    for y, x0, x1, a in ((23, 9, 31, .42), (24, 8, 32, .34), (25, 7, 33, .26), (26, 7, 33, .18), (27, 8, 32, .1)):
        h = t.peint(t.rect(x0, y, x1 - x0, 1), 'verre', 2, True)
        t.A[h] = a
    t.pose(t.membre(22, 4, 31, 1.5, .5), 'acier', 16, 'plat', cerne=False)


# ---------------------------------------------------------------- école, église
def livre(t, x, y, w, h, z, mat='papier'):
    t.pose(t.rect(x, y, w, h, 1), mat, z, r=1)
    t.rainure(x + w / 2, y + 1, x + w / 2, y + h - 1, .2)
    for v in np.arange(y + 2.5, y + h - 1.5, 2):
        t.peint(t.rect(x + 1.5, v, w / 2 - 2.5, .8), 'gris')
        t.peint(t.rect(x + w / 2 + 1.5, v, w / 2 - 3, .8), 'gris')


@asset('school_desk', 36, 38, (30, 18), 'École et église', 'pupitre et sa chaise')
def _(t):
    chaise(t, 10, 20, 'b')
    bois(t, 3, 3, 30, 18, 'pin', 9, 2)
    t.rainure(5, 7, 31, 7, .3)
    t.pose(t.rect(7, 4.5, 14, 1.6, .8), 'chene', 8, 'creux', 1, cerne=False)
    t.pose(t.rond(27, 5.5, 2), 'noir', 8, 'creux', 1)
    livre(t, 8, 9, 14, 10, 11)
    t.pose(t.membre(24, 10, 29, 17, .9), 'rouge', 11, 'dome', 1)
    t.crasse(force=.8)
    t.ton(t.membre(24, 18, 28, 16, .4), -2)


@asset('school_desk_down', 44, 40, (30, 18), 'École et église', 'pupitre renversé')
def _(t):
    bois(t, 7, 11, 30, 18, 'chene', 5, 2)
    t.pose(t.rect(10, 14, 24, 12, 1), 'bois', 3, 'creux', 2, cerne=False)
    t.veines(t.rect(11, 15, 22, 10))
    for (x, y), (u, v) in (((10, 14), (3, 6)), ((34, 14), (41, 7)), ((10, 26), (5, 34)), ((34, 26), (40, 33))):
        metal(t, t.membre(x, y, u, v, 1.4), 'fonte', 8, 1.4, 'dome')
        t.pose(t.rond(u, v, 2), 'noir', 9, 'dome', 1.5)
    livre(t, 1, 29, 13, 9, 3)
    boite(t, 29, 1.5, 10, 7, 'bleu', 3)
    t.pose(t.membre(19, 33, 27, 36, .8), 'jaune', 2, 'dome', .8)
    t.crasse(force=.8)
    t.sang(22, 30, 4, 3, 5, 'seche')


@asset('blackboard', 128, 24, (124, 8), 'École et église', 'tableau : la dernière leçon')
def _(t):
    bois(t, 2, 1, 124, 22, 'bois', 5, 2)
    m = t.pose(t.rect(5, 3, 118, 16), 'ardoise', 2, 'creux', 1.5)
    t.T[m] += (np.clip(bruit(t.h, t.w, t.alea, (4, 16)), 0, 1) * 1.6)[m]      # anciennes leçons effacées
    lettre_bits(t, 9, 4, 'RESTEZ ICI', 'craie')
    lettre_bits(t, 34, 12, "N'OUVREZ PAS", 'craie')
    for x in range(80, 108, 6):
        t.peint(t.membre(x, 5, x - 1, 10, .45), 'craie', 0, True)
    t.peint(t.membre(77, 9.5, 108, 5.5, .45), 'craie', -.5, True)
    bois(t, 5, 19, 118, 3, 'pin', 6, 1)
    for x in (30, 37, 61):
        t.pose(t.membre(x, 20.5, x + 3.5, 20.5, .9), 'craie', 9, 'dome', 1)
    boite(t, 46, 19, 11, 4, 'kraft', 9, False)
    salit(t, m, 116, 12, 6, 6, 'seche')
    for x in (113.5, 117, 120):
        t.peint(t.membre(x, 13, x - .5, 13 + t.alea.uniform(4, 9), .55), 'seche')


@asset('pew', 112, 30, (108, 20), 'École et église', 'banc d’église')
def _(t):
    bois(t, 3, 11, 106, 13, 'bois', 6, 2.5)                       # assise
    t.rainure(5, 17.5, 107, 17.5, .3)
    bois(t, 3, 4, 106, 7, 'chene', 12, 3)                         # dossier
    for x in (1.5, 53.5, 105.5):
        bois(t, x, 3, 5, 22, 'chene', 14, 2, vertical=True, coin=2)
        t.pose(t.rond(x + 2.5, 22, 2), 'bois', 17, 'dome', 2)
    livre(t, 19, 13, 14, 8, 9, 'ecru')
    boite(t, 76, 13, 9, 8, 'bordeaux', 9, False)
    t.peint(t.rect(79.5, 14, 2, 6) | t.rect(78, 15.5, 5, 1.6), 'laiton', 1)
    t.crasse(force=.9)
    t.sang(92, 19, 6, 4, 6, 'seche')


def bougie(t, x, y, allumee=True, z=10, h=4):
    t.pose(t.rond(x, y, 3.4), 'ecru', z, r=1, cerne=False)        # cire coulée
    t.pose(t.rond(x, y, 2.4), 'blanc', z + h, r=1.5)
    t.point(int(x), int(y), -2)
    if allumee:
        halo = t.bas(t.rond(x, y - 2, 4.5)) & (t.M < 0)
        t.peint(halo, 'flamme', 1, True)
        t.A[halo] = .3
        t.peint(t.membre(x, y - .5, x - .3, y - 4, 1.5, .5), 'flamme', 1, True)
        t.peint(t.membre(x, y - 1, x, y - 2, .7), 'flamme', 2.6, True)


@asset('altar', 96, 46, (88, 30), 'École et église', 'autel, cierges et nappe souillée')
def _(t):
    m = t.pose(t.rect(4, 8, 88, 30, 2), 'pierre', 8, r=2.5)
    t.crasse(m, 1.2, 4)
    n = t.pose(t.poly((17, 7), (79, 7), (79, 40), (70, 39), (61, 42), (48, 39), (35, 42), (25, 39), (17, 40)), 'blanc', 10, r=2)
    t.plis(n, 16, 1.4, (6, 14), 90, 30)
    for y in (33, 35.5):
        t.peint(t.rect(18, y, 60, 1) & t.fin(n), 'laiton')
    metal(t, t.rect(45, 10, 5, 22, 1), 'laiton', 13, 2)
    metal(t, t.rect(39, 15, 17, 5, 1), 'laiton', 13, 2)
    livre(t, 24, 22, 16, 11, 12, 'ecru')
    t.pose(t.rond(61, 16, 4.5), 'laiton', 13, r=1.5)              # calice renversé
    t.pose(t.rond(61, 16, 2.8), 'bordeaux', 11, 'creux', 1)
    t.crasse(n, .7, 5)
    salit(t, n, 66, 28, 12, 9, 'seche')
    t.sang(65, 27, 6, 4, 6)
    t.peint(t.chaine([(67, 29), (68.5, 38), (68, 43)], 1.6, .8), 'sang', -.3, True)
    for x, y in ((10, 15), (10, 30), (86, 14), (24, 13), (73, 12)):
        bougie(t, x, y, x != 86, 11)
    bougie(t, 85.5, 30, False, 11, 2)


@asset('candles', 44, 34, None, 'Traces', 'mémorial : bougies et photos')
def _(t):
    for x, y, c, a in ((8, 5, 'bleu', -8), (19, 2, 'bois', 3), (30, 6, 'kaki', 10)):
        ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))

        def p(u, v):
            return x + 5 + u * ca - v * sa, y + 7 + u * sa + v * ca
        t.pose(t.poly(p(-5, -7), p(5, -7), p(5, 7), p(-5, 7)), 'papier', 2, r=1)
        t.pose(t.poly(p(-3.6, -5.6), p(3.6, -5.6), p(3.6, 3.6), p(-3.6, 3.6)), c, 2, 'plat', cerne=False)
        t.peint(t.rond(*p(0, -2), 1.8, 2.1), 'chair')
        t.peint(t.rond(*p(0, -3.4), 2, 1.3), 'cheveux')
        t.peint(t.rond(*p(0, 2.4), 2.8, 2.4) & t.poly(p(-4, 0), p(4, 0), p(4, 3.6), p(-4, 3.6)), 'noir')
    for x, y in ((14, 19), (41, 29), (25, 31), (3, 28)):          # fleurs fanées
        t.pose(t.membre(x, y, x + t.alea.uniform(-5, 5), y - 5, .5), 'moisi', 1, 'plat', cerne=False)
        for k in range(5):
            a = k * 1.26
            t.pose(t.rond(x + math.cos(a) * 1.5, y + math.sin(a) * 1.5, 1.4), 'bordeaux', 2, 'dome', 1, cerne=False)
    for x, y, a, h in ((6.5, 23, True, 5), (13, 28, True, 3), (20, 22, False, 6), (28, 27, True, 4), (37, 23, True, 6), (33, 19, False, 2)):
        bougie(t, x, y, a, 2, h)


# ---------------------------------------------------------------- hôpital
def lit_hopital(t):
    for x, y in ((3, 5), (37, 5), (3, 66), (37, 66)):
        t.pose(t.rect(x, y, 6, 8, 3), 'noir', 2, 'dome', 2)
    for x in (6, 37):
        metal(t, t.rect(x, 3, 3, 72, 1.5), 'acier', 6, 1.5, 'dome', True)
    for y in (2, 72):
        metal(t, t.rect(6, y, 34, 4, 2), 'acier', 10, 2, 'dome')
        for x in (14, 23, 31):
            t.pose(t.rond(x, y + 2, 1.2), 'metal', 13, 'dome', 1)
    m = matelas(t, 9, 7, 28, 64, 'drap')
    return m


@asset('hospital_bed', 46, 78, (36, 70), 'Hôpital', 'lit à sangles, arrachées')
def _(t):
    m = lit_hopital(t)
    o = oreiller(t, 12, 9, 22, 12)
    d = couverture(t, ((10, 45), (24, 50), (36, 44), (36, 69), (10, 70)), 'sarcelle', 7, 9)
    salit(t, m, 22, 36, 13, 16, 'seche')
    salit(t, o, 27, 18, 5, 4, 'seche')
    t.sang(23, 34, 6, 8, 6)
    t.crasse(force=.6)
    for y, x0, x1 in ((28, 6, 19), (30, 30, 40), (48, 6, 16), (51, 27, 40)):
        s = t.pose(t.rect(x0, y, x1 - x0, 5, 1), 'cuir', 11, r=1.5)
        t.veines(s, force=.6)
        bout = x1 - 3 if x0 < 10 else x0
        metal(t, t.rect(bout, y, 3, 5, 1), 'acier', 13, 1)
    t.pose(t.chaine([(34, 52), (40, 58), (41, 66), (38, 70)], 2, 1.6), 'cuir', 10, 'dome', 1.6)


@asset('sheeted_bed', 46, 78, (36, 70), 'Cachettes', 'corps sous le drap (faux mort ?)')
def _(t):
    lit_hopital(t)


@dessus('sheeted_bed')
def _(t):
    d = t.pose(t.poly((10, 8), (23, 6), (36, 9), (38, 40), (36, 70), (24, 68), (9, 71), (8, 40)), 'blanc', 8, r=3)
    for forme, h in ((t.rond(23, 18, 6, 7), 6), (t.membre(18, 28, 28, 28, 5), 4.5), (t.membre(23, 30, 23, 42, 8, 6.5), 4.5),
                     (t.membre(19, 44, 18, 62, 4, 2.6), 4), (t.membre(27, 44, 28, 62, 4, 2.6), 4),
                     (t.rond(18, 65, 2.8, 3.6), 4), (t.rond(28, 65, 2.8, 3.6), 4)):
        z = t.bas(forme)
        k = distance(z) / max(distance(z).max(), 1)
        t.H[z] += (h * np.sqrt(np.clip(1 - (1 - k) ** 2, 0, 1)))[z]
    for x0, y0, x1, y1 in ((16, 30, 10, 46), (30, 30, 36, 50), (23, 45, 23, 64), (14, 12, 17, 24), (33, 12, 28, 26)):
        t.pose(t.membre(x0, y0, x1, y1, .7), 'blanc', 1.2, 'dome', 1, cerne=False, sur=True)
    t.plis(d, 8, .9, (5, 12))
    salit(t, d, 24, 18, 4.5, 4, 'ichor')
    salit(t, d, 27, 38, 4, 6, 'ichor')
    t.pose(t.rect(17, 63, 5, 4, 1), 'papier', 18, r=1)


@asset('gurney', 34, 70, (26, 62), 'Hôpital', 'brancard vide, sang frais')
def _(t):
    for x, y in ((2, 6), (26, 6), (2, 57), (26, 57)):
        t.pose(t.rect(x, y, 6, 8, 3), 'noir', 2, 'dome', 2)
    for x in (4, 27):
        metal(t, t.rect(x, 4, 3, 63, 1.5), 'acier', 8, 1.5, 'dome', True)
    m = t.pose(t.rect(7, 5, 20, 60, 6), 'bleu', 6, r=3)
    t.plis(m, 12, 1.2, (6, 14))
    o = oreiller(t, 10, 7, 14, 10, 9, 'drap')
    salit(t, o, 19, 13, 4, 3, 'seche')
    for y in (2, 64):
        metal(t, t.rect(5, y, 24, 4, 2), 'acier', 11, 2, 'dome')
    for y in (27, 47):
        t.pose(t.rect(4, y, 9, 3.5, 1), 'noir', 12, r=1)
        metal(t, t.rect(10, y, 3, 3.5, 1), 'acier', 13, 1)
    t.rouiller(t.M == NOMS.index('acier'), .12, 3)
    salit(t, m, 17, 36, 8, 13, 'seche')
    t.sang(18, 35, 5, 8, 8)
    t.peint(t.chaine([(20, 40), (21, 52), (24, 60), (27, 68)], 1.3, .7), 'sang', -.2, True)


@asset('screen', 84, 40, (78, 8), 'Hôpital', 'paravent, quelqu’un derrière')
def _(t):
    for i, x in enumerate((3, 29, 55)):
        y = 15 if i % 2 == 0 else 18
        metal(t, t.rect(x - 1, y - 1, 28, 14, 2), 'acier', 9, 1.5)
        m = t.pose(t.rect(x + 1.5, y + 1.5, 23, 9, 1), 'blanc', 7, 'plat', cerne=False)
        t.H[m] += (np.sin(t.x * .95) * 1.8)[m]
        t.crasse(m, 1, 4)
        if i == 0:
            salit(t, m, 14, 21, 6, 4, 'seche')
        for u in (x - 1, x + 26):
            t.pose(t.rond(u + .5, y + 13, 2), 'fonte', 13, 'dome', 2)


@asset('iv_stand', 30, 30, (12, 12), 'Hôpital', 'pied à perfusion')
def _(t):
    for k in range(5):
        a = math.radians(-90 + k * 72)
        x, y = 15 + math.cos(a) * 11, 15 + math.sin(a) * 11
        metal(t, t.membre(15, 15, x, y, 1.2), 'acier', 2, 1.2, 'dome')
        t.pose(t.rond(x, y, 1.8), 'noir', 2, 'dome', 1.5)
    metal(t, t.membre(9, 13, 21, 13, .9), 'acier', 11, 1, 'dome')
    for x, mat in ((8.5, 'verre'), (19.5, 'sang')):
        t.pose(t.rect(x - 3.5, 8, 7, 11, 2.5), mat, 12, 'dome', 3, alpha=.88)
        t.peint(t.rect(x - 2, 14, 4, 3), 'email')
        t.ton(t.membre(x - 2, 10, x - 2, 13, .45), 2.5)
    t.pose(t.rond(15, 14, 2.4), 'acier', 18, 'dome', 2)
    t.pose(t.chaine([(9, 19), (7, 24), (11, 27), (18, 26), (23, 28)], .55), 'verre', 1, 'plat', cerne=False, alpha=.7)


@asset('morgue', 128, 40, (124, 34), 'Hôpital', 'tiroirs de morgue, un ouvert')
def _(t):
    metal(t, t.rect(2, 3, 124, 27, 2), 'metal', 12, 3)
    for i in range(5):
        x = 5 + i * 24
        if i == 2:
            continue
        metal(t, t.rect(x, 7, 22, 20, 2), 'acier', 14, 2, vertical=True)
        t.pose(t.rect(x + 3, 10, 16, 14, 1), 'acier', 14, 'creux', 1, cerne=False)
        metal(t, t.rect(x + 7, 21, 8, 3, 1.5), 'fonte', 17, 1.5, 'dome')
        t.pose(t.rect(x + 8, 11, 6, 4), 'papier', 15, r=.5, cerne=False)
        t.peint(t.rect(x + 9, 12.5, 4, .9), 'gris')
    t.pose(t.rect(53, 7, 22, 20), 'noir', 2, 'creux', 2)
    t.rouiller(t.M == NOMS.index('metal'), .2, 4)
    metal(t, t.rect(55, 17, 18, 21, 3), 'acier', 9, 2, vertical=True)     # plateau tiré
    t.pose(t.rect(58, 20, 12, 14, 2), 'metal', 8, 'creux', 2, cerne=False)
    t.crasse(force=.7)
    t.sang(63, 29, 5, 4, 7, 'ichor')
    t.peint(t.chaine([(67, 31), (72, 36), (79, 38)], 1.3, .7), 'ichor', -.2, True)
    for x in (31, 34, 36.5):
        t.peint(t.membre(x, 27, x - .5, 27 + t.alea.uniform(5, 10), .7), 'ichor')


# ---------------------------------------------------------------- base militaire
@asset('bunk', 46, 78, (42, 72), 'Base militaire', 'lit superposé de chambrée')
def _(t):
    for x in (3, 39):
        metal(t, t.rect(x, 4, 4, 70, 2), 'fonte', 7, 2, 'dome', True)
    matelas(t, 6, 7, 34, 64, 'drap')
    oreiller(t, 10, 10, 26, 12, 9, 'drap')
    c = couverture(t, ((6, 33), (22, 30), (40, 27), (40, 71), (6, 71)), 'kaki', 9, 14)
    t.pose(t.poly((6, 33), (22, 30), (40, 27), (40, 33), (6, 40)), 'ecru', 12, r=2)
    for y in (60, 63):
        t.peint(t.rect(6, y, 34, 1.4) & t.fin(c), 'olive')
    for y in (3, 71):
        metal(t, t.rect(3, y, 40, 4, 2), 'fonte', 12, 2, 'dome')
    for x in (2, 38):
        for y in (2, 70):
            metal(t, t.rond(x + 3, y + 3, 3.6), 'metal', 15, 2, 'dome')
    for y in range(42, 66, 6):
        metal(t, t.rect(38, y, 7, 2, 1), 'acier', 17, 1)
    lettre_bits(t, 15, 48, '14', 'blanc', 1)
    t.crasse(force=.8)
    salit(t, c, 30, 64, 7, 5, 'seche')


@asset('gun_rack', 96, 28, (92, 20), 'Base militaire', 'râtelier vidé')
def _(t):
    bois(t, 2, 4, 92, 20, 'chene', 4, 2)
    t.pose(t.rect(5, 7, 86, 14), 'olive', 2, 'creux', 1.5, cerne=False)
    for i, x in enumerate(range(10, 92, 13)):
        if i == 4:
            continue
        ombre = t.rect(x - 1, 8, 4, 12, 1) | t.rect(x + .2, 5, 1.6, 6)     # la place vide, dans la poussière
        t.ton(ombre, 1.3)
    for y in (7, 19):
        bois(t, 3, y, 90, 3, 'bois', 7, 1.5)
        for x in range(10, 92, 13):
            t.pose(t.rect(x - 1.5, y - .5, 5, 3, 1.5), 'noir', 4, 'creux', 1, cerne=False)
    # le seul fusil resté
    t.pose(t.poly((60, 16), (66, 16), (68, 27), (59, 27)), 'acajou', 12, r=2)
    metal(t, t.rect(60.5, 9, 5, 8, 1), 'fonte', 14, 1.5)
    bois(t, 61, 5, 4, 5, 'acajou', 13, 1.5, vertical=True)
    metal(t, t.rect(62, .8, 2, 6, 1), 'metal', 14, 1, 'dome', True)
    metal(t, t.rect(65.5, 11, 3, 5, 1), 'noir', 13, 1)
    for x, y in ((24, 13), (44, 15), (78, 12)):
        t.pose(t.membre(x, y, x + 3.5, y + 1.5, 1.1), 'laiton', 5, 'dome', 1.2)
    t.crasse(force=.6)


@asset('radio_desk', 80, 48, (64, 26), 'Base militaire', 'poste radio, le dernier message')
def _(t):
    chaise(t, 46, 29, 'b')
    bois(t, 8, 7, 64, 27, 'kaki', 6, 2)
    bois(t, 8, 7, 64, 22, 'olive', 8, 2)
    metal(t, t.rect(11, 8, 30, 17, 2), 'kaki', 14, 3)             # le poste
    for x in (18, 27):
        metal(t, t.rond(x, 13.5, 4.2), 'acier', 15, 1.5)
        t.pose(t.rond(x, 13.5, 2.4), 'noir', 17, 'dome', 2)
        t.peint(t.membre(x, 13.5, x + 1.4, 11.8, .45), 'email', 1, True)
    t.pose(t.rect(33, 10, 6, 4, 1), 'vert', 14, 'creux', 1)
    t.peint(t.rect(34, 11, 4, 2), 'vert', 2.6, True)
    for x in range(14, 39, 3):
        t.peint(t.rect(x, 19.5, 1.4, 4), 'noir')
    metal(t, t.membre(13, 9, 5, 2, .6), 'acier', 16, .6, 'dome')
    f = t.pose(t.poly((51, 9), (68, 8), (69, 23), (52, 24)), 'papier', 10.5, r=1)
    for k in (12, 15, 18):
        t.peint(t.membre(54, k, 54 + t.alea.uniform(7, 12), k - .5, .45), 'gris')
    t.pose(t.chaine([(40, 18), (45, 22), (44, 27), (50, 30), (56, 33), (60, 37)], .8), 'noir', 11, 'dome', .8)
    t.pose(t.membre(61, 37, 70, 41, 2.4), 'fonte', 3, 'dome', 2)  # combiné à terre
    for x, y in ((61, 37), (70, 41)):
        t.pose(t.rond(x, y, 3), 'fonte', 3.5, 'dome', 2.4)
    t.pose(t.rond(46.5, 13, 3), 'metal', 11, r=1)
    t.pose(t.rond(46.5, 13, 1.8), 'chene', 10, 'creux', 1)
    t.crasse(force=.7)
    salit(t, f, 66, 20, 6, 5, 'seche')
    t.sang(65, 23, 4, 3, 6)


def sac_mortuaire(t, x, y, ouvert=False):
    forme = (t.rond(x + 12, y + 11, 9, 10) | t.poly((x + 3, y + 10), (x + 6, y + 5), (x + 18, y + 5), (x + 21, y + 10),
                                                    (x + 23, y + 22), (x + 20, y + 42), (x + 17, y + 53), (x + 7, y + 53),
                                                    (x + 4, y + 42), (x + 1, y + 22)) | t.rond(x + 12, y + 51, 7, 5))
    m = t.pose(forme, 'olive', 3, 'dome', 7)
    t.plis(m, 16, 1.5, (5, 13))
    for u in (x + 1.5, x + 20.5):
        for v in (y + 20, y + 40):
            t.pose(t.rect(u, v, 3, 6, 1), 'noir', 9, r=1)
    t.pose(t.membre(x + 12, y + 5, x + 12, y + 50, .9), 'noir', 11, 'plat', cerne=False)
    for v in np.arange(y + 6, y + 50, 2):
        t.point(int(x + 12), int(v), 3)
    if ouvert:
        t.pose(t.poly((x + 12, y + 2), (x + 19, y + 10), (x + 17, y + 22), (x + 12, y + 30), (x + 7, y + 22), (x + 5, y + 10)),
               'noir', 5, 'creux', 2)
    else:
        t.pose(t.rect(x + 8, y + 33, 8, 5, 1), 'papier', 12, r=.6)
        t.peint(t.rect(x + 9, y + 34.5, 5, .9), 'gris')


@asset('bodybags', 90, 64, (82, 54), 'Cachettes', 'housses alignées, une ouverte')
def _(t):
    sac_mortuaire(t, 4, 3)
    sac_mortuaire(t, 33, 5)
    sac_mortuaire(t, 62, 3, True)
    t.crasse(force=.6)
    t.sang(50, 52, 6, 4, 9)


@dessus('bodybags')
def _(t):
    t.ombre = False
    for cote in (-1, 1):                                          # les pans ouverts, sur la tête et les épaules
        t.pose(t.chaine([(74 + cote * 8, 11), (74 + cote * 7, 22), (74 + cote * 2, 31)], 1.8, 1), 'olive', 13, 'dome', 1.4)


# ---------------------------------------------------------------- cachettes
@asset('tarp_body', 60, 70, None, 'Cachettes', 'bâche sur une forme, des pieds')
def _(t):
    t.sang(38, 50, 14, 11, 16, 'ichor')


@dessus('tarp_body')
def _(t):
    m = t.pose(t.poly((13, 7), (25, 4), (46, 3), (52, 14), (56, 31), (50, 42), (52, 55), (40, 53), (30, 58), (11, 57), (13, 43), (4, 27), (9, 17)),
               'bache', 4, r=2)
    for forme, h in ((t.rond(29, 16, 8, 9), 7), (t.membre(22, 27, 38, 27, 6), 4), (t.membre(30, 27, 30, 44, 12, 9), 6)):
        z = t.bas(forme) & m
        d = distance(z)
        k = d / max(d.max(), 1)
        t.H[z] += (h * np.sqrt(np.clip(1 - (1 - k) ** 2, 0, 1)))[z]
    for a, b, c, d in ((13, 9, 24, 22), (48, 7, 37, 23), (7, 28, 18, 33), (53, 32, 41, 37), (13, 55, 24, 43), (48, 52, 37, 42)):
        t.pose(t.membre(a, b, c, d, 1.1, .5), 'bache', 1.8, 'dome', 1.5, cerne=False, sur=True)
    t.plis(m, 14, 1.3, (5, 14))
    for x, y in ((14, 8), (45, 5), (53, 30), (12, 55), (50, 53)):     # œillets
        t.pose(t.rond(x, y, 1.6), 'acier', 7, 'creux', 1.5)
    t.crasse(m, 1, 5)
    salit(t, m, 36, 48, 8, 6, 'ichor')


@asset('tarp_stack', 68, 52, (58, 42), 'Cachettes', 'caisses bâchées, un vide derrière')
def _(t):
    bois(t, 46, 27, 18, 21, 'bois', 4, 2)
    t.pose(t.rect(49, 30, 12, 15), 'noir', 1, 'creux', 1)
    m = t.pose(t.poly((5, 6), (12, 3), (60, 4), (64, 10), (62, 30), (50, 33), (47, 46), (30, 49), (8, 47), (3, 30)), 'kaki', 5, r=3)
    for forme, h in ((t.rect(9, 8, 31, 30, 3), 8), (t.rect(38, 9, 21, 19, 3), 5)):
        z = t.bas(forme) & m
        t.H[z] += np.minimum(distance(z), 3)[z] / 3 * h
    for a, b, c, d in ((5, 7, 13, 12), (60, 6, 56, 11), (7, 46, 13, 36), (45, 45, 37, 36), (62, 28, 55, 25), (24, 48, 24, 37)):
        t.pose(t.membre(a, b, c, d, 1.2, .5), 'kaki', 1.8, 'dome', 1.5, cerne=False, sur=True)
    t.plis(m, 13, 1.2, (6, 15))
    for x in (20, 46):
        t.pose(t.chaine([(x, 4), (x + 1, 20), (x - 1, 34), (x, 48 if x < 30 else 33)], 1.2), 'kraft', 1, 'dome', 1.2, sur=True)
    for x, y in ((6, 6), (61, 7), (7, 45), (44, 44)):
        t.pose(t.rond(x, y, 1.6), 'laiton', 9, 'creux', 1.5)
    t.crasse(force=.9)


def carton(t, cx, cy, w, h, a, z, ouvert=False):
    ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))

    def p(u, v):
        return cx + u * ca - v * sa, cy + u * sa + v * ca

    def q(u0, v0, u1, v1):
        return t.poly(p(u0, v0), p(u1, v0), p(u1, v1), p(u0, v1))

    m = t.pose(q(-w / 2, -h / 2, w / 2, h / 2), 'carton', z, r=1.5)
    if ouvert:
        t.pose(q(-w / 2 + 2, -h / 2 + 2, w / 2 - 2, h / 2 - 2), 'chene', z - 4, 'creux', 2, cerne=False)
        for pts in (((-w / 2, -h / 2), (w / 2, -h / 2), (w / 2 - 3, -h / 2 - 5), (-w / 2 + 1, -h / 2 - 4)),
                    ((w / 2, -h / 2), (w / 2, h / 2), (w / 2 + 5, h / 2 - 2), (w / 2 + 4, -h / 2 + 3))):
            t.pose(t.poly(*[p(*v) for v in pts]), 'kraft', z + 1, r=1)
        t.pose(t.membre(*p(-4, 0), *p(3, 2), 2.2), 'sarcelle', z - 2, 'dome', 2)
    else:
        t.rainure(*p(-w / 2 + 1, 0), *p(w / 2 - 1, 0), .3)
        t.pose(q(-w / 2 + .5, -2, w / 2 - .5, 2), 'kraft', z + 1.6, 'plat', cerne=False)
        t.peint(q(-w / 2 + 2, h / 2 - 6, -w / 2 + 9, h / 2 - 3), 'email')
        t.peint(q(w / 2 - 7, -h / 2 + 2.5, w / 2 - 3, -h / 2 + 3.5), 'chene')
    t.crasse(m, .8, 4)


@asset('cardboard', 68, 60, (50, 40), 'Cachettes', 'cartons empilés')
def _(t):
    carton(t, 21, 20, 25, 22, -3, 7)
    carton(t, 47, 23, 23, 20, 6, 6)
    carton(t, 23, 40, 22, 19, 4, 9)
    carton(t, 46, 42, 20, 16, -9, 5, True)
    carton(t, 31, 27, 21, 19, -14, 14)
    carton(t, 10, 51, 14, 10, 18, 3)
    t.pose(t.poly((53, 51), (65, 47), (63, 56), (55, 57)), 'kraft', 1.5, r=1)
    salit(t, t.M == NOMS.index('carton'), 40, 36, 6, 5, 'tache')


@asset('dumpster', 80, 50, (72, 40), 'Cachettes', 'benne, couvercle soulevé')
def _(t):
    for x in (2, 74):
        metal(t, t.rect(x, 12, 4, 24, 2), 'fonte', 6, 2, 'dome', True)
    metal(t, t.rect(4, 5, 72, 40, 3), 'vert', 10, 3)
    t.pose(t.rect(41, 9, 32, 32, 2), 'noir', 1, 'creux', 2)
    for x, y, r in ((50, 33, 7), (64, 36, 6), (58, 29, 5)):       # sacs au fond
        s = t.pose(t.rond(x, y, r, r * .8), 'fonte', 3, 'dome', 3)
        t.plis(s, 3, 1, (3, 7))
    metal(t, t.rect(7, 7, 33, 35, 2), 'vert', 14, 2.5)
    for x in (13, 22, 31):
        metal(t, t.rect(x, 10, 4, 29, 2), 'vert', 17, 2, 'dome', True)
    c = t.pose(t.poly((42, 6), (74, 2.5), (73, 24), (43.5, 29)), 'vert', 19, r=2)        # couvercle soulevé
    for u in (49, 58, 66):
        metal(t, t.membre(u, 7, u + .5, 23, 1.4), 'vert', 22, 1.4, 'dome')
    metal(t, t.rect(10, 3, 24, 3, 1), 'fonte', 20, 1)
    t.rouiller((t.M == NOMS.index('vert')), .2, 6)
    t.crasse(force=1)


@asset('plastic_curtain', 96, 22, None, 'Cachettes', 'lanières plastique : on devine derrière')
def _(t):
    t.sang(25, 17, 3, 3, 8)


@dessus('plastic_curtain')
def _(t):
    t.ombre = False
    for i, x in enumerate(range(3, 92, 8)):
        d = t.alea.uniform(-1.5, 1.5)
        h = 16 if i != 8 else 9
        forme = t.poly((x, 4), (x + 8.4, 4), (x + 8.4 + d, 4 + h), (x + .4 + d, 4 + h - 1))
        m = t.bas(forme)
        t.M[m], t.A[m], t.cerne[m] = NOMS.index('verre'), .5, False
        t.H[m], t.T[m] = 3, 0
        for u, q in ((1.5, 1.8), (2.5, .8), (6.5, -1.1), (7.8, 1.2)):
            t.ton(t.membre(x + u, 5, x + u + d, 3 + h, .45) & forme, q)
    t.T[(t.M == NOMS.index('verre')) & (bruit(22, 96, t.alea, 4) > .25)] -= .8
    metal(t, t.rect(1, 1, 94, 5, 2), 'metal', 9, 2, 'dome')
    for x in range(5, 92, 8):
        t.rivet(x + 2, 3)
    t.rouiller(t.M == NOMS.index('metal'), .2, 3)


@asset('corpse', 50, 56, None, 'Cachettes', 'faux mort, face contre terre')
def _(t):
    pass                                    # rien d'autre que le zombie mort du mod


@asset('corpse_sitting', 48, 44, None, 'Traces', 'mort adossé au mur')
def _(t):
    t.peint(t.rond(24, 5, 12, 4), 'ichor', 0, True)                # son sang sur le mur, vert comme le leur
    for x in (15, 22, 28, 33):
        t.peint(t.membre(x, 4, x + t.alea.uniform(-1, 1), 4 + t.alea.uniform(4, 12), 1.4, .7), 'ichor', -.4, True)
    t.sang(25, 19, 13, 9, 10, 'ichor')


@asset('body_pile_1', 88, 76, (60, 44), 'Cachettes', 'tas de corps (un bouge)')
def _(t):
    t.sang(43, 42, 35, 26, 26, 'ichor')


@asset('body_pile_2', 76, 66, (50, 36), 'Cachettes', 'corps entassés sous des draps')
def _(t):
    t.sang(36, 36, 28, 21, 20, 'ichor')


@dessus('body_pile_2')
def _(t):
    d = t.pose(t.poly((17, 21), (30, 17), (52, 15), (58, 27), (61, 45), (48, 44), (38, 51), (22, 49), (20, 36)), 'drap', 15, r=3)
    for forme, h in ((t.rond(30, 27, 8, 7), 5), (t.rond(46, 36, 12, 8, 25), 6), (t.membre(24, 44, 40, 40, 4), 4), (t.rond(48, 22, 5), 4)):
        z = t.bas(forme) & d
        x = distance(z)
        k = x / max(x.max(), 1)
        t.H[z] += (h * np.sqrt(np.clip(1 - (1 - k) ** 2, 0, 1)))[z]
    t.plis(d, 14, 1.3, (6, 14))
    salit(t, d, 46, 38, 8, 7, 'ichor')
    salit(t, d, 27, 26, 4, 3, 'ichor')
    t.crasse(force=.6)


# ---------------------------------------------------------------- traces (à plat)
def peinture(t, m, mat, coulures, seche=.0):
    """Peinture à la main : épaisse au centre, mince et cassée au bord, coulures."""
    z = t.bas(m)
    ys, xs = np.nonzero(z)
    if not len(ys):
        return
    if coulures:
        bas_ = [(x, y) for y, x in zip(ys, xs) if y + 1 >= t.h or not z[min(y + 1, t.h - 1), x]]
        t.alea.shuffle(bas_)
        pris = []
        for x, y in bas_:
            if len(pris) >= coulures or any(abs(x - u) < 6 for u in pris):
                continue
            l = min(t.alea.uniform(2, 9), t.h - y - 2.5)
            if l < 2:
                continue
            pris.append(x)
            m = m | t.membre(x + .5, y, x + .5, y + l, .65, .5) | t.rond(x + .5, y + l, 1.0)
    z = t.peint(m, mat, 0, True)
    d = distance(z)
    n = bruit(t.h, t.w, t.alea, 3, 2)
    t.T[z] = (np.where(d <= 1, .2, -.5) + np.where(n > .3, .9, 0) - np.where(n < -.35, .8, 0))[z]
    use = z & (bruit(t.h, t.w, t.alea, (2, 5), 2) < -.62 + seche)
    t.A[use] = .5


def message(t, texte, mat='sang', marge=0, coulures=6):
    x = (t.w - marge - (len(texte) * 12 - 3)) / 2
    m = ecrit(t, texte, x, 6, 8, 13, 12, 2.5, .9)
    peinture(t, m, mat, coulures)
    for _i in range(8):
        u, v = t.alea.uniform(2, t.w - 3), t.alea.choice((t.alea.uniform(1, 5), t.alea.uniform(21, 26)))
        g = t.peint(t.rond(u, v, t.alea.choice((.6, .8, 1.2))), mat, t.alea.uniform(-1, .4), True)


for _nom, _texte, _legende in (('msg_open', "N'OUVREZ PAS", 'message : N’OUVREZ PAS'),
                               ('msg_sleep', 'ILS DORMENT', 'message : ILS DORMENT'),
                               ('msg_noise', 'PAS DE BRUIT', 'message : PAS DE BRUIT'),
                               ('msg_dead', 'ICI LES MORTS', 'message : ICI LES MORTS'),
                               ('msg_up', 'ILS SONT LA', 'message : ILS SONT LA')):
    asset(_nom, len(_texte) * 12 + 8, 28, None, 'Traces', _legende)(lambda t, texte=_texte: (setattr(t, 'ombre', False), message(t, texte)))


@asset('msg_chalk', 138, 28, None, 'Traces', 'craie : À LA BASE, flèche')
def _(t):
    t.ombre = False
    x = (138 - 22 - (9 * 12 - 3)) / 2
    m = ecrit(t, 'A LA BASE', x, 7, 8, 13, 12, 1.9, 1.0)
    m |= t.chaine([(112, 14), (123, 13), (133, 13.5)], 1) | t.chaine([(126, 7), (134, 13.5), (127, 20)], 1)
    z = t.peint(m, 'craie', 0, True)
    n = bruit(28, 138, t.alea, 1.5, 1)
    t.T[z] = (n * 1.6)[z]
    t.A[z & (n < -.3)] = .55
    for _i in range(70):
        u, v = t.alea.gauss(x + 50, 40), t.alea.uniform(2, 26)
        if 1 < u < 136:
            p = t.peint(t.rect(u, v, 1, 1), 'craie', -1, True)
            t.A[p] = .4


def trainee(t, chemin):
    """Traînée d'un corps : voile étalé aux bords déchiquetés, sillons interrompus. Les bouts restent
    identiques d'un module à l'autre."""
    t.ombre = False

    def le_long(d, r):
        m = np.zeros(t.X.shape, bool)
        for (x0, y0), (x1, y1) in zip(chemin, chemin[1:]):
            l = math.hypot(x1 - x0, y1 - y0) or 1
            nx, ny = -(y1 - y0) / l * d, (x1 - x0) / l * d
            m |= t.membre(x0 + nx, y0 + ny, x1 + nx, y1 + ny, r)
        return t.bas(m)

    bouts = np.zeros((t.h, t.w), bool)
    bouts[[0, 1, -1, -2], :] = True
    bouts[:, [0, 1, -1, -2]] = True
    bord = bruit(t.h, t.w, t.alea, 4, 2)
    large = le_long(0, 8.5)
    voile = le_long(0, 5.5) | (large & (bord > .12) & ~bouts)
    z = t.peint(voile, 'seche', 0, True)
    t.A[z] = .6
    n = bruit(t.h, t.w, t.alea, (5, 5), 2)
    t.T[z & (n > .3)] += .7
    t.A[z & (n < -.3) & ~bouts] = .35
    for d, r, ton, a, seuil in ((-3.4, 1.3, 0, .95, -.25), (2.4, 2, -.6, .95, -.3), (-.4, .7, -1.4, .9, -.1),
                                (5, .5, .6, .85, .05), (-5.6, .5, -.2, .8, 0)):
        coupe = bruit(t.h, t.w, t.alea, (7, 7), 1)
        z = t.peint(le_long(d, r) & ((coupe > seuil) | bouts), 'sang', ton, True)
        t.A[z] = a
    for _i in range(int(t.h * t.w / 260)):
        u, v = t.alea.uniform(2, t.w - 3), t.alea.uniform(3, t.h - 4)
        if large[int(v), int(u)] or abs(u - chemin[1][0]) < 11:
            t.peint(t.rond(u, v, t.alea.choice((.6, .6, 1.1))), 'sang', t.alea.choice((-1, 0)), True)


# La traînée va d'un bord à l'autre : les modules de 48 px se raccordent.
@asset('drag_straight', 24, 48, None, 'Traces', 'traînée droite (raccordable)')
def _(t):
    t.raccord = True
    trainee(t, ((12, -9), (12, 24), (12, 57)))


@asset('drag_corner', 48, 48, None, 'Traces', 'traînée qui tourne')
def _(t):
    t.raccord = True
    trainee(t, ((12, -9), (12, 20), (15, 29), (21, 34), (30, 36), (57, 36)))


@asset('drag_end', 34, 52, None, 'Traces', 'fin de traînée : mains agrippées')
def _(t):
    t.raccord = True
    trainee(t, ((17, -9), (17, 10), (17, 21)))
    for x, cote in ((9, -1), (25, 1)):
        for k in range(4):                                       # les doigts qui lâchent prise
            u = x + (k - 1.5) * 2.8
            z = t.peint(t.chaine([(u, 29), (u + cote * 1, 39), (u + cote * 2.5, 45 + (k % 2) * 3)], .8, .4), 'sang', -.3, True)
        t.sang(x, 31, 4, 5, 2)
    

@asset('handprints', 44, 30, None, 'Traces', 'mains sur une porte ou un mur')
def _(t):
    t.ombre = False
    for x, y, a in ((11, 17, -105), (24, 12, -82), (34, 19, -60)):
        ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))

        def p(u, v):
            return x + u * ca - v * sa, y + u * sa + v * ca
        paume = t.rond(*p(-1, 0), 3.4, 3.2, a) | t.rond(*p(-2.6, 1.4), 2, 2.2)
        for v, l in ((-2.8, 4.6), (-1, 6), (.9, 6.2), (2.8, 4.4)):
            paume |= t.membre(*p(2.6, v), *p(2.6 + l, v * 1.45), .8, .65)
        paume |= t.membre(*p(-1, 3), *p(1.5, 6), 1.1, .8)
        z = t.peint(paume, 'sang', 0, True)
        n = bruit(30, 44, t.alea, 2.4, 2)
        t.T[z] = (n * 1.2 - .2)[z]
        t.A[z & (n < -.35)] = .45
        g = t.peint(t.chaine([p(-3, 0), (x, y + 7), (x + .5, min(27, y + 11))], .9, .4), 'sang', -.6, True)
        t.A[g] = .8


@asset('scratches', 34, 30, None, 'Traces', 'griffures')
def _(t):
    t.ombre = False
    for i, x in enumerate((8, 14, 20, 26)):
        y0 = 3 + (i % 2) * 2 + t.alea.uniform(0, 2)
        pts = [(x + 3, y0), (x + 1, 11), (x - 2.5, 19), (x - 4, 26 - t.alea.uniform(0, 3))]
        t.peint(t.chaine([(u + 1.3, v + .4) for u, v in pts], .45, .2), 'craie', -.5, True)
        t.peint(t.chaine(pts, .4, 1.1), 'noir', 0, True)
        t.peint(t.chaine(pts[1:3], .5), 'noir', -1.5, True)
    for _i in range(10):
        e = t.peint(t.rect(t.alea.uniform(2, 30), t.alea.uniform(23, 27), 1.6, 1), 'pin', t.alea.uniform(-1, 1), True)
    t.sang(8, 6, 2.2, 2.2, 3, 'seche')


@asset('footprints', 30, 64, None, 'Traces', 'pas nus, ensanglantés')
def _(t):
    t.ombre = False
    for i, y in enumerate((11, 24, 39, 54)):
        x, cote = (10, 1) if i % 2 else (20, -1)
        forme = (t.rond(x + cote * .2, y - 1.8, 3.2, 2.4) | t.rond(x - cote * .3, y + 4.5, 2.2, 2.6)
                 | t.membre(x + cote * 1.2, y - 1, x + cote * .4, y + 4, 1.1))
        for k, (u, v, r) in enumerate(((3, -6.5, 1.3), (.7, -7, .7), (-1.2, -6.4, .7), (-2.9, -5.2, .65))):
            forme |= t.rond(x + cote * u, y + v, r, r * 1.2)
        z = t.peint(forme, 'sang', 0, True)
        n = bruit(64, 30, t.alea, 2, 2)
        t.T[z] = (n * 1.1 - .3)[z]
        t.A[z] = (.55, .7, .85, 1)[i]
        t.A[z & (n < -.4)] *= .5


@asset('blood_pool', 56, 46, None, 'Traces', 'mare de sang')
def _(t):
    t.ombre = False
    m = t.sang(27, 23, 20, 15, 26)
    for x, y, rx, ry, d in ((31, 26, 12, 8, -.7), (33, 28, 7, 5, -.7), (20, 18, 6, 4, .7)):
        t.T[t.bas(t.rond(x, y, rx, ry)) & m] += d


def feuille(t, x, y, w, h, a, z):
    ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))

    def p(u, v):
        return x + u * ca - v * sa, y + u * sa + v * ca
    m = t.pose(t.poly(p(-w / 2, -h / 2), p(w / 2, -h / 2), p(w / 2, h / 2 - 3), p(w / 2 - 3, h / 2), p(-w / 2, h / 2)), 'papier', z, r=.8)
    t.pose(t.poly(p(w / 2, h / 2 - 3), p(w / 2 - 3, h / 2 - 3), p(w / 2 - 3, h / 2)), 'ecru', z + .6, 'plat')
    for v in np.arange(-h / 2 + 3, h / 2 - 3, 2.4):
        t.peint(t.membre(*p(-w / 2 + 2, v), *p(w / 2 - 2 - t.alea.uniform(0, 5), v), .45), 'gris')
    return m


@asset('papers', 56, 44, None, 'Traces', 'papiers éparpillés')
def _(t):
    for i, (x, y, w, h, a) in enumerate(((10, 14, 12, 16, -18), (25, 11, 16, 12, 8), (41, 17, 12, 15, 24),
                                         (19, 31, 15, 12, 30), (42, 33, 13, 14, -12), (29, 23, 12, 16, -4))):
        m = feuille(t, x, y, w, h, a, 1 + i * .5)
    t.crasse(force=.8)
    salit(t, t.M == NOMS.index('papier'), 40, 34, 5, 4, 'seche')
    t.sang(31, 33, 2.5, 2.5, 7)


@asset('glass', 48, 34, None, 'Traces', 'verre brisé (bruit sous les pas)')
def _(t):
    t.ombre = False
    for _i in range(46):
        x, y = min(max(t.alea.gauss(24, 10), 3), 42), min(max(t.alea.gauss(17, 6), 3), 29)
        a, l = t.alea.uniform(0, 6.3), t.alea.uniform(1.5, 5) * (1.3 if _i < 8 else .8)
        pts = ((x, y), (x + math.cos(a) * l, y + math.sin(a) * l), (x + math.cos(a + 2) * l * .6, y + math.sin(a + 2) * l * .6))
        g = t.peint(t.poly(*[(u + 1, v + 1) for u, v in pts]), 'noir', 0, True)
        t.A[g] = .35
        eclat(t, pts, 0)
    for x, y in ((19, 15), (29, 20), (25, 11)):
        t.peint(t.rect(x, y, 1, 1) | t.rect(x + 1, y - 1, 1, 1), 'blanc', 2.4, True)


@asset('drawing', 32, 26, None, 'Traces', 'dessin d’enfant')
def _(t):
    feuille_ = t.pose(t.poly((2, 4), (29, 2), (30, 23), (4, 24)), 'blanc', 1.5, r=.8)
    t.T[t.bas(feuille_)] += (bruit(26, 32, t.alea, 7) * .5)[t.bas(feuille_)]
    for x, h, c in ((9, 8, 'bleu'), (16, 5.5, 'rouge'), (24, 9.5, 'noir')):
        y = 19 - h
        t.peint(t.rond(x, y, 2.3) & ~t.rond(x, y, 1.1), c)
        for trait in ([(x, y + 2), (x, 17)], [(x - 3, y + 6), (x, y + 3.5), (x + 3, y + 5)], [(x - 2.5, 21.5), (x, 17), (x + 2.5, 21)]):
            t.peint(t.chaine(trait, .55), c)
    t.peint(t.rect(22.5, 9, 1.2, 1) | t.rect(24.8, 9, 1.2, 1), 'rouge', 1)
    for u in range(5, 28, 3):
        t.peint(t.membre(u, 22, u + 1.5, 21, .45), 'vert')
    t.pose(t.rect(13, 1, 7, 4), 'kraft', 4, 'plat', cerne=False, alpha=.85)
    salit(t, feuille_, 27, 20, 3, 3, 'seche')


# ================================================================ planche et fichiers
TAILLES = {nom: c[:2] for nom, c in CATALOGUE.items()}
BOITES = {nom: c[2] for nom, c in CATALOGUE.items() if c[2]}


def images():
    """{nom: image}, dans l'ordre du catalogue."""
    faites = {}
    for nom, dessine in DESSINS.items():
        t = Toile(nom)
        dessine(t)
        faites[nom] = Image.fromarray(t.rendu(), 'RGBA')
    return faites


def dessus_images():
    """{nom: image} de ce qui recouvre les corps."""
    faites = {}
    for nom, dessine in DESSUS.items():
        t = Toile(nom)
        t.alea = random.Random(nom + ' dessus')
        dessine(t)
        faites[nom] = Image.fromarray(t.rendu(), 'RGBA')
    return faites


def planche(faites=None):
    """(image, texte) : rangement par étagères, 1 px d'écart."""
    faites = faites or images()
    places, x, y, haut = {}, 1, 1, 0
    for nom in sorted(faites, key=lambda n: (-TAILLES[n][1], n)):
        w, h = TAILLES[nom]
        if x + w + 1 > LARGEUR:
            x, y, haut = 1, y + haut + 1, 0
        places[nom] = (x, y, w, h)
        x, haut = x + w + 1, max(haut, h)
    feuille_ = Image.new('RGBA', (LARGEUR, y + haut + 1), (0, 0, 0, 0))
    for nom, (x, y, w, h) in places.items():
        feuille_.paste(faites[nom], (x, y))
    return feuille_, ''.join('%s = %d %d %d %d\n' % (nom, *places[nom]) for nom in TAILLES)


def planche_dessus():
    """La seconde planche, aux places de la première : tout vide sauf les recouvrements."""
    feuille_, texte = planche()
    haut = Image.new('RGBA', feuille_.size, (0, 0, 0, 0))
    faites = dessus_images()
    for ligne in texte.splitlines():
        nom, rect = ligne.split(' = ')
        if nom in faites:
            haut.paste(faites[nom], tuple(map(int, rect.split()[:2])))
    return haut


_COMPOSER = r'''
local painter, bodies = require('scripts/zombie_painter'), require('scripts/horror_bodies')
local pixels = require('scripts/pixels')
local q, sheet = cadres('bs_actor_animations'), api.image.newImageData('x/bs_actor_animations.png')
sheet = { data = sheet, buffers = {} }
local sources = painter.prepare(function(f) local c = q[f.source] return pixels.crop(api, sheet, c.x, c.y, f.w, f.h) end)
local painted, frames = painter.paint(sources, bodies.CLASS), painter.frames()
local places = {}
for l in io.lines('%(txt)s') do
	local n, x, y, w, h = l:match('^(.-) = (%%d+) (%%d+) (%%d+) (%%d+)')
	places[n] = { x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) }
end
rendre('atlas', %(w)d, %(h)d, bodies.compose(painted, frames, places, lire('%(under)s'), lire('%(over)s'), %(w)d, %(h)d))
rendre('zombies', frames.w, frames.h, painted)
for _, f in ipairs(frames) do print(f.name, f.x, f.y, f.w, f.h) end
'''


def composees():
    """({nom: image avec ses corps}, planche des zombies peints, {image: cadre}) par le Lua du mod,
    sur les images du jeu extraites localement : pour les planches de présentation, jamais livré."""
    import tempfile
    import atelier
    feuille_, texte = planche()
    with tempfile.TemporaryDirectory() as tmp:
        chemins = {c: os.path.join(tmp, c) for c in ('under', 'over', 'txt')}
        for cle, octets in (('under', feuille_.tobytes()), ('over', planche_dessus().tobytes()), ('txt', texte.encode('utf-8'))):
            with open(chemins[cle], 'wb') as f:
                f.write(octets)
        ims, sortie = atelier.peindre(['bs_actor_animations'],
                                      _COMPOSER % dict(chemins, w=feuille_.width, h=feuille_.height))
    faites = {}
    for ligne in texte.splitlines():
        nom, rect = ligne.split(' = ')
        x, y, w, h = map(int, rect.split())
        faites[nom] = ims['atlas'].crop((x, y, x + w, y + h))
    cadres = {l.split()[0]: tuple(map(int, l.split()[1:])) for l in sortie.splitlines()}
    return faites, ims['zombies'], cadres


def comparaison(faites, zombies, cadres, ech=4):
    """En-tête : les corps des objets à côté des zombies du mod, au même agrandissement."""
    from PIL import ImageFont
    police = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', 17)
    rangs = (('ZOMBIES DU MOD', [(n, zombies.crop((x, y, x + w, y + h))) for n in
                                 ('death_1_15', 'death_3_8', 'death_2_13', 'death_4_16', 'idle_sit_breathe_1', 'unarmed_idle_1')
                                 for x, y, w, h in [cadres[n]]]),
             ('OBJETS DU DÉCOR', [(n, faites['ds_h_' + n]) for n in
                                  ('corpse', 'corpse_sitting', 'body_pile_1', 'body_pile_2', 'sheeted_bed', 'morgue')]),
             ('', [(n, faites['ds_h_' + n]) for n in
                   ('bodybags', 'tarp_body', 'screen', 'wardrobe_ajar', 'bathtub_curtain')]),
             ('', [(n, faites['ds_h_' + n]) for n in
                   ('plastic_curtain', 'dumpster', 'tarp_stack')]))
    hauteurs = [max(im.height for _, im in r) * ech + 40 for _, r in rangs]
    large = 2400
    fond = Image.new('RGBA', (large, sum(hauteurs) + 10), (105, 100, 90, 255))
    d = ImageDraw.Draw(fond)
    y = 8
    for (titre, rang), haut in zip(rangs, hauteurs):
        d.text((16, y), titre, font=police, fill=(255, 236, 190))
        x = 200
        for nom, im in rang:
            if x + im.width * ech > large:
                raise ValueError('rang de comparaison trop large')
            fond.alpha_composite(im.resize((im.width * ech, im.height * ech), Image.NEAREST), (x, y))
            d.text((x, y + im.height * ech + 6), nom, font=police, fill=(245, 240, 225))
            x += max(im.width * ech, int(d.textlength(nom, font=police))) + 36
        y += haut
    return fond


def lisible(chemin, entete=None, faites=None):
    """Planche de présentation : par thème, agrandie 3 fois, légendée, avec la boîte de collision.
    `entete` : image de comparaison collée en haut."""
    from PIL import ImageFont
    ech, large = 3, 2400
    police = os.path.join('/usr/share/fonts/truetype/dejavu', 'DejaVuSans%s.ttf')

    def fonte(taille, gras=''):
        try:
            return ImageFont.truetype(police % gras, taille)
        except OSError:
            return ImageFont.load_default()

    titre, sous, texte, petit = fonte(40, '-Bold'), fonte(28, '-Bold'), fonte(17), fonte(14)
    faites = faites or images()
    themes = ('Façades', 'Boutique', 'Appartement', 'École et église', 'Hôpital', 'Base militaire', 'Cachettes', 'Traces')
    fond = Image.new('RGBA', (large, 9000), (34, 33, 31, 255))
    d = ImageDraw.Draw(fond)
    d.text((24, 18), 'DEAD SIGNAL : assets d’horreur (ds_horror), version 3, agrandis 3 fois', font=titre, fill=(236, 230, 210))
    d.text((24, 70), 'Cadre rouge : collision. Sans cadre : à plat, on marche dessus. Le joueur mesure 32 px (96 px ici).',
           font=texte, fill=(170, 165, 150))
    y = 110
    if entete is not None:
        fond.alpha_composite(entete, (0, y))
        y += entete.height + 20
    for theme in themes:
        d.text((24, y), theme.upper(), font=sous, fill=(214, 96, 74))
        y += 42
        x, haut = 24, 0
        for nom, (w, h, boite_, th, legende) in CATALOGUE.items():
            if th != theme:
                continue
            case = max(w * ech + 24, int(d.textlength(legende, font=texte)) + 24, int(d.textlength(nom, font=petit)) + 24)
            if x + case > large - 16:
                x, y, haut = 24, y + haut + 12, 0
            d.rectangle((x, y, x + case - 8, y + h * ech + 20), fill=(105, 100, 90))
            gros = faites[nom].resize((w * ech, h * ech), Image.NEAREST)
            gx, gy = x + (case - 8 - w * ech) // 2, y + 10
            fond.alpha_composite(gros, (gx, gy))
            if boite_:
                cx, cy, bw, bh = gx + w * ech // 2, gy + h * ech // 2, boite_[0] * ech // 2, boite_[1] * ech // 2
                for u, v in ((cx - bw, cy - bh), (cx + bw, cy - bh), (cx - bw, cy + bh), (cx + bw, cy + bh)):
                    su, sv = 1 if u < cx else -1, 1 if v < cy else -1
                    d.line((u, v, u + su * 12, v), fill=(230, 70, 60))
                    d.line((u, v, u, v + sv * 12), fill=(230, 70, 60))
            d.text((x + 4, y + h * ech + 24), legende, font=texte, fill=(230, 225, 208))
            d.text((x + 4, y + h * ech + 46), nom, font=petit, fill=(140, 136, 124))
            x, haut = x + case, max(haut, h * ech + 68)
        y += haut + 20
    os.makedirs(os.path.dirname(chemin), exist_ok=True)
    fond.crop((0, 0, large, y + 8)).convert('RGB').save(chemin, optimize=True)


def main():
    args = [a for a in sys.argv[1:] if a != '--planche']
    dossier = args[0] if args else art.SORTIE
    os.makedirs(dossier, exist_ok=True)
    feuille_, texte = planche()
    feuille_.save(os.path.join(dossier, 'ds_horror.png'), optimize=True)
    with open(os.path.join(dossier, 'ds_horror.txt'), 'w', encoding='utf-8', newline='\n') as f:
        f.write(texte)
    planche_dessus().save(os.path.join(dossier, 'ds_horror_over.png'), optimize=True)
    print('ds_horror : %d images, %dx%d' % (len(TAILLES), *feuille_.size))
    if '--planche' in sys.argv:
        faites, zombies, cadres = composees()           # demande les images du jeu dans _reference
        lisible(os.path.join(art.MOD, 'campagne', 'maquettes', 'v6', 'assets_v3.png'),
                comparaison(faites, zombies, cadres), faites)


if __name__ == '__main__':
    main()
