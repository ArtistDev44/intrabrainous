#!/usr/bin/env python3
"""Maquette du pilote du drone : Sean ou Steve regardant un écran (propositions, rien n'est livré).

Les personnages sont les images du jeu (extraction locale _reference/) ; seuls les appareils,
les bras de la proposition C et les lueurs sont dessinés ici. La planche dérive d'images du
jeu : elle reste sur cette machine. Écrit _reference/drone_pilote.png.
"""
import math
import random
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "dead_signal/tools"))
import atelier  # noqa: E402  (lecture seule : peintre de la tenue Dead Signal)
from maquette_drone import ACCENT, DANGER, DIM, TEXT, drone, text  # noqa: E402

SHEETS = ROOT / "_reference/game_extracted/textures/spritesheets"
QUADS = {}
for f in SHEETS.glob("bs_*.txt"):
    for line in f.read_text(errors="ignore").splitlines():
        m = re.match(r"^(.*?) = (-?\d+) (-?\d+) (\d+) (\d+)", line)
        if m:
            QUADS[m[1]] = (f.stem, *map(int, m.groups()[1:]))
_CACHE = {}
REPAINT = {}  # images repeintes (tenue Dead Signal) à la place de celles du jeu


def game(name):
    if name in REPAINT:
        return REPAINT[name].copy()
    sheet, x, y, w, h = QUADS[name]
    if sheet not in _CACHE:
        _CACHE[sheet] = Image.open(SHEETS / f"{sheet}.png").convert("RGBA")
    return _CACHE[sheet].crop((x, y, x + w, y + h))


# --- le personnage et son écran ----------------------------------------------

S = 44          # côté de la toile d'un personnage, en pixels du jeu ; il regarde vers le haut
CX = 22         # axe du corps
BASE = 34       # bas du torse
INK = (10, 8, 12, 255)
SKIN = [(97, 44, 68, 255), (155, 71, 79, 255), (180, 118, 89, 255), (196, 158, 115, 255)]
SKINS = {c[:3] for c in SKIN} | {(197, 136, 86), (149, 103, 70), (141, 64, 58), (101, 42, 54)}
CASE, EDGE = (38, 42, 48, 255), (104, 112, 118, 255)
PREFIX = {"sean": "sean_", "steve": "player_"}
LEGS = {"sean": "player_sb2_legs_walk_4", "steve": "player_legs_walk_4"}


def put(d, x, y, w, h, color):
    d.rectangle((x, y, x + w - 1, y + h - 1), fill=color)


