"""L'arbalète montée : ce que le jeu compose à partir des vignettes (apercu_arbalete_montee)."""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
try:
    import apercu_arbalete_montee as montee
except ImportError:  # Pillow absent
    montee = None


@unittest.skipIf(montee is None, 'Pillow absent')
class ArbaleteMontee(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sprites = montee.sprites()

    def test_meme_cadre_que_les_vignettes(self):
        arme = self.sprites['hud_wep_ds_crossbow_idle'].size
        for nom in montee.ACCESSOIRES:
            for etat in ('active', 'inactive', 'hover'):
                self.assertEqual(self.sprites['hud_ds_xbow_%s_%s' % (nom, etat)].size, arme, nom)

    def test_un_accessoire_redonne_sa_vignette(self):
        # Preuve que l'arme et la vignette sont alignées au pixel : la composition d'un seul
        # accessoire est exactement la vignette que le jeu montre dans la liste.
        for nom in montee.ACCESSOIRES:
            compose = montee.composer(self.sprites, ['ds_xbow_' + nom])
            vignette = self.sprites['hud_ds_xbow_%s_active' % nom]
            self.assertEqual(compose.tobytes(), vignette.tobytes(), nom)

    def test_tous_les_accessoires_restent_visibles(self):
        nue = montee.composer(self.sprites, [])
        tous = montee.composer(self.sprites, ['ds_xbow_' + n for n in montee.TOUS])
        self.assertNotEqual(tous.tobytes(), nue.tobytes())
        for nom in montee.TOUS:
            sans = ['ds_xbow_' + n for n in montee.TOUS if n != nom]
            self.assertNotEqual(montee.composer(self.sprites, sans).tobytes(), tous.tobytes(), nom)


if __name__ == '__main__':
    unittest.main()
