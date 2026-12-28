#!/usr/bin/env python3
"""DEAD SIGNAL : décor militaire de la carte ANTIDOTE, vu de dessus.

Produit files/textures/world/ds_world.png et .txt. Dessin original, entièrement calculé ici :
aucun pixel du jeu n'est lu ni copié. Pour se fondre dans ses objets, il en suit les règles :
aplats de 3 à 6 tons, contour sombre d'un pixel, avant des véhicules vers le bas, lumière venant
du dessus (le toit est le plus clair), aucun dégradé, aucune transparence partielle.

Les tailles sont un contrat avec map_antidote/militaire.py et files/scripts/world_art.lua
(tests/ds_test_world_art.py) : les changer déplace les collisions de la carte.

Usage : generate_world_art.py [dossier de sortie]
"""
import os
import random
import sys

import numpy as np
from PIL import Image

MOD = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
SORTIE = os.path.join(MOD, 'files', 'textures', 'world')
LARGEUR = 512

# Tailles des images. Un module raccordable de 48 px a 1 px vide de chaque côté.
TAILLES = {
    'ds_tank': (96, 250), 'ds_tank_wreck': (96, 250), 'ds_apc': (74, 164), 'ds_apc_wreck': (74, 164),
    'ds_truck': (70, 186), 'ds_car_burnt_1': (56, 112), 'ds_car_burnt_2': (56, 112),
    'ds_car_burnt_3': (56, 112), 'ds_wire_1': (50, 28), 'ds_wire_2': (50, 28), 'ds_wire_3': (50, 28),
    'ds_wire_down_1': (50, 36), 'ds_wire_down_2': (50, 36), 'ds_hedgehog': (46, 46),
    'ds_sandbags_1': (50, 36), 'ds_sandbags_2': (50, 36), 'ds_crate_army_1': (52, 36),
    'ds_crate_army_2': (52, 36), 'ds_mg_nest': (34, 58),
}

NOIR, TRAIT = '121314', '222222'
# Du plus sombre au plus clair.
OLIVE = ('363628', '5e6348', '6d754f', '83895f', '99a97c')
BRULE = ('1b1614', '39322c', '4a413b', '665951', '877d74')
BACHE = ('554f41', '7b7366', '96937f', 'a6a090', 'c3bda6')
ACIER = ('323638', '4c4d4e', '65656f', '85888d', 'b8c8c6')
SABLE = ('483d27', '7b664b', 'a78666', 'b49272', 'd0c1ad')
ROUILLE = ('432b23', '723523', '99622c')
VITRE = ('183f45', '285d5f', '49898d')


def rvb(code):
    return tuple(int(code[i:i + 2], 16) for i in (0, 2, 4)) + (255,)


class Toile:
    """Image dont le repère est au centre. Une forme est un masque de pixels ; avec `sym`, chaque
    forme est doublée par son reflet ; `repere` tourne tout ce qui est dessiné ensuite."""

    def __init__(s, nom):
        s.w, s.h = TAILLES[nom]
        s.px = np.zeros((s.h, s.w, 4), np.uint8)
        s.alea = random.Random(nom)
        s.sym = False
        s.repere()

    def repere(s, cx=0, cy=0, degres=0):
        x, y = np.meshgrid(np.arange(s.w) + .5 - s.w / 2 - cx, np.arange(s.h) + .5 - s.h / 2 - cy)
        a = np.deg2rad(degres)
        s.x, s.y = x * np.cos(a) + y * np.sin(a), y * np.cos(a) - x * np.sin(a)

    def _forme(s, f):
        return f(s.x, s.y) | f(-s.x, s.y) if s.sym else f(s.x, s.y)

    def rect(s, x0, y0, x1, y1):
        return s._forme(lambda x, y: (x >= x0) & (x < x1) & (y >= y0) & (y < y1))

    def rond(s, cx, cy, rx, ry=None):
        return s._forme(lambda x, y: ((x - cx) / rx) ** 2 + ((y - cy) / (ry or rx)) ** 2 <= 1)

    def poly(s, *pts):
        """Polygone convexe."""
        def f(x, y):
            d = [(bx - ax) * (y - ay) - (by - ay) * (x - ax)
                 for (ax, ay), (bx, by) in zip(pts, pts[1:] + pts[:1])]
            return np.all([v >= 0 for v in d], axis=0) | np.all([v <= 0 for v in d], axis=0)
        return s._forme(f)

    def ligne(s, x0, y0, x1, y1, ep=1):
        def f(x, y):
            dx, dy = x1 - x0, y1 - y0
            t = np.clip(((x - x0) * dx + (y - y0) * dy) / (dx * dx + dy * dy), 0, 1)
            return np.maximum(abs(x - x0 - t * dx), abs(y - y0 - t * dy)) <= ep / 2
        return s._forme(f)

    def peint(s, m, couleur):
        s.px[m] = rvb(couleur)

    def plaque(s, m, fond, bord=TRAIT, clair=None):
        """Pièce de tôle : contour, filet clair à l'intérieur, aplat."""
        dedans = creuse(m)
        s.peint(m, bord)
        s.peint(dedans, clair or fond)
        s.peint(creuse(dedans) if clair else dedans, fond)

    def opaque(s):
        return s.px[..., 3] > 0

    def taches(s, m, couleur, n, aire, coeur=None):
        """n plaques irrégulières d'environ `aire` pixels, dans le masque m, surtout le long des bords de
        tôle. Chacune pousse au hasard depuis un point ; `coeur` peint l'intérieur d'un autre ton."""
        bords = np.argwhere(m & ~creuse(m))
        tout = np.argwhere(m)
        for _ in range(n if len(tout) else 0):
            source = bords if s.alea.random() < .65 else tout
            front, pris = [tuple(source[s.alea.randrange(len(source))])], np.zeros_like(m)
            reste = max(9, int(aire * s.alea.choice((.15, .3, .5, 1, 1.8))))
            while front and reste > 0:
                y, x = front.pop(s.alea.randrange(len(front)))
                if pris[y, x]:
                    continue
                pris[y, x] = True
                reste -= 1
                front += [(v, u) for v, u in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1))
                          if 0 <= v < s.h and 0 <= u < s.w and m[v, u] and not pris[v, u]]
            v = voisins(pris)  # ni trou ni pixel isolé : des aplats francs
            pris = (pris & (v >= 2)) | (m & (v >= 3))
            s.peint(pris, couleur)
            if coeur:
                s.peint(creuse(pris), coeur)

    def contour(s, couleur=TRAIT):
        s.peint(s.opaque() & ~creuse(s.opaque()), couleur)


