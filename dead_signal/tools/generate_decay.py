#!/usr/bin/env python3
"""DEAD SIGNAL : décalques d'abandon (scripts/decay.lua) : herbes, lierre, mousse, racines,
moisissures, humidité, peinture écaillée, fissures, salissures, sang séché, humeurs vertes
des infectés, huile et gravats.

Produit files/textures/world/ds_decay.png et .txt (alpha tout ou rien). Dessin original, entièrement calculé ici :
aucun pixel du jeu n'est lu ni copié. Vue de dessus, aplats ; les voiles (humidité, crasse)
sont rendus translucides par le jeu pour laisser lire le sol. Dans les images « de pied de mur » (lierre,
racines), le mur est en haut.

Usage : generate_decay.py [dossier de sortie]
"""
import math
import os
import random
import sys

from PIL import Image

MOD = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
SORTIE = os.path.join(MOD, 'files', 'textures', 'world')
LARGEUR = 256

VERTS = ((34, 48, 24), (52, 72, 32), (72, 96, 40), (98, 118, 52))
SEC = ((74, 62, 30), (112, 98, 46), (142, 126, 62))
BRUNS = ((34, 24, 16), (60, 42, 26), (84, 60, 36))
MOISI = ((16, 24, 18), (30, 44, 30), (52, 68, 42), (86, 100, 66))


def toile(l, h):
    return Image.new('RGBA', (l, h), (0, 0, 0, 0))


def point(im, x, y, couleur, a=255):
    """Pose un pixel ; hors image, rien. Une couleur translucide ne recouvre pas plus opaque."""
    x, y = int(round(x)), int(round(y))
    if 0 <= x < im.width and 0 <= y < im.height and a >= im.getpixel((x, y))[3]:
        im.putpixel((x, y), couleur + (a,))


