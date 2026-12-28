#!/usr/bin/env python3
"""DEAD SIGNAL — calques « survivant » des portraits de Sean et Steve.

Dessins entièrement originaux, à la taille des portraits du jeu (78 x 87). Aucune image du
jeu n'est lue. La planche ne contient pas des couleurs mais des consignes de peinture, que
files/scripts/survivor_portraits.lua applique sur les pixels du portrait :
  ligne 0, derrière (sur le seul fond)  : R = matière, V = ton
  ligne 1, matières peintes par-dessus  : R = matière, V = ton, B = 1 si le ton suit la
                                          touche du vêtement qu'il recouvre
  ligne 2, retouches du portrait        : R = 1 ombre ou lumière, 2 griffure ; V = 128 + tons
Une colonne par portrait, dans l'ordre de survivor_portraits.NAMES.

La peinture suit celle du jeu : aplats par plans, sans contour, bords cassés en touches
obliques, lumière chaude à droite et contre-jour vert à gauche, vue de trois quarts.
"""
from pathlib import Path

from PIL import Image, ImageDraw

W, H = 78, 87
NAMES = ['sean', 'sean2', 'sean3', 'steve', 'steve2', 'steve3', 'steve4']
OUT = Path(__file__).resolve().parents[1] / 'files/textures/ui/ds_survivor_portraits.png'

# matières : les rampes de couleurs sont dans survivor_portraits.MATERIALS
CHECHE, BANDANA, HOOD, STRAP, RIM, GLOW = 1, 2, 3, 4, 5, 6


def dab(x, y):
    """Décalage d'une touche oblique : casse les bords comme le pinceau du tableau."""
    stripe = (x + y) // 3          # bandes à 45 degrés
    along = (x - y + 200) // 4     # longueur de la touche
    return ((stripe * 7 + along * 5 + stripe * along) % 5 - 2) // 2


class Paint:
    """Un calque de matières : des plans posés l'un sur l'autre, puis cassés en touches."""

    def __init__(self):
        self.cells = {}

    def plane(self, points, material, level, follow=1, broken=True):
        mask = Image.new('1', (W, H))
        ImageDraw.Draw(mask).polygon(points, fill=1)
        px = mask.load()
        for y in range(H):
            for x in range(W):
                j = dab(x, y) if broken else 0
                sx, sy = min(max(x + j, 0), W - 1), min(max(y - j, 0), H - 1)
                if px[sx, sy]:
                    self.cells[x, y] = (material, level, follow)

    def stroke(self, points, material, level, follow=0, gaps=0):
        """Une touche fine et interrompue : arête éclairée ou creux d'un pli."""
        mask = Image.new('1', (W, H))
        ImageDraw.Draw(mask).line(points, fill=1)
        px = mask.load()
        for y in range(H):
            for x in range(W):
                if px[x, y] and not (gaps and (x * 3 + y) % gaps == 0):
                    self.cells[x, y] = (material, level, follow)

    def image(self):
        out = Image.new('RGBA', (W, H))
        for at, (material, level, follow) in self.cells.items():
            out.putpixel(at, (material, level, follow, 255))
        return out


