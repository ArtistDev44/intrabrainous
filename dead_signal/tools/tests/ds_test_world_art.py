#!/usr/bin/env python3
"""Décor militaire d'ANTIDOTE : la planche ds_world, et les objets que militaire.py pose sur la carte."""
import math
import os
import random
import sys
import unittest

import numpy as np
from PIL import Image

OUTILS = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
sys.path[:0] = [OUTILS, os.path.join(OUTILS, 'map_antidote')]
import generate_world_art as art  # noqa: E402
import militaire as M  # noqa: E402

DEBOUT, TOMBES = ['ds_wire_1', 'ds_wire_2', 'ds_wire_3'], ['ds_wire_down_1', 'ds_wire_down_2']


class Carte:
    """Ce que militaire.py utilise de moteur.Carte."""

    def __init__(self):
        self.obst, self.poses, self.rng = [], [], random.Random(1)

    def brut(self, classe, **champs):
        self.poses.append((classe, champs))
        return champs


class DecorMilitaire(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.feuille, cls.texte = art.planche()
        cls.images = {nom: np.array(im) for nom, im in art.images().items()}

    def test_planche_livree_est_celle_du_generateur(self):
        livree = Image.open(os.path.join(art.SORTIE, 'ds_world.png')).convert('RGBA')
        self.assertEqual(livree.size, self.feuille.size)
        self.assertEqual(livree.tobytes(), self.feuille.tobytes())
        with open(os.path.join(art.SORTIE, 'ds_world.txt'), encoding='utf-8') as f:
            self.assertEqual(f.read(), self.texte)
        self.assertEqual(M.IMAGES, art.TAILLES)

    def test_style_du_jeu(self):
        """Aplats francs, sans transparence partielle ; les objets du jeu ont de 5 à 23 couleurs."""
        for nom, px in self.images.items():
            with self.subTest(nom):
                self.assertLessEqual(set(np.unique(px[..., 3])), {0, 255})
                couleurs = {tuple(p) for p in px[px[..., 3] > 0]}
                self.assertTrue(5 <= len(couleurs) <= 24, len(couleurs))
                bord = np.concatenate([px[0], px[-1], px[:, 0], px[:, -1]])
                self.assertFalse(bord[:, 3].any(), 'dessin rogné')

    def test_modules_droits_sans_trou(self):
        """Posés tous les 48 px, barbelés et sacs se touchent : dessin jusqu'aux colonnes 1 et 48 sur 50."""
        for nom in DEBOUT + ['ds_sandbags_1']:
            plein = self.images[nom][..., 3] > 0
            self.assertTrue((plein[:, 1] & plein[:, 48]).any(), nom)

    def test_debout_plus_clair_que_tombe(self):
        """D'un coup d'œil : ce qui barre est clair et cerné de noir, ce qui est écrasé ne l'est pas."""
        noir = np.array(art.rvb(art.NOIR)[:3])
        for nom in DEBOUT + ['ds_wire_down_1']:
            px = self.images[nom]
            part = (px[px[..., 3] > 0][:, :3] == noir).all(1).mean()
            (self.assertGreater if nom in DEBOUT else self.assertLess)(part, .2, nom)

    def test_boites_dans_leur_image(self):
        for quad, (w, h) in M.BOITES.items():
            self.assertTrue(w <= M.IMAGES[quad][0] and h <= M.IMAGES[quad][1], quad)
        self.assertGreater(M.BOITES['ds_tank'][0], 1.7 * 52)  # Car_1 : 52x97
        self.assertGreater(M.BOITES['ds_tank'][1], 1.7 * 97)

    def test_obstacles_centres_et_tournes(self):
        for f in (M.char, M.char_epave, M.blinde, M.blinde_epave, M.camion, M.voiture_brulee, M.herisson,
                  M.sacs, M.sacs_angle, M.caisse):
            C = Carte()
            d = f(C, 10, 20, .3)
            self.assertEqual(C.poses[0][0], 'map_obstacle')
            self.assertEqual((d['x'] + d['w'] / 2, d['y'] + d['h'] / 2), (160, 320), f.__name__)
            self.assertEqual((d['w'], d['h']), M.BOITES[d['quad']])
            self.assertAlmostEqual(d['angle'], .3 * math.pi / 2)
            self.assertEqual(C.obst, [(160, 320, d['w'], d['h'], d['angle'], d['quad'])])

    def test_barbeles(self):
        for angle, attendu in ((0, (48, 18)), (1, (18, 48)), (2, (48, 18)), (-1, (18, 48))):
            C = Carte()
            M.barbeles(C, 10, 20, angle)
            murs = [k for c, k in C.poses if c == 'invisible_wall_seethrough']
            self.assertEqual([(m['w'], m['h']) for m in murs], [attendu])
            self.assertEqual((murs[0]['x'] + attendu[0] / 2, murs[0]['y'] + attendu[1] / 2), (160, 320))
            self.assertFalse([c for c, _ in C.poses if c.startswith('map_obstacle')], 'la vue resterait coupée')
        # En biais : quatre carrés qui se suivent sans laisser passer un homme.
        C = Carte()
        M.barbeles(C, 10, 20, .5)
        self.assertEqual(len(C.obst), 4)
        for a, b in zip(C.obst, C.obst[1:]):
            self.assertLess(max(abs(a[0] - b[0]), abs(a[1] - b[1])), a[2])
        for f in (M.barbeles_tombes, M.mitrailleuse):
            C = Carte()
            f(C, 10, 20)
            self.assertEqual((len(C.poses), C.obst), (1, []))

    def test_rangee(self):
        C = Carte()
        M.rangee(C, M.sacs, 10, 20, 3, 1)
        self.assertEqual([(o[0], o[1]) for o in C.obst], [(160, 320), (160, 368), (160, 416)])


if __name__ == '__main__':
    unittest.main()
