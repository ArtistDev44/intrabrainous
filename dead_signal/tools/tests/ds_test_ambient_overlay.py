#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Tests Python ds_ — superposition ambiante ANIMÉE « nuages toxiques ».

Verrouille :
  - texture de REPLI : RGBA 1920x1080, alpha max 13/255 ~= 0.051, min 2/255,
    moyen ~0.021, 0 % > 0.25, vert toxique dominant, et correspondance EXACTE
    avec la sortie du générateur (déterminisme, graine 20240902, scale 0.24) ;
  - simulation numpy MIROIR du shader (tools/generate_ambient_clouds.py) :
    écran de chargement discret (max 0.18), passe de jeu visible mais
    transparente (max 0.46), mouvement et déformation entre t=0/2/4 s ;
  - contrat du module ambient_overlay.lua : API shader RÉELLE (newShader,
    setShader, send, u_time, effect), interface préservée pour le câblage
    parent (apply/restore/update/setEnabled/setZombieActive/setModDirectory +
    singleton DOT), priorité > -1, repli texture journalisé, restore qui
    réinitialise le shader, avance du temps par update(dt) ;
  - les anciennes propositions de diagnostics/ambient_concepts/ sont INTACTES
    (md5 figés) et la planche 3 temps existe.

Usage : python3 -m unittest ds_test_ambient_overlay -v   (depuis tools/tests)
"""
import hashlib
import importlib.util
import re
import unittest
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[3]          # racine intrabrainous
FILES = ROOT / 'dead_signal' / 'files'
TOOLS = ROOT / 'dead_signal' / 'tools'
TEX = FILES / 'textures' / 'effects' / 'ds_ambient_toxic_clouds.png'
MODULE = FILES / 'scripts' / 'ambient_overlay.lua'
GEN = TOOLS / 'generate_ambient_clouds.py'
DIAG = ROOT / 'diagnostics' / 'ambient_concepts'
BOARD = DIAG / 'ambiance_animee_t0_t2_t4.png'

FALLBACK_SCALE = 0.24
ALPHA_MAX_8BIT = 13          # round(255 * 0.21 * 0.24) = 13 -> 13/255 ~= 0.051
ALPHA_MIN_8BIT = 2           # round(255 * 0.035 * 0.24) = 2

OLD_MD5 = {
    'ambiance_1_brume_diffuse.png': '5c2577991eeeede95578a9da8c13da03',
    'ambiance_2_nuages_toxiques.png': '747237015b045166607aa9d280e99834',
    'ambiance_3_voile_spectral.png': 'b31af0ae91d99b1e02b73d0b4a26ef39',
    'comparaison.png': '5a3afec7198b57fdb6196da71ad790d9',
    'ambiance_2_nuages_toxiques_50pct.png': '059023261eceee1cc097ae8945813c7b',
}


def load_gen():
    spec = importlib.util.spec_from_file_location('generate_ambient_clouds', GEN)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def md5(path):
    return hashlib.md5(Path(path).read_bytes()).hexdigest()


class TestFallbackTexture(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not TEX.exists():
            raise unittest.SkipTest(f'texture absente : {TEX}')
        cls.rgba = np.asarray(Image.open(TEX).convert('RGBA'), dtype=np.uint8)

    def test_dimensions_et_mode(self):
        self.assertEqual(self.rgba.shape, (1080, 1920, 4))

    def test_alpha_max_environ_005(self):
        a = self.rgba[..., 3]
        self.assertEqual(int(a.max()), ALPHA_MAX_8BIT,
                         f'alpha max {a.max()}/255 != 13/255 (~0.051)')
        self.assertLessEqual(a.max() / 255.0, 0.051)

    def test_alpha_min_plancher_plein_cadre(self):
        a = self.rgba[..., 3]
        self.assertEqual(int(a.min()), ALPHA_MIN_8BIT)
        self.assertGreater(int(a.min()), 0)

    def test_alpha_moyen_et_seuils(self):
        a = self.rgba[..., 3].astype(np.float64) / 255.0
        self.assertAlmostEqual(float(a.mean()), 0.0209, delta=0.002)
        self.assertEqual(float((a > 0.25).mean()) * 100.0, 0.0)
        self.assertEqual(float((a > 0.051).mean()) * 100.0, 0.0,
                         'aucun pixel au-dessus de la cible max ~0.05')

    def test_vert_toxique_dominant(self):
        a = self.rgba[..., 3]
        mask = a > 0
        rgb = self.rgba[..., :3].astype(np.float64)
        r = rgb[..., 0][mask].mean()
        g = rgb[..., 1][mask].mean()
        b = rgb[..., 2][mask].mean()
        self.assertGreater(g, r, 'le vert doit dominer le rouge')
        self.assertGreater(g, b, 'le vert doit dominer le bleu')

    def test_correspond_exactement_au_generateur(self):
        """Déterminisme : la texture == sortie du générateur (graine + scale)."""
        gen = load_gen()
        color, alpha = gen.variant_2_nuages_toxiques(1920, 1080)
        a = np.clip(alpha * FALLBACK_SCALE, 0.0, 1.0)
        exp_rgb = np.clip(color * 255.0 + 0.5, 0, 255).astype(np.uint8)
        exp_a = np.clip(a * 255.0 + 0.5, 0, 255).astype(np.uint8)
        self.assertTrue(np.array_equal(self.rgba[..., :3], exp_rgb), 'RGB different')
        self.assertTrue(np.array_equal(self.rgba[..., 3], exp_a), 'alpha different')


class TestShaderSimulation(unittest.TestCase):
    """Statistiques de la simulation numpy miroir du SHADER_GLSL."""

    @classmethod
    def setUpClass(cls):
        cls.gen = load_gen()

    def test_alpha_max_et_moyen_aux_temps(self):
        # view=None : chargement ; sinon passe de jeu, en unités du monde.
        for view, top, low, high in ((None, 0.18, 0.05, 0.14),
                                     ((0, 0, 1920, 1080), 0.46, 0.15, 0.35)):
            for t in (0.0, 2.0, 4.0):
                with self.subTest(view=view, t=t):
                    _rgb, a = self.gen.simulate_shader_frame(t, 320, 180, view=view)
                    self.assertLessEqual(float(a.max()), top + 1e-6)
                    self.assertGreaterEqual(float(a.max()), top * 0.9, 'des coeurs de nuage')
                    self.assertGreaterEqual(float(a.mean()), low, 'visible')
                    self.assertLessEqual(float(a.mean()), high, 'transparent')

    def test_constantes_identiques_au_module_lua(self):
        src = MODULE.read_text(encoding='utf-8')
        for lua, value in (('ALPHA_MAX', self.gen.SHADER_AMAX),
                           ('ALPHA_FLOOR', self.gen.SHADER_FLOOR),
                           ('LOADING_ALPHA_MAX', self.gen.LOADING_AMAX),
                           ('LOADING_ALPHA_FLOOR', self.gen.LOADING_FLOOR),
                           ('WORLD_CELL', self.gen.SHADER_CELL),
                           ('SHADER_SCALE', self.gen.SHADER_SCALE)):
            m = re.search(rf'ambient_overlay\.{lua}\s*=\s*([0-9.]+)', src)
            self.assertAlmostEqual(float(m.group(1)), value, places=6, msg=lua)
        self.assertIn(f'smoothstep({self.gen.SHADER_LO:.2f}, {self.gen.SHADER_HI:.2f}, raw)', src)
        self.assertIn('vec2(t * {:g}, t * {:g})'.format(*self.gen.SHADER_ADV1), src)
        self.assertIn('vec2(t * {:g}, t * {:g})'.format(*self.gen.SHADER_ADV2), src)

    def test_mouvement_et_deformation_entre_les_temps(self):
        _r0, a0 = self.gen.simulate_shader_frame(0.0, 320, 180)
        _r2, a2 = self.gen.simulate_shader_frame(2.0, 320, 180)
        _r4, a4 = self.gen.simulate_shader_frame(4.0, 320, 180)
        d02 = np.abs(a2 - a0)
        d24 = np.abs(a4 - a2)
        self.assertGreater(float(d02.mean()), 0.0005, 'mouvement t0 -> t2')
        self.assertGreater(float(d24.mean()), 0.0005, 'mouvement t2 -> t4')
        self.assertGreater(float(d02.max()), 0.005, 'deplacement local visible')
        self.assertFalse(np.array_equal(a0, a2), 'les formes doivent evoluer')
        self.assertFalse(np.array_equal(a2, a4), 'les formes doivent evoluer')

    def test_couleurs_toxiques(self):
        rgb, a = self.gen.simulate_shader_frame(0.0, 160, 90)
        mask = a > 0.02
        r = float(rgb[..., 0][mask].mean())
        g = float(rgb[..., 1][mask].mean())
        b = float(rgb[..., 2][mask].mean())
        self.assertGreater(g, r, 'vert dominant')
        self.assertGreater(g, b, 'vert dominant')


class TestModuleContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not MODULE.exists():
            raise unittest.SkipTest(f'module absent : {MODULE}')
        cls.src = MODULE.read_text(encoding='utf-8')

    def test_api_shader_reelle(self):
        for token in ('newShader', 'setShader', ':send', 'u_time', 'effect(',
                      'u_rect', 'u_alphaMax'):
            self.assertIn(token, self.src, f'token shader absent : {token}')

    def test_interface_preservee_pour_le_cablage_parent(self):
        for fn in ('function api:apply', 'function api:restore',
                   'function api:update', 'function api:drawFrame',
                   'function api:setEnabled', 'function api:setZombieActive',
                   'function api:setModDirectory', 'function api:isApplied',
                   'function ambient_overlay.get', 'function ambient_overlay.apply',
                   'function ambient_overlay.restore', 'function ambient_overlay.update',
                   'function ambient_overlay.setEnabled',
                   'function ambient_overlay.setZombieActive',
                   'function ambient_overlay.setModDirectory'):
            self.assertIn(fn, self.src, f'interface absente : {fn}')

    def test_priorite_au_dessus_du_hud_et_alpha(self):
        m = re.search(r'ambient_overlay\.LAYER_PRIORITY\s*=\s*(-?\d+)', self.src)
        self.assertIsNotNone(m)
        self.assertGreater(int(m.group(1)), -1)
        m2 = re.search(r'ambient_overlay\.ALPHA_MAX\s*=\s*([0-9.]+)', self.src)
        self.assertIsNotNone(m2)
        self.assertGreaterEqual(float(m2.group(1)), 0.3, 'nuages visibles en partie')
        self.assertLessEqual(float(m2.group(1)), 0.6, 'nuages transparents')

    def test_repli_texture_journalise_et_referencee(self):
        self.assertIn('newImage', self.src)
        self.assertIn('repli texture statique', self.src)
        m = re.search(r"TEXTURE_PATH\s*=\s*'([^']+)'", self.src)
        self.assertIsNotNone(m)
        self.assertTrue((FILES / m.group(1)).exists(),
                        f"texture referencee absente : {m.group(1)}")

    def test_restore_reinitialise_le_shader(self):
        self.assertIn('g.setShader()', self.src, 'reset du shader par defaut')
        self.assertIn('release', self.src)
        self.assertIn('state.time = 0', self.src)

    def test_temps_avance_par_update_dt(self):
        self.assertIn('function api:update(dt)', self.src)
        self.assertIn('state.time = state.time + (tonumber(dt) or 0)', self.src)

    def test_pas_de_chemin_absolu(self):
        self.assertNotRegex(self.src, r'([A-Za-z]:\\|/home/|/Users/|/tmp/)')


class TestLivrablesDiagnostics(unittest.TestCase):
    def test_anciennes_propositions_intactes(self):
        for name, expected in OLD_MD5.items():
            p = DIAG / name
            self.assertTrue(p.exists(), f'{name} absent')
            self.assertEqual(md5(p), expected, f'{name} a ete modifie')

    @unittest.skipUnless(BOARD.exists(), 'planche 3 temps absente')
    def test_planche_3_temps(self):
        with Image.open(BOARD) as img:
            w, h = img.size
        self.assertGreaterEqual(w, 1900)
        self.assertGreaterEqual(h, 400)


if __name__ == '__main__':
    unittest.main(verbosity=2)
