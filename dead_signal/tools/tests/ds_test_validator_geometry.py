#!/usr/bin/env python3
"""Tests Python ds_ — détection des régressions géométriques par validate_assets.

Tests NÉGATIFS : reconstruit les défauts qui causaient les « blobs » et les
« étirements » (dimensions variables dans une animation, contenu décentré,
contenu rogné, frame quasi vide/vide) et vérifie que les contrôles de
validate_assets.py les-signalent bien. Si ces tests passent, le validateur
attrapera toute réintroduction du bug.

Usage : python3 ds_test_validator_geometry.py   (depuis tools/tests)
"""
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image, ImageDraw

TOOLS = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(TOOLS))
import validate_assets as va  # noqa: E402


def make_frame(w, h, draw_fn=None):
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    if draw_fn:
        draw_fn(ImageDraw.Draw(img), w, h)
    return img


def centered_block(draw, w, h):
    draw.rectangle((w // 2 - 3, h // 2 - 3, w // 2 + 3, h // 2 + 3),
                   fill=(90, 100, 80, 255))


class TestDetecteVariationsDimensions(unittest.TestCase):
    def setUp(self):
        va.errors.clear()

    def run_geometry(self, frames, zombie_sheet=True):
        width = sum(f.size[0] for _name, f in frames) + 4
        height = max(f.size[1] for _name, f in frames) + 4
        sheet = Image.new('RGBA', (width, height), (0, 0, 0, 0))
        x = 2
        placed = []
        for name, frame in frames:
            sheet.paste(frame, (x, 2), frame)
            placed.append((name, x, 2, frame.size[0], frame.size[1]))
            x += frame.size[0] + 2
        va.check_frame_geometry('synthetic.txt', sheet, placed,
                                zombie_sheet=zombie_sheet)
        return list(va.errors)

    def test_detecte_variation_de_hauteur_dans_une_animation(self):
        """Le bug original : melee h=26 vs h=35 dans la même animation."""
        frames = [
            ('ds_zombie_normal_unarmed_melee_1',
             make_frame(19, 35, centered_block)),
            ('ds_zombie_normal_unarmed_melee_2',
             make_frame(19, 26, centered_block)),
        ]
        errors = self.run_geometry(frames)
        self.assertTrue(any('variation excessive' in e for e in errors),
                        f'non détecté : {errors}')

    def test_accepte_des_dimensiones_uniformes(self):
        frames = [
            ('ds_zombie_normal_unarmed_melee_1',
             make_frame(36, 44, centered_block)),
            ('ds_zombie_normal_unarmed_melee_2',
             make_frame(36, 44, centered_block)),
        ]
        errors = self.run_geometry(frames)
        self.assertEqual(errors, [])

    def test_detecte_contenu_decentre(self):
        """Le bug des cadavres : contenu 13 px sous le centre du quad."""
        def low_content(draw, w, h):
            draw.rectangle((w // 2 - 4, h - 8, w // 2 + 4, h - 2),
                           fill=(90, 100, 80, 255))
        frames = [('ds_zombie_normal_death_1_13',
                   make_frame(21, 50, low_content))]
        errors = self.run_geometry(frames)
        self.assertTrue(any('décentré' in e for e in errors),
                        f'non détecté : {errors}')

    def test_detecte_contenu_rogne(self):
        def edge_content(draw, w, h):
            draw.rectangle((0, h // 2 - 3, 6, h // 2 + 3),
                           fill=(90, 100, 80, 255))
        frames = [('ds_zombie_normal_unarmed_idle_1',
                   make_frame(24, 12, edge_content))]
        errors = self.run_geometry(frames)
        self.assertTrue(any('rogné' in e for e in errors),
                        f'non détecté : {errors}')

    def test_detecte_frame_quasi_vide(self):
        def speck(draw, w, h):
            draw.point((w // 2, h // 2), fill=(90, 100, 80, 255))
        frames = [('ds_zombie_normal_death_1_7',
                   make_frame(22, 21, speck))]
        errors = self.run_geometry(frames)
        self.assertTrue(any('minuscule' in e or 'quasi vide' in e
                            for e in errors), f'non détecté : {errors}')


class TestDetecteFrameVideEndToEnd(unittest.TestCase):
    def setUp(self):
        va.errors.clear()

    def test_check_parsing_signale_frame_vide_et_rect_invalide(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            png = tmp / 'ds_fake.png'
            txt = tmp / 'ds_fake.txt'
            sheet = Image.new('RGBA', (64, 64), (0, 0, 0, 0))
            d = ImageDraw.Draw(sheet)
            d.rectangle((4, 4, 8, 8), fill=(90, 100, 80, 255))
            sheet.save(png)
            txt.write_text(
                'ds_fake_a_1 = 2 2 9 9\n'      # valide
                'ds_fake_a_2 = 30 30 9 9\n'    # vide
                'ds_fake_a_3 = 60 60 9 9\n',   # hors limites
                encoding='utf-8')
            va.check_parsing(str(txt), str(png))
        joined = '\n'.join(va.errors)
        self.assertIn('frame vide', joined)
        self.assertIn('hors limites', joined)


class TestPlancheZombieLivree(unittest.TestCase):
    """Une planche de zombie livrée doit être vide et complète."""

    def setUp(self):
        va.errors.clear()

    def check(self, change_png=None, change_txt=lambda text: text):
        source = TOOLS.parent / 'files' / 'textures' / 'zombies' / 'ds_zombie_tank.txt'
        with tempfile.TemporaryDirectory() as tmp:
            txt = Path(tmp) / 'ds_zombie_tank.txt'
            txt.write_text(change_txt(source.read_text(encoding='utf-8')), encoding='utf-8')
            sheet = Image.new('RGBA', (510, 1273))
            if change_png:
                change_png(sheet)
            sheet.save(txt.with_suffix('.png'))
            va.check_parsing(str(txt), str(txt.with_suffix('.png')))
        return '\n'.join(va.errors)

    def test_planche_vide_acceptee(self):
        self.assertEqual(self.check(), '')

    def test_pixel_visible_ou_cache_refuse(self):
        """Même une couleur sous une transparence totale serait un pixel livré."""
        for rgba in ((90, 100, 80, 255), (90, 100, 80, 0)):
            va.errors.clear()
            with self.subTest(pixel=rgba):
                self.assertIn('image non vide',
                              self.check(lambda sheet: sheet.putpixel((9, 9), rgba)))

    def test_mise_en_page_incomplete_ou_deformee(self):
        self.assertIn('1 frame(s) absente(s)', self.check(
            change_txt=lambda text: text.split('\n', 1)[1]))
        va.errors.clear()
        self.assertIn('dims TXT 25x12', self.check(
            change_txt=lambda text: text.replace('idle_1 = 1 1 24 12', 'idle_1 = 1 1 25 12')))


if __name__ == '__main__':
    unittest.main(verbosity=2)