class Retouch:
    """Ombres, crasse et griffures : des tons décalés sur les pixels du portrait."""

    def __init__(self):
        self.cells = {}

    def shade(self, pixels, steps):
        for at in pixels:
            if 0 <= at[0] < W and 0 <= at[1] < H:
                self.cells[at] = (1, 128 + steps, 0)

    def plane(self, points, steps, broken=True):
        paint = Paint()
        paint.plane(points, 1, 0, broken=broken)
        self.shade(paint.cells, steps)

    def dirt(self, x, y, strokes):
        """Crasse : de courtes traînées obliques, (dx, dy, longueur), un ton plus bas."""
        for dx, dy, long in strokes:
            for i in range(long):
                self.shade([(x + dx + i, y + dy - i // 2)], -1)

    def scratch(self, path):
        """Griffure : (x, y, ton) pixel par pixel ; la lèvre du dessous prend la lumière."""
        for x, y, step in path:
            self.cells[x, y] = (2, 128 + step, 0)
        for x, y, step in path[2:-2]:
            self.cells.setdefault((x, y + 1), (1, 129, 0))

    def cloth_shadow(self, paint, down=2, right=-1, steps=-1):
        """L'ombre d'un volume sur ce qui n'est pas lui (lumière venue d'en haut à droite)."""
        for x, y in paint.cells:
            for k in range(1, down + 1):
                for at in ((x, y - k), (x + right * k, y)):
                    if at not in paint.cells:
                        self.shade([at], steps)

    def image(self):
        out = Image.new('RGBA', (W, H))
        for at, cell in self.cells.items():
            out.putpixel(at, cell + (255,))
        return out


def moved(points, dx, dy):
    return [(x + dx, y + dy) for x, y in points]


def cheche(p):
    """Sean : chèche enroulé. Il passe derrière le cou à droite et sous le menton."""
    body = [(22, 80), (27, 79), (32, 82), (38, 83), (45, 81), (50, 77), (53, 72), (57, 69), (60, 72), (64, 77), (66, 87), (20, 87)]
    p.plane(body, CHECHE, 2)
    # le tour du haut : éclairé à droite, dans l'ombre à gauche
    p.plane([(23, 80), (28, 80), (33, 83), (39, 84), (38, 86), (30, 84), (23, 83)], CHECHE, 1)
    p.plane([(39, 84), (46, 82), (51, 78), (54, 73), (57, 70), (59, 72), (55, 76), (52, 81), (46, 84)], CHECHE, 3)
    p.plane([(50, 79), (54, 73), (57, 70), (58, 71), (55, 74), (53, 79)], CHECHE, 4)
    # le creux entre les deux tours
    p.plane([(24, 84), (33, 86), (41, 86), (48, 84), (54, 81), (59, 75), (61, 76), (57, 83), (49, 87), (30, 87)], CHECHE, 0)
    # le tour du bas
    p.plane([(44, 87), (52, 85), (58, 81), (62, 76), (65, 79), (66, 87)], CHECHE, 3)
    p.plane([(56, 84), (61, 79), (63, 80), (60, 85)], CHECHE, 4)
    p.plane([(20, 87), (23, 84), (31, 87)], CHECHE, 1)
    p.stroke([(23, 80), (28, 80), (33, 83), (39, 84), (46, 82), (51, 78), (54, 73), (57, 70)], CHECHE, 3, follow=0)
    p.stroke([(39, 83), (46, 81), (50, 77), (54, 72), (57, 69)], CHECHE, 4)
    p.stroke([(24, 84), (33, 86), (41, 86), (48, 84), (54, 81), (59, 75)], CHECHE, 0)
    p.stroke([(34, 87), (44, 87), (51, 85), (58, 80), (62, 76)], CHECHE, 3, gaps=5)
    p.stroke([(22, 80), (26, 79)], RIM, 1)
    p.stroke([(21, 82), (20, 86)], RIM, 0, gaps=3)


def bandana(p, dx=0, dy=0):
    """Steve : foulard noué lâche, la pointe vers l'avant de ses trois quarts, le nœud derrière."""
    def area(points, level):
        p.plane(moved(points, dx, dy), BANDANA, level)
    area([(29, 76), (33, 79), (39, 80), (46, 78), (52, 74), (57, 69), (61, 68), (64, 73), (60, 79), (52, 82), (45, 87), (38, 87), (31, 82)], 2)
    area([(29, 76), (33, 79), (36, 80), (37, 87), (32, 82)], 1)                       # flanc à l'ombre
    area([(40, 81), (47, 79), (52, 75), (57, 70), (60, 71), (55, 76), (48, 82), (43, 85)], 3)
    area([(52, 75), (57, 70), (59, 70), (56, 74), (52, 78)], 4)                       # arête éclairée
    area([(36, 80), (41, 82), (44, 87), (39, 87)], 1)                                 # creux du pli
    area([(48, 83), (55, 80), (59, 78), (52, 82), (46, 86)], 1)
    area([(61, 70), (65, 70), (66, 74), (63, 76), (61, 74)], 3)                       # nœud
    area([(64, 75), (67, 80), (65, 83), (63, 77)], 2)                                 # pan
    p.stroke(moved([(40, 80), (46, 78), (52, 74), (57, 69), (61, 68)], dx, dy), BANDANA, 4, gaps=6)
    p.stroke(moved([(36, 81), (40, 83), (44, 87)], dx, dy), BANDANA, 0)
    p.stroke(moved([(62, 74), (63, 76)], dx, dy), BANDANA, 0)
    p.stroke(moved([(29, 77), (31, 81), (35, 85)], dx, dy), RIM, 0, gaps=3)


def straps(p, lines):
    """Sangles : une bande courbe, plan clair à droite, sombre à gauche, sans boucle plaquée."""
    for points, width in lines:
        dark = points + moved(points[::-1], width, 0)
        p.plane(dark, STRAP, 1, broken=False)
        p.plane(moved(points, width - 2, 0) + moved(points[::-1], width, 0), STRAP, 2, broken=False)
        p.stroke(moved(points, width, 0), STRAP, 3, gaps=5)
        x, y = points[1]
        p.stroke([(x, y), (x + width - 1, y - 1)], STRAP, 0)        # passant
        p.stroke([(x, y - 1), (x + width - 1, y - 2)], STRAP, 3, gaps=3)


HOODS = {
    'sean': [  # (contour, pli sombre, plan éclairé)
        ([(8, 87), (10, 79), (15, 72), (21, 68), (27, 72), (29, 87)],
         [(16, 76), (20, 73), (24, 87), (19, 87)], [(11, 80), (15, 73), (19, 71), (15, 79), (13, 86)]),
        ([(55, 66), (61, 66), (68, 71), (72, 78), (71, 87), (58, 87)],
         [(60, 71), (64, 73), (66, 87), (62, 87)], [(57, 67), (62, 68), (67, 72), (64, 72)])],
    'steve': [
        ([(10, 87), (11, 76), (15, 68), (21, 62), (27, 68), (32, 87)],
         [(16, 73), (21, 68), (26, 87), (20, 87)], [(12, 77), (16, 69), (20, 65), (17, 74), (14, 85)]),
        ([(54, 58), (60, 58), (68, 65), (72, 74), (70, 87), (52, 87)],
         [(59, 65), (63, 68), (66, 87), (60, 87)], [(56, 59), (61, 61), (67, 66), (63, 66)])],
}


def behind(name):
    p = Paint()
    kind = 'sean' if name.startswith('sean') else 'steve'
    cx = 24 if kind == 'sean' else 27
    for y in range(H):
        for x in range(W):
            r = (((x - cx) / 40) ** 2 + ((y - 36) / 46) ** 2) ** 0.5
            level = int((1.08 - r) * 3.2 + dab(x // 2, y // 2) * 0.18)
            if level > 0:
                p.cells[x, y] = (GLOW, min(level, 3) - 1, 0)
    for side, (outline, fold, lit) in enumerate(HOODS[kind]):
        p.plane(outline, HOOD, 1, follow=0)
        p.plane(fold, HOOD, 0, follow=0)
        p.plane(lit, HOOD, 3 if side else 2, follow=0)
        if side == 0:  # le contre-jour vert ne vient que de gauche, en touches rompues
            p.stroke(outline[1:4], RIM, 0, gaps=3)
    return p.image()


# Griffures : chacune la sienne, en dents de scie le long du plan de la joue ou du front.
SCRATCHES = {
    'sean': [[(49, 58, 0), (50, 58, 0), (51, 59, -1), (52, 59, -1), (53, 60, -1), (54, 61, 0), (55, 61, 0)]],
    'sean2': [[(33, 29, 0), (34, 29, 0), (35, 28, -1), (36, 28, -1), (37, 27, 0), (38, 27, 0)]],
    'sean3': [[(53, 47, 0), (53, 48, 0), (54, 49, -1), (54, 50, 0)]],
    'steve': [[(38, 24, 0), (39, 24, 0), (40, 25, -1), (41, 25, -1), (42, 26, 0)]],
    'steve2': [[(48, 55, 0), (49, 55, 0), (50, 56, -1), (51, 56, -1), (52, 57, 0), (53, 58, 0)]],
    'steve3': [[(42, 63, 0), (43, 63, 0), (44, 62, -1), (45, 62, 0)]],
    'steve4': [],
}
DIRT = {
    'sean': [(48, 66, [(0, 0, 3), (2, 2, 4), (-2, 3, 2)]), (37, 27, [(0, 0, 3), (4, 2, 2)]), (29, 56, [(0, 0, 3), (1, 3, 2)])],
    'sean2': [(43, 26, [(0, 0, 4), (2, 3, 2), (-5, 1, 2)]), (52, 50, [(0, 0, 3)])],
    'sean3': [(44, 37, [(0, 0, 4), (6, 2, 2)])],
    'steve': [(44, 60, [(0, 0, 3), (3, 2, 3), (-2, 4, 2)]), (43, 19, [(0, 0, 3), (2, 3, 3)])],
    'steve2': [(45, 20, [(0, 0, 4), (3, 3, 2)]), (35, 63, [(0, 0, 3), (1, 3, 2)]), (52, 46, [(0, 0, 2)])],
    'steve3': [(40, 20, [(0, 0, 3), (4, 2, 2)]), (50, 64, [(0, 0, 3)])],
    'steve4': [(43, 38, [(0, 0, 3)])],
}


def front(name):
    paint, touch = Paint(), Retouch()
    if name.startswith('sean'):
        straps(paint, [([(13, 79), (10, 83), (7, 87)], 5), ([(62, 74), (64, 80), (63, 87)], 6)])
        cheche(paint)
    elif name == 'steve':
        straps(paint, [([(62, 72), (64, 79), (64, 87)], 6), ([(17, 80), (13, 83), (9, 87)], 4)])
        bandana(paint, -3, -1)
    else:
        straps(paint, [([(67, 73), (69, 80), (68, 87)], 6)])
        bandana(paint)
    touch.cloth_shadow(paint)
    for x, y, strokes in DIRT[name]:
        touch.dirt(x, y, strokes)
    for path in SCRATCHES[name]:
        touch.scratch(path)
    # un bout de ruban sur l'optique abîmée : la peinture d'en dessous, éclaircie
    if name == 'sean3':
        touch.plane([(38, 16), (46, 13), (47, 15), (39, 18)], 2)
    if name == 'steve4':
        touch.plane([(33, 14), (36, 12), (41, 19), (38, 20)], 2)
    return paint.image(), touch.image()


def main():
    sheet = Image.new('RGBA', (W * len(NAMES), H * 3))
    for i, name in enumerate(NAMES):
        paint, touch = front(name)
        for row, layer in enumerate((behind(name), paint, touch)):
            sheet.paste(layer, (i * W, row * H))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(OUT, optimize=True)
    print(OUT)


if __name__ == '__main__':
    main()
