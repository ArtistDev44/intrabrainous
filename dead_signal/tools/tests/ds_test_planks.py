#!/usr/bin/env python3
"""Planches de barricade : la planche livrée est celle du générateur, au style du décor."""
import os
import sys
import unittest

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
import generate_planks as art  # noqa: E402


class Planches(unittest.TestCase):
    def test_planche_livree_est_celle_du_generateur(self):
        feuille, texte = art.planche()
        livree = Image.open(os.path.join(art.SORTIE, 'ds_planks.png')).convert('RGBA')
        self.assertEqual(livree.tobytes(), feuille.tobytes())
        with open(os.path.join(art.SORTIE, 'ds_planks.txt'), encoding='utf-8') as f:
            self.assertEqual(f.read(), texte)

    def test_style(self):
        for nom in art.NOMS:
            px = np.array(art.planche_de_bois(nom))
            self.assertLessEqual(set(np.unique(px[..., 3])), {0, 255}, nom)
            couleurs = {tuple(p) for p in px[px[..., 3] > 0]}
            self.assertTrue(5 <= len(couleurs) <= 8, nom)


if __name__ == '__main__':
    unittest.main()
