#!/usr/bin/env python3
"""DEAD SIGNAL : tourelles, établi et base (scripts/turrets.lua, scripts/base.lua), vus de dessus.

Produit files/textures/world/ds_turrets.png et .txt. Dessin original, entièrement calculé ici :
aucun pixel du jeu n'est lu ni copié. Mêmes règles que ds_world : aplats de quelques tons,
contour sombre d'un pixel, lumière du dessus, aucune transparence partielle.

Les têtes visent vers +x (la droite) : le mod les tourne de l'angle de visée. Le pivot est au
centre de l'image ((24, 24) pour les tourelles, une base et une tête par modèle et par niveau).

Usage : generate_turret_art.py [dossier de sortie] [--apercu chemin.png]
"""
import math
import os
import random
import sys

from PIL import Image, ImageDraw

MOD = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
SORTIE = os.path.join(MOD, 'files', 'textures', 'world')

NOIR = (22, 22, 23, 255)
# Du plus sombre au plus clair.
OLIVE = ((54, 54, 40, 255), (94, 99, 72, 255), (131, 137, 95, 255), (153, 169, 124, 255))
ACIER = ((50, 54, 56, 255), (76, 77, 78, 255), (101, 101, 111, 255), (184, 200, 198, 255))
BRIQUE = ((67, 43, 35, 255), (114, 53, 35, 255), (153, 98, 44, 255), (214, 160, 70, 255))
CYAN = ((24, 63, 69, 255), (40, 93, 95, 255), (73, 137, 141, 255), (148, 224, 214, 255))
BOIS = ((72, 61, 39, 255), (123, 102, 75, 255), (167, 134, 102, 255), (208, 193, 173, 255))
LAITON = (214, 182, 82, 255)
ROUGE = (190, 60, 45, 255)


def neuve(w=32, h=32):
    return Image.new('RGBA', (w, h), (0, 0, 0, 0))


def contour(im):
    """Ajoute le trait sombre d'un pixel autour de tout ce qui est dessiné."""
    w, h = im.size
    src = im.load()
    out = im.copy()
    px = out.load()
    for y in range(h):
        for x in range(w):
            if src[x, y][3]:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                u, v = x + dx, y + dy
                if 0 <= u < w and 0 <= v < h and src[u, v][3]:
                    px[x, y] = NOIR
                    break
    return out


# --- Les tourelles : 48x48, pivot (24, 24), tête vers +x ---

SARCELLE = ((10, 58, 80, 255), (15, 100, 130, 255), (38, 134, 162, 255), (74, 162, 182, 255))
PALE = ((60, 96, 108, 255), (96, 140, 154, 255), (126, 172, 184, 255), (176, 214, 222, 255))
SOUTE = ((30, 38, 42, 255), (48, 60, 66, 255), (72, 86, 94, 255))
REFLET = (232, 250, 252, 255)
DOUILLE = (176, 112, 52, 255)


def toile():
    im = neuve(48, 48)
    return im, ImageDraw.Draw(im)


def coller(im, *couches):
    """Chaque pièce porte son propre contour : elles restent lisibles l'une sur l'autre."""
    for couche in couches:
        im.alpha_composite(contour(couche))
    return im


