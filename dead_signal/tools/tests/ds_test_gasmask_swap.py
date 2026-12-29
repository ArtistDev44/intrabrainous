#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Le verre pendant le changement de masque : le VRAI GLSL de gasmask_view.lua, hors écran (OSMesa)."""
import unittest

import numpy as np

from ds_test_shaders_glsl import Offscreen, lua_shader

W, H = 192, 108
REPOS = {'u_shift': 0, 'u_wave': 0, 'u_time': 0, 'u_glassOn': 0, 'u_mirror': 1, 'u_dirt': 0, 'u_amp': (0, 0),
         'u_blur': (4 / W, 4 / H), 'u_grade': 0.6, 'u_lift': 0.3, 'u_press': (.5, .5, 0, W / H), 'u_tube': (0, 0, 0, 0)}


class VerreEnMouvement(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ecran = Offscreen(W, H)
        cls.programme = cls.ecran.program(lua_shader('gasmask_view'))
        cls.scene = np.random.default_rng(3).uniform(.2, .8, (H, W, 3))

    def rend(self, **valeurs):
        self.ecran.texture(self.scene)
        return self.ecran.render(self.programme, {**REPOS, **valeurs})[..., :3].copy()

    def ecart(self, image):
        return np.abs(image - self.scene).max(axis=2)

    def test_en_place_la_place_nulle_ne_change_rien(self):
        envoyee = self.rend(u_moveX=(0, 0, 0), u_moveY=(0, 0, 0))
        self.ecran.texture(self.scene)
        neuf = self.ecran.program(lua_shader('gasmask_view'))  # la place n'y a jamais été envoyée
        np.testing.assert_array_equal(self.ecran.render(neuf, REPOS)[..., :3], envoyee)

    def test_sortie_l_image_est_celle_du_jeu(self):
        dehors = self.rend(u_moveX=(0, 0, 0), u_moveY=(0, 0, 1.3))
        self.assertLess(self.ecart(dehors).max(), .01)

    def test_a_mi_course_l_effet_suit_la_visiere(self):
        # montée de la moitié de l'écran : son bas est au milieu, le reste est à l'air libre
        moitie = self.ecart(self.rend(u_moveX=(0, 0, 0), u_moveY=(0, 0, .5)))
        self.assertGreater(moitie[:H // 3].mean(), .05)
        self.assertLess(moitie[int(H * .66):].max(), .01)


if __name__ == '__main__':
    unittest.main()
