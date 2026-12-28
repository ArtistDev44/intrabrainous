#!/usr/bin/env python3
"""DEAD SIGNAL : le métro (tourniquets, plan de ligne, rame, rails, valises, barricade, panneaux), vu de dessus.

Produit files/textures/world/ds_metro.png et .txt. Dessin original, entièrement calculé ici : aucun pixel
du jeu n'est lu ni copié. Mêmes règles que generate_world_art.py, dont il reprend la toile : aplats,
contour sombre d'un pixel, aucun dégradé, aucune transparence partielle. Les quais, le ballast, les
escaliers, les bancs et les lampes sont ceux du jeu (map_sourdine/metro.py les nomme).

Les images de la rame et des rails sont dessinées debout (la voie nord-sud) ; la carte les tourne.
Les tailles sont un contrat avec map_sourdine/metro.py et files/scripts/world_art.lua.

Usage : generate_metro_art.py [dossier de sortie]
"""
import os
import random
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate_world_art as art  # noqa: E402

LARGEUR = 512
NOIR, TRAIT = art.NOIR, art.TRAIT
ACIER, VITRE, ROUILLE, BACHE, SABLE = art.ACIER, art.VITRE, art.ROUILLE, art.BACHE, art.SABLE

TAILLES = {
    'ds_metro_turnstile_1': (34, 16), 'ds_metro_turnstile_2': (34, 34), 'ds_metro_map': (50, 24),
    'ds_metro_sign_exit': (34, 16), 'ds_metro_sign_name': (72, 18), 'ds_metro_sign_saintpaul': (72, 18), 'ds_metro_totem': (30, 30),
    'ds_metro_suitcase_1': (22, 17), 'ds_metro_suitcase_2': (16, 24), 'ds_metro_suitcase_3': (34, 30),
    'ds_metro_barricade': (66, 34), 'ds_metro_rail': (80, 48),
    'ds_metro_car': (96, 320), 'ds_metro_car_roof': (96, 320),
}

# Chiffres et lettres de 3 x 5 des panneaux émaillés.
LETTRES = {
    'A': '010101111101101', 'E': '111100110100111', 'H': '101101111101101', 'I': '111010010010111',
    'L': '100100100100111', 'M': '101111111101101', 'O': '111101101101111', 'P': '110101110100100',
    'R': '110101110101101', 'S': '011100010001110', 'T': '111010010010010', '1': '010110010010111',
    '2': '110001010100111', '3': '110001010001110',
    'U': '101101101101111',
}