def screen(d, glow, x, y, w, h, frame):
    """Écran allumé : mini carte, point rouge (ennemi), point blanc (le drone) qui bouge."""
    for layer in (d, glow):
        put(layer, x, y, w, h, (64, 176, 140, 255))
        put(layer, x, y, w, 1, (150, 240, 200, 255))
        put(layer, x + w // 2 - 1, y + 1, 1, h - 1, (170, 250, 205, 255))
        put(layer, x + w - 2 - (w > 7), y + h - 2, 1, 1, (255, 84, 68, 255))
        put(layer, x + 1 + frame % (w - 3), y + 1 + (frame == 1), 2 if w > 7 else 1, 1,
            (255, 255, 255, 255))


def limb(img, pts, thick=3):
    """Avant-bras dessiné aux teintes de peau du jeu (proposition C seulement)."""
    d = ImageDraw.Draw(img)
    d.fontmode = "1"
    for width, color in ((thick + 2, INK), (thick, SKIN[1]), (1, SKIN[2])):
        d.line(pts, fill=color, width=width)
    x, y = pts[-1]
    put(d, x - 1, y - 1, 3, 3, SKIN[2])
    put(d, x, y - 1, 2, 1, SKIN[3])


def place(canvas, sprite, dx=0, dy=0):
    canvas.alpha_composite(sprite, (CX - sprite.width // 2 + dx, BASE - sprite.height + dy))


def pilot(kind, who, frame, crouch=False):
    """Retourne (image, émissif) : l'émissif ne dépend pas de l'éclairage."""
    p = PREFIX[who]
    img = Image.new("RGBA", (S, S))
    glow = Image.new("RGBA", (S, S))
    if crouch:  # le jeu n'a pas d'image accroupie : jambes du jeu pliées sous le torse
        legs = game(LEGS[who])
        img.alpha_composite(legs, (CX - 9, BASE - 4))  # un pied loin derrière
        knee = legs.crop((0, 0, 7, 6))
        img.alpha_composite(knee, (CX + 4, BASE - 3))  # l'autre genou sorti sur le côté
    if kind == "A":
        body = game(f"{p}mine_place_{(1, 3, 5)[frame]}")
        px = body.load()
        for x in range(6, 19):  # on retire la mine du jeu, les mains restent
            for y in range(0, 5):
                if px[x, y][3] and px[x, y][:3] not in SKINS:
                    px[x, y] = (0, 0, 0, 0)
        place(img, body)
        d, g = ImageDraw.Draw(img), ImageDraw.Draw(glow)
        ox, oy = CX - 7, BASE - 21
        put(d, ox, oy, 14, 9, INK)
        put(d, ox + 1, oy + 1, 12, 7, EDGE)
        screen(d, g, ox + 2, oy + 2, 10, 5, frame)
        for side, hx in ((0, ox - 1), (1, ox + 13)):  # les pouces
            ty = oy + 5 + (frame == 1 + side)
            put(d, hx, ty, 2, 2, SKIN[3])
    elif kind == "B":
        body = game(f"{p}lockpick_loop_{(1, 3, 5)[frame]}")
        place(img, body)
        d, g = ImageDraw.Draw(img), ImageDraw.Draw(glow)
        ox, oy = CX - 7, BASE - 20
        for side in (-1, 1):  # antennes en V
            x0 = CX + side * 6 - (side > 0)
            d.line((x0, oy + 1, x0 + side * 4, oy - 7), fill=INK, width=2)
            put(d, x0 + side * 4, oy - 8, 1, 2, (220, 226, 228, 255))
        put(d, ox, oy, 14, 8, INK)
        put(d, ox + 1, oy + 1, 12, 6, CASE)
        put(d, ox + 1, oy + 1, 12, 1, EDGE)
        put(d, ox + 3, oy - 3, 8, 6, INK)  # petit écran sur sa patte
        screen(d, g, ox + 4, oy - 2, 6, 4, frame)
        for side, sx in ((0, ox + 2), (1, ox + 10)):  # manches et pouces
            dx = (0, 1, -1)[(frame + side) % 3]
            put(d, sx, oy + 4, 2, 2, (190, 196, 200, 255))
            put(d, sx + dx, oy + 5, 2, 2, SKIN[3])
        put(g, ox + 7, oy + 5, 1, 1, (255, 190, 60, 255))
    else:
        body = game(f"{p}unarmed_idle_{(1, 4, 7)[frame]}")
        px = body.load()
        for x in list(range(0, 4)) + list(range(body.width - 4, body.width)):  # bras au repos
            for y in range(body.height):
                if px[x, y][3] and px[x, y][:3] in SKINS:
                    px[x, y] = (0, 0, 0, 0)
        place(img, body, dy=0)
        top = BASE - 12
        limb(img, [(CX - 10, top + 6), (CX - 10, top - 3), (CX + 3, top - 5)])
        tap = (0, 2, 1)[frame]
        limb(img, [(CX + 10, top + 6), (CX + 10, top), (CX + 5, top - 3 - (2 - tap))], 2)
        d, g = ImageDraw.Draw(img), ImageDraw.Draw(glow)
        ox, oy = CX - 7, top - 10
        put(d, ox, oy, 11, 8, INK)
        put(d, ox + 1, oy + 1, 9, 6, CASE)
        screen(d, g, ox + 2, oy + 2, 7, 4, frame)
    return img, glow


# --- décor réel : une pièce et un trottoir, dalles du jeu --------------------

def decor(w, h):
    rnd = random.Random(5)
    img = Image.new("RGBA", (w, h))
    wood = [n for n in QUADS if re.fullmatch(r"floor_parquet1_1_\d+", n)]
    road = [n for n in QUADS if re.fullmatch(r"concrete_\d+", n)]
    for y in range(0, h, 16):
        for x in range(0, w, 16):
            names = wood if x < w * 0.68 else road
            img.alpha_composite(game(rnd.choice(sorted(names))), (x, y))
    d = ImageDraw.Draw(img)
    wx = int(w * 0.68) // 16 * 16
    for a, b in ((0, h // 3), (h * 2 // 3, h)):
        put(d, wx - 3, a, 6, b - a, (150, 142, 130, 255))
        d.line((wx - 4, a, wx - 4, b), fill=(24, 20, 26, 255))
        d.line((wx + 3, a, wx + 3, b), fill=(24, 20, 26, 255))
    return img


def lit(base, sprites, night_vision):
    """Compose : sprites = [(image, émissif, x, y)]. La lueur de l'écran éclaire autour."""
    world = base.copy()
    emit = Image.new("RGBA", base.size)
    for img, glow, x, y in sprites:
        shadow = Image.new("RGBA", img.size, (0, 0, 0, 0))
        shadow.paste((0, 0, 0, 90), (0, 0), img)
        world.alpha_composite(shadow, (x + 1, y + 2))
        world.alpha_composite(img, (x, y))
        emit.alpha_composite(glow, (x, y))
    a = np.asarray(world.convert("RGB"), float) * (0.88 if not night_vision else 0.55)
    e = np.asarray(emit, float)
    mask = e[..., 3] > 0
    halo = np.zeros(a.shape[:2])
    ys, xs = np.nonzero(mask)
    if len(ys):
        yy, xx = np.mgrid[0:a.shape[0], 0:a.shape[1]]
        for img, glow, x, y in sprites:
            box = glow.getbbox()
            if box:
                cx, cy = x + (box[0] + box[2]) / 2, y + (box[1] + box[3]) / 2
                halo = np.maximum(halo, np.clip(1 - np.hypot(xx - cx, yy - cy) / 17, 0, 1) ** 1.6)
    a = a + halo[..., None] * np.array([18, 74, 56])
    a[mask] = e[..., :3][mask]
    if night_vision:
        lum = a @ [0.3, 0.59, 0.11]
        lum = lum * 1.35 + 10 + halo * 45
        lum[mask] = np.maximum(lum[mask] * 1.6, 215)
        a = np.stack([lum * 0.38, lum, lum * 0.42], axis=2)
        noise = np.random.default_rng(3).normal(0, 4, a.shape[:2])
        a = a + noise[..., None]
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


def zoom(img, z):
    return img.resize((img.width * z, img.height * z), Image.NEAREST)


def close(kind, who, frame, crouch):
    img, glow = pilot(kind, who, frame, crouch)
    base = decor(96, 64).crop((8, 8, 8 + S, 8 + S))
    return zoom(lit(base, [(img, glow, 0, 0)], False), 6)


def ingame(kind, who, night_vision):
    """Debout puis accroupi, à la taille réelle : zoom 1 au-dessus, zoom 2 dessous."""
    base = decor(112, 64)
    sprites = []
    for i, crouch in enumerate((False, True)):
        img, glow = pilot(kind, who, 0, crouch)
        sprites.append((img, glow, 6 + i * 52, 10))
    one = lit(base, sprites, night_vision)
    out = Image.new("RGB", (224, 64 + 6 + 128), (0, 0, 0))
    out.paste(one, (56, 0))
    out.paste(zoom(one, 2), (0, 70))
    return out


def camera(kind, who):
    """Flux du drone (zoom 2) : le drone au-dessus de la pièce, le pilote à l'écart."""
    w, h = 208, 126
    img, glow = pilot(kind, who, 0, True)
    base = decor(w, h)
    world = lit(base, [(img, glow, 26, 56)], False)
    d = ImageDraw.Draw(world)
    drone(d, 120, 46)
    a = np.asarray(world, float)
    yy, xx = np.mgrid[0:h, 0:w]
    seen = np.clip((112 - np.hypot(xx - 112, yy - 62)) / 14, 0.18, 1)
    wall = 140
    behind = (xx > wall) & ~((yy > h / 3) & (yy < h * 2 / 3))
    seen[behind] = 0.18
    lum = (a @ [0.3, 0.59, 0.11]) > 150
    seen[lum & (xx < 70)] = 1
    a = a * seen[..., None] * 1.3
    a = a * 0.87 + np.array([40, 90, 60]) * 0.13
    out = zoom(Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)), 2)
    d = ImageDraw.Draw(out, "RGBA")
    d.fontmode = "1"
    for y in range(0, out.height, 3):
        d.line((0, y, out.width, y), fill=(0, 0, 0, 34))
    for x, sx in ((6, 1), (out.width - 7, -1)):
        for y, sy in ((6, 1), (out.height - 7, -1)):
            d.line((x, y, x + sx * 18, y), fill=DIM)
            d.line((x, y, x, y + sy * 18), fill=DIM)
    text(d, 14, 10, "REC", DANGER)
    return out


def hud_thumb():
    """Autre lecture : le pilote en petite image dans l'interface du drone."""
    out = Image.new("RGB", (640, 250), (10, 14, 13))
    d = ImageDraw.Draw(out)
    d.fontmode = "1"
    for i, (who, label) in enumerate((("sean", "SEAN"), ("steve", "STEVE"))):
        x = 12 + i * 316
        feed = camera("A", who).resize((300, 182), Image.NEAREST)
        out.paste(feed, (x, 34))
        img, glow = pilot("A", who, 0, True)
        inset = zoom(lit(decor(96, 64).crop((8, 8, 8 + S, 8 + S)), [(img, glow, 0, 0)], False), 2)
        out.paste(inset, (x + 300 - 92, 34 + 182 - 92))
        d.rectangle((x + 208, 124, x + 296, 212), outline=ACCENT, width=2)
        text(d, x, 10, f"PILOTE : {label}", ACCENT)
    text(d, 12, 226, "Vignette incrustée : visible en permanence, même si Sean/Steve est hors champ.", TEXT)
    return out


def dead_signal_row():
    """Proposition A sur la tenue Dead Signal, peinte par le peintre du mod (lecture seule)."""
    names = [f"{p}{n}" for p in PREFIX.values() for n in ("mine_place_1", "mine_place_3", "mine_place_5")]
    lua = """
local pixels, painter = require('scripts/pixels'), require('scripts/player_outfit_painter')
local outfit = require('scripts/player_outfit')
local s = pixels.gameSheet(api, 'bs_actor_animations_iv2goons')
local s2 = pixels.gameSheet(api, 'bs_actor_animations')
for _, nom in ipairs({ %s }) do
	local q, sh = cadres('bs_actor_animations_iv2goons')[nom], s
	if not q then q, sh = cadres('bs_actor_animations')[nom], s2 end
	local m = pixels.crop(api, sh, q.x, q.y, q.w, q.h)
	rendre(nom, q.w, q.h, painter.paint(m, outfit.wearer(nom), nom))
end
""" % ", ".join(f"'{n}'" for n in names)
    painted, _ = atelier.peindre(["bs_actor_animations", "bs_actor_animations_iv2goons"], lua)
    REPAINT.update(painted)
    row = Image.new("RGB", (6 * 268, 264), (0, 0, 0))
    for i, who in enumerate(("sean", "steve")):
        for f in range(3):
            row.paste(close("A", who, f, False), ((i * 3 + f) * 268, 0))
    REPAINT.clear()
    return row


def main():
    titles = {
        "A": "A. TABLETTE À DEUX MAINS (recommandée) : pose de mine du jeu, tablette à la place de la mine",
        "B": "B. RADIOCOMMANDE À ANTENNES + PETIT ÉCRAN : pose de crochetage du jeu",
        "C": "C. MONITEUR AU POIGNET : un avant-bras en travers, l'autre main tapote (bras à dessiner)",
    }
    cell, gap, label = 264, 4, 80
    xs = [label + i * (cell + gap) + (16 if i >= 3 else 0) for i in range(6)]
    xn = xs[-1] + cell + 24
    xv = xn + 224 + 16
    xc = xv + 224 + 24
    width = xc + 416 + 12
    block = 30 + 2 * (cell + gap) + 10
    height = 70 + 3 * block + 300 + 310
    sheet = Image.new("RGB", (width, height), (16, 18, 20))
    d = ImageDraw.Draw(sheet)
    d.fontmode = "1"
    text(d, 12, 8, "DRONE : LE PILOTE REGARDE SON ÉCRAN (propositions, rien n'est intégré)", TEXT, 32)
    for x, s in ((xs[0], "DEBOUT, 3 images d'animation (x6)"), (xs[3], "ACCROUPI, 3 images (x6)"),
                 (xn, "EN JEU x1 et x2"), (xv, "VISION NOCTURNE"), (xc, "VU PAR LA CAMÉRA DU DRONE")):
        text(d, x, 46, s, DIM)
    y = 70
    for kind in "ABC":
        text(d, 12, y + 6, titles[kind], ACCENT)
        y += 30
        for who in ("sean", "steve"):
            text(d, 12, y + cell // 2 - 8, who.upper(), TEXT)
            for i in range(6):
                sheet.paste(close(kind, who, i % 3, i >= 3), (xs[i], y))
            sheet.paste(ingame(kind, who, False), (xn, y + 20))
            sheet.paste(ingame(kind, who, True), (xv, y + 20))
            sheet.paste(camera(kind, who), (xc, y + 6))
            y += cell + gap
        y += 10
    text(d, 12, y + 4, "A avec la tenue Dead Signal (Sean puis Steve)", ACCENT)
    sheet.paste(dead_signal_row(), (label, y + 30))
    y += 300
    text(d, 12, y + 4, "AUTRE LECTURE POSSIBLE de la demande : petite image du pilote dans l'interface du drone", ACCENT)
    sheet.paste(hud_thumb(), (label, y + 30))
    out = ROOT / "_reference/drone_pilote.png"
    sheet.save(out, optimize=True)
    print(out, sheet.size)


if __name__ == "__main__":
    main()
