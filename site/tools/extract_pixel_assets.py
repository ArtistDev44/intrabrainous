#!/usr/bin/env python3
"""Extrait les assets pixel art ORIGINAUX du mod pour le site vitrine.

Sources (toutes marquées ORIGINAL dans dead_signal/ASSET_PROVENANCE.txt :
dessins entièrement calculés par les outils du mod, publiables) :
  - dead_signal/files/textures/ui/ds_icons.png        (icônes UI 32×32)
  - dead_signal/files/textures/weapons/ds_crossbow.png (arbalète)
  - dead_signal/files/textures/world/ds_world.png      (sacs de sable, fil barbelé…)
  - dead_signal/files/textures/world/ds_planks.png     (planches de barricade)
  - dead_signal/files/textures/world/ds_metro.png      (totem « H »)
  - dead_signal/files/textures/world/ds_horror.png     (enseigne URGENCES, graffitis)
  - dead_signal/files/textures/effects/ds_decals.png   (éclaboussures)
  - dead_signal/preview.png                            (key art, exception approuvée
    par l'auteur — image exacte, aucune modification)

Les sprites de zombies peints (ds_zombie_*.png) dérivent du jeu de base et ne
sont PAS distribuables : les icônes de classes manquantes (cracheur, explosif,
hurleur) et l'icône « vision nocturne » sont donc redessinées ici from scratch,
dans le style exact de tools/generate_assets.py (même palette, mêmes primitives,
canvas 32×32, contenu recentré).

Sorties :
  - site/public/pixel/*.png        (assets web, upscalés nearest-neighbor)
  - site/public/icon.svg, favicon.ico, apple-touch-icon.png, icon-192/512.png
  - site/src/assets/screenshots/hero.png  (copie exacte de preview.png)

Usage : python3 site/tools/extract_pixel_assets.py
"""
from __future__ import annotations

import math
import os
import shutil
from pathlib import Path

from PIL import Image, ImageDraw

SITE = Path(__file__).resolve().parent.parent
MOD = SITE.parent / 'dead_signal'
TEX = MOD / 'files' / 'textures'
OUT = SITE / 'public' / 'pixel'
SHOTS = SITE / 'src' / 'assets' / 'screenshots'

# Palette UI du mod (tools/generate_assets.py, « rework icônes »).
BONE = (202, 194, 174)
BONE_DIM = (162, 154, 136)
ASH = (128, 126, 118)
STEEL = (120, 128, 134)
CHAR = (24, 28, 32)
RUST = (154, 56, 42)
RUST_DARK = (100, 38, 32)
# Vert acide échantillonné sur ds_decals/ds_explosion (même DA que le jeu).
ACID = (98, 168, 56)
ACID_DARK = (56, 114, 26)
NOIR = (5, 8, 5)  # --noir du site


def shade(c, f):
    return tuple(int(v * f) for v in c)


def sheet(name):
    return Image.open(TEX / name).convert('RGBA')


def quad(img, x, y, w, h):
    return img.crop((x, y, x + w, y + h))


def save(img, name, scale=1):
    """Upscale nearest-neighbor (pixel art net) et écrit dans public/pixel/."""
    OUT.mkdir(parents=True, exist_ok=True)
    if scale != 1:
        img = img.resize((img.width * scale, img.height * scale), Image.NEAREST)
    img.save(OUT / name)
    print(f'  pixel/{name}  {img.width}x{img.height}')


