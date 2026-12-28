#!/usr/bin/env python3
"""DEAD SIGNAL : restes des portes cassées (scripts/broken_doors.lua), vus de dessus.

Produit files/textures/world/ds_doors.png et .txt. Dessin original, entièrement calculé ici :
aucun pixel du jeu n'est lu ni copié. Dans la continuité du jeu : un battant fait 48x8 px,
aplats, contour sombre d'un pixel, aucune transparence partielle. Les cassures montrent la
matière claire, pour rester lisibles de nuit et en vision nocturne.

Usage : generate_broken_doors.py [dossier de sortie]
"""
import os
import random
import sys

from PIL import Image, ImageDraw

MOD = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
SORTIE = os.path.join(MOD, 'files', 'textures', 'world')


def rvb(code):
    return tuple(int(code[i:i + 2], 16) for i in (0, 2, 4)) + (255,)


# trait, ombre, corps, reflet, cassure
MATIERES = {
    'wood': tuple(map(rvb, ('2b1c29', '7d4223', 'b48d53', 'd2ab70', 'f0d8a8'))),
    'office': tuple(map(rvb, ('0e0d11', '42495a', '6a7279', '8f949c', 'd9d4c4'))),
    'metal': tuple(map(rvb, ('2b1c29', '475557', '649898', '94c4c3', 'dceeed'))),
}
NOMS = ('leaf', 'stub', 'half', 'jamb', 'splinters_1', 'splinters_2')
VIDE = (0, 0, 0, 0)


def battant(alea, ton, largeur, casse_gauche, casse_droite):
    """Morceau de battant de 8 px d'épaisseur (10 avec les échardes)."""
    trait, ombre, corps, reflet, clair = ton
    im = Image.new('RGBA', (largeur, 10), VIDE)
    px = im.load()
    bords = []
    for y in range(1, 9):
        debut = alea.choice((0, 1, 3, 4, 6)) if casse_gauche else 0
        fin = largeur - (alea.choice((0, 1, 3, 4, 6)) if casse_droite else 0)
        bords.append((debut, fin))
        for x in range(debut, fin):
            px[x, y] = trait if y in (1, 8) else reflet if y == 3 else ombre if y == 7 else corps
        px[debut, y] = clair if casse_gauche else trait
        px[fin - 1, y] = clair if casse_droite else trait
        if casse_gauche:
            px[min(debut + 1, fin - 1), y] = clair if y % 2 else ombre
        if casse_droite:
            px[max(fin - 2, debut), y] = clair if y % 2 == 0 else ombre
    # Rainures, comme les lames des portes du jeu.
    for x in range(8, largeur - 6, 8):
        px[x, 2] = px[x, 7] = ombre
    return im


def fissure(alea, im, ton, x):
    trait, clair = ton[0], ton[4]
    px = im.load()
    for y in range(1, 9):
        px[x, y] = trait
        px[x + 1, y] = clair
        x += alea.choice((-1, 0, 1, 1))


def poignee(im, x):
    d = ImageDraw.Draw(im)
    d.rectangle((x, 3, x + 2, 6), fill=rvb('34363a'))
    d.point((x + 1, 4), fill=rvb('b8c0c0'))


def echardes(alea, ton, nombre, largeur, hauteur):
    """Éclats épars : petits traits clairs ou sombres, doublés d'une ombre."""
    trait, ombre, corps, reflet, clair = ton
    im = Image.new('RGBA', (largeur, hauteur), VIDE)
    d = ImageDraw.Draw(im)
    for _ in range(nombre):
        # serrées au milieu, rares au bord
        x = int(alea.triangular(1, largeur - 7, largeur / 2))
        y = int(alea.triangular(1, hauteur - 5, hauteur / 2))
        dx, dy = alea.choice(((2, 0), (3, 1), (4, -1), (5, 1), (1, 2), (2, -2), (0, 3)))
        y = max(2, y)
        d.line((x, y + 1, x + dx, y + dy + 1), fill=trait)
        d.line((x, y, x + dx, y + dy), fill=alea.choice((corps, reflet, clair, clair)))
    for _ in range(nombre):
        d.point((alea.randrange(largeur), alea.randrange(hauteur)), fill=alea.choice((ombre, clair)))
    return im


def chambranle(alea, ton):
    """Sur le seuil : les gonds arrachés et le bois du cadre à vif, aux deux bouts."""
    trait, ombre, corps, reflet, clair = ton
    im = Image.new('RGBA', (48, 14), VIDE)
    d = ImageDraw.Draw(im)
    # côté charnière : deux gonds tordus
    for y in (3, 9):
        d.rectangle((0, y, 4, y + 2), fill=trait)
        d.line((1, y + 1, 3, y + 1), fill=rvb('b8c0c0'))
    # des deux côtés : moignons de battant restés dans le cadre
    for x0, sens, long in ((0, 1, 6), (47, -1, 5)):
        for y in range(4, 10):
            fin = x0 + sens * alea.randrange(1, long)
            d.line((x0, y, fin, y), fill=trait if y in (4, 9) else corps)
            d.point((fin, y), fill=clair)
    for _ in range(14):
        x, y = alea.randrange(6, 42), alea.randrange(2, 12)
        d.line((x, y, x + alea.randrange(2), y), fill=alea.choice((ombre, clair, corps)))
    return im


def image(matiere, nom):
    alea = random.Random(matiere + nom)
    ton = MATIERES[matiere]
    if nom == 'leaf':
        im = battant(alea, ton, 48, True, False)
        fissure(alea, im, ton, 15)
        fissure(alea, im, ton, 31)
        poignee(im, 40)
        return im
    if nom == 'stub':
        return battant(alea, ton, 22, False, True)
    if nom == 'half':
        im = battant(alea, ton, 27, True, False)
        poignee(im, 20)
        return im
    if nom == 'jamb':
        return chambranle(alea, ton)
    if nom == 'splinters_1':
        return echardes(alea, ton, 14, 34, 18)
    return echardes(alea, ton, 24, 46, 24)


def planche():
    """(image, texte) : une colonne par matière, 1 px d'écart."""
    images = {m: [image(m, n) for n in NOMS] for m in MATIERES}
    colonne = max(i.width for i in images['wood']) + 2
    hauteur = sum(i.height + 2 for i in images['wood']) + 1
    feuille = Image.new('RGBA', (colonne * len(MATIERES) + 1, hauteur), VIDE)
    lignes = []
    for c, matiere in enumerate(MATIERES):
        y = 1
        for nom, im in zip(NOMS, images[matiere]):
            x = 1 + c * colonne
            feuille.paste(im, (x, y))
            lignes.append('ds_door_%s_%s = %d %d %d %d\n' % (matiere, nom, x, y, im.width, im.height))
            y += im.height + 2
    return feuille, ''.join(lignes)


def main():
    dossier = sys.argv[1] if len(sys.argv) > 1 else SORTIE
    os.makedirs(dossier, exist_ok=True)
    feuille, texte = planche()
    feuille.save(os.path.join(dossier, 'ds_doors.png'), optimize=True)
    with open(os.path.join(dossier, 'ds_doors.txt'), 'w', encoding='utf-8', newline='\n') as f:
        f.write(texte)
    print('ds_doors : %d images, %dx%d' % (len(texte.splitlines()), *feuille.size))


if __name__ == '__main__':
    main()
