#!/usr/bin/env python3
"""Tests Python ds_ — assets d'effets DEAD SIGNAL (ds_explosion.*, ds_decals.*).

Vérifie les IDs consommables par le Lua parent (explosion de zombie),
les frames non vides à alpha binaire, l'expansion du burst et la couleur
olive très sombre des flaques de sang vert.

Usage : python3 ds_test_effects_assets.py   (depuis tools/tests)
"""
import unittest
from pathlib import Path

from PIL import Image

FILES = Path(__file__).resolve().parent.parent.parent / 'files'
EFF = FILES / 'textures' / 'effects'

EXPLOSION_IDS = ([f'ds_explosion_{i}' for i in range(1, 7)]
                 + [f'ds_explosion_decal_{i}' for i in range(1, 4)]
                 + [f'ds_gib_{i}' for i in range(1, 5)])
DECAL_IDS = (['decal_blood_1', 'decal_blood_2', 'decal_blood_3',
              'decal_impact_1', 'decal_scorch_1']
             + [f'ds_blood_{shape}_{i}' for shape in ('green', 'b', 'c', 'trail', 'drag', 'drip')
                for i in range(1, 5)]
             + [f'ds_hit_green_{i}' for i in range(1, 7)]
             + [f'ds_hitbig_green_{i}' for i in range(1, 7)]
             + [f'ds_gib_blood_{i}' for i in range(1, 4)])


def load_sheet(name):
    png = EFF / f'{name}.png'
    txt = png.with_suffix('.txt')
    img = Image.open(png).convert('RGBA')
    entries = {}
    for line in txt.read_text(encoding='utf-8').splitlines():
        if ' = ' not in line:
            continue
        key, values = line.split(' = ', 1)
        entries[key] = tuple(int(v) for v in values.split())
    return img, entries


def crop(img, rect):
    x, y, w, h = rect
    return img.crop((x, y, x + w, y + h))


def ink(frame):
    return sum(frame.getchannel('A').histogram()[1:])


class TestExplosionAssets(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.img, cls.entries = load_sheet('ds_explosion')

    def test_ids_attendus(self):
        self.assertEqual(set(self.entries), set(EXPLOSION_IDS))

    def test_rectangles_dans_limites_et_frames_non_vides(self):
        sheet_w, sheet_h = self.img.size
        for name, (x, y, w, h) in self.entries.items():
            with self.subTest(frame=name):
                self.assertGreater(w, 0)
                self.assertGreater(h, 0)
                self.assertLessEqual(x + w, sheet_w)
                self.assertLessEqual(y + h, sheet_h)
                frame = crop(self.img, (x, y, w, h))
                self.assertIsNotNone(frame.getbbox(), 'frame vide')
                self.assertGreaterEqual(ink(frame), 0.02 * w * h,
                                        'frame quasi vide')

    def test_alpha_binaire(self):
        hist = self.img.getchannel('A').histogram()
        self.assertEqual(sum(hist[1:255]), 0)

    def test_le_burst_s_etend(self):
        first = crop(self.img, self.entries['ds_explosion_1'])
        last = crop(self.img, self.entries['ds_explosion_6'])
        bb_first = first.getbbox()
        bb_last = last.getbbox()
        width_first = bb_first[2] - bb_first[0]
        width_last = bb_last[2] - bb_last[0]
        self.assertGreater(width_last, width_first * 2,
                           'le burst ne s\'étend pas')
        self.assertGreater(ink(last), ink(first) * 2,
                           'le burst ne gagne pas en matière')

    def test_les_gibs_sont_petits(self):
        for i in range(1, 5):
            _x, _y, w, h = self.entries[f'ds_gib_{i}']
            self.assertLessEqual(max(w, h), 16)

    def test_les_decals_d_explosion_existent(self):
        for i in range(1, 4):
            frame = crop(self.img, self.entries[f'ds_explosion_decal_{i}'])
            self.assertGreater(ink(frame), 100)


class TestDecalsAssets(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.img, cls.entries = load_sheet('ds_decals')

    def test_ids_attendus(self):
        self.assertEqual(set(self.entries), set(DECAL_IDS))

    def test_frames_non_vides_alpha_binaire(self):
        for name, rect in self.entries.items():
            with self.subTest(frame=name):
                frame = crop(self.img, rect)
                self.assertIsNotNone(frame.getbbox(), 'frame vide')
                if not name.startswith('ds_blood'):
                    self.assertEqual(sum(frame.getchannel('A').histogram()[1:255]), 0)

    def test_le_sang_au_sol_est_dilue_et_petit(self):
        """Ni buisson ni aplat : on voit le décor et les infectés au travers."""
        for name, rect in self.entries.items():
            if not name.startswith('ds_blood'):
                continue
            frame = crop(self.img, rect).convert('RGBA')
            with self.subTest(decal=name):
                self.assertLessEqual(max(p[3] for p in frame.getdata()), 130)
                left, top, right, bottom = frame.getbbox()
                self.assertLessEqual(max(right - left, bottom - top), 46)

    def test_tout_le_sang_de_zombie_est_vert(self):
        """Flaques, gerbes et débris : le vert domine nettement, sans pixel rouge."""
        for name, rect in self.entries.items():
            if not name.startswith(('ds_blood', 'ds_hit', 'ds_gib')):
                continue
            frame = crop(self.img, rect).convert('RGBA')
            px = [p for p in frame.getdata() if p[3] > 0]
            with self.subTest(decal=name):
                self.assertGreater(len(px), 5)
                # seuls les éclats d'os (pâles, à peine plus rouges que verts) font exception
                self.assertFalse([p for p in px if p[0] > p[1] * 1.15], 'pixel rouge')
                self.assertGreater(sum(p[1] for p in px), 1.3 * sum(p[0] for p in px))


if __name__ == '__main__':
    unittest.main(verbosity=2)
