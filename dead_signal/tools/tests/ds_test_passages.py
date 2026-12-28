"""Faux passages : aucun intervalle visible entre deux obstacles que le joueur croit franchir et ne peut pas (tools/map_antidote/passages.py)."""
import os, sys, unittest
import numpy as np
ICI = os.path.dirname(os.path.abspath(__file__)); MOD = os.path.join(ICI, "..", "..", "files"); REF = os.path.join(ICI, "..", "..", "..", "_reference")
sys.dont_write_bytecode = True; sys.path.insert(0, os.path.join(REF, "tools")); sys.path.insert(0, os.path.join(ICI, "..", "map_antidote"))
try: from bitser_py import load_gdsmap
except ImportError: load_gdsmap = None
import passages


def salle(ecart):
    """Une salle vide, deux blocs de 64 px qui barrent le milieu en laissant ecart px entre eux ; le joueur des deux cotes."""
    W = H = 20; murs = np.zeros((H, W), bool); murs[0] = murs[-1] = True; murs[:, 0] = murs[:, -1] = True
    bloc = lambda x, w: {"x": x, "y": 150, "w": w, "h": 20, "angle": 0}
    milieu = 160
    obj = {"invisible_wall": [bloc(16, milieu - ecart / 2 - 16), bloc(milieu + ecart / 2, 304 - milieu - ecart / 2)]}
    return passages.Carte(murs, np.zeros((H, W), bool), obj, [(160, 60)])


class Detection(unittest.TestCase):
    def test_intervalle_trop_etroit_signale(self):
        """Le joueur fait 32 px : 24 px ont l'air d'un passage et n'en sont pas un (des deux cotes, ou il peut venir)."""
        K = salle(24); K.libre = passages.inonder(K.bloque, [(30, 80), (130, 80)])
        self.assertEqual(len(K.cas()), 1)

    def test_fente_et_vrai_passage_ignores(self):
        for ecart in (4, 40):
            K = salle(ecart); K.libre = passages.inonder(K.bloque, [(30, 80), (130, 80)])
            self.assertEqual(K.cas(), [], ecart)


@unittest.skipUnless(load_gdsmap and os.path.isdir(os.path.join(REF, "game_extracted")), "jeu extrait absent")
class CarteAntidote(unittest.TestCase):
    def verifier(self, nom):
        m = load_gdsmap(os.path.join(MOD, "maps", nom + ".gdsmap"))
        self.assertEqual([passages.decrire(c) for c in passages.depuis_gdsmap(m).cas()], [])
        obj = {g["class"]: g["data"] for g in m["objects"]}
        self.assertEqual(passages.recouvrements(obj), [])
        self.assertEqual(passages.bloquants_au_ras(obj), [])
        return obj

    def test_aucun_faux_passage(self): self.verifier("antidote")

    def test_quarantaine_ni_faux_passage_ni_mur_invisible(self):
        """Les troncs d'arbres, caches sous le feuillage, arretaient le joueur sans qu'il voie quoi que ce soit."""
        obj = self.verifier("quarantine"); self.assertNotIn("invisible_wall", obj)


if __name__ == "__main__":
    unittest.main()
