#!/usr/bin/env python3
"""DEAD SIGNAL : planche de contrôle des animations de zombies (scripts/zombie_anim.lua).

Peint les planches avec le vrai peintre Lua (images du jeu extraites localement), puis
assemble torse et jambes comme en jeu. Sortie : _reference/apercu_animations.png (images
dérivées du jeu : elle reste sur cette machine et ne se distribue pas).
"""
import numpy as np
from PIL import Image, ImageDraw

import atelier
import zombie_sprites as zs

SCALE = 5
OUT = atelier.RACINE / '_reference' / 'apercu_animations.png'
CATEGORIES = ('normal', 'soldier', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer')
ROWS = (
    ('debout (avant)', [('unarmed_walk_1', 'legs_walk_1'), ('unarmed_walk_8', 'legs_walk_8')]),
    ('boiteux A', [(f'pose_gait_{i}', f'pose_drag_{2 * i - 1}') for i in range(1, 5)]),
    ('boiteux B', [(f'pose_gait_{i}', f'pose_drag_{7 + 2 * i - 9}') for i in range(5, 9)]),
    ('boiteux C', [(f'pose_gait_{i}', f'pose_drag_{2 * i - 17}') for i in range(9, 13)]),
    ('reveil', [(f'pose_wake_{i}', None) for i in range(1, 4)]),
    ('elan', [(f'pose_wind_{i}', None) for i in range(1, 3)]),
    ('annonce', [(f'pose_tell_{i}', None) for i in range(1, 5)]),
    ('repos : balance, spasmes, tete', [(f'pose_idle_{i}', None) for i in range(1, 7)]),
    ('martelage a deux mains', [(f'pose_bang_{i}', None) for i in range(1, 4)]),
    ('festin', [(f'pose_feast_{i}', None) for i in range(1, 6)]),
)
LUA = r'''
local pixels, painter = require('scripts/pixels'), require('scripts/zombie_painter')
local data = require('scripts/zombie_painter_data')
local quads, sheet = cadres(data.SHEET), pixels.gameSheet(api, data.SHEET)
local sources = painter.prepare(function(frame)
	local q = quads[frame.source]
	return pixels.crop(api, sheet, q.x, q.y, q.w, q.h)
end)
local frames = painter.frames()
for _, category in ipairs({ %s }) do rendre(category, frames.w, frames.h, painter.paint(sources, category)) end
'''


def night(image):
    """Approximation de la vision nocturne : clarté seule, teinte verte."""
    a = np.asarray(image.convert('RGB'), dtype=float)
    lum = np.clip((a @ [0.3, 0.59, 0.11]) * 1.25 + 8, 0, 255)
    return Image.fromarray(np.stack([lum * 0.35, lum, lum * 0.4], axis=2).astype(np.uint8))


def main():
    sheets, _ = atelier.peindre(['bs_actor_animations'],
                                LUA % ', '.join(f"'{c}'" for c in CATEGORIES))
    rects = zs.read_rects(zs.DEFAULT_FILES / 'textures' / 'zombies' / 'ds_zombie_normal.txt')

    def cut(category, suffix):
        x, y, w, h = rects[f'ds_zombie_normal_{suffix}']
        return sheets[category].crop((x, y, x + w, y + h))

    def actor(category, torso, legs):
        cell = Image.new('RGBA', (38, 44), (58, 62, 60, 255))
        for suffix in (legs, torso):
            if suffix:
                im = cut(category, suffix)
                cell.alpha_composite(im, (19 - im.width // 2, 22 - im.height // 2))
        return cell.resize((38 * SCALE, 44 * SCALE), Image.NEAREST)

    label, gap, cw, ch = 100, 16, 38 * SCALE, 44 * SCALE
    bands = [ROWS[:-3], ROWS[-3:]]  # marche et attaque, puis repos, porte et festin
    width = label + max(sum(len(cells) * cw + gap for _, cells in band) for band in bands)
    band_height = 24 + len(CATEGORIES) * (ch + 4)
    height = band_height * len(bands)
    board = Image.new('RGB', (width, height), (24, 26, 26))
    draw = ImageDraw.Draw(board)
    for n, band in enumerate(bands):
        x, top = label, n * band_height
        for name, cells in band:
            draw.text((x + 4, top + 6), name, fill=(235, 235, 220))
            for row, category in enumerate(CATEGORIES):
                for i, (torso, legs) in enumerate(cells):
                    board.paste(actor(category, torso, legs), (x + i * cw, top + 24 + row * (ch + 4)))
            x += len(cells) * cw + gap
        for row, category in enumerate(CATEGORIES):
            draw.text((6, top + 24 + row * (ch + 4) + ch // 2), category, fill=(255, 220, 120))
    both = Image.new('RGB', (width, height * 2), (0, 0, 0))
    both.paste(board, (0, 0))
    both.paste(night(board), (0, height))
    both.save(OUT, optimize=True)
    print(OUT, both.size)


if __name__ == '__main__':
    main()
