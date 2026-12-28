#!/usr/bin/env python3
"""DEAD SIGNAL : planche de contrôle du festin (scripts/feast.lua, feast_art.lua, pose_feast).

Des scènes de 1 à 4 mangeurs sur de vrais corps de QUARANTAINE (sol et décor rendus par
map_antidote/render_map.py), composées par le vrai dessin Lua : quatre instants, vision
nocturne, pénombre, « Gore » réduit, et la taille du jeu. `--avant DOSSIER` ajoute en tête la
version précédente (images <classe>_<n>.png des cinq poses d'alors, anneau de 21 px).
Sortie : _reference/apercu_festin.png (images dérivées du jeu : elle ne se distribue pas).
"""
import argparse
import math
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageEnhance

import atelier
import zombie_sprites as zs
from apercu_animations import LUA, night

sys.path.insert(0, str(Path(__file__).resolve().parent / 'map_antidote'))
import render_map  # noqa: E402

OUT = atelier.RACINE / '_reference' / 'apercu_festin.png'
CATEGORIES = ('normal', 'soldier', 'sprinter', 'tank')
SIZE = 96  # px de monde par scène

SCENE = r'''
local art = require('scripts/feast_art')
for name, p in pairs(art.paint()) do rendre(name, p.w, p.h, p.bytes) end
local out, tag
local g = {
	image = function(name, x, y, angle, scale)
		if out then print(tag, 'I', name, x, y, angle or 0, scale or 1) end
	end,
	rect = function(c, x, y, w, h) if out then print(tag, 'R', c[1], c[2], c[3], x, y, w, h) end end,
}
local function run(layer, name, id, gore, grow, before, after)
	local scene = { x = 48, y = 48, angle = id * 1.3, grow = grow, gore = gore, time = 0 }
	scene.eaters, out = before, false
	art.over(g, scene)
	scene.eaters, scene.time, out, tag = after, 0.25, true, name
	art[layer](g, scene)
end
'''


def places(count):
    return [0.6 + k * 2 * math.pi / count for k in range(count)]


def corpses():
    """Quatre corps du décor de QUARANTAINE : la carte et leur centre."""
    carte = render_map.load_gdsmap(str(zs.DEFAULT_FILES / 'maps' / 'quarantine.gdsmap'))
    tex = render_map.Textures()
    found = []
    for group in carte['objects']:
        for d in group['data']:
            quad = d.get('quad')
            if group['class'] == 'map_decor' and isinstance(quad, str) and '_death_1_15' in quad:
                image = tex.get(quad)
                found.append((d['x'] + image.width / 2, d['y'] + image.height / 2))
    return carte, tex, found[:4]


