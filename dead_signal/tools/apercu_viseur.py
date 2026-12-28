#!/usr/bin/env python3
"""Planche des marqueurs de l'ennemi visé : diagnostics/viseur/propositions.png.

Les formes sortent de files/scripts/target_marker.lua lui-même (LuaJIT), avec les
réglages de config.lua ; le zombie est une silhouette schématique.
Usage : apercu_viseur.py [chemin/vers/luajit]
"""
import pathlib
import random
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

MOD = pathlib.Path(__file__).resolve().parents[1]
OUT = MOD.parent / "diagnostics" / "viseur" / "propositions.png"
LUAJIT = sys.argv[1] if len(sys.argv) > 1 else "luajit"

DUMP = """
package.path = 'files/?.lua;' .. package.path
package.loaded['scripts/zombie_types'] = { RENDER_SCALE = {} }
local config = require('scripts/config')
local marker = require('scripts/target_marker')
for _, style in ipairs(marker.STYLES) do
    for _, s in ipairs(marker.shapes(style, config.targetMarker.halfSize, 0.35, 1)) do
        print(style, s.color[1], s.color[2], s.color[3], s.alpha, table.concat(s.points, ' '))
    end
end
"""

NOMS = {
    "coins": ("1. coins (par défaut)", "coins blancs, croix rouge en tirets"),
    "cercle": ("2. cercle", "anneau rouge en quatre arcs, point blanc"),
    "chevrons": ("3. chevrons", "quatre pointes rouges, trait blanc"),
}


def formes():
    sortie = subprocess.run([LUAJIT, "-e", DUMP], cwd=MOD, check=True,
                            capture_output=True, text=True).stdout
    styles = {}
    for ligne in sortie.splitlines():
        style, r, g, b, a, points = ligne.split("\t")
        p = [float(v) for v in points.split()]
        styles.setdefault(style, []).append(
            ((int(r), int(g), int(b), int(a)), list(zip(p[::2], p[1::2]))))
    return styles


def zombie():
    """Silhouette schématique vue de dessus : les planches du mod sont peintes en jeu."""
    img = Image.new("RGBA", (24, 24))
    d = ImageDraw.Draw(img)
    peau, habit, noir = (150, 160, 140, 255), (110, 108, 98, 255), (12, 12, 14, 255)
    for bras in ((10, 3, 20, 6), (10, 17, 20, 20)):
        d.rectangle(bras, fill=peau, outline=noir)
    d.ellipse((6, 4, 15, 19), fill=habit, outline=noir)
    d.ellipse((9, 8, 16, 15), fill=peau, outline=noir)
    return img


def sol(taille, clair, zoom):
    rng = random.Random(7)
    base = (128, 138, 138) if clair else (46, 54, 62)
    petit = Image.new("RGBA", (taille[0] // zoom, taille[1] // zoom))
    d = ImageDraw.Draw(petit)
    for y in range(0, petit.height, 4):
        for x in range(0, petit.width, 4):
            v = rng.randint(-6, 6)
            d.rectangle((x, y, x + 3, y + 3), fill=tuple(c + v for c in base) + (255,))
    return petit.resize(taille, Image.NEAREST)


def scene(liste, sprite, taille, zoom, clair):
    img = sol(taille, clair, zoom)
    cx, cy = taille[0] // 2, taille[1] // 2
    corps = sprite.resize((sprite.width * zoom, sprite.height * zoom), Image.NEAREST)
    corps = corps.rotate(150, Image.NEAREST, expand=True)
    img.alpha_composite(corps, (cx - corps.width // 2, cy - corps.height // 2))
    for couleur, points in liste:
        calque = Image.new("RGBA", taille)
        ImageDraw.Draw(calque).polygon(
            [(cx + x * zoom, cy + y * zoom) for x, y in points], fill=couleur)
        img.alpha_composite(calque)
    return img


def police(taille, gras=False):
    nom = "DejaVuSans-Bold.ttf" if gras else "DejaVuSans.ttf"
    return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/" + nom, taille)


def main():
    styles, sprite = formes(), zombie()
    col, marge = 360, 16
    planche = Image.new("RGBA", (3 * col + 4 * marge, 700), (14, 14, 17, 255))
    d = ImageDraw.Draw(planche)
    for i, (style, (titre, detail)) in enumerate(NOMS.items()):
        x = marge + i * (col + marge)
        d.text((x, 14), titre, font=police(20, True), fill=(236, 236, 228))
        d.text((x, 42), detail, font=police(14), fill=(154, 150, 140))
        planche.alpha_composite(scene(styles[style], sprite, (col, 360), 6, False), (x, 68))
        d.text((x, 436), "en jeu (zoom 3), sol sombre puis clair", font=police(13),
               fill=(154, 150, 140))
        for j, clair in enumerate((False, True)):
            planche.alpha_composite(
                scene(styles[style], sprite, (col // 2 - 4, 210), 3, clair),
                (x + j * (col // 2 + 4), 460))
    d.text((marge, 678), "Réglage : config.targetMarker.style = 'coins', 'cercle' ou 'chevrons'",
           font=police(13), fill=(154, 150, 140))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    planche.convert("RGB").save(OUT)
    print(OUT)


main()