class Toile(art.Toile):
    def __init__(s, nom):
        s.w, s.h = TAILLES[nom]
        s.px = np.zeros((s.h, s.w, 4), np.uint8)
        s.alea = random.Random(nom)
        s.sym = False
        s.repere()

    def bloc(s, x, y, w, h, fond, bord=TRAIT, clair=None):
        """Plaque donnée par son coin haut gauche, en pixels de l'image."""
        x, y = x - s.w / 2, y - s.h / 2
        s.plaque(s.rect(x, y, x + w, y + h), fond, bord, clair)

    def aplat(s, x, y, w, h, couleur):
        x, y = x - s.w / 2, y - s.h / 2
        s.peint(s.rect(x, y, x + w, y + h), couleur)

    def point(s, cx, cy, r, couleur):
        s.peint(s.rond(cx - s.w / 2, cy - s.h / 2, r), couleur)

    def mot(s, x, y, texte, couleur, gros=1):
        for c in texte:
            for i, bit in enumerate(LETTRES.get(c, '0' * 15)):
                if bit == '1':
                    s.aplat(x + i % 3 * gros, y + i // 3 * gros, gros, gros, couleur)
            x += 4 * gros


def tourniquet(ferme):
    """Caisson d'inox (allée à l'est et à l'ouest) ; fermé, les bras barrent l'allée au sud."""
    t = Toile('ds_metro_turnstile_2' if ferme else 'ds_metro_turnstile_1')
    t.bloc(2, 2, 30, 12, ACIER[2], TRAIT, ACIER[3])
    t.aplat(4, 4, 26, 2, ACIER[4])
    t.aplat(4, 11, 26, 2, ACIER[1])
    t.bloc(5, 5, 7, 6, ACIER[0], NOIR)
    t.aplat(7, 7, 3, 2, 'c23a2a' if ferme else '5cb85c')
    t.aplat(22, 7, 6, 1, NOIR)
    t.point(17, 8, 3.5, TRAIT)
    t.point(17, 8, 2.5, ACIER[3])
    if ferme:
        for x1, y1 in ((17, 32), (7, 26), (27, 26)):
            t.peint(t.ligne(0, 8 - 17, x1 - 17, y1 - 17, 4), TRAIT)
            t.peint(t.ligne(0, 8 - 17, x1 - 17, y1 - 17, 2), ACIER[4])
        t.point(17, 11, 3.5, TRAIT)
        t.point(17, 11, 2.5, ACIER[2])
    return t


def plan():
    """Panneau du plan de ligne, penché vers le joueur : quatre lignes, leurs stations, « vous êtes ici »."""
    t = Toile('ds_metro_map')
    t.bloc(1, 1, 48, 22, '20456a', TRAIT, '2f6590')
    t.bloc(3, 3, 44, 18, 'd9d2bd', NOIR)
    lignes = (('c23a2a', ((5, 8), (16, 8), (24, 13), (44, 13))), ('2f6fb0', ((9, 19), (9, 13), (18, 5), (40, 5))),
              ('3f8a4a', ((5, 16), (30, 16), (38, 9), (45, 9))), ('d8a32a', ((31, 4), (31, 19))))
    for couleur, pts in lignes:
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            t.peint(t.ligne(x0 - 25, y0 - 12, x1 - 25, y1 - 12, 2), couleur)
    for x, y in ((12, 8), (31, 13), (41, 13), (9, 16), (22, 5), (20, 16), (43, 9), (31, 7)):
        t.aplat(x - 1, y - 1, 3, 3, NOIR)
        t.aplat(x, y, 1, 1, 'd9d2bd')
    t.point(31, 16.5, 2.6, NOIR)
    t.point(31, 16.5, 1.6, 'f0e24a')
    return t


def sortie():
    t = Toile('ds_metro_sign_exit')
    t.bloc(1, 1, 32, 14, '2c6b43', TRAIT, '46935c')
    blanc = 'e4ead8'
    # bonhomme qui court
    t.aplat(8, 3, 2, 2, blanc)
    for a, b in (((8, 6), (7, 9)), ((7, 9), (4, 12)), ((7, 9), (10, 10)), ((10, 10), (10, 13)), ((5, 7), (11, 8))):
        t.peint(t.ligne(a[0] - 17, a[1] - 8, b[0] - 17, b[1] - 8, 1.6), blanc)
    t.aplat(14, 7, 11, 2, blanc)
    t.peint(t.poly((7, -5), (13, 0), (7, 5)), blanc)
    t.aplat(2, 13, 30, 1, '1e4a30')
    return t


def nom_station():
    t = Toile('ds_metro_sign_name')
    t.bloc(1, 1, 70, 16, '21406e', TRAIT, 'd9d2bd')
    t.bloc(3, 3, 66, 12, '21406e', '21406e')
    t.mot(9, 4, 'HOPITAL', 'e4ead8', 2)
    for x in (4, 66):
        t.aplat(x, 8, 2, 2, ACIER[4])
    t.taches(t.opaque() & (t.px[..., 2] > 90) & (t.px[..., 0] < 60), ROUILLE[0], 3, 5)
    return t


def nom_saint_paul():
    """La station du quartier, meme plaque emaillee (la ligne : Saint-Paul, Hopital, Base)."""
    t = Toile('ds_metro_sign_saintpaul')
    t.bloc(1, 1, 70, 16, '21406e', TRAIT, 'd9d2bd')
    t.bloc(3, 3, 66, 12, '21406e', '21406e')
    t.mot(9, 4, 'ST PAUL', 'e4ead8', 2)
    for x in (4, 66):
        t.aplat(x, 8, 2, 2, ACIER[4])
    t.taches(t.opaque() & (t.px[..., 2] > 90) & (t.px[..., 0] < 60), ROUILLE[0], 3, 5)
    return t


def totem():
    """Le M de la bouche de métro, sur son mât, vu de dessus."""
    t = Toile('ds_metro_totem')
    t.point(15, 15, 14, TRAIT)
    t.point(15, 15, 13, ACIER[3])
    t.point(15, 15, 11, NOIR)
    t.point(15, 15, 10, '9e2f2a')
    t.point(14, 13, 7, 'b9423a')
    t.mot(11, 8, 'M', 'ece6d2', 3)
    return t


def valise(n):
    nom = 'ds_metro_suitcase_%d' % n
    t = Toile(nom)
    if n == 1:          # cuir, deux sangles
        t.bloc(1, 3, 20, 13, '7a4e2e', TRAIT, '9a6a40')
        for x in (5, 15):
            t.aplat(x, 4, 2, 11, '4a2c1c')
            t.aplat(x, 9, 2, 2, 'c5aa6b')
        t.bloc(8, 1, 7, 3, '4a2c1c', NOIR)
    elif n == 2:        # à roulettes, poignée tirée
        t.bloc(4, 1, 8, 6, ACIER[1], TRAIT)
        t.aplat(6, 3, 4, 4, NOIR)
        t.bloc(1, 5, 14, 17, '2f5578', TRAIT, '41729a')
        for x in (4, 7, 10):
            t.aplat(x, 8, 1, 11, '27435c')
        for x in (2, 11):
            t.aplat(x, 22, 3, 2, NOIR)
    else:               # éventrée : couvercle renversé, linge répandu
        t.bloc(2, 1, 24, 12, '6d3430', TRAIT, '8a4a40')
        t.bloc(4, 3, 20, 8, '3a2222', NOIR)
        t.bloc(2, 12, 24, 13, '6d3430', TRAIT, '8a4a40')
        t.bloc(4, 14, 20, 9, BACHE[3], NOIR)
        t.aplat(5, 15, 8, 6, '41729a')
        t.aplat(14, 16, 9, 5, BACHE[4])
        for (x, y, c) in ((27, 17, BACHE[4]), (21, 24, '41729a'), (8, 25, 'b9423a')):
            t.bloc(x, y, 6, 5, c, TRAIT)
        t.aplat(12, 13, 2, 2, 'c5aa6b')
    return t


def barricade():
    """Bancs renversés, tôle et bagages entassés en travers du quai ; des barbelés par-dessus."""
    t = Toile('ds_metro_barricade')
    t.bloc(2, 8, 62, 18, ACIER[1], NOIR, ACIER[2])
    for x, y, a, ton in ((17, 12, -8, '7a5a34'), (47, 21, 6, '8c6a3e'), (33, 16, 14, '6a4c2c')):
        t.repere(x - 33, y - 17, a)
        t.plaque(t.rect(-16, -5, 16, 5), ton, TRAIT)
        for k in (-2, 2):
            t.peint(t.rect(-15, k, 15, k + 1), '4a3420')
        for k in (-12, 10):
            t.peint(t.rect(k, -7, k + 3, 7), ACIER[0])
    t.repere(-16, 7, 22)
    t.plaque(t.rect(-9, -6, 9, 6), '2f5578', TRAIT, '41729a')
    t.repere(17, -6, -18)
    t.plaque(t.rect(-8, -6, 8, 6), '7a4e2e', TRAIT, '9a6a40')
    t.repere(24, 6, 35)
    t.plaque(t.rect(-7, -7, 7, 7), 'c5832c', TRAIT, 'd8a32a')
    t.peint(t.rect(-6, -1, 6, 2), NOIR)
    t.repere()
    for x in range(-31, 26, 12):                                 # barbelés : un zigzag et ses pointes
        t.peint(t.ligne(x, -10, x + 6, -4, 1), ACIER[3])
        t.peint(t.ligne(x + 6, -4, x + 12, -10, 1), ACIER[3])
        t.aplat(x + 39, 13, 2, 2, ACIER[4])
    return t


def rail():
    """Une traverse de bois et ses deux files d'acier ; posé tous les 48 px sur le ballast du jeu."""
    t = Toile('ds_metro_rail')
    t.bloc(1, 17, 78, 14, '3c2a1e', NOIR, '4c3626')
    for y in (22, 26):
        t.aplat(4, y, 72, 1, '2e2018')
    for x in (16, 59):
        t.aplat(x - 2, 0, 9, 48, NOIR)
        t.bloc(x - 4, 19, 13, 10, ROUILLE[0], NOIR)
        for k in (x - 2, x + 6):
            t.aplat(k, 23, 1, 2, ACIER[3])
        t.aplat(x - 1, 0, 7, 48, ROUILLE[0])
        t.aplat(x, 0, 5, 48, ACIER[1])
        t.aplat(x + 1, 0, 3, 48, ACIER[2])
        t.aplat(x + 2, 0, 1, 48, ACIER[3])
    return t


# Portes latérales et soufflets de la rame, en pixels de l'image : la carte en tire ses collisions.
PORTES = (36, 140, 244)          # y du haut de chaque porte, des deux côtés
PORTE = 40               # plus large que le corps du joueur (32 px)
PASSAGE = (28, 68)               # x du passage aux deux bouts


def rame_ouverte():
    """Voiture écorchée de son toit, comme les pièces du jeu : parois, banquettes, barres, allée."""
    t = Toile('ds_metro_car')
    t.bloc(1, 1, 94, 318, '6f7276', TRAIT)
    t.aplat(32, 3, 32, 314, '5d6064')
    for y in range(6, 316, 6):
        t.aplat(35, y, 26, 1, '50535a')
    t.taches(t.opaque() & (t.px[..., 0] == 0x6f), '63666a', 26, 45)
    for x in (2, 87):                                            # parois, leurs vitres et leurs portes
        t.bloc(x - 1, 1, 9, 318, 'b9bcb4', TRAIT, 'd3d4c8')
        t.aplat(x + (5 if x < 40 else 0), 3, 2, 314, '9e2f2a')
        for y0, y1 in ((6, 32), (80, 136), (184, 240), (288, 314)):
            for y in range(y0, y1 - 14, 24):
                t.bloc(x + 1, y + 2, 4, 18, VITRE[1], NOIR)
                t.aplat(x + 2, y + 4, 1, 8, VITRE[2])
    for y in PORTES:
        for x, dehors in ((0, True), (87, False)):
            t.aplat(x, y, 9, PORTE, '6f7276')
            t.aplat(x if dehors else x + 7, y, 2, PORTE, '8a7a3a')
            for v in (y - 3, y + PORTE):
                t.bloc(x + 1, v, 8, 4, ACIER[1], NOIR)
    for y0, y1 in ((8, 30), (82, 136), (186, 240), (290, 312)):  # banquettes
        for x, dos in ((9, 9), (73, 83)):
            t.bloc(x, y0, 14, y1 - y0, '2f5578', TRAIT)
            t.aplat(dos, y0 + 1, 4, y1 - y0 - 2, '27435c')
            for y in range(y0 + 1, y1 - 8, 13):
                t.bloc(x + (4 if x < 40 else 1), y, 9, 12, '41729a', '27435c', '4f86ad')
    for y in (50, 70, 154, 172, 258, 276):                       # barres
        for x in (28, 68):
            t.point(x, y, 3, TRAIT)
            t.point(x, y, 2, ACIER[4])
    for x in (1, PASSAGE[1]):                                    # cloisons des soufflets
        for y in (1, 312):
            t.bloc(x, y, 95 - PASSAGE[1], 7, 'b9bcb4', TRAIT, 'd3d4c8')
    for y in (1, 312):
        t.aplat(PASSAGE[0], y, PASSAGE[1] - PASSAGE[0], 7, '3a3c40')
        for x in range(PASSAGE[0] + 3, PASSAGE[1] - 2, 5):
            t.aplat(x, y + 1, 2, 5, NOIR)
    # traînée de sang vers une porte, un verre éclaté
    for x, y, r in ((52, 208, 6), (56, 217, 4), (62, 224, 5), (69, 228, 3), (77, 231, 4), (84, 232, 3)):
        t.point(x, y, r, '5a1c18')
        t.point(x - 1, y - 1, r * .55, '75261f')
    for x, y in ((36, 96), (40, 101), (33, 104), (44, 94), (39, 110), (58, 120), (61, 113)):
        t.aplat(x, y, 2, 1, 'b8c8c6')
    return t


def rame_fermee():
    """La voiture de queue, toit fermé : climatiseurs, trappes, rouille ; une face avant et ses feux."""
    t = Toile('ds_metro_car_roof')
    t.peint(t.poly((-47, -140), (-36, -158), (36, -158), (47, -140), (47, 159), (-47, 159)), TRAIT)
    t.peint(t.poly((-46, -139), (-35, -157), (35, -157), (46, -139), (46, 158), (-46, 158)), 'b9bcb4')
    t.bloc(7, 22, 82, 294, '8e918c', TRAIT, 'a6a9a2')
    for x in (3, 90):
        t.aplat(x, 24, 3, 290, '9e2f2a')
    t.bloc(10, 6, 76, 14, VITRE[0], NOIR, VITRE[1])
    t.aplat(47, 7, 2, 12, NOIR)
    for x in (14, 74):
        t.bloc(x, 2, 8, 4, 'd8c97a', TRAIT)
    for x in (22, 71):
        t.aplat(x, 24, 3, 290, '75786f')
    for y in (40, 132, 224):
        t.bloc(27, y, 42, 54, ACIER[2], TRAIT, ACIER[3])
        for v in range(y + 6, y + 48, 5):
            t.aplat(32, v, 32, 2, ACIER[0])
    for y in (108, 200, 294):
        t.point(48, y, 9, TRAIT)
        t.point(48, y, 8, ACIER[3])
        t.point(48, y, 5, ACIER[1])
        t.aplat(42, y, 12, 1, NOIR)
    toit = t.opaque() & (t.px[..., 0] == 0x8e)
    t.taches(toit, '75786f', 40, 50)
    t.taches(toit, ROUILLE[0], 9, 24, ROUILLE[1])
    return t


def images():
    """{nom: image}, dans l'ordre de TAILLES."""
    faits = [tourniquet(False), tourniquet(True), plan(), sortie(), nom_station(), nom_saint_paul(), totem(),
             valise(1), valise(2), valise(3), barricade(), rail(), rame_ouverte(), rame_fermee()]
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
        feuille.paste(faites[nom], (x, y))
    return feuille, ''.join('%s = %d %d %d %d\n' % (nom, *places[nom]) for nom in TAILLES)


def main():
    dossier = sys.argv[1] if len(sys.argv) > 1 else art.SORTIE
    os.makedirs(dossier, exist_ok=True)
    feuille, texte = planche()
    feuille.save(os.path.join(dossier, 'ds_metro.png'), optimize=True)
    with open(os.path.join(dossier, 'ds_metro.txt'), 'w', encoding='utf-8', newline='\n') as f:
        f.write(texte)
    print('ds_metro : %d images, %dx%d' % (len(TAILLES), *feuille.size))


if __name__ == '__main__':
    main()