def backgrounds():
    """Par corps : le sol sans lui, et lui seul (le reste du décor), pour glisser la mare dessous."""
    carte, tex, found = corpses()
    bare = dict(carte, objects=[dict(g, data=[d for d in g['data']
                                              if '_death_' not in str(d.get('quad'))])
                                for g in carte['objects']])
    reg = render_map.registre()
    out = []
    for cx, cy in found:
        tx, ty = int(cx // 16) - 4, int(cy // 16) - 4
        cells = []
        for source in (bare, carte):
            image = render_map.render(source, reg, (tx, ty, tx + 8, ty + 8), tex=tex)
            cell = Image.new('RGBA', (SIZE, SIZE), (8, 9, 11, 255))
            cell.paste(image, (round(SIZE / 2 - (cx - tx * 16)), round(SIZE / 2 - (cy - ty * 16))))
            cells.append(cell)
        ground, full = cells
        body = full.copy()
        mask = Image.eval(ImageChops.difference(ground.convert('RGB'), full.convert('RGB')).convert('L'),
                          lambda v: 255 if v else 0)
        body.putalpha(mask)
        out.append((ground, body))
    return out


def put(board, sprite, x, y, angle=0, scale=1):
    if scale != 1:
        sprite = sprite.resize((round(sprite.width * scale),) * 2, Image.NEAREST)
    if angle:
        sprite = sprite.rotate(-math.degrees(angle), Image.NEAREST, expand=True)
    board.alpha_composite(sprite, (round(x - sprite.width / 2), round(y - sprite.height / 2)))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--avant', type=Path)
    args = parser.parse_args()
    sheets, _ = atelier.peindre(['bs_actor_animations'],
                                LUA % ', '.join(f"'{c}'" for c in CATEGORIES))
    rects = zs.read_rects(zs.DEFAULT_FILES / 'textures' / 'zombies' / 'ds_zombie_normal.txt')

    def cut(category, frame):
        x, y, w, h = rects[f'ds_zombie_normal_pose_feast_{frame}']
        return sheets[category].crop((x, y, x + w, y + h))

    # instants : image de chaque mangeur, puis âge du repas
    moments = [((1, 5, 4, 1), 0.3), ((2, 1, 5, 3), 0.55), ((5, 3, 2, 4), 0.8), ((3, 4, 1, 2), 1.0)]
    floors = backgrounds()

    def eaters(count, frames):
        items = []
        for k, angle in enumerate(places(count)):
            x, y = 48 + 19 * math.cos(angle), 48 + 19 * math.sin(angle)
            items.append(f'{{x={x},y={y},rot={angle - math.pi / 2},frame={frames[k]}}}')
        return '{' + ','.join(items) + '}'

    def after(frames, grow, gore=True):
        calls = ''.join(f'run("{layer}", "{layer}{n}", {n + 1}, {"true" if gore else "false"}, {grow}, '
                        f'{eaters(n + 1, (1, 1, 1, 1))}, {eaters(n + 1, frames)})\n'
                        for n in range(4) for layer in ('under', 'over'))
        images, text = atelier.peindre([], SCENE + calls)
        row = Image.new('RGBA', (4 * SIZE, SIZE))

        def replay(cell, tag):
            draw = ImageDraw.Draw(cell)
            for line in text.splitlines():
                word = line.split()
                if word[0] != tag:
                    continue
                if word[1] == 'I':
                    x, y, angle, scale = map(float, word[3:7])
                    put(cell, images[word[2]], x, y, angle, scale)
                else:
                    r, g, b, x, y, w, h = map(float, word[2:9])
                    draw.rectangle((x, y, x + w - 1, y + h - 1), fill=(int(r), int(g), int(b), 255))

        for n in range(4):
            ground, body = floors[n]
            cell = ground.copy()
            replay(cell, f'under{n}')
            cell.alpha_composite(body)
            replay(cell, f'over{n}')
            for k, angle in enumerate(places(n + 1)):
                put(cell, cut(CATEGORIES[k % 4], frames[k]), 48 + 19 * math.cos(angle),
                    48 + 19 * math.sin(angle), angle - math.pi / 2)
            row.paste(cell, (n * SIZE, 0))
        return row

    def before():
        row = Image.new('RGBA', (4 * SIZE, SIZE))
        for n in range(4):
            cell = floors[n][0].copy()
            cell.alpha_composite(floors[n][1])
            for k, angle in enumerate([0.6 + i * 2.4 for i in range(n + 1)]):
                old = Image.open(args.avant / f'{CATEGORIES[k % 4]}_{(1, 5, 2, 4)[k]}.png').convert('RGBA')
                put(cell, old, 48 + 21 * math.cos(angle), 48 + 21 * math.sin(angle), angle - math.pi / 2)
            row.paste(cell, (n * SIZE, 0))
        return row

    def zoom(image, factor):
        return image.resize((image.width * factor, image.height * factor), Image.NEAREST).convert('RGB')

    rows = [after(frames, grow) for frames, grow in moments]
    parts = [('AVANT', zoom(before(), 4))] if args.avant else []
    parts += [(f'APRES, instant {i + 1}', zoom(row, 4)) for i, row in enumerate(rows)]
    parts += [('vision nocturne', night(zoom(rows[2], 4))),
              ('dans le noir', ImageEnhance.Brightness(zoom(rows[2], 4)).enhance(0.35)),
              ('Gore reduit', zoom(after((2, 1, 5, 3), 0.8, gore=False), 4)),
              ('taille du jeu (x2)', zoom(rows[1], 2))]
    board = Image.new('RGB', (4 * SIZE * 4, sum(p.height + 18 for _, p in parts)), (24, 26, 26))
    draw, y = ImageDraw.Draw(board), 0
    for name, part in parts:
        draw.text((6, y + 4), name, fill=(235, 235, 220))
        board.paste(part, (0, y + 18))
        y += part.height + 18
    board.save(OUT, optimize=True)
    print(OUT, board.size)


if __name__ == '__main__':
    main()
