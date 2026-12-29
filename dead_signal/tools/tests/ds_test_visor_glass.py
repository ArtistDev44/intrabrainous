#!/usr/bin/env python3
"""Le verre brisé de la visière : images livrées (tools/generate_visor_glass.py) et accord avec
scripts/gasmask_view.lua, dont le vrai GLSL est exécuté hors écran.

Usage : python3 ds_test_visor_glass.py   (depuis tools/tests)
"""
import re
import sys
import unittest
from pathlib import Path

import numpy as np
from PIL import Image

OUTILS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(OUTILS))
import apercu_visiere  # noqa: E402
import generate_visor_glass as verre  # noqa: E402

VUE = apercu_visiere.VUE


def constante(nom):
    return float(re.search(rf'view\.{nom} = ([\d.]+)', VUE).group(1))


def lis(genre, reseau, palier):
    return np.asarray(Image.open(verre.SORTIE / f'ds_{genre}_{reseau}_{palier}.png'))


class TestImages(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.verres = {(r, p): lis('glass', r, p) for r in range(1, verre.VARIANTES + 1)
                      for p in range(1, verre.PALIERS + 1)}
        cls.vide = {cle: v[..., 3] < 128 for cle, v in cls.verres.items()}
        y, x = np.mgrid[0:verre.GH, 0:verre.GW]
        cls.rayon = (np.abs((x + .5) / verre.GW * 2 - 1) ** 4 + np.abs((y + .5) / verre.GH * 2 - 1) ** 4) ** .25

    def test_accord_avec_le_jeu(self):
        self.assertEqual(constante('LEVELS'), verre.PALIERS)
        self.assertEqual(constante('NETWORKS'), verre.VARIANTES)
        self.assertEqual(constante('GLASS_PX'), verre.DECALAGE)
        self.assertAlmostEqual(float(re.search(r'1\.0 \+ ([\d.]+) \* \(piece\.b', VUE).group(1)), 2 * verre.CLARTE)

    def test_toutes_les_images_et_rien_d_autre(self):
        attendu = {f'ds_{g}_{r}_{p}.png' for g in ('glass', 'crack') for r, p in self.verres}
        self.assertEqual({f.name for f in verre.SORTIE.iterdir()}, attendu)
        for r, p in self.verres:
            self.assertEqual(self.verres[r, p].shape, (verre.GH, verre.GW, 4))
            self.assertEqual(lis('crack', r, p).shape, (verre.H, verre.W, 4))

    def test_les_breches_grandissent_jamais_au_centre(self):
        for r in range(1, verre.VARIANTES + 1):
            parts = [self.vide[r, p].mean() for p in range(1, verre.PALIERS + 1)]
            premier = int(constante('HOLE_LEVEL'))
            self.assertEqual(max(parts[:premier - 1]), 0, 'aucune brèche avant view.HOLE_LEVEL')
            self.assertGreater(parts[premier - 1], 0)
            self.assertTrue(all(a < b for a, b in zip(parts[premier - 1:], parts[premier:])), parts)
            self.assertTrue(.2 < parts[-1] < .45, f'masque détruit : béant, {parts[-1]:.2f}')
            for p in range(1, verre.PALIERS + 1):
                self.assertFalse((self.vide[r, p] & (self.rayon < verre.CENTRE_LIBRE - .01)).any(), (r, p))

    def test_les_fissures_s_ajoutent(self):
        for r in range(1, verre.VARIANTES + 1):
            encre = [(lis('crack', r, p)[..., 3] > 40).mean() for p in range(1, verre.PALIERS)]
            self.assertGreater(encre[0], .0005, 'le premier coup se voit')
            self.assertTrue(all(a < b * 1.02 for a, b in zip(encre, encre[1:])), encre)

    def test_le_centre_reste_lisible(self):
        """Au milieu de la vue, hors du trait des fissures, l'image bouge peu et reste claire."""
        centre = self.rayon < .3
        for (r, p), v in self.verres.items():
            decale = np.hypot(v[..., 0] - 128., v[..., 1] - 128.)[centre] / 127 * verre.DECALAGE
            self.assertLess(np.percentile(decale, 95), 6, (r, p))
            clarte = (v[..., 2][centre] - 128.) / 127 * verre.CLARTE
            self.assertGreater(np.percentile(clarte, 2), -.14, (r, p))


class TestShader(unittest.TestCase):
    """Le verre posé sur une image unie et sur un dégradé, par le GLSL du mod."""

    @classmethod
    def setUpClass(cls):
        cls.ecran = apercu_visiere.Ecran()

    def compose(self, scene, verre_, **valeurs):
        o = apercu_visiere.opaque
        return self.ecran.rend(self.ecran.composite, [('ds_tex', o(scene)), ('u_glass', verre_), ('u_ghost', o(scene))], {
            'u_glassOn': 1, 'u_mirror': 1, 'u_dirt': 1, 'u_amp': (18 / 1920, 18 / 1080), 'u_blur': (1e-6, 1e-6),
            'u_grade': 0, 'u_lift': 0, 'u_press': (.5, .5, 0, 16 / 9), 'u_tube': (0, 0, 0, 0), **valeurs})[..., :3]

    def test_breche_nue_plaque_decalee_et_miroir(self):
        rampe = np.repeat(np.linspace(0, 1, 1920)[None, :, None], 3, 2).repeat(1080, 0)
        v = np.full((4, 4, 4), 128 / 255)
        v[..., 3] = 1
        v[:, 0, 3] = 0          # à gauche, le verre manque
        v[:, 3, 0] = 255 / 255  # à droite, l'image vient de 18 px plus loin
        for miroir in (1, -1):
            image = self.compose(rampe, v, u_mirror=miroir, u_dirt=0)[200]
            nu, plaque = (100, 1850) if miroir > 0 else (1820, 70)
            self.assertAlmostEqual(image[nu, 1], rampe[0, nu, 1], delta=.004)
            self.assertAlmostEqual(image[plaque, 1] - rampe[0, plaque, 1], miroir * 18 / 1920, delta=.004)

    def test_verre_sale_plus_sombre_que_la_breche(self):
        gris = np.full((1080, 1920, 3), .5)
        v = np.full((4, 4, 4), 128 / 255)
        v[..., 3] = 1
        v[:, 0, 3] = 0
        image = self.compose(gris, v)[200]
        self.assertAlmostEqual(image[100, 1], .5, delta=.004)
        self.assertLess(image[1500, 1], .47)

    def test_ambre_jamais_assombri_en_marron(self):
        """Lunettes faibles : ni verre sale ni plaque sombre sur l'ambre."""
        gris = np.full((1080, 1920, 3), .5)
        sombre = np.full((4, 4, 4), 1.)
        sombre[..., :3] = 128 / 255
        neutre = self.compose(gris, sombre, u_dirt=0, u_tube=(1, 1, 0, 0))[540, 960]
        sombre[..., 2] = 60 / 255
        np.testing.assert_allclose(self.compose(gris, sombre, u_tube=(1, 1, 0, 0))[540, 960], neutre, atol=.005)

    def test_les_fissures_prennent_la_lumiere(self):
        blanc = np.ones((8, 8, 4))
        def vu(clarte):
            scene = apercu_visiere.opaque(np.full((8, 8, 3), clarte))
            return self.ecran.rend(self.ecran.teinte, [('ds_tex', blanc), ('u_scene', scene), ('u_glass', blanc)], {
                'u_light': (1, 1, 1), 'u_plain': 1, 'u_mirror': 1, 'u_lit': 1, 'u_cut': 0})[540, 960, 1]
        self.assertAlmostEqual(vu(0), .3, delta=.02)
        self.assertLess(vu(0), vu(.1))
        self.assertLess(vu(.1), vu(.4))


if __name__ == '__main__':
    unittest.main()