def creuse(m):
    """Le masque sans son bord d'un pixel."""
    p = np.pad(m, 1)
    return m & p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]


def voisins(m):
    """Nombre de voisins directs dans le masque."""
    p = np.pad(m, 1).astype(int)
    return p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]


def tole(t):
    """Tout ce qui est peint, sauf les creux noirs et les traits."""
    return t.opaque() & (t.px[..., :3].sum(-1) > 110)


def rouille(t, m, n):
    """Tôle brûlée : suie, plaques de rouille cernées de sombre, cendre claire."""
    t.taches(m, BRULE[1], n, 60)
    t.taches(m, BRULE[0], n // 2, 70, NOIR)
    t.taches(m, ROUILLE[0], n, 60, ROUILLE[1])
    t.taches(m, ROUILLE[1], n // 2, 14, ROUILLE[2])
    t.taches(m, BRULE[4], n // 3, 14)


def grille(t, x0, y0, x1, y1, tons, pas=3):
    t.plaque(t.rect(x0, y0, x1, y1), tons[0])
    for y in range(y0 + 2, y1 - 1, pas):
        t.peint(t.rect(x0 + 1, y, x1 - 1, y + 1), tons[2])


def trappe(t, x, y, r, tons):
    t.peint(t.rond(x, y, r + 1), tons[0])
    t.plaque(t.rond(x, y, r), tons[2], tons[0], tons[4])
    t.peint(t.rect(x - r + 2, y - .5, x + r - 2, y + .5), tons[1])


def char(epave):
    t = Toile('ds_tank_wreck' if epave else 'ds_tank')
    c = BRULE if epave else OLIVE
    t.sym = True
    # Chenilles : patins visibles sur tout le côté.
    t.peint(t.rect(-45, -86, -27, 86), NOIR)
    for y in range(-85, 85, 4):
        t.peint(t.rect(-44, y, -28, y + 3), ACIER[0] if not epave else BRULE[0])
        t.peint(t.rect(-44, y, -41, y + 2), ACIER[2] if not epave else ROUILLE[0])
    # Garde-boue et jupes.
    t.plaque(t.rect(-39, -74, -25, 76), c[1], TRAIT, c[2])
    for y in (-50, -24, 2, 28, 54):
        t.peint(t.rect(-38, y, -26, y + 1), c[0])
    # Caisse, plage arrière, glacis.
    t.plaque(t.rect(-27, -85, 27, 84), c[2], TRAIT, c[3])
    t.peint(t.rect(-26, 52, 26, 53), c[0])
    t.peint(t.rect(-26, 53, 26, 70), c[2])
    t.peint(t.rect(-26, 70, 26, 71), c[0])
    t.peint(t.rect(-26, 71, 26, 83), c[1])
    t.peint(t.rect(-26, 53, 26, 54), c[4])
    grille(t, -23, -80, -3, -62, c)
    grille(t, -23, -59, -3, -46, c)
    t.peint(t.rect(-22, -86, -10, -83), NOIR)
    # Pilote, phares, crochets.
    trappe(t, 0, 62, 6, c)
    t.peint(t.rect(-5, 71, -2, 73), VITRE[1] if not epave else NOIR)
    t.plaque(t.rect(-24, 73, -16, 81), c[0])
    t.peint(t.rect(-22, 75, -18, 79), 'c5aa6b' if not epave else NOIR)
    t.peint(t.rect(-12, 80, -8, 85), c[0])
    # Coffres sur les garde-boue.
    t.plaque(t.rect(-38, -46, -28, -26), c[2], c[0], c[3])
    t.plaque(t.rect(-38, 6, -28, 24), c[2], c[0], c[3])
    if epave:
        t.sym = False
        rouille(t, tole(t), 24)
        # Chenille gauche cassée, ses patins traînent devant.
        t.px[t.rect(-46, 56, -40, 90)] = 0
        for i, (x, y) in enumerate(((-42, 58), (-40, 64), (-43, 70), (-38, 77))):
            t.peint(t.rect(x, y, x + 9, y + 3), BRULE[1 + i % 2])
        t.peint(t.rond(-33, 70, 5), NOIR)
        t.peint(t.rond(-33, 70, 3), ACIER[1])
        t.sym = True
    # Tourelle : tournée et soulevée par l'explosion sur l'épave.
    t.repere(*((3, -4, -17) if epave else (0, -6, 0)))
    tourelle = ((-20, -40), (20, -40), (30, -28), (32, 8), (21, 34), (9, 40),
                (-9, 40), (-21, 34), (-32, 8), (-30, -28))
    ombre = tuple((x * 1.07, y * 1.05) for x, y in tourelle)
    t.peint(t.poly(*ombre), c[0])
    # Panier arrière chargé.
    t.plaque(t.rect(-23, -55, 23, -38), c[0])
    for x, l, ton in ((-20, 9, BACHE[1]), (-10, 7, c[2])):
        t.plaque(t.rect(x, -52, x + l, -42), ton if not epave else BRULE[1], NOIR)
    t.peint(t.rect(-22, -47, 22, -46), c[3])
    t.peint(t.rect(-1, -54, 1, -38), c[3])
    # Canon.
    t.plaque(t.rect(-10, 38, 10, 47), c[1], TRAIT, c[2])
    t.peint(t.rect(-4, 46, 4, 118), TRAIT)
    t.peint(t.rect(-3, 46, 3, 118), c[1])
    t.peint(t.rect(-1, 46, 1, 118), c[4])
    t.plaque(t.rect(-5, 74, 5, 90), c[2])
    t.peint(t.rect(-1, 75, 1, 89), c[4])
    t.plaque(t.rect(-5, 110, 5, 123), c[1])
    t.peint(t.rect(-1, 111, 1, 120), c[3])
    t.peint(t.rect(-5, 114, 5, 115), TRAIT)
    # Blindage : flancs sombres, toit clair.
    t.plaque(t.poly(*tourelle), c[1], TRAIT, c[2])
    toit = t.poly((-17, -35), (17, -35), (23, -24), (24, 4), (11, 26), (-11, 26), (-24, 4), (-23, -24))
    t.plaque(toit, c[3], c[0], c[4])
    t.peint(t.ligne(-31, 8, -24, 4), c[0])
    t.peint(t.ligne(-10, 39, -11, 26), c[0])
    for y in (12, 17, 22):  # lance-pots fumigènes
        t.peint(t.rect(-29 + (y - 12) * .5, y, -24 + (y - 12) * .5, y + 3), c[0])
    t.sym = False
    trappe(t, -10, -9, 7, c)
    t.peint(t.rond(10, -10, 11), c[0])
    t.plaque(t.rond(10, -10, 10), c[1], TRAIT, c[2])
    trappe(t, 10, -10, 6, c)
    for x, y in ((3, -4), (17, -4), (3, -17), (17, -17)):
        t.peint(t.rect(x - 1, y - 1, x + 1, y + 1), VITRE[1] if not epave else NOIR)
    t.plaque(t.rect(7, 0, 13, 9), ACIER[1], NOIR)  # mitrailleuse du chef
    t.peint(t.rect(9, 9, 11, 25), NOIR)
    t.plaque(t.rect(-18, 8, -9, 17), c[1], c[0])
    t.peint(t.rect(-16, 12, -11, 15), VITRE[1] if not epave else NOIR)
    t.peint(t.rect(-8, -31, 9, -30), c[1])
    t.peint(t.rect(-20, -29, -18, -27), NOIR)
    if epave:
        rouille(t, creuse(t.poly(*tourelle)) & tole(t), 9)
        t.peint(t.rond(-10, -9, 6), NOIR)       # trappe arrachée
        t.plaque(t.rond(13, 14, 5, 4), NOIR, ROUILLE[1])  # impact
    t.contour()
    return t


def blinde(epave):
    t = Toile('ds_apc_wreck' if epave else 'ds_apc')
    c = BRULE if epave else OLIVE
    t.sym = True
    for y in (-66, -38, 6, 34):  # quatre roues par côté
        t.plaque(t.rect(-35, y, -23, y + 24), ACIER[0] if not epave else BRULE[0], NOIR)
        for k in range(3, 22, 4):
            t.peint(t.rect(-34, y + k, -29, y + k + 1), ACIER[2] if not epave else ROUILLE[0])
    caisse = ((-25, -79), (25, -79), (31, -70), (31, 44), (22, 70), (14, 79),
              (-14, 79), (-22, 70), (-31, 44), (-31, -70))
    t.plaque(t.poly(*caisse), c[1], TRAIT, c[2])
    haut = t.poly((-20, -72), (20, -72), (24, -64), (24, 36), (17, 50), (-17, 50), (-24, 36), (-24, -64))
    t.plaque(haut, c[3], c[0], c[4])
    if not epave:  # camouflage : grands aplats
        t.sym = False
        dedans = creuse(creuse(haut))
        for ton in ('52501f', c[1], '52501f', c[1]):
            t.taches(dedans, ton, 4, 300)
        t.sym = True
    # Avant : plan incliné, volet de pare-brise, phares.
    t.peint(t.ligne(-21, 70, -17, 50), c[0])
    t.peint(t.rect(-14, 66, 14, 67), c[0])
    t.plaque(t.rect(-15, 53, -3, 62), c[2], c[0], c[3])
    t.peint(t.rect(-13, 58, -5, 60), VITRE[0] if not epave else NOIR)
    t.peint(t.rect(-13, 58, -10, 59), VITRE[2] if not epave else NOIR)
    t.plaque(t.rect(-20, 68, -13, 75), c[0])
    t.peint(t.rect(-18, 70, -15, 73), 'c5aa6b' if not epave else NOIR)
    t.peint(t.rect(-6, 74, 6, 76), ACIER[1])
    # Trappes de la troupe, aérations, coffres latéraux.
    t.plaque(t.rect(-17, -66, -2, -42), c[2], c[0], c[4])
    t.peint(t.rect(-14, -55, -5, -53), c[0])
    grille(t, -20, 24, -8, 34, c)
    t.plaque(t.rect(-30, -34, -25, -14), c[2], c[0])
    t.plaque(t.rect(-30, 14, -25, 32), c[2], c[0])
    t.sym = False
    trappe(t, 13, 42, 5, c)
    trappe(t, -13, 42, 5, c)
    if epave:
        rouille(t, tole(t), 18)
        t.peint(t.rect(-16, -65, -3, -43), NOIR)  # trappe ouverte, intérieur brûlé
        t.plaque(t.rect(-32, -64, -18, -43), BRULE[2], TRAIT, BRULE[3])
        t.px[t.rect(24, 34, 37, 60) & ~t.poly(*caisse)] = 0  # roue avant arrachée
        t.repere(0, -8, 38)
    else:
        t.peint(t.rect(27, -8, 29, 8), SABLE[1])  # pelle sanglée
        t.peint(t.rect(26, 8, 30, 13), ACIER[2])
        t.repere(0, -8)
    # Tourelleau et canon court.
    t.sym = True
    t.peint(t.rond(0, 0, 16), c[0])
    t.peint(t.rect(-3, 10, 3, 52), TRAIT)
    t.peint(t.rect(-2, 10, 2, 52), c[1])
    t.peint(t.rect(-1, 10, 1, 52), c[4])
    t.plaque(t.rect(-4, 45, 4, 53), c[1])
    t.plaque(t.poly((-12, -11), (-8, -14), (8, -14), (12, -11), (13, 6), (7, 15), (-7, 15), (-13, 6)),
             c[2], TRAIT, c[4])
    t.sym = False
    trappe(t, 3, -4, 5, c)
    t.plaque(t.rect(-10, 1, -4, 8), c[1], c[0])
    t.peint(t.rect(-9, 5, -5, 7), VITRE[1] if not epave else NOIR)
    if epave:
        t.plaque(t.rond(-2, 4, 5, 4), NOIR, ROUILLE[2])
    t.contour()
    return t


def camion():
    t = Toile('ds_truck')
    c, b = OLIVE, BACHE
    t.sym = True
    for y in (-76, -52, 52):  # deux essieux arrière jumelés, un essieu avant
        t.plaque(t.rect(-33, y, -22, y + 21), ACIER[0], NOIR)
        for k in range(3, 19, 4):
            t.peint(t.rect(-32, y + k, -29, y + k + 1), ACIER[2])
    # Capot, ailes, calandre.
    t.plaque(t.poly((-30, 56), (-26, 50), (26, 50), (30, 56), (30, 76), (25, 88), (-25, 88), (-30, 76)),
             c[1], TRAIT, c[2])
    t.plaque(t.rect(-17, 60, 17, 88), c[2], c[0], c[3])
    t.peint(t.rect(-1, 62, 1, 86), c[4])
    for y in (66, 70, 74):
        t.peint(t.rect(-13, y, -5, y + 1), c[0])
    t.peint(t.rect(-26, 87, 26, 91), ACIER[1])
    t.peint(t.rect(-26, 87, 26, 88), ACIER[3])
    t.plaque(t.rect(-27, 79, -19, 87), c[0])
    t.peint(t.rect(-25, 81, -21, 85), 'c5aa6b')
    t.peint(t.rect(-24, 81, -22, 83), 'd0c1ad')
    # Cabine : pare-brise en deux parties, toit clair.
    t.plaque(t.rect(-27, 26, 27, 62), c[1], TRAIT, c[2])
    t.plaque(t.rect(-24, 51, 0, 60), VITRE[0], NOIR)
    t.peint(t.rect(-22, 52, -3, 54), VITRE[1])
    t.peint(t.rect(-22, 52, -18, 53), VITRE[2])
    t.peint(t.rect(-1, 51, 1, 60), c[2])
    t.plaque(t.rect(-24, 28, 24, 52), c[3], c[0], c[4])
    t.peint(t.rect(-27, 40, -25, 52), VITRE[0])
    t.peint(t.ligne(-31, 55, -28, 53, 2), NOIR)  # rétroviseurs
    t.sym = False
    trappe(t, 9, 38, 8, c)
    t.sym = True
    # Bâche tendue sur cinq arceaux : le dessus est clair, les pans tombent en sombre.
    t.plaque(t.rect(-31, -90, 31, 27), b[1], TRAIT, b[0])
    t.peint(t.rect(-24, -88, 24, 25), b[2])
    t.peint(t.rect(-15, -88, 15, 25), b[3])
    for y in range(-87, 27, 22):
        t.peint(t.rect(-30, y, 30, y + 3), b[1])
        t.peint(t.rect(-24, y, 24, y + 3), b[3])
        t.peint(t.rect(-15, y, 15, y + 2), b[4])
        t.peint(t.rect(-30, y + 3, 30, y + 4), b[0])
    for y in range(-76, 20, 22):  # sandows, plis entre les arceaux
        t.peint(t.rect(-31, y, -26, y + 2), NOIR)
        t.peint(t.ligne(-23, y - 3, -17, y + 3), b[1])
        t.peint(t.ligne(-12, y + 5, -6, y), b[2])
    t.sym = False
    t.plaque(t.poly((-6, -22), (7, -24), (9, -13), (-4, -11)), c[2], b[0])  # pièce recousue
    t.contour()
    return t


def voiture(n):
    """Trois carcasses brûlées : berline, break au capot enfoncé, camionnette."""
    t = Toile('ds_car_burnt_%d' % n)
    cendre, noir = ('665951', '877d74', '9b918a'), BRULE[0]
    haut, bas = {1: (-52, 53), 2: (-53, 46), 3: (-53, 53)}[n]
    t.sym = True
    for y in (haut + 14, bas - 30):  # jantes nues : les pneus ont fondu
        t.peint(t.rect(-25, y, -19, y + 17), NOIR)
        t.peint(t.rect(-25, y + 4, -22, y + 13), ACIER[1])
    corps = t.poly((-20, haut), (20, haut), (23, haut + 7), (24, 0), (23, bas - 10), (18, bas),
                   (-18, bas), (-23, bas - 10), (-24, 0), (-23, haut + 7))
    t.plaque(corps, cendre[0], TRAIT, BRULE[2])
    # Habitacle ouvert : vitres éclatées, on voit les armatures des sièges.
    toit = {1: (-16, 12), 2: (-36, 10), 3: (2, 18)}[n]
    a, b = toit[0] - 13, toit[1] + 14
    t.peint(t.poly((-18, a), (18, a), (21, toit[0]), (21, toit[1]), (18, b), (-18, b),
                   (-21, toit[1]), (-21, toit[0])), NOIR)
    for y in (a + 4, b - 8):
        t.peint(t.rect(-13, y, -4, y + 1), ACIER[1])
        t.peint(t.rect(-13, y + 3, -4, y + 4), BRULE[1])
    t.plaque(t.rect(-17, toit[0], 17, toit[1]), cendre[1], TRAIT, cendre[2])
    t.peint(t.ligne(-20, a + 2, -17, toit[0], 2), cendre[0])
    t.peint(t.ligne(-20, b - 2, -17, toit[1], 2), cendre[0])
    t.peint(t.rect(-23, 2, -17, 4), cendre[0])
    # Capot et coffre.
    t.peint(t.rect(-13, b + 3, -12, bas - 3), BRULE[1])
    t.peint(t.rect(-18, bas - 5, -12, bas - 2), NOIR)
    if n == 3:  # benne vide
        t.plaque(t.rect(-19, haut + 5, 19, a - 3), noir, TRAIT, BRULE[1])
        for y in range(haut + 11, a - 5, 5):
            t.peint(t.rect(-16, y, 16, y + 1), BRULE[1])
    elif a - haut > 10:
        t.peint(t.rect(-18, a - 3, 18, a - 2), BRULE[1])
    t.sym = False
    rouille(t, creuse(t.opaque()) & tole(t), 13)
    if n == 1:  # portière arrachée, malle entrouverte
        t.px[t.rect(20, -14, 28, 2)] = 0
        t.peint(t.rect(19, -14, 20, 2), TRAIT)
        t.peint(t.rect(-15, haut + 4, 15, haut + 6), NOIR)
    if n == 2:  # avant plié contre un obstacle
        t.px[t.poly((4, bas + 1), (28, bas + 1), (28, bas - 14))] = 0
        for x0, y0, x1, y1 in ((-16, bas - 14, -4, bas - 7), (-4, bas - 7, 6, bas - 15), (6, bas - 15, 15, bas - 9)):
            t.peint(t.ligne(x0, y0, x1, y1), NOIR)
            t.peint(t.ligne(x0, y0 - 1, x1, y1 - 1), cendre[2])
        t.plaque(t.rect(-24, bas + 3, -2, bas + 7), BRULE[2], TRAIT)  # pare-chocs tombé
    if n == 3:
        t.plaque(t.rect(-14, haut + 12, -4, haut + 22), BRULE[1], ROUILLE[1])
        t.peint(t.rond(8, haut + 17, 6), NOIR)
        t.peint(t.rond(8, haut + 17, 3), ACIER[1])
    t.contour()
    return t


def barbeles(n):
    """Cheval de frise : une poutre, des pieux croisés, un ressort de fil barbelé tout autour.
    Tout se répète tous les 48 px : les modules se raccordent. Clair et cerné de noir, il barre."""
    t = Toile('ds_wire_%d' % n)
    module = t.rect(-24, -13, 24, 13)
    bois = ('483d27', '8c6743', 'a9906b', 'b8a07c')
    fil, eclat = (ACIER[3], ACIER[4]) if n != 2 else ('8f8685', 'c5aa6b')

    def trait(x0, y0, x1, y1, ep, couleur):
        for d in (-48, 0, 48):
            t.peint(t.ligne(x0 + d, y0, x1 + d, y1, ep) & module, couleur)

    for x in range(-24, 24, 12):  # brins du dessous
        trait(x + 6, 10, x + 12, -10, 3, NOIR)
        trait(x + 6, 10, x + 12, -10, 1, ACIER[2])
    for x in (-15, 9):  # pieux en croix, puis la poutre
        for x0, x1 in ((x - 5, x + 5), (x + 5, x - 5)):
            trait(x0, -12, x1, 11, 5, NOIR)
            trait(x0, -11, x1, 10, 3, bois[1])
            trait(x0 - .5, -11, x1 - .5, 10, 1, bois[3])
    t.peint(t.rect(-24, -3, 24, 3), NOIR)
    t.peint(t.rect(-24, -2, 24, 2), bois[1])
    t.peint(t.rect(-24, -2, 24, 0), bois[2])
    t.peint(t.rect(-1, -2, 0, 2) | t.rect(-13, 0, -7, 1) | t.rect(12, 0, 17, 1), bois[0])
    for i, x in enumerate(range(-24, 24, 12)):  # brins du dessus : larges, clairs, hérissés de pointes
        if n == 3 and i == 2:
            continue  # un brin a sauté
        trait(x, -10, x + 6, 10, 4, NOIR)
        trait(x, -10, x + 6, 10, 2, fil)
        for u, v in ((x - 1, -11), (x + 2, -4), (x + 4, 4), (x + 7, 11)):
            for d in (-48, 0, 48):
                t.peint((t.rect(u + d - 1, v, u + d + 2, v + 1) | t.rect(u + d, v - 1, u + d + 1, v + 2)) & module, eclat)
    if n == 2:  # lambeau de treillis accroché
        t.plaque(t.poly((-5, -9), (5, -7), (7, 4), (1, 1), (-3, 6)), OLIVE[1], TRAIT, OLIVE[3])
    if n == 3:  # tissu ensanglanté
        t.plaque(t.poly((-3, -8), (6, -6), (4, 5), (0, 2), (-4, 7)), '811311', TRAIT, 'ab3920')
    return t


def barbeles_tombes(n):
    """Module écrasé : fil terne, plaqué au sol, sans contour ni pointes ; pieux cassés. On passe."""
    t = Toile('ds_wire_down_%d' % n)
    fil, bois = (ACIER[2], ACIER[3]), ('5f331d', '734d28')
    for i in range(7):  # longues boucles aplaties, ouvertes au milieu
        x = -18 + i * 6 + t.alea.uniform(-2, 2)
        plein = t.rond(np.clip(x, -14, 14), t.alea.uniform(-4, 4), t.alea.uniform(7, 10), t.alea.uniform(10, 13))
        t.peint(plein & ~creuse(plein), fil[i % 2])
    casses = (((-22, 12, -11, 3), (-7, -13, 4, -9), (12, 13, 21, 4)) if n == 1 else ((-22, -12, -13, -3), (14, 1, 21, 13)))
    for x0, y0, x1, y1 in casses:
        t.peint(t.ligne(x0, y0, x1, y1, 3), bois[0])
        t.peint(t.ligne(x0, y0 - .5, x1, y1 - .5, 1.5), bois[1])
        t.peint(t.rect(x1 - 1, y1 - 1, x1 + 1, y1 + 1), 'a9906b')  # cassure fraîche
    if n == 2:  # planches jetées en travers pour passer
        for x, y in ((-10, 0), (-2, -1), (6, 1)):
            t.plaque(t.rect(x, y - 15, x + 7, y + 15), '8c6743', '5f331d', 'a9906b')
            t.peint(t.rect(x + 3, y - 12, x + 4, y + 9), '734d28')
            for v in (-13, 11):
                t.peint(t.rect(x + 3, y + v, x + 4, y + v + 1), NOIR)
    return t


def herisson():
    """Croix antichar : trois profilés d'acier soudés au centre."""
    t = Toile('ds_hedgehog')
    for angle, l in ((90, 15), (-38, 21), (38, 21)):
        t.repere(0, 0, angle)
        t.plaque(t.rect(-l, -4, l, 4), ACIER[1])
        t.peint(t.rect(-l + 1, -3, l - 1, -1), ACIER[3])
        t.peint(t.rect(-l + 1, 2, l - 1, 3), ACIER[2])
        for x in (-l, l - 3):
            t.plaque(t.rect(x, -4, x + 3, 4), ACIER[4] if angle == 38 else ACIER[2])
        t.taches(creuse(t.rect(-l, -4, l, 4)), ROUILLE[1], 3, 2.5)
    t.repere()
    t.plaque(t.rond(0, 0, 6), ACIER[2], NOIR, ACIER[3])
    t.peint(t.rect(-1, -1, 1, 1), NOIR)
    t.contour()
    return t


def sacs(n):
    """Mur de sacs de sable : deux rangs au sol, un rang posé dessus à cheval sur les joints."""
    t = Toile('ds_sandbags_%d' % n)

    def sac(cx, cy, lx, ly, pose, cadre=None):
        """Coussin de toile : coins ronds et pincés, dessus bombé plus clair, couture au bout."""
        def coussin(rx, ry, dx=0, dy=0):
            m = np.zeros_like(cadre)
            for d in (-48, 0, 48) if n == 1 else (0,):
                m |= t._forme(lambda x, y: (abs(x - cx - dx - d) / rx) ** 3 + (abs(y - cy - dy) / ry) ** 3 <= 1)
            return m & cadre
        fond, dessus, reflet = (SABLE[2], SABLE[3], SABLE[4]) if pose else (SABLE[1], '96805c', SABLE[2])
        t.peint(coussin(lx, ly), SABLE[0])
        t.peint(coussin(lx - 1, ly - 1), fond)
        t.peint(coussin(lx - 2.5, ly - 2.2), dessus)
        t.peint(coussin((lx - 3) * .55, (ly - 3) * .5, -.5, -.8), reflet)
        for d in (-48, 0, 48) if n == 1 else (0,):  # couture
            if lx > ly:
                t.peint(t.rect(cx + d + lx - 4, cy - ly / 2, cx + d + lx - 3, cy + ly / 2) & cadre, SABLE[0])
            else:
                t.peint(t.rect(cx - lx / 2, cy + ly - 4, cx + lx / 2, cy + ly - 3) & cadre, SABLE[0])

    if n == 1:
        cadre = t.rect(-24, -10, 24, 10)
        for x in (-16, 0, 16):
            sac(x, -5, 8.4, 5.2, False, cadre)
            sac(x, 5, 8.4, 5.2, False, cadre)
        for x in (-24, -8, 8):
            sac(x, 0, 8.4, 5.6, True, cadre)
        return t
    # Angle : ses deux branches partent vers la droite et vers le bas, même épaisseur.
    cadre = t.rect(-17, -17, 17, 17)
    t.peint(t.rect(-16, -16, 2, 16) | t.rect(-16, -16, 16, 2), SABLE[0])
    for x, y, lx, ly in ((8.5, -12, 8.4, 5.2), (8.5, -2.5, 8.4, 5.2), (-12, 8.5, 5.2, 8.4), (-2.5, 8.5, 5.2, 8.4), (-8.5, -12, 8.4, 5.2)):
        sac(x, y, lx, ly, False, cadre)
    for x, y, lx, ly in ((9, -7.5, 8, 5.6), (-7.5, 9, 5.6, 8), (-7, -7, 7.6, 7.2)):
        sac(x, y, lx, ly, True, cadre)
    return t


def caisse(n):
    t = Toile('ds_crate_army_%d' % n)
    c = OLIVE
    if n == 1:  # longue caisse d'armes fermée : planches, ferrures, marquage au pochoir
        t.plaque(t.rect(-25, -14, 25, 14), c[2], TRAIT, c[3])
        for y in (-5, 4):
            t.peint(t.rect(-24, y, 24, y + 1), c[0])
            t.peint(t.rect(-24, y + 1, 24, y + 2), c[3])
        for x in (-19, 14):
            t.plaque(t.rect(x, -14, x + 5, 14), c[1], c[0], c[2])
            for y in (-11, 9):
                t.peint(t.rect(x + 2, y, x + 3, y + 2), ACIER[4])
        for x, l in ((-10, 5), (-3, 3), (2, 7)):
            t.peint(t.rect(x, -2, x + l, 2), 'c3bda6')
        t.peint(t.rect(-3, 13, 3, 16), ACIER[2])
        t.peint(t.rect(-3, 15, 3, 16), TRAIT)
        return t
    # Deux boîtes de munitions et une caisse ouverte.
    t.plaque(t.rect(-24, -15, 2, 15), c[1], TRAIT, c[3])
    t.peint(t.rect(-21, -12, -1, 12), NOIR)
    for y in range(-11, 11, 4):  # rangées de cartouches
        t.peint(t.rect(-20, y, -2, y + 3), 'a48015')
        t.peint(t.rect(-20, y, -2, y + 1), 'dbaa24')
        for x in range(-18, -2, 3):
            t.peint(t.rect(x, y, x + 1, y + 3), '764f0c')
    for y in (-15, 1):
        t.plaque(t.rect(4, y, 24, y + 14), c[2], TRAIT, c[4])
        t.peint(t.rect(7, y + 6, 21, y + 8), c[0])
        t.peint(t.rect(11, y + 5, 17, y + 9), ACIER[2])
        t.peint(t.rect(11, y + 5, 17, y + 6), ACIER[4])
    return t


def mitrailleuse():
    """Mitrailleuse lourde sur trépied, canon vers le bas."""
    t = Toile('ds_mg_nest')
    for x0, y0, x1, y1 in ((0, 2, -13, 13), (0, 2, 13, 13), (0, 0, 0, -25)):
        t.peint(t.ligne(x0, y0, x1, y1, 4), NOIR)
        t.peint(t.ligne(x0, y0, x1, y1, 2), ACIER[1])
    for x, y in ((-13, 13), (13, 13), (0, -25)):
        t.plaque(t.rect(x - 2, y - 2, x + 3, y + 3), ACIER[2], NOIR)
    t.plaque(t.rect(-15, -9, -4, 3), OLIVE[2], TRAIT, OLIVE[4])  # boîte de bande
    t.peint(t.rect(-5, -3, -2, 1), 'dbaa24')
    t.peint(t.rect(-5, -2, -2, -1), '764f0c')
    t.plaque(t.rect(-4, -15, 4, 9), ACIER[1], NOIR, ACIER[2])
    t.peint(t.rect(-1, -13, 1, 7), ACIER[3])
    t.peint(t.rect(-6, -18, 6, -16) | t.rect(-6, -21, -4, -16) | t.rect(4, -21, 6, -16), NOIR)
    t.plaque(t.rect(-3, 8, 3, 18), ACIER[0], NOIR)
    for y in (10, 13, 16):
        t.peint(t.rect(-2, y, 2, y + 1), ACIER[2])
    t.peint(t.rect(-1.5, 18, 1.5, 27), NOIR)
    t.peint(t.rect(-.5, 18, .5, 26), ACIER[2])
    return t


def images():
    """{nom: image}, dans l'ordre de TAILLES."""
    faits = [char(False), char(True), blinde(False), blinde(True), camion(), voiture(1), voiture(2), voiture(3),
             barbeles(1), barbeles(2), barbeles(3), barbeles_tombes(1), barbeles_tombes(2), herisson(),
             sacs(1), sacs(2), caisse(1), caisse(2), mitrailleuse()]
    return {nom: Image.fromarray(t.px, 'RGBA') for nom, t in zip(TAILLES, faits)}


def planche():
    """(image, texte) : rangement par étagères, 1 px d'écart."""
    faites = images()
    places, x, y, haut = {}, 1, 1, 0
    for nom in sorted(faites, key=lambda n: (-TAILLES[n][1], n)):
        w, h = TAILLES[nom]
        if x + w + 1 > LARGEUR:
            x, y, haut = 1, y + haut + 1, 0
        places[nom] = (x, y, w, h)
        x, haut = x + w + 1, max(haut, h)
    feuille = Image.new('RGBA', (LARGEUR, y + haut + 1), (0, 0, 0, 0))
    for nom, (x, y, w, h) in places.items():
        assert faites[nom].size == (w, h), nom
        feuille.paste(faites[nom], (x, y))
    return feuille, ''.join('%s = %d %d %d %d\n' % (nom, *places[nom]) for nom in TAILLES)


def main():
    dossier = sys.argv[1] if len(sys.argv) > 1 else SORTIE
    os.makedirs(dossier, exist_ok=True)
    feuille, texte = planche()
    feuille.save(os.path.join(dossier, 'ds_world.png'), optimize=True)
    with open(os.path.join(dossier, 'ds_world.txt'), 'w', encoding='utf-8', newline='\n') as f:
        f.write(texte)
    print('ds_world : %d images, %dx%d' % (len(TAILLES), *feuille.size))


if __name__ == '__main__':
    main()
