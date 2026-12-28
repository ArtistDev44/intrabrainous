#!/usr/bin/env python3
"""Planche « où sont les récompenses ? » (Ravitaillement éloigné) : trois propositions.
RIEN n'est installé. Décor : une vraie capture de QUARANTAINE (1080p, pixels 1:1) ; les
teintes « jour » et « nuit sans vision » sont simulées. Positions des caches et murs : ceux
du générateur de la carte (carte_quarantaine.py).

Usage : apercu_recompenses.py [SORTIE.png] [CAPTURE.png]"""
import glob
import io
import contextlib
import math
import os
import random
import sys

sys.dont_write_bytecode = True
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ICI = os.path.dirname(os.path.abspath(__file__))
REF = os.path.join(ICI, '..', '..', '_reference')
sys.path.insert(0, os.path.join(ICI, 'map_antidote'))
with contextlib.redirect_stdout(io.StringIO()):
    import carte_quarantaine as Q  # noqa: E402  (construit la carte en mémoire, n'écrit rien)

VERT, TEXTE, DIM = (128, 214, 140), (216, 212, 201), (140, 138, 130)
ROUGE, NOIR, FOND = (232, 52, 44), (8, 8, 10), (18, 20, 22)
CACHE_PX = (350, 315)          # la cache dans la vignette
VUE = (700, 480)
ORIGINE = (840, 590)           # coin de la vignette dans la capture


def police(n):
    return ImageFont.truetype(os.path.join(REF, 'game_extracted', 'fonts', 'Pixellari.ttf'), n)


def capture():
    if len(sys.argv) > 2:
        return Image.open(sys.argv[2]).convert('RGB')
    motif = os.path.expanduser('~/Images/Captures d*cran/*2026-12-26 16-43-59.png')
    return Image.open(glob.glob(motif)[0]).convert('RGB')


def teinte(im, mode):
    if mode == 'vision':
        return im.copy()
    lum = im.convert('L')
    if mode == 'jour':
        chaud = Image.merge('RGB', [lum.point(lambda v, k=k, b=b: min(255, int(v * k + b)))
                                    for k, b in ((1.16, 14), (1.02, 8), (.84, 4))])
        return Image.blend(chaud, im, .22)
    nuit = Image.merge('RGB', [lum.point(lambda v, k=k, b=b: int(v * k + b))
                               for k, b in ((.27, 4), (.30, 6), (.40, 16))])
    return nuit


def texte(d, xy, t, f, c=TEXTE, ancre='la'):
    d.fontmode = '1'
    d.text(xy, t, font=f, fill=c, stroke_width=2, stroke_fill=NOIR, anchor=ancre)


def carre(d, x, y, r, c=TEXTE, creux=False):
    d.rectangle([x - r - 2, y - r - 2, x + r + 2, y + r + 2], fill=NOIR)
    d.rectangle([x - r, y - r, x + r, y + r], fill=None if creux else c, outline=c)


def caisse(d, x, y, palier, u=1.0, vide=False, c=TEXTE):
    """Le symbole d'une cache : un carré plein, 1 à 3 points dessus selon sa valeur."""
    r = 4 * u
    carre(d, x, y, r, DIM if vide else c, creux=vide)
    if vide:
        return
    for i in range(palier):
        px = x + (i - (palier - 1) / 2) * 5 * u
        d.rectangle([px - 2 * u, y - r - 7 * u, px + 2 * u, y - r - 3 * u], fill=NOIR)
        d.rectangle([px - u, y - r - 6 * u, px + u, y - r - 4 * u], fill=c)


def losange(d, x, y, r, c):
    pts = [(x, y - r), (x + r, y), (x, y + r), (x - r, y), (x, y - r)]
    d.line(pts, fill=NOIR, width=5)
    d.line(pts, fill=c, width=2)


def point(d, x, y, r, c):
    d.ellipse([x - r - 1, y - r - 1, x + r + 1, y + r + 1], fill=NOIR)
    d.ellipse([x - r, y - r, x + r, y + r], fill=c)


