#!/usr/bin/env python3
"""Assets d'horreur : la planche ds_horror, ses boîtes et la brique qui les pose."""
import math
import os
import re
import sys
import unittest

import numpy as np
from PIL import Image

OUTILS = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
sys.path[:0] = [OUTILS, os.path.join(OUTILS, 'map_sourdine')]
import atelier  # noqa: E402
import generate_horror_assets as G  # noqa: E402
import generate_world_art as art  # noqa: E402
import horreur as H  # noqa: E402


class Carte:
    def __init__(self):
        self.obst, self.poses = [], []

    def brut(self, classe, **champs):
        self.poses.append((classe, champs))
        return champs


class AssetsHorreur(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.feuille, cls.texte = G.planche()
        cls.images = {nom: np.array(im) for nom, im in G.images().items()}

    def test_planche_livree_est_celle_du_generateur(self):
        livree = Image.open(os.path.join(art.SORTIE, 'ds_horror.png')).convert('RGBA')
        self.assertEqual(livree.size, self.feuille.size)
        self.assertEqual(livree.tobytes(), self.feuille.tobytes())
        dessus = Image.open(os.path.join(art.SORTIE, 'ds_horror_over.png')).convert('RGBA')
        self.assertEqual(dessus.tobytes(), G.planche_dessus().tobytes())
        with open(os.path.join(art.SORTIE, 'ds_horror.txt'), encoding='utf-8') as f:
            self.assertEqual(f.read(), self.texte)

    def test_contrat_des_tailles_et_des_boites(self):
        self.assertEqual(H.IMAGES, G.TAILLES)
        self.assertEqual(H.BOITES, G.BOITES)
        for nom, (w, h) in G.BOITES.items():
            self.assertTrue(w <= G.TAILLES[nom][0] and h <= G.TAILLES[nom][1], nom)

    def test_style_du_jeu(self):
        """Des volumes à plusieurs tons ; la transparence reste l'exception (ombres, verre, traces) ; rien de rogné."""
        for nom, px in self.images.items():
            if nom == 'ds_h_corpse':       # vide à la livraison : c'est un zombie du mod, posé au chargement
                self.assertEqual(int(px[..., 3].max()), 0)
                continue
            with self.subTest(nom):
                couleurs = {tuple(p[:3]) for p in px[px[..., 3] > 0]}
                self.assertTrue(3 <= len(couleurs) <= 200, len(couleurs))
                if nom not in ('ds_h_drag_straight', 'ds_h_drag_corner', 'ds_h_drag_end'):  # raccordables
                    bord = np.concatenate([px[0], px[-1], px[:, 0], px[:, -1]])
                    self.assertLessEqual(int(bord[:, 3].max()), 110, 'dessin rogné')
                if nom in G.BOITES:          # ce qui barre le passage est plein, pas un fantôme
                    w, h = G.BOITES[nom]
                    H_, W = px.shape[:2]
                    coeur = px[(H_ - h) // 2:(H_ + h) // 2, (W - w) // 2:(W + w) // 2, 3]
                    self.assertGreater(float((coeur > 0).mean()), .25)

    @unittest.skipUnless(atelier.disponible(), 'images du jeu non extraites')
    def test_les_corps_sont_les_zombies_du_mod(self):
        """Le faux mort est, au pixel près, un zombie mort ; les planches livrées n'en contiennent rien."""
        faites, zombies, cadres = G.composees()
        x, y, w, h = cadres['death_1_15']
        corps = zombies.crop((x, y, x + w, y + h))
        attendu = Image.new('RGBA', G.TAILLES['ds_h_corpse'], (0, 0, 0, 0))
        attendu.paste(corps, (16, 2), corps)
        self.assertEqual(faites['ds_h_corpse'].tobytes(), attendu.tobytes())
        changes = {nom for nom in G.TAILLES if faites[nom].tobytes() != Image.fromarray(self.images[nom]).tobytes()}
        source = open(os.path.join(art.MOD, 'files', 'scripts', 'horror_bodies.lua'), encoding='utf-8').read()
        scenes = set(re.findall(r'^\t(ds_h_\w+) = \{', source, re.M))
        self.assertEqual(changes, scenes | set(G.DESSUS))

    def test_dessin_deterministe(self):
        self.assertEqual(G.planche()[0].tobytes(), self.feuille.tobytes())

    def test_messages_dans_la_police(self):
        source = open(G.__file__, encoding='utf-8').read()
        for texte in re.findall(r"'msg_\w+', [\"']([A-Z' ]+)[\"']", source):
            self.assertLessEqual(set(texte) - {' '}, set(G.GRANDES), texte)

    def test_poser(self):
        C = Carte()
        H.poser(C, 'ds_h_counter', 10, 20, 1)
        classe, d = C.poses[0]
        self.assertEqual(classe, 'map_obstacle')
        self.assertEqual((d['x'] + d['w'] / 2, d['y'] + d['h'] / 2), (160, 320))
        self.assertEqual(C.obst, [(160, 320, 92, 28, math.pi / 2, 'ds_h_counter')])
        H.poser(C, 'ds_h_msg_open', 10, 20)
        self.assertEqual((C.poses[1][0], len(C.obst)), ('map_decor', 1))


if __name__ == '__main__':
    unittest.main()