def bloc(boite, tons, rayon=4, reflet=True):
    """Corps arrondi : flanc sombre, dessus clair, un trait de reflet."""
    im, d = toile()
    x0, y0, x1, y1 = boite
    d.rounded_rectangle(boite, rayon, fill=tons[1])
    d.rounded_rectangle((x0 + 1, y0 + 1, x1 - 2, y1 - 3), max(1, rayon - 1), fill=tons[2])
    if reflet and x1 - x0 > 7:
        d.line((x0 + 3, y0 + 2, x0 + max(5, (x1 - x0) // 2), y0 + 2), fill=REFLET)
        d.point((x0 + 2, y0 + 3), fill=REFLET)
    return im


def disque(x, y, r, tons):
    im, d = toile()
    d.ellipse((x - r, y - r, x + r, y + r), fill=tons[1])
    d.ellipse((x - r + 1, y - r + 1, x + r - 2, y + r - 2), fill=tons[2])
    d.point((x - r // 2, y - r // 2), fill=REFLET)
    d.point((x - r // 2 + 1, y - r // 2), fill=REFLET)
    return im


def canon(x0, x1, y, demi, tons, bout=SOUTE[1]):
    """Canon vu de dessus : fût, reflet, bouche cerclée."""
    im, d = toile()
    d.rectangle((x0, y - demi, x1 - 4, y + demi), fill=tons[1])
    d.line((x0, y - demi + 1, x1 - 5, y - demi + 1), fill=tons[3])
    d.rectangle((x1 - 4, y - demi - 1, x1, y + demi + 1), fill=bout)
    d.line((x1 - 4, y - demi - 1, x1 - 1, y - demi - 1), fill=SOUTE[2])
    return im


def bande(points):
    """Ruban de cartouches : une douille en travers à chaque point."""
    im, d = toile()
    for x, y in points:
        d.rectangle((x - 1, y - 3, x, y + 3), fill=DOUILLE)
        d.point((x, y - 3), fill=ROUGE)
        d.point((x - 1, y), fill=LAITON)
        d.point((x, y + 3), fill=LAITON)
    return im


def patte(angle, longueur, tons, large):
    im, d = toile()
    a = math.radians(angle)
    x, y = 23.5 + math.cos(a) * longueur, 23.5 + math.sin(a) * longueur
    d.line((23.5, 23.5, x, y), fill=SOUTE[1], width=large + 2)
    d.line((23.5, 23.5, x, y), fill=SOUTE[2], width=max(1, large - 2))
    d.ellipse((x - large, y - large, x + large, y + large), fill=tons[1])
    d.ellipse((x - large + 1, y - large + 1, x + large - 2, y + large - 2), fill=tons[2])
    d.point((round(x), round(y)), fill=SOUTE[0])
    return im


def base_mg(niveau):
    def dessin():
        im = neuve(48, 48)
        angles = (60, 180, 300) if niveau == 1 else (45, 135, 225, 315)
        coller(im, *[patte(a, 18, SARCELLE, 3 if niveau < 3 else 4) for a in angles])
        coller(im, disque(24, 24, 11 + niveau, SARCELLE))
        if niveau == 3:
            d = ImageDraw.Draw(im)
            for k in range(8):
                a = math.radians(k * 45 + 22)
                d.point((round(23.5 + math.cos(a) * 12), round(23.5 + math.sin(a) * 12)), fill=LAITON)
        return im
    return dessin


def tete_mg(niveau):
    def dessin():
        im = neuve(48, 48)
        if niveau == 1:
            coller(im, bande([(22, 33), (19, 35), (16, 36), (13, 35), (10, 33)]))
            coller(im, canon(30, 45, 24, 2, PALE))
            coller(im, bloc((13, 16, 31, 31), SARCELLE, 6))
            coller(im, bloc((27, 20, 33, 27), PALE, 2, False), disque(18, 24, 4, SOUTE + (REFLET,)))
        elif niveau == 2:
            coller(im, bande([(21, 36), (18, 38), (15, 39), (12, 38), (9, 36), (7, 33)]))
            coller(im, canon(30, 46, 19, 2, PALE), canon(30, 46, 29, 2, PALE))
            coller(im, bloc((12, 14, 31, 34), SARCELLE, 6))
            coller(im, bloc((28, 17, 34, 22), PALE, 2, False), bloc((28, 26, 34, 31), PALE, 2, False))
            coller(im, bloc((14, 20, 24, 28), PALE, 3), bloc((8, 30, 18, 38), SOUTE + (REFLET,), 2, False))
        else:
            coller(im, bande([(22, 39), (19, 41), (16, 42), (13, 41), (10, 39), (8, 36)]))
            coller(im, bande([(22, 8), (19, 6), (16, 5), (13, 6), (10, 8), (8, 11)]))
            for y in (19, 24, 29):
                coller(im, canon(30, 46, y, 1, PALE))
            coller(im, bloc((36, 16, 39, 32), SOUTE + (REFLET,), 1, False))
            coller(im, bloc((11, 13, 31, 35), SARCELLE, 7))
            coller(im, bloc((24, 9, 33, 17), PALE, 3), bloc((24, 31, 33, 39), PALE, 3))
            coller(im, disque(19, 24, 6, PALE))
            ImageDraw.Draw(im).rectangle((18, 23, 20, 25), fill=ROUGE)
        return im
    return dessin


def base_blast(niveau):
    def dessin():
        im = neuve(48, 48)
        r = 16 + niveau
        if niveau >= 2:
            coller(im, *[patte(a, 25 + niveau, SARCELLE, 3) for a in (45, 135, 225, 315)])
        plaque, d = toile()
        c = 6
        x0, x1 = 24 - r, 23 + r
        d.polygon([(x0 + c, x0), (x1 - c, x0), (x1, x0 + c), (x1, x1 - c), (x1 - c, x1), (x0 + c, x1), (x0, x1 - c), (x0, x0 + c)], fill=PALE[1])
        d.polygon([(x0 + c, x0 + 2), (x1 - c, x0 + 2), (x1 - 2, x0 + c), (x1 - 2, x1 - c), (x1 - c, x1 - 2), (x0 + c, x1 - 2), (x0 + 2, x1 - c), (x0 + 2, x0 + c)], fill=PALE[2])
        for x, y, sx, sy in ((x0 + 2, x0 + 2, 1, 1), (x1 - 2, x0 + 2, -1, 1), (x0 + 2, x1 - 2, 1, -1), (x1 - 2, x1 - 2, -1, -1)):
            for k in (3, 4, 7):
                for i in range(k + 1):
                    d.point((x + sx * i, y + sy * (k - i)), fill=LAITON if k != 4 else NOIR)
        coller(im, plaque, disque(24, 24, 10, SOUTE + (REFLET,)))
        return im
    return dessin


def fusee(x0, x1, y):
    """Tube de roquette, l'ogive rouge dépasse."""
    im, d = toile()
    d.rectangle((x0, y - 2, x1, y + 2), fill=PALE[2])
    d.line((x0, y - 1, x1 - 1, y - 1), fill=PALE[3])
    d.line((x0, y + 2, x1, y + 2), fill=PALE[1])
    d.line((x0 + 5, y - 2, x0 + 5, y + 2), fill=SARCELLE[1])
    d.polygon([(x1 + 1, y - 2), (x1 + 6, y), (x1 + 1, y + 2)], fill=ROUGE)
    d.point((x1 + 2, y - 1), fill=(240, 130, 104, 255))
    return im


def tete_blast(niveau):
    def dessin():
        im = neuve(48, 48)
        rangs = {1: (20, 28), 2: (16, 21, 27, 32), 3: (12, 17, 22, 26, 31, 36)}[niveau]
        if niveau == 3:
            coller(im, bloc((13, 9, 30, 22), SARCELLE, 4), bloc((13, 26, 30, 39), SARCELLE, 4))
        coller(im, *[fusee(14, 34, y) for y in rangs])
        haut, bas = rangs[0] - 3, rangs[-1] + 3
        coller(im, bloc((10, haut, 19, bas), SARCELLE, 3))
        coller(im, bloc((25, haut, 28, bas), SARCELLE, 1, False))
        coller(im, disque(15, 24, 4 + (niveau > 1), PALE))
        if niveau == 3:
            ImageDraw.Draw(im).rectangle((14, 23, 16, 25), fill=LAITON)
        return im
    return dessin


def base_scan(niveau):
    def dessin():
        im = neuve(48, 48)
        angles = (45, 135, 225, 315) if niveau < 3 else (0, 60, 120, 180, 240, 300)
        coller(im, *[patte(a, 18 + niveau, PALE, 2) for a in angles])
        coller(im, disque(24, 24, 9 + niveau, PALE), disque(24, 24, 6, SOUTE + (REFLET,)))
        return im
    return dessin


def boule(x, y, depuis):
    """Antenne : une tige et sa boule."""
    im, d = toile()
    d.line((depuis[0], depuis[1], x, y), fill=SOUTE[2], width=1)
    return contour(im).copy() if False else coller(im, disque(x, y, 2, SARCELLE))


def tete_scan(niveau):
    def dessin():
        im = neuve(48, 48)
        h = {1: 12, 2: 16, 3: 20}[niveau]
        for x, y in {1: [(9, 24)], 2: [(8, 15), (8, 33)], 3: [(7, 11), (4, 24), (7, 37)]}[niveau]:
            coller(im, boule(x, y, (20, 24)))
        # La parabole : un croissant épais, creux vers l'avant.
        dish, d = toile()
        d.ellipse((13, 24 - h, 37, 24 + h), fill=PALE[2])
        d.ellipse((16, 24 - h + 2, 37, 24 + h - 2), fill=SARCELLE[2])
        d.ellipse((21, 24 - h + 3, 46, 24 + h - 3), fill=(0, 0, 0, 0))
        d.arc((14, 24 - h + 1, 36, 24 + h - 1), 150, 215, fill=REFLET)
        coller(im, dish)
        mat, d = toile()
        d.rectangle((20, 23, 39, 25), fill=PALE[2])
        d.line((20, 23, 39, 23), fill=PALE[3])
        for x, t in [(29, 4), (33, 6), (37, 3)][:niveau]:
            d.line((x, 24 - t, x, 24 + t), fill=SOUTE[1])
        coller(im, mat, disque(41, 24, 2 + niveau // 2, SARCELLE))
        coller(im, bloc((15, 19, 25, 29), SARCELLE, 3))
        d = ImageDraw.Draw(im)
        d.line([(21, 21), (18, 24), (22, 24), (19, 27)], fill=LAITON)
        return im
    return dessin


def epave():
    im = neuve(48, 48)
    coller(im, patte(70, 17, SOUTE + (REFLET,), 3), patte(200, 18, SOUTE + (REFLET,), 3), patte(315, 14, SOUTE + (REFLET,), 2))
    coller(im, disque(23, 25, 11, SOUTE + (REFLET,)))
    tube, d = toile()
    d.line((26, 22, 43, 10), fill=PALE[1], width=4)
    d.line((12, 36, 22, 42), fill=PALE[0], width=4)
    coller(im, tube)
    plaques, d = toile()
    d.polygon([(14, 18), (25, 15), (31, 23), (20, 27)], fill=SARCELLE[1])
    d.polygon([(28, 29), (37, 31), (32, 39)], fill=SARCELLE[0])
    coller(im, plaques)
    d = ImageDraw.Draw(im)
    d.polygon([(19, 20), (26, 22), (22, 28), (17, 25)], fill=NOIR)
    for x, y, c in ((21, 23, DOUILLE), (23, 24, ROUGE), (8, 16, PALE[3]), (38, 22, LAITON), (15, 8, PALE[2]), (40, 37, PALE[2])):
        d.rectangle((x, y, x + 1, y), fill=c)
    return im


TOURELLES = tuple(('ds_turret_%s_%s_%d' % (partie, genre, n), fabrique(n))
                  for genre, base_, tete_ in (('mg', base_mg, tete_mg), ('blast', base_blast, tete_blast), ('scan', base_scan, tete_scan))
                  for partie, fabrique in (('base', base_), ('head', tete_)) for n in (1, 2, 3))


def etabli():
    im = neuve(56, 36)
    d = ImageDraw.Draw(im)
    # Plateau de planches.
    d.rectangle((2, 4, 53, 30), fill=BOIS[1])
    for y in (5, 14, 23):
        d.rectangle((3, y, 52, y + 6), fill=BOIS[2])
        d.line((3, y, 52, y), fill=BOIS[3])
    # Caisse de pièces.
    d.rectangle((6, 8, 20, 22), fill=OLIVE[1])
    d.rectangle((8, 10, 18, 20), fill=OLIVE[0])
    for x, y in ((9, 11), (13, 13), (10, 16), (15, 17), (16, 11)):
        d.rectangle((x, y, x + 1, y + 1), fill=ACIER[3])
        d.point((x, y + 2), fill=ACIER[2])
    # Étau.
    d.rectangle((44, 7, 50, 18), fill=ACIER[1])
    d.rectangle((45, 8, 49, 10), fill=ACIER[3])
    d.rectangle((45, 14, 49, 16), fill=ACIER[2])
    d.line((47, 18, 47, 23), fill=ACIER[0], width=1)
    d.line((44, 23, 50, 23), fill=ACIER[3])
    # Canon démonté, clé, marteau.
    d.rectangle((23, 9, 40, 10), fill=ACIER[2])
    d.line((23, 9, 40, 9), fill=ACIER[3])
    d.rectangle((24, 11, 29, 13), fill=ACIER[1])
    d.line((25, 24, 37, 18), fill=ACIER[3], width=2)
    d.ellipse((35, 15, 40, 20), fill=ACIER[3])
    d.point((38, 17), fill=BOIS[2])
    d.line((30, 26, 42, 26), fill=BOIS[0], width=2)
    d.rectangle((40, 23, 43, 29), fill=ACIER[1])
    # Lampe verte.
    d.ellipse((6, 24, 12, 29), fill=CYAN[1])
    d.ellipse((8, 25, 10, 27), fill=CYAN[3])
    return contour(im)


# --- La base (scripts/base.lua) ---

def mur(niveau):
    """Un tronçon de 64 x 24 : palissade de planches et barbelés, puis tôles, puis béton."""
    def piece(im, dessine):
        couche = neuve(64, 24)
        dessine(ImageDraw.Draw(couche))
        im.alpha_composite(contour(couche))

    def planche_bois(im, a, b, ton):
        def f(d):
            d.line((a, b), fill=BOIS[ton], width=4)
            d.line(((a[0], a[1] - 1), (b[0], b[1] - 1)), fill=BOIS[ton + 1])
            for x, y in (a, b):  # clous
                d.point((x + (3 if x < 32 else -3), y), fill=ACIER[3])
        piece(im, f)

    def pieu(im, x):
        def f(d):
            d.rectangle((x - 2, 4, x + 2, 20), fill=BOIS[0])
            d.rectangle((x - 1, 5, x + 1, 9), fill=BOIS[2])
            d.point((x, 6), fill=BOIS[3])
        piece(im, f)

    def barbeles(im, y):
        """Un fil tendu devant la barricade, avec ses picots."""
        d = ImageDraw.Draw(im)
        fil = [(x, y + (-1 if (x // 8) % 2 else 1)) for x in range(2, 63, 8)]
        d.line(fil, fill=ACIER[2])
        for x, v in fil:
            d.line((x - 1, v - 2, x + 1, v + 2), fill=ACIER[3])
            d.line((x - 1, v + 2, x + 1, v - 2), fill=ACIER[3])

    def dessin():
        im = neuve(64, 24)
        if niveau == 1:
            planche_bois(im, (1, 9), (40, 12), 1)
            planche_bois(im, (22, 14), (62, 9), 0)
            planche_bois(im, (3, 16), (33, 8), 1)
            planche_bois(im, (31, 9), (60, 16), 1)
            for x in (5, 32, 58):
                pieu(im, x)
            barbeles(im, 20)
        elif niveau == 2:
            for x0, x1, tons, dy in ((1, 21, OLIVE, 0), (20, 44, BRIQUE, 2), (43, 62, ACIER, 0)):
                def tole(d, x0=x0, x1=x1, tons=tons, dy=dy):
                    d.rectangle((x0, 6 + dy, x1, 15 + dy), fill=tons[1])
                    for x in range(x0 + 2, x1 - 1, 4):  # ondulations
                        d.line((x, 6 + dy, x, 15 + dy), fill=tons[2])
                        d.line((x + 1, 6 + dy, x + 1, 15 + dy), fill=tons[0])
                    d.line((x0, 6 + dy, x1, 6 + dy), fill=tons[3])
                    for x in (x0 + 2, x1 - 2):
                        d.point((x, 8 + dy), fill=ACIER[3])
                piece(im, tole)
            for x in (3, 21, 43, 60):
                pieu(im, x)
            barbeles(im, 20)
        else:
            for x0 in (1, 22, 43):
                def bloc_beton(d, x0=x0):
                    d.rectangle((x0, 4, x0 + 19, 19), fill=ACIER[1])
                    d.rectangle((x0 + 2, 7, x0 + 17, 14), fill=ACIER[2])
                    d.line((x0 + 2, 7, x0 + 17, 7), fill=ACIER[3])
                    for x in range(x0 + 2, x0 + 15, 6):
                        d.polygon([(x, 16), (x + 3, 16), (x + 1, 19), (x - 2, 19)], fill=LAITON)
                    d.rectangle((x0 + 8, 9, x0 + 11, 12), fill=ACIER[0])
                piece(im, bloc_beton)
            barbeles(im, 4)
        return im
    return dessin


def porte(niveau, ouverte):
    """Un tronçon à deux battants, sans montants. Ouverte, le jeu ne dessine rien (scripts/base.lua)."""
    def dessin():
        im = neuve(64, 24)
        tons = (BOIS, OLIVE, ACIER)[niveau - 1]
        for gauche in (True, False):
            battant = neuve(64, 24)
            d = ImageDraw.Draw(battant)
            if ouverte:
                x0 = 8 if gauche else 50
                d.rectangle((x0, 2, x0 + 5, 14), fill=tons[1])
                d.line((x0 + 1, 3, x0 + 1, 13), fill=tons[3])
                d.line((x0, 8, x0 + 5, 8), fill=tons[0])
            else:
                x0, x1 = (1, 31) if gauche else (33, 62)
                d.rectangle((x0, 9, x1, 15), fill=tons[1])
                d.line((x0, 9, x1, 9), fill=tons[3])
                for x in range(x0 + 3, x1 - 1, 5):
                    d.line((x, 10, x, 15), fill=tons[0])
                d.rectangle((x1 - 3 if gauche else x0, 11, x1 if gauche else x0 + 3, 13), fill=LAITON)
            im.alpha_composite(contour(battant))
        return im
    return dessin


def emetteur(etat):
    """L'émetteur « Dead Signal » : caisson sur quatre patins, mât, antennes et parabole.
    1 intact, 2 abîmé (tôle noircie, antenne pliée), 3 détruit."""
    def dessin():
        im = neuve(48, 48)

        def piece(dessine):
            couche = neuve(48, 48)
            dessine(ImageDraw.Draw(couche))
            im.alpha_composite(contour(couche))

        def pieds(d):
            for x, y in ((9, 13), (34, 13), (9, 37), (34, 37)):
                d.rectangle((x, y, x + 5, y + 4), fill=ACIER[1])
                d.line((x, y, x + 5, y), fill=ACIER[3])
        piece(pieds)

        def caisson(d):
            d.rounded_rectangle((12, 17, 35, 38), 3, fill=OLIVE[0])
            d.rounded_rectangle((13, 18, 34, 33), 2, fill=OLIVE[2] if etat < 3 else OLIVE[0])
            d.line((15, 19, 32, 19), fill=OLIVE[3] if etat < 3 else OLIVE[1])
            for x in range(15, 24, 3):  # ouïes
                d.line((x, 27, x, 31), fill=NOIR)
            d.rectangle((25, 26, 32, 31), fill=NOIR)
            d.rectangle((26, 27, 31, 30), fill=CYAN[3] if etat == 1 else ROUGE if etat == 2 else ACIER[0])
            for x, ton in ((16, LAITON), (20, ROUGE)):
                d.rectangle((x, 35, x + 2, 36), fill=ton if etat < 3 else ACIER[0])
        piece(caisson)

        if etat < 3:
            def mat(d):
                d.line((23, 23, 23, 5), fill=ACIER[1], width=3)
                d.line((23, 23, 23, 5), fill=ACIER[3], width=1)
                for y, demi in ((8, 8), (13, 6)):
                    pli = 4 if etat == 2 and y == 8 else 0
                    d.line((23 - demi, y + pli, 23 + demi, y), fill=ACIER[3])
                d.rectangle((22, 3, 24, 5), fill=CYAN[3] if etat == 1 else ROUGE)
            piece(mat)

            def parabole(d):
                d.pieslice((27, 8, 43, 24), 100, 280, fill=ACIER[2])
                d.arc((29, 10, 41, 22), 110, 270, fill=ACIER[3])
                d.line((35, 16, 40, 14), fill=ACIER[0])
                d.point((40, 14), fill=LAITON)
            piece(parabole)
        else:
            def debris(d):
                d.line((23, 25, 6, 34), fill=ACIER[1], width=3)
                d.line((23, 25, 6, 34), fill=ACIER[2], width=1)
                d.polygon([(31, 9), (42, 13), (39, 20), (33, 16)], fill=ACIER[1])
                for x, y, ton in ((8, 8, 0), (40, 40, 1), (4, 24, 2), (26, 42, 1)):
                    d.rectangle((x, y, x + 3, y + 2), fill=ACIER[ton])
            piece(debris)
        if etat > 1:
            d = ImageDraw.Draw(im)
            hasard = random.Random(etat)
            for _ in range(16 if etat == 2 else 60):
                x, y = hasard.randint(13, 33), hasard.randint(18, 36)
                d.point((x, y), fill=NOIR)
            d.line((15, 21, 20, 25), fill=NOIR)
            d.line((20, 25, 18, 30), fill=NOIR)
        return im
    return dessin


def gravats():
    im = neuve(64, 16)
    d = ImageDraw.Draw(im)
    for x, y, w, ton in ((3, 4, 7, 1), (14, 9, 5, 0), (22, 3, 4, 2), (33, 8, 8, 1), (47, 5, 5, 0), (55, 10, 6, 2)):
        d.polygon([(x, y + 3), (x + w // 2, y), (x + w, y + 2), (x + w - 2, y + 4)], fill=BOIS[ton])
    for x, y in ((11, 5), (29, 11), (44, 12), (52, 3)):
        d.line((x, y, x + 3, y + 1), fill=ACIER[1])
    return contour(im)


def emplacement():
    """Quatre équerres peintes au sol."""
    im = neuve()
    d = ImageDraw.Draw(im)
    for x, y, sx, sy in ((3, 3, 1, 1), (28, 3, -1, 1), (3, 28, 1, -1), (28, 28, -1, -1)):
        d.line((x, y, x + 7 * sx, y), fill=LAITON, width=2)
        d.line((x, y, x, y + 7 * sy), fill=LAITON, width=2)
    d.rectangle((15, 15, 16, 16), fill=LAITON)
    return im


def ratelier():
    im = neuve(48, 28)
    d = ImageDraw.Draw(im)
    d.rectangle((1, 3, 46, 24), fill=BOIS[0])
    d.rectangle((3, 6, 44, 21), fill=BOIS[1])
    for x in range(4, 44, 8):
        d.ellipse((x, 10, x + 7, 18), fill=NOIR)
    d.line((3, 6, 44, 6), fill=BOIS[3])
    d.rectangle((1, 1, 4, 26), fill=ACIER[1])
    d.rectangle((43, 1, 46, 26), fill=ACIER[1])
    return contour(im)


def grenade():
    im = neuve(8, 10)
    d = ImageDraw.Draw(im)
    d.ellipse((1, 3, 6, 8), fill=OLIVE[1])
    d.ellipse((2, 3, 4, 5), fill=OLIVE[3])
    d.rectangle((3, 1, 4, 2), fill=ACIER[3])
    d.point((5, 1), fill=LAITON)
    return contour(im)


def caisse_munitions():
    im = neuve(36, 24)
    d = ImageDraw.Draw(im)
    d.rectangle((2, 3, 33, 20), fill=OLIVE[0])
    d.rectangle((3, 4, 32, 12), fill=OLIVE[2])
    d.line((3, 4, 32, 4), fill=OLIVE[3])
    d.rectangle((3, 14, 32, 19), fill=OLIVE[1])
    for x in (9, 14, 19, 24):
        d.rectangle((x, 7, x + 2, 11), fill=LAITON)
        d.rectangle((x, 6, x + 2, 6), fill=BRIQUE[2])
    d.rectangle((15, 15, 20, 17), fill=ACIER[3])
    return contour(im)


def caisse_cocktails():
    """Casier à bouteilles et bidon d'essence."""
    im = neuve(36, 24)
    d = ImageDraw.Draw(im)
    d.rectangle((2, 7, 25, 21), fill=BOIS[0])
    d.rectangle((3, 8, 24, 13), fill=BOIS[2])
    d.line((3, 8, 24, 8), fill=BOIS[3])
    for x in range(8, 24, 6):
        d.line((x, 14, x, 20), fill=BOIS[1])
    d.rectangle((27, 5, 34, 21), fill=BRIQUE[1])
    d.line((28, 6, 33, 6), fill=BRIQUE[3])
    d.line((28, 9, 33, 18), fill=BRIQUE[0])
    d.rectangle((29, 2, 32, 4), fill=ACIER[2])
    return contour(im)


def bouteille():
    im = neuve(6, 14)
    d = ImageDraw.Draw(im)
    d.rectangle((1, 6, 4, 12), fill=OLIVE[2])
    d.point((2, 7), fill=OLIVE[3])
    d.rectangle((2, 4, 3, 5), fill=OLIVE[1])
    d.rectangle((2, 2, 3, 3), fill=PEINTURE[1])
    d.point((3, 1), fill=ROUGE)
    return contour(im)


def poste_soins():
    im = neuve(36, 24)
    d = ImageDraw.Draw(im)
    d.rectangle((2, 3, 33, 20), fill=ACIER[2])
    d.rectangle((3, 4, 32, 19), fill=(206, 204, 192, 255))
    d.line((3, 4, 32, 4), fill=(236, 234, 224, 255))
    d.rectangle((15, 6, 20, 17), fill=ROUGE)
    d.rectangle((11, 9, 24, 14), fill=ROUGE)
    for x in (5, 28):
        d.rectangle((x, 7, x + 2, 16), fill=CYAN[2])
    return contour(im)


# --- Le carrefour et son avant-poste, posés dans la carte QUARANTAINE ---

PEINTURE = [(150, 148, 138, 255), (170, 168, 156, 255), (122, 120, 112, 255)]


def peinture(w, h, pleins, graine):
    """Peinture de chaussée usée : des bandes, rongées au hasard (tirage fixe)."""
    def dessin():
        im = neuve(w, h)
        d = ImageDraw.Draw(im)
        hasard = random.Random(graine)
        for boite in pleins:
            d.rectangle(boite, fill=PEINTURE[0])
            x0, y0, x1, y1 = boite
            for _ in range((x1 - x0) * (y1 - y0) // 7):
                x, y = hasard.randint(x0, x1), hasard.randint(y0, y1)
                d.point((x, y), fill=PEINTURE[hasard.randint(1, 2)] if hasard.random() < .6 else (0, 0, 0, 0))
        return im
    return dessin


def bache(w, h, tons, croix=False):
    """Bâche tendue au sol entre quatre piquets, l'arrière replié sur un tiers."""
    def dessin():
        im = neuve(w, h)
        d = ImageDraw.Draw(im)
        d.polygon([(4, 6), (w - 7, 3), (w - 4, h - 6), (6, h - 4)], fill=tons[1])
        for x in range(10, w - 8, 14):
            d.line((x, 6, x + 2, h - 7), fill=tons[0])
        d.polygon([(4, 6), (w - 7, 3), (w - 8, 16), (5, 19)], fill=tons[2])
        d.line((5, 7, w - 8, 4), fill=tons[3])
        if croix:
            d.rectangle((w - 22, h - 26, w - 17, h - 11), fill=ROUGE)
            d.rectangle((w - 27, h - 21, w - 12, h - 16), fill=ROUGE)
        for x, y in ((3, 4), (w - 6, 2), (w - 4, h - 6), (5, h - 4)):
            d.line((x, y, x + (3 if x < w // 2 else -3), y + (3 if y < h // 2 else -3)), fill=ACIER[1])
            d.rectangle((x - 1, y - 1, x + 1, y + 1), fill=ACIER[3])
        return contour(im)
    return dessin


def cable():
    """Câble du groupe électrogène, qui traîne au sol."""
    im = neuve(96, 24)
    d = ImageDraw.Draw(im)
    points = [(2, 6), (14, 10), (26, 9), (38, 15), (52, 17), (64, 12), (76, 13), (93, 18)]
    d.line(points, fill=NOIR, width=2)
    d.line([(x, y - 1) for x, y in points], fill=ACIER[0], width=1)
    d.rectangle((90, 16, 93, 20), fill=LAITON)
    return im


# Images de la carte (tools/map_antidote/carte_quarantaine.py), et non du Lua.
CARTE = (
    ('ds_post_dash', peinture(48, 6, [(4, 1, 43, 4)], 1)),
    ('ds_post_stop', peinture(176, 9, [(3, 1, 172, 7)], 2)),
    ('ds_post_zebra', peinture(122, 30, [(x, 2, x + 8, 27) for x in range(3, 118, 17)], 3)),
    ('ds_post_tent', bache(84, 68, OLIVE)),
    ('ds_post_tarp', bache(60, 50, BOIS)),
    ('ds_post_medical', bache(64, 52, [(150, 146, 134, 255), (188, 184, 170, 255), (206, 202, 190, 255),
                                       (232, 228, 216, 255)], True)),
    ('ds_post_cable', cable),
)


IMAGES = TOURELLES + (
    ('ds_turret_wreck', epave), ('ds_turret_bench', etabli),
    ('ds_base_wall_1', mur(1)), ('ds_base_wall_2', mur(2)), ('ds_base_wall_3', mur(3)),
    ('ds_base_rubble', gravats), ('ds_base_pad', emplacement),
    ('ds_base_gate_1', porte(1, False)), ('ds_base_gate_2', porte(2, False)), ('ds_base_gate_3', porte(3, False)),
    ('ds_base_gate_1_open', porte(1, True)), ('ds_base_gate_2_open', porte(2, True)),
    ('ds_base_gate_3_open', porte(3, True)),
    ('ds_emitter_1', emetteur(1)), ('ds_emitter_2', emetteur(2)), ('ds_emitter_3', emetteur(3)),
    ('ds_base_rack', ratelier), ('ds_base_grenade', grenade), ('ds_base_ammo', caisse_munitions),
    ('ds_base_med', poste_soins), ('ds_base_molotov', caisse_cocktails), ('ds_base_bottle', bouteille),
) + CARTE


def planche():
    """(image, texte) : les images l'une à côté de l'autre, 1 px d'écart."""
    images = [(nom, dessin()) for nom, dessin in IMAGES]
    largeur = 1 + sum(im.width + 1 for _, im in images)
    feuille = neuve(largeur, 2 + max(im.height for _, im in images))
    lignes, x = [], 1
    for nom, im in images:
        feuille.paste(im, (x, 1))
        lignes.append('%s = %d 1 %d %d\n' % (nom, x, im.width, im.height))
        x += im.width + 1
    return feuille, ''.join(lignes)


def apercu(chemin, zoom=3):
    """Les tourelles montées, puis la base assemblée comme en jeu, sur un sol sombre."""
    images = dict((nom, dessin()) for nom, dessin in IMAGES)
    fond = Image.new('RGBA', (600, 716), (58, 55, 50, 255))

    def poser(nom, x, y, tourne=False):
        im = images[nom].rotate(90, expand=True) if tourne else images[nom]
        fond.alpha_composite(im, (x - im.width // 2, y - im.height // 2))

    montees = []
    for i, genre in enumerate(('mg', 'blast', 'scan')):
        x = 40 + i * 48
        poser('ds_turret_base_%s_1' % genre, x, 26)
        poser('ds_turret_head_%s_1' % genre, x, 26)
    poser('ds_turret_wreck', 184, 26)
    for i, niveau in enumerate((1, 2, 3)):
        poser('ds_base_wall_%d' % niveau, 260 + (i % 2) * 70, 16 + (i // 2) * 20)
    cx, cy = 300, 388
    # Grande enceinte : porte nord ouverte, un tronçon sud abattu.
    for d in (-231, -165, -99, -33, 33, 99, 165, 231):
        for sens in (-1, 1):
            porte_ici = d == 33 * sens
            nom = 'ds_base_gate_1' + ('_open' if sens < 0 else '') if porte_ici else 'ds_base_wall_1'
            if d == 99 and sens > 0:
                nom = 'ds_base_rubble'
            poser(nom, cx + d, cy + sens * 264)
            poser('ds_base_gate_1' if porte_ici else 'ds_base_wall_1', cx + sens * 264, cy + d, True)
    # Ligne du milieu (en travers des rues) et dernier rempart.
    for d in (-64, 0, 64):
        for sens in (-1, 1):
            nom = 'ds_base_gate_1' if d == 0 else 'ds_base_wall_1'
            poser(nom, cx + d, cy + sens * 176)
            poser(nom, cx + sens * 176, cy + d, True)
    for d in (-32, 32):
        poser('ds_base_gate_1' if d < 0 else 'ds_base_wall_1', cx + d, cy - 64)
        poser('ds_base_gate_1' if d > 0 else 'ds_base_wall_1', cx + d, cy + 64)
        poser('ds_base_wall_1', cx - 64, cy + d, True)
        poser('ds_base_wall_1', cx + 64, cy + d, True)
    poser('ds_emitter_1', cx, cy)
    poser('ds_turret_bench', cx - 92, cy - 92)
    poser('ds_base_rack', cx - 92, cy + 92)
    for i in range(2):
        poser('ds_base_grenade', cx - 108 + i * 8, cy + 92)
    poser('ds_base_ammo', cx + 92, cy - 92)
    poser('ds_base_med', cx + 92, cy + 92)
    poser('ds_base_molotov', cx - 132, cy + 48)
    for i in range(2):
        poser('ds_base_bottle', cx - 143 + i * 6, cy + 45)
    for x, y in ((48, -220), (-48, 220), (-220, -48), (220, 48), (-48, -220), (48, 220), (-220, 48), (220, -48),
                 (0, -120), (0, 120), (-120, 0), (120, 0)):
        poser('ds_base_pad', cx + x, cy + y)
    poser('ds_turret_base_mg_1', cx + 48, cy - 220)
    poser('ds_turret_head_mg_1', cx + 48, cy - 220)
    # Les trois états de l'émetteur.
    for i, etat in enumerate((1, 2, 3)):
        poser('ds_emitter_%d' % etat, 240 + i * 60, 688)
    fond.resize((fond.width * zoom, fond.height * zoom), Image.NEAREST).save(chemin)


def main():
    args = sys.argv[1:]
    vue = None
    if '--apercu' in args:
        i = args.index('--apercu')
        vue = args[i + 1]
        del args[i:i + 2]
    dossier = args[0] if args else SORTIE
    os.makedirs(dossier, exist_ok=True)
    feuille, texte = planche()
    feuille.save(os.path.join(dossier, 'ds_turrets.png'), optimize=True)
    with open(os.path.join(dossier, 'ds_turrets.txt'), 'w', encoding='utf-8', newline='\n') as f:
        f.write(texte)
    if vue:
        apercu(vue)
    print('ds_turrets : %d images, %dx%d' % (len(IMAGES), *feuille.size))


if __name__ == '__main__':
    main()