# ---------------------------------------------------------------- A : mini-carte
RAYON = 45                     # cases de 16 px (config.minimap.radius)


def minimap(vue, mode, vides=()):
    cote, m = 237, 26
    half = cote / 2
    cache = min((c for c in Q.CACHES if c[0] == 2), key=lambda c: c[1])
    px, py = cache[1] + 14, cache[2] + 8                 # le joueur, en cases de 16 px
    echelle = half / RAYON
    murs = Image.new('L', (cote, cote))
    dm = ImageDraw.Draw(murs)
    ys, xs = Q.C.mur.nonzero()
    for y, x in zip(ys, xs):
        a, b = (x - px) * echelle + half, (y - py) * echelle + half
        if -3 < a < cote and -3 < b < cote:
            dm.rectangle([a, b, a + echelle - .3, b + echelle - .3], fill=150)
    fondu = Image.new('L', (cote, cote))
    df = ImageDraw.Draw(fondu)
    for i in range(int(half), 0, -1):
        v = 255 if i < half * .6 else int(255 * (half - i) / (half * .4))
        df.ellipse([half - i, half - i, half + i, half + i], fill=v)
    murs = ImageChops.multiply(murs, fondu)
    ombre = murs.filter(ImageFilter.MaxFilter(3))
    vue.paste(Image.new('RGB', (cote, cote), NOIR), (m, m), ombre.point(lambda v: v * 110 // 150))
    vue.paste(Image.new('RGB', (cote, cote), TEXTE), (m, m), murs)
    d = ImageDraw.Draw(vue)
    cx = cy = m + half
    r = random.Random(3)
    for _ in range(5):
        point(d, cx + r.uniform(-70, 40), cy + r.uniform(-90, 80), 3, ROUGE)
    point(d, cx, cy, 4.5, VERT)
    loin = []
    for i, (palier, x, y) in enumerate(Q.CACHES):
        dx, dy = (x - px) * echelle, (y - py) * echelle
        if math.hypot(dx, dy) <= half - 9:
            caisse(d, cx + dx, cy + dy, palier, vide=i in vides)
        elif palier == 3 and i not in vides:
            loin.append((math.hypot(dx, dy), dx, dy))
    if loin:                                             # la meilleure cache pleine la plus proche
        n, dx, dy = min(loin)
        caisse(d, cx + dx / n * half, cy + dy / n * half, 3)
    bx, by = (Q.DEPART[0] - px) * echelle, (Q.DEPART[1] - py) * echelle
    n = math.hypot(bx, by)
    if n > half - 5:
        d.rectangle([cx + bx / n * half - 5, cy + by / n * half - 5,
                     cx + bx / n * half + 5, cy + by / n * half + 5], outline=TEXTE, width=2)


# ---------------------------------------------------------------- B : bâton lumineux et fumée
def fumee(vue, mode, x, y, palier):
    force = {'jour': .85, 'nuit': .95, 'vision': 1.45}[mode]
    couleur = {'jour': (116, 224, 128), 'nuit': (110, 240, 140), 'vision': (236, 255, 232)}[mode]
    lueur = Image.new('L', vue.size)
    d = ImageDraw.Draw(lueur)
    for r in range(62, 4, -4):
        d.ellipse([x - r, y - r * .8, x + r, y + r * .8], fill=int(120 * (1 - r / 66) * force))
    vue.paste(Image.new('RGB', vue.size, couleur), (0, 0), lueur.filter(ImageFilter.GaussianBlur(5)))
    panache = Image.new('L', vue.size)
    d = ImageDraw.Draw(panache)
    r = random.Random(11)
    for i in range(70):
        t = i / 70
        cx = x + t * t * 130 + r.uniform(-4, 4) * (1 + t * 3)
        cy = y - t * 190 + r.uniform(-5, 5)
        s = 5 + t * 26
        d.ellipse([cx - s, cy - s, cx + s, cy + s], fill=int((105 - 80 * t) * force))
    vue.paste(Image.new('RGB', vue.size, couleur), (0, 0), panache.filter(ImageFilter.GaussianBlur(4)))
    d = ImageDraw.Draw(vue)
    for i in range(palier):                              # autant de bâtons que de valeur
        bx = x + (i - (palier - 1) / 2) * 11
        d.line([bx - 3, y + 24, bx + 4, y + 9], fill=NOIR, width=7)
        d.line([bx - 3, y + 24, bx + 4, y + 9], fill=couleur, width=4)
        d.line([bx - 1, y + 20, bx + 2, y + 13], fill=(255, 255, 255), width=2)


# ---------------------------------------------------------------- C : carte d'ensemble et cible
def reperage(vue):
    """Le seul élément à l'écran, carte fermée : la cible choisie, au bord, avec sa distance."""
    d = ImageDraw.Draw(vue)
    x, y = 648, 70                                       # direction de la cible (nord-est)
    a = math.atan2(y - VUE[1] / 2, x - VUE[0] / 2)

    def p(da, r):
        return x + math.cos(a + da) * r, y + math.sin(a + da) * r
    d.polygon([p(0, 17), p(2.5, 15), p(-2.5, 15)], fill=NOIR)
    d.polygon([p(0, 12), p(2.5, 10), p(-2.5, 10)], fill=VERT)
    caisse(d, x - 30, y + 14, 3, 1.3, c=VERT)
    texte(d, (x - 48, y + 14), '62 m', police(20), VERT, 'rm')


def carte(largeur, echelle_icone=1.6):
    h, w = Q.C.mur.shape
    k = largeur / w
    base = Image.new('RGB', (w, h), NOIR)
    px = base.load()
    for y in range(h):
        for x in range(w):
            if Q.C.mur[y, x]:
                px[x, y] = (184, 180, 168)
            elif Q.C.sol[y, x]:
                px[x, y] = (62, 64, 62)
    im = base.resize((largeur, int(h * k)), Image.NEAREST)
    d = ImageDraw.Draw(im)
    u = echelle_icone
    vides = {1, 4, 8}
    for i, (palier, x, y) in enumerate(Q.CACHES):
        caisse(d, x * k, y * k, palier, u, vide=i in vides)
    bx, by = Q.DEPART[0] * k, Q.DEPART[1] * k
    d.rectangle([bx - 9, by - 9, bx + 9, by + 9], outline=TEXTE, width=3)
    jx, jy = bx + 40, by - 8
    d.polygon([(jx + 14, jy), (jx - 9, jy - 9), (jx - 9, jy + 9)], fill=(120, 220, 255), outline=NOIR)
    cible = max((c for c in Q.CACHES if c[0] == 3), key=lambda c: c[1] - c[2])
    tx, ty = cible[1] * k, cible[2] * k
    d.ellipse([tx - 17, ty - 19, tx + 17, ty + 15], outline=VERT, width=3)
    caisse(d, tx, ty, 3, u, c=VERT)
    texte(d, (14, 10), "Vue d'ensemble", police(24))
    texte(d, (14, im.height - 28), 'M  Fermer      Clic : choisir la cible', police(18), DIM)
    return im


# ---------------------------------------------------------------- planche
def vignette(cap, mode, cas):
    x, y = ORIGINE
    vue = teinte(cap.crop((x, y, x + VUE[0], y + VUE[1])), mode)
    if cas == 'A':
        minimap(vue, mode)
    elif cas == 'B':
        fumee(vue, mode, *CACHE_PX, 2)
    elif cas == 'C':
        reperage(vue)
    return vue


def main():
    sortie = sys.argv[1] if len(sys.argv) > 1 else os.path.join(REF, 'apercu_recompenses.png')
    cap = capture()
    L, M = 3 * VUE[0] + 4 * 20, 20
    planche = Image.new('RGB', (L, 4200), FOND)
    d = ImageDraw.Draw(planche)
    y = M

    def titre(t, sous):
        nonlocal y
        texte(d, (M, y), t, police(34), VERT)
        texte(d, (M, y + 42), sous, police(20), DIM)
        y += 78

    def rang(cas):
        nonlocal y
        for i, (mode, nom) in enumerate((('jour', 'Jour (teinte simulée)'), ('nuit', 'Nuit (teinte simulée)'),
                                         ('vision', 'Vision nocturne (capture du jeu)'))):
            x = M + i * (VUE[0] + M)
            planche.paste(vignette(cap, mode, cas), (x, y))
            texte(d, (x + VUE[0] - 10, y + VUE[1] - 10), nom, police(18), TEXTE, 'rs')
        y += VUE[1] + 12

    def zoom(x, im, legende, h):
        planche.paste(im, (x, y))
        texte(d, (x, y + h + 8), legende, police(18), DIM)

    texte(d, (M, y), "OÙ SONT LES RÉCOMPENSES ?  Trois propositions, rien n'est installé", police(40))
    y += 62
    texte(d, (M, y), "Taille réelle : pixels 1:1 d'un écran 1080p. Plus de points = meilleure cache "
          "(1 près, 2 à mi-chemin, 3 au bout). Caisse creuse = déjà vidée.", police(20), DIM)
    y += 46

    titre('A.  Les caches sur la mini-carte', 'Carré plein + points de valeur. Hors de portée : une seule au bord, '
          'la plus proche des meilleures. Aucun texte.')
    rang('A')
    ech = vignette(cap, 'vision', 'A').crop((26, 26, 263, 263)).resize((474, 474), Image.NEAREST)
    zoom(M, ech, 'La mini-carte agrandie x2', 474)
    leg = Image.new('RGB', (690, 190), NOIR)
    dl = ImageDraw.Draw(leg)
    for i, (p, v, t) in enumerate(((1, False, 'proche : pistolets'), (2, False, 'mi-chemin : pompe, PM, arbalète'),
                                   (3, False, 'au bout : fusils d\'assaut'), (1, True, 'vidée'))):
        caisse(dl, 40, 30 + i * 42, p, 2.4, v)
        texte(dl, (84, 30 + i * 42), t, police(20), TEXTE, 'lm')
    planche.paste(leg, (M + 500, y))
    y += 514

    titre('B.  Bâton lumineux et fumée verte posés sur la cache', "Aucun HUD. 1, 2 ou 3 bâtons selon la valeur. "
          "La fumée s'éteint quand l'arme est prise.")
    rang('B')
    for i, mode in enumerate(('jour', 'nuit', 'vision')):
        v = vignette(cap, mode, 'B').crop((230, 200, 510, 380)).resize((VUE[0] - 140, 360), Image.NEAREST)
        planche.paste(v, (M + i * (VUE[0] + M), y))
    y += 368
    texte(d, (M, y), 'Détail agrandi x2 (jour, nuit, vision nocturne)', police(18), DIM)
    y += 46

    titre("C.  Carte d'ensemble (touche M), puis une flèche vers la cache choisie",
          "À l'écran : rien, sauf la cible et sa distance. Positions exactes des 20 caches de QUARANTAINE.")
    rang('C')
    grande = carte(1400)
    planche.paste(grande, (M, y))
    det = vignette(cap, 'vision', 'C').crop((540, 30, 690, 120)).resize((600, 360), Image.NEAREST)
    planche.paste(det, (M + 1420, y))
    texte(d, (M + 1420, y + 368), 'La cible au bord, agrandie x4', police(18), DIM)
    for i, t in enumerate(('Carte peinte avec les murs du jeu,', 'comme celle d\'ANTIDOTE (touche M).',
                           'Cercle vert : la cache choisie.', 'Carré creux au centre : la base.',
                           'Flèche bleue : le joueur.')):
        texte(d, (M + 1420, y + 420 + i * 30), t, police(20))
    y += grande.height + 24

    planche.crop((0, 0, L, y)).save(sortie)
    print(sortie, L, y)


if __name__ == '__main__':
    main()
