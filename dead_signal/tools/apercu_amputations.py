#!/usr/bin/env python3
"""DEAD SIGNAL : planche de contrôle des rampants et des amputés (scripts/maim.lua).

Sortie : _reference/apercu_amputations.png (images dérivées du jeu : elle reste sur cette
machine). Moitié haute en couleurs, moitié basse en vision nocturne.
"""
from PIL import Image, ImageDraw

import atelier
import apercu_animations as anims
import zombie_sprites as zs

OUT = atelier.RACINE / '_reference' / 'apercu_amputations.png'
CATEGORIES = ('normal', 'soldier', 'sprinter', 'tank', 'spitter')
BANDS = (
    (('rampant : avance', range(1, 5), 'pose_crawl'), ('repos', range(5, 7), 'pose_crawl'),
     ('attaque', range(7, 9), 'pose_crawl'), ('mort', range(9, 11), 'pose_crawl')),
    (('sans bras gauche : marche', range(1, 5), 'pose_maim'), ('repos', range(5, 7), 'pose_maim'),
     ('attaque', range(7, 9), 'pose_maim'), ('mort', range(9, 10), 'pose_maim')),
    (('sans bras droit : marche', range(10, 14), 'pose_maim'), ('repos', range(14, 16), 'pose_maim'),
     ('attaque', range(16, 18), 'pose_maim'), ('mort', range(18, 19), 'pose_maim')),
    (('sans les deux bras', range(19, 23), 'pose_maim'), ('repos', range(23, 25), 'pose_maim'),
     ('attaque', range(25, 27), 'pose_maim'), ('mort', range(27, 28), 'pose_maim')),
    (('sans tete', range(28, 29), 'pose_maim'), ('trainee', range(1, 2), 'pose_stump'),
     ('membres au sol', range(1, 4), 'pose_limb')),
)
SCALE = 4


def main():
    sheets, _ = atelier.peindre(['bs_actor_animations'],
                                anims.LUA % ', '.join(f"'{c}'" for c in CATEGORIES))
    rects = zs.read_rects(zs.DEFAULT_FILES / 'textures' / 'zombies' / 'ds_zombie_normal.txt')

    def actor(category, suffix):
        x, y, w, h = rects[f'ds_zombie_normal_{suffix}']
        image = sheets[category].crop((x, y, x + w, y + h))
        cell = Image.new('RGBA', (38, 50), (58, 62, 60, 255))
        cell.alpha_composite(image, (19 - w // 2, 25 - h // 2))
        return cell.resize((38 * SCALE, 50 * SCALE), Image.NEAREST)

    label, gap, cw, ch = 80, 14, 38 * SCALE, 50 * SCALE
    width = label + max(sum(len(r) * cw + gap for _, r, _ in band) for band in BANDS)
    band_height = 22 + len(CATEGORIES) * (ch + 3)
    board = Image.new('RGB', (width, band_height * len(BANDS)), (24, 26, 26))
    draw = ImageDraw.Draw(board)
    for n, band in enumerate(BANDS):
        x, top = label, n * band_height
        for name, numbers, group in band:
            draw.text((x + 4, top + 6), name, fill=(235, 235, 220))
            for row, category in enumerate(CATEGORIES):
                for i, number in enumerate(numbers):
                    board.paste(actor(category, f'{group}_{number}'),
                                (x + i * cw, top + 22 + row * (ch + 3)))
            x += len(numbers) * cw + gap
        for row, category in enumerate(CATEGORIES):
            draw.text((6, top + 22 + row * (ch + 3) + ch // 2), category, fill=(255, 220, 120))
    both = Image.new('RGB', (width, board.height * 2))
    both.paste(board, (0, 0))
    both.paste(anims.night(board), (0, board.height))
    both.save(OUT, optimize=True)
    print(OUT, both.size)


if __name__ == '__main__':
    main()
