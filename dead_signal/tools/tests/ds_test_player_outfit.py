#!/usr/bin/env python3
"""Tenue du joueur : le vrai code Lua du mod, sur les vraies images du jeu (jamais livrees)."""
import re, sys, unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import atelier, player_outfit

FILES = Path(__file__).resolve().parents[2] / 'files'
PEAU = {(196, 158, 115), (180, 118, 89), (155, 71, 79), (97, 44, 68)}   # chair du jeu


class TenueLivree(unittest.TestCase):
    def test_aucune_image_du_joueur_dans_le_mod(self):
        self.assertFalse((FILES / 'textures' / 'player').exists())
        self.assertFalse((FILES / 'scripts' / 'player_outfit_frames.lua').exists())


@unittest.skipUnless(atelier.disponible(), 'code et images du jeu extraits absents')
class TenuePeinte(unittest.TestCase):
    @classmethod
    def setUpClass(cls): cls.images = player_outfit.images()

    def peintes(self): return [(n, i, self.images['avant/' + n.split('/')[1]]) for n, i in self.images.items() if not n.startswith('avant/')]

    def test_tout_le_personnage_est_couvert(self):
        noms = [n for n, _, _ in self.peintes()]
        self.assertEqual(sum(n.startswith('sean/') for n in noms), 3100)
        self.assertEqual(sum(n.startswith('steve/') for n in noms), 3447)

    def test_silhouette_inchangee(self):
        for nom, apres, avant in self.peintes():
            self.assertEqual(apres.size, avant.size, nom)
            self.assertEqual(apres.getchannel('A').tobytes(), avant.getchannel('A').tobytes(), nom)

    def test_plus_de_peau_nue(self):
        for nom, apres, _ in self.peintes():
            self.assertFalse(PEAU & {c[:3] for _, c in apres.getcolors(5000) if c[3]}, nom)

    def test_chaque_image_debout_change(self):
        for nom, apres, avant in self.peintes():
            if re.search('unarmed_(idle|walk|run)', nom): self.assertNotEqual(apres.tobytes(), avant.tobytes(), nom)


if __name__ == '__main__': unittest.main()