def center_icon(img, size=32):
    """Recentre le contenu (bounding-box) — même contrat que generate_assets.py."""
    bbox = img.getbbox()
    if bbox is None:
        return img
    crop = img.crop(bbox)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(crop, ((size - crop.width) // 2, (size - crop.height) // 2), crop)
    return out


# ---------------------------------------------------------------------------
# Nouvelles icônes 32×32, style identique à generate_assets.py (_draw_ui_*)
# ---------------------------------------------------------------------------

def draw_spitter(d):
    """Cracheur : buste de dessus avec outres acide verte qui goutte."""
    d.ellipse([11, 4, 21, 14], fill=CHAR)                  # tête
    d.ellipse([12, 5, 20, 13], fill=BONE)
    d.point((14, 9), fill=CHAR)                            # yeux
    d.point((18, 9), fill=CHAR)
    d.polygon([(8, 28), (24, 28), (22, 15), (10, 15)], fill=CHAR)   # buste gonflé
    d.polygon([(9, 27), (23, 27), (21, 16), (11, 16)], fill=BONE)
    d.ellipse([12, 17, 20, 25], fill=ACID_DARK)            # outre acide
    d.ellipse([13, 18, 19, 24], fill=ACID)
    d.point((15, 20), fill=shade(ACID, 1.35))              # reflet
    d.point((16, 29), fill=ACID)                           # gouttes
    d.point((14, 30), fill=ACID_DARK)
    d.point((19, 29), fill=ACID_DARK)


def draw_exploder(d):
    """Explosif : bedaine ronde tendue, mèche rouge qui fume."""
    d.ellipse([12, 3, 20, 11], fill=CHAR)                  # petite tête
    d.ellipse([13, 4, 19, 10], fill=BONE)
    d.point((15, 7), fill=CHAR)
    d.point((17, 7), fill=CHAR)
    d.ellipse([3, 11, 29, 29], fill=CHAR)                  # bedaine très ronde
    d.ellipse([4, 12, 28, 28], fill=BONE)
    d.line([(16, 12), (16, 5)], fill=RUST_DARK, width=1)   # mèche
    d.point((16, 4), fill=RUST)                            # étincelle
    d.point((15, 3), fill=shade(RUST, 1.3))
    for x0, y0, x1, y1 in ((9, 17, 13, 21), (23, 17, 19, 21), (12, 25, 20, 25)):  # coutures tendues
        d.line([(x0, y0), (x1, y1)], fill=RUST_DARK, width=1)
    d.point((10, 14), fill=shade(BONE, 0.62))              # usure
    d.point((22, 24), fill=shade(BONE, 0.62))


def draw_screamer(d):
    """Hurleur : tête de face, bouche grande ouverte, arcs de cri."""
    d.ellipse([5, 6, 21, 22], fill=CHAR)                   # tête
    d.ellipse([6, 7, 20, 21], fill=BONE)
    d.point((10, 12), fill=CHAR)                           # yeux
    d.point((16, 12), fill=CHAR)
    d.ellipse([10, 15, 16, 20], fill=CHAR)                 # bouche ouverte
    d.ellipse([11, 16, 15, 19], fill=RUST_DARK)            # gorge
    for r, col in ((5, BONE), (8, BONE_DIM)):              # arcs de cri à droite
        d.arc([21 - r + 4, 14 - r, 21 + r + 4, 14 + r], 300, 60, fill=col, width=2)
    d.point((8, 9), fill=shade(BONE, 0.62))


def draw_nvg(d):
    """Vision nocturne : lunettes à deux lentilles vertes et sangle."""
    d.rectangle([3, 13, 29, 17], fill=CHAR)                # sangle
    d.rectangle([4, 14, 28, 16], fill=BONE_DIM)
    for cx in (10, 22):                                    # deux lentilles
        d.ellipse([cx - 6, 8, cx + 6, 22], fill=CHAR)
        d.ellipse([cx - 5, 9, cx + 5, 21], fill=BONE)
        d.ellipse([cx - 3, 12, cx + 3, 18], fill=ACID_DARK)  # verre vert
        d.ellipse([cx - 2, 13, cx + 2, 17], fill=ACID)
        d.point((cx - 1, 14), fill=shade(ACID, 1.4))       # reflet
    d.rectangle([15, 13, 17, 17], fill=CHAR)               # pontet
    d.rectangle([15, 14, 17, 16], fill=ASH)


def new_icon(fn):
    img = Image.new('RGBA', (32, 32), (0, 0, 0, 0))
    fn(ImageDraw.Draw(img))
    return center_icon(img)


# ---------------------------------------------------------------------------
# compositions
# ---------------------------------------------------------------------------

def hstrip(images, gap=6, pad=2):
    """Aligne des sprites sur une ligne, bas alignés, fond transparent."""
    w = sum(i.width for i in images) + gap * (len(images) - 1) + pad * 2
    h = max(i.height for i in images) + pad * 2
    out = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    x = pad
    for im in images:
        out.alpha_composite(im, (x, h - pad - im.height))
        x += im.width + gap
    return out


def main():
    print('Extraction des assets pixel art →', OUT)

    icons = sheet('ui/ds_icons.png')
    world = sheet('world/ds_world.png')
    planks = sheet('world/ds_planks.png')
    metro = sheet('world/ds_metro.png')
    horror = sheet('world/ds_horror.png')
    crossbow = sheet('weapons/ds_crossbow.png')
    decals = sheet('effects/ds_decals.png')

    # --- icônes UI existantes (quads de ds_icons.txt) ---
    quads = {
        'icon-normal': (1, 1), 'icon-sprinter': (35, 1), 'icon-tank': (69, 1),
        'icon-alert': (103, 1), 'icon-ammo': (1, 35), 'icon-skull': (35, 35),
        'icon-wave': (69, 35), 'icon-drop': (103, 35), 'icon-health': (1, 69),
    }
    for name, (x, y) in quads.items():
        save(quad(icons, x, y, 32, 32), f'{name}.png', scale=3)

    # --- nouvelles icônes dessinées from scratch, même style ---
    for name, fn in (('icon-spitter', draw_spitter), ('icon-exploder', draw_exploder),
                     ('icon-screamer', draw_screamer), ('icon-nvg', draw_nvg)):
        save(new_icon(fn), f'{name}.png', scale=3)

    # --- arbalète (HUD, vue de profil bleu cyan) ---
    save(quad(crossbow, 207, 1, 101, 37), 'xbow.png', scale=3)

    # --- graffitis de sang (ds_horror.txt) ---
    save(quad(horror, 1, 397, 152, 28), 'graffiti-open.png', scale=3)    # N'OUVREZ PAS
    save(quad(horror, 305, 368, 152, 28), 'graffiti-noise.png', scale=3)  # PAS DE BRUIT

    # --- enseigne URGENCES + totem H (ANTIDOTE) ---
    save(quad(horror, 74, 451, 80, 20), 'sign-urgences.png', scale=4)
    save(quad(metro, 413, 1, 30, 30), 'totem-h.png', scale=3)

    # --- bande « défense » pour la carte QUARANTAINE (vue de dessus) ---
    strip = hstrip([
        quad(world, 303, 252, 50, 36),   # ds_sandbags_1
        quad(world, 1, 365, 50, 28),     # ds_wire_1
        quad(world, 150, 252, 46, 46),   # ds_hedgehog
        quad(world, 197, 252, 52, 36),   # ds_crate_army_1
    ])
    save(strip, 'quarantaine-strip.png', scale=3)

    # --- bande « hôpital » pour la carte ANTIDOTE ---
    sign = quad(horror, 74, 451, 80, 20)
    row = hstrip([quad(metro, 413, 1, 30, 30), quad(icons, 1, 69, 32, 32)], gap=8)
    band = Image.new('RGBA', (max(sign.width, row.width) + 8, sign.height + row.height + 10), (0, 0, 0, 0))
    band.alpha_composite(sign, ((band.width - sign.width) // 2, 2))
    band.alpha_composite(row, ((band.width - row.width) // 2, sign.height + 8))
    save(band, 'antidote-strip.png', scale=3)

    # --- trio de zombies (Multijoueur) ---
    trio = hstrip([quad(icons, 1, 1, 32, 32), quad(icons, 35, 1, 32, 32),
                   quad(icons, 69, 1, 32, 32)], gap=6)
    save(trio, 'multijoueur-strip.png', scale=3)

    # --- règle « barricade » : 3 planches bout à bout, répétable horizontalement ---
    rule = hstrip([quad(planks, 1, 1, 48, 7), quad(planks, 1, 9, 48, 7),
                   quad(planks, 1, 17, 48, 7)], gap=0, pad=0)
    save(rule, 'plank-rule.png', scale=2)

    # --- décals décoratifs ---
    save(quad(decals, 2, 2, 64, 64), 'decal-blood.png', scale=2)          # decal_blood_1
    save(quad(horror, 98, 306, 44, 30), 'decal-handprints.png', scale=3)  # ds_h_handprints
    save(quad(decals, 134, 68, 64, 64), 'decal-acid.png', scale=2)        # ds_blood_green_1

    # --- key art du héros : copie EXACTE de preview.png (exception approuvée) ---
    SHOTS.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(MOD / 'preview.png', SHOTS / 'hero.png')
    print('  screenshots/hero.png  (copie exacte de preview.png)')

    # --- favicons : crâne sur fond --noir, cohérent avec icon.svg actuel ---
    skull = quad(icons, 35, 35, 32, 32)
    fav = Image.new('RGBA', (32, 32), NOIR + (255,))
    fav.alpha_composite(skull)
    fav.save(SITE / 'public' / 'favicon.ico', sizes=[(16, 16), (32, 32)])
    fav.resize((180, 180), Image.NEAREST).save(SITE / 'public' / 'apple-touch-icon.png')
    fav.resize((192, 192), Image.NEAREST).save(SITE / 'public' / 'icon-192.png')
    fav.resize((512, 512), Image.NEAREST).save(SITE / 'public' / 'icon-512.png')

    # icon.svg : rects fusionnés par rangée (rendu net à toute taille)
    px = fav.load()
    parts = [f'<rect width="32" height="32" fill="#{NOIR[0]:02x}{NOIR[1]:02x}{NOIR[2]:02x}"/>']
    for y in range(32):
        x = 0
        while x < 32:
            r, g, b, a = px[x, y]
            if a == 0:
                x += 1
                continue
            x2 = x
            while x2 + 1 < 32 and px[x2 + 1, y] == (r, g, b, a):
                x2 += 1
            parts.append(f'<rect x="{x}" y="{y}" width="{x2 - x + 1}" height="1" fill="#{r:02x}{g:02x}{b:02x}"/>')
            x = x2 + 1
    svg = ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" '
           'shape-rendering="crispEdges">\n  <title>Zombie Mode - Intrabrainous</title>\n  '
           + '\n  '.join(parts) + '\n</svg>\n')
    (SITE / 'public' / 'icon.svg').write_text(svg, encoding='utf-8')
    print('  icon.svg + favicon.ico + apple-touch-icon + icon-192/512 (crâne)')


if __name__ == '__main__':
    main()
    # les illustrations tirées du jeu remplacent les icônes plates
    import extract_game_art
    extract_game_art.main()