def trait(im, alea, x, y, angle, long, couleurs, tremble=0.3, a=255):
    for i in range(long):
        point(im, x, y, couleurs[min(len(couleurs) - 1, i * len(couleurs) // max(1, long))], a)
        angle += alea.uniform(-tremble, tremble)
        x, y = x + math.cos(angle), y + math.sin(angle)
    return x, y


def feuille_de(im, x, y, couleurs):
    """Petite feuille de 3x3 : bord sombre, nervure claire."""
    for u, v in ((0, -1), (-1, 0), (1, 0), (0, 1)):
        point(im, x + u, y + v, couleurs[1])
    point(im, x + 1, y + 1, couleurs[0])
    point(im, x, y, couleurs[2])


def tache(im, alea, cx, cy, rayon, couleur, a, relief=1.0):
    """Tache aux bords irréguliers."""
    ondes = [(alea.randrange(2, 7), alea.uniform(0, 6.3), alea.uniform(.05, .18) * relief) for _ in range(3)]
    for y in range(im.height):
        for x in range(im.width):
            t = math.atan2(y - cy, x - cx)
            r = rayon * (1 + sum(k * math.sin(n * t + p) for n, p, k in ondes))
            if math.hypot(x - cx, y - cy) <= r:
                point(im, x, y, couleur, a)


def touffe(alea, l, brins, secs):
    im = toile(l, l)
    c = l / 2
    for i in range(brins):
        angle = 6.283 * i / brins + alea.uniform(-.4, .4)
        tons = SEC if alea.random() < secs else VERTS
        trait(im, alea, c + alea.uniform(-1.5, 1.5), c + alea.uniform(-1.5, 1.5), angle,
              alea.randrange(l // 4, l // 2), tons, .25)
    point(im, c, c, VERTS[0])
    return im


def broussaille(alea):
    im = toile(32, 32)
    for _ in range(9):
        petite = touffe(alea, 16, 11, .25)
        im.alpha_composite(petite, (alea.randrange(2, 15), alea.randrange(2, 15)))
    for _ in range(14):
        feuille_de(im, alea.randrange(6, 26), alea.randrange(6, 26), VERTS[1:])
    return im


def mousse(alea, l):
    im = toile(l, l)
    for _ in range(4):
        cx, cy = alea.uniform(l * .3, l * .7), alea.uniform(l * .3, l * .7)
        tache(im, alea, cx, cy, l * alea.uniform(.12, .22), VERTS[1], 120)
    pleins = [(x, y) for y in range(l) for x in range(l) if im.getpixel((x, y))[3]]
    for x, y in alea.sample(pleins, len(pleins) // 3):
        point(im, x, y, alea.choice((VERTS[0], VERTS[2], VERTS[2], VERTS[3])), alea.choice((170, 220)))
    for _ in range(l):
        point(im, alea.gauss(l / 2, l / 5), alea.gauss(l / 2, l / 5), VERTS[2], 180)
    return im


def racines(alea):
    im = toile(48, 16)
    for _ in range(3):
        x = alea.uniform(8, 40)
        for sens in (0, math.pi):
            bx, by = trait(im, alea, x, 1, sens + (.25 if sens == 0 else -.25), alea.randrange(12, 22),
                           (BRUNS[1], BRUNS[1], BRUNS[0]), .22)
            trait(im, alea, bx, by, math.pi / 2, alea.randrange(2, 6), BRUNS[:1], .5)
        x2 = x
        for y in range(3):
            point(im, x2, y, BRUNS[2])
            point(im, x2 + 1, y, BRUNS[0])
    return im


def lierre(alea):
    im = toile(32, 16)
    for _ in range(5):
        x, y = alea.uniform(3, 29), 0.0
        angle = math.pi / 2 + alea.uniform(-1.1, 1.1)
        for i in range(alea.randrange(5, 14)):
            point(im, x, y, BRUNS[1])
            if i % 3 == 1:
                feuille_de(im, x + alea.choice((-2, 2)), y + alea.choice((-1, 0, 1)), VERTS[:3])
            angle += alea.uniform(-.5, .5)
            x, y = x + math.cos(angle), y + abs(math.sin(angle)) * .8
    for _ in range(16):
        feuille_de(im, alea.randrange(2, 30), int(abs(alea.gauss(1, 2.5))), VERTS[1:])
    return im


def feuilles_mortes(alea):
    im = toile(16, 16)
    for _ in range(6):
        feuille_de(im, alea.randrange(2, 14), alea.randrange(2, 14),
                   alea.choice((SEC, BRUNS, (BRUNS[1], (108, 70, 30), (140, 96, 40)))))
    return im


def moisissure(alea, l):
    """Auréole verdâtre et colonies noires, plus denses vers le centre."""
    im = toile(l, l)
    tache(im, alea, l / 2, l / 2, l * .3, MOISI[2], 55)
    for _ in range(l * 2):
        x, y = alea.gauss(l / 2, l / 6), alea.gauss(l / 2, l / 6)
        ton, a = alea.choice(((MOISI[0], 215), (MOISI[1], 190), (MOISI[2], 170), (MOISI[3], 165)))
        point(im, x, y, ton, a)
        if alea.random() < .25:
            for u, v in ((1, 0), (0, 1), (1, 1)):
                point(im, x + u, y + v, ton, a)
    return im


def humidite(alea):
    """Voile brun à liseré plus sombre : la marque d'une flaque qui a séché."""
    im = toile(48, 48)
    graine = alea.random()
    tache(im, random.Random(graine), 24, 24, 18, (58, 44, 24), 72, .45)
    bord = [(x, y) for y in range(48) for x in range(48) if im.getpixel((x, y))[3]
            and any(not (0 <= x + u < 48 and 0 <= y + v < 48 and im.getpixel((x + u, y + v))[3])
                    for u, v in ((1, 0), (-1, 0), (0, 1), (0, -1)))]
    voile = toile(48, 48)
    tache(voile, alea, 22, 26, 10, (38, 30, 18), 58, .6)
    im.alpha_composite(voile)
    for x, y in bord:
        im.putpixel((x, y), (48, 34, 18, 105))
    return im


def crasse(alea):
    """Usure : mouchetis sombre, sans bord lisible."""
    im = toile(48, 48)
    for _ in range(3):
        tache(im, alea, alea.uniform(16, 32), alea.uniform(16, 32), alea.uniform(7, 12), (28, 22, 14), 38)
    for _ in range(170):
        x, y = alea.gauss(24, 9), alea.gauss(24, 9)
        if math.hypot(x - 24, y - 24) < 22:
            point(im, x, y, alea.choice(((22, 18, 12), (44, 34, 22))), alea.choice((80, 120)))
    return im


def fissure(alea):
    im = toile(32, 32)
    angle = alea.uniform(0, 6.3)
    for sens in (angle, angle + math.pi + alea.uniform(-.6, .6)):
        x, y = 16, 16
        for _ in range(alea.randrange(2, 4)):
            sens += alea.uniform(-.8, .8)
            x, y = trait(im, alea, x, y, sens, alea.randrange(4, 8), ((14, 12, 10),), .35, 170)
            if alea.random() < .6:
                trait(im, alea, x, y, sens + alea.choice((-1.2, 1.2)), alea.randrange(3, 7),
                      ((20, 18, 14),), .4, 120)
    return im


def ecailles(alea):
    """Éclats de peinture et de plâtre tombés : clairs, avec leur ombre d'un pixel."""
    im = toile(16, 16)
    teintes = ((172, 166, 146), (146, 150, 134), (188, 178, 150))
    teinte = alea.choice(teintes)
    for _ in range(7):
        x, y = alea.randrange(1, 12), alea.randrange(1, 12)
        forme = alea.choice((((0, 0), (1, 0), (0, 1)), ((0, 0), (1, 0), (2, 0), (1, 1)),
                             ((0, 0), (1, 1)), ((0, 0),)))
        for u, v in forme:
            point(im, x + u + 1, y + v + 1, (30, 26, 20), 140)
        for u, v in forme:
            point(im, x + u, y + v, teinte, 230)
    return im


SANG = ((62, 12, 8), (92, 18, 10), (122, 30, 16))
HUMEUR = ((38, 62, 14), (70, 108, 22), (112, 152, 38))


def eclaboussure(alea, tons):
    """Flaque séchée au bord sombre, gouttes projetées tout autour (sang, humeurs vertes)."""
    im = toile(32, 32)
    cx, cy = alea.uniform(13, 19), alea.uniform(13, 19)
    for _ in range(3):
        x, y = cx + alea.uniform(-4, 4), cy + alea.uniform(-4, 4)
        r = alea.uniform(3, 6)
        tache(im, alea, x, y, r + 1, tons[0], 255, 1.6)
        tache(im, alea, x, y, r - 1, tons[1], 255, 1.6)
    for _ in range(45):
        angle, loin = alea.uniform(0, 6.3), alea.uniform(6, 15)
        x, y = cx + math.cos(angle) * loin, cy + math.sin(angle) * loin
        ton = alea.choice(tons)
        point(im, x, y, ton)
        if loin < 11:
            point(im, x - math.cos(angle), y - math.sin(angle), ton)
            point(im, x + 1, y, ton)
    for _ in range(10):
        point(im, alea.gauss(cx, 2), alea.gauss(cy, 2), tons[2])
    return im


def trainee(alea):
    """Traînée d'un corps qu'on a tiré."""
    im = toile(48, 16)
    for bande in range(5):
        y = 4 + bande * 2 + alea.uniform(-1, 1)
        x = alea.uniform(1, 10)
        while x < alea.uniform(30, 46):
            if alea.random() < .85:
                point(im, x, y, alea.choice(SANG[:2]))
                if bande in (1, 2):
                    point(im, x, y + 1, SANG[1])
            x += 1
            y += alea.uniform(-.25, .25)
    tache(im, alea, 7, 8, 4, SANG[0], 255, 1.4)
    return im


def huile(alea):
    im = toile(48, 48)
    tache(im, alea, 24, 24, 15, (24, 20, 16), 255, 1.3)
    tache(im, alea, 22, 25, 9, (10, 9, 8), 255, 1.2)
    for _ in range(60):
        x, y = alea.gauss(24, 11), alea.gauss(24, 11)
        point(im, x, y, (16, 13, 10))
    for _ in range(10):
        point(im, alea.gauss(20, 3), alea.gauss(20, 3), (64, 70, 74))
    return im


def gravats(alea):
    """Éclats de plâtre, de brique et de bois, chacun avec son ombre."""
    im = toile(16, 16)
    for _ in range(9):
        x, y = alea.randrange(2, 13), alea.randrange(2, 13)
        ton = alea.choice(((150, 140, 120), (112, 100, 84), (128, 70, 46), (104, 76, 44)))
        forme = alea.choice((((0, 0), (1, 0), (0, 1), (1, 1)), ((0, 0), (1, 0)), ((0, 0),)))
        for u, v in forme:
            point(im, x + u + 1, y + v + 1, (18, 14, 10))
        for u, v in forme:
            point(im, x + u, y + v, ton)
    return im


def mur(alea, genre):
    """16x16 posé sur la case d'un mur : des touches, le mur reste lisible dessous."""
    im = toile(16, 16)
    if genre == 'ivy':
        x, y, angle = alea.uniform(1, 15), alea.uniform(1, 15), alea.uniform(0, 6.3)
        for i in range(14):
            point(im, x, y, BRUNS[1])
            if i % 2 == 0:
                feuille_de(im, x + alea.choice((-1, 1)), y + alea.choice((-1, 1)), VERTS[:3])
            angle += alea.uniform(-.6, .6)
            x, y = (x + math.cos(angle)) % 16, (y + math.sin(angle)) % 16
    elif genre == 'moss':
        for _ in range(3):
            tache(im, alea, alea.uniform(3, 13), alea.uniform(3, 13), alea.uniform(1.5, 3.5), VERTS[1], 190)
        for _ in range(16):
            x, y = alea.randrange(16), alea.randrange(16)
            if im.getpixel((x, y))[3]:
                point(im, x, y, alea.choice(VERTS[2:]), 220)
    elif genre == 'mould':
        for _ in range(3):
            cx, cy = alea.uniform(3, 13), alea.uniform(3, 13)
            for _ in range(12):
                point(im, alea.gauss(cx, 1.6), alea.gauss(cy, 1.6), alea.choice(MOISI[:3]), 200)
    else:  # peinture écaillée : le plâtre apparaît, ourlé d'ombre
        cx, cy = alea.uniform(4, 12), alea.uniform(4, 12)
        tache(im, alea, cx + 1, cy + 1, 3.5, (32, 26, 20), 170)
        tache(im, alea, cx, cy, 3, (160, 150, 128), 235)
        for _ in range(8):
            point(im, alea.gauss(cx, 3), alea.gauss(cy, 3), (178, 170, 148), 220)
    return im


# (famille, variantes, dessin) : scripts/decay.lua compte sur ces noms et ces nombres.
FAMILLES = (
    ('tuft', 6, lambda a, i: touffe(a, 16, 9 + i, .15 if i < 4 else .8)),
    ('weeds', 3, lambda a, i: broussaille(a)),
    ('moss', 4, lambda a, i: mousse(a, 32)),
    ('root', 3, lambda a, i: racines(a)),
    ('ivy', 4, lambda a, i: lierre(a)),
    ('leaf', 3, lambda a, i: feuilles_mortes(a)),
    ('mould', 4, lambda a, i: moisissure(a, 32)),
    ('damp', 3, lambda a, i: humidite(a)),
    ('grime', 3, lambda a, i: crasse(a)),
    ('crack', 4, lambda a, i: fissure(a)),
    ('peel', 3, lambda a, i: ecailles(a)),
    ('wallivy', 3, lambda a, i: mur(a, 'ivy')),
    ('wallmoss', 3, lambda a, i: mur(a, 'moss')),
    ('wallmould', 3, lambda a, i: mur(a, 'mould')),
    ('wallpeel', 3, lambda a, i: mur(a, 'peel')),
    ('blood', 3, lambda a, i: eclaboussure(a, SANG)),
    ('ooze', 3, lambda a, i: eclaboussure(a, HUMEUR)),
    ('smear', 2, lambda a, i: trainee(a)),
    ('oil', 2, lambda a, i: huile(a)),
    ('rubble', 3, lambda a, i: gravats(a)),
)


def net(im, trame):
    """Alpha tout ou rien, comme les autres planches (tools/validate_assets.py), et un pixel
    vide tout autour. La transparence des voiles vient du jeu (decay.ALPHA) ; `trame` ajoure
    en damier les halos clairs de la mousse et du moisi."""
    fini = toile(*im.size)
    for y in range(1, im.height - 1):
        for x in range(1, im.width - 1):
            r, v, b, a = im.getpixel((x, y))
            if a and not (trame and a < 130 and (x + y) % 2):
                fini.putpixel((x, y), (r, v, b, 255))
    return fini


def images():
    """{ nom : image }, dans l'ordre de la planche."""
    return {'ds_%s_%d' % (famille, i + 1): net(dessin(random.Random('%s%d' % (famille, i)), i),
                                           famille in ('moss', 'mould'))
            for famille, n, dessin in FAMILLES for i in range(n)}


def planche():
    """(image, texte) : images rangées en bandes, 1 px d'écart."""
    places, x, y, haut = [], 1, 1, 0
    for nom, im in images().items():
        if x + im.width + 1 > LARGEUR:
            x, y, haut = 1, y + haut + 1, 0
        places.append((nom, im, x, y))
        x, haut = x + im.width + 1, max(haut, im.height)
    feuille = toile(LARGEUR, y + haut + 1)
    for _, im, x, y in places:
        feuille.paste(im, (x, y))
    texte = ''.join('%s = %d %d %d %d\n' % (nom, x, y, im.width, im.height) for nom, im, x, y in places)
    return feuille, texte


def main():
    dossier = sys.argv[1] if len(sys.argv) > 1 else SORTIE
    os.makedirs(dossier, exist_ok=True)
    feuille, texte = planche()
    feuille.save(os.path.join(dossier, 'ds_decay.png'), optimize=True)
    with open(os.path.join(dossier, 'ds_decay.txt'), 'w', encoding='utf-8', newline='\n') as f:
        f.write(texte)
    print('ds_decay : %d images, %dx%d' % (len(texte.splitlines()), *feuille.size))


if __name__ == '__main__':
    main()
