"""Le module Lua du mod (scripts/sourdine_carte.lua) et son double Python (tools/map_sourdine/recette.py) rendent la
meme carte, et la recette d'essai tient ses promesses. Demande le jeu extrait (_reference/) et LuaJIT."""
import os, sys, unittest

ICI = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.join(ICI, "..", "map_sourdine"))
try:
    import numpy  # noqa: F401
    import recette as R
    PRET = os.path.isdir(R.CARTES)
except ImportError:
    PRET = False


@unittest.skipUnless(PRET, "jeu extrait, numpy ou Pillow absents")
class Recette(unittest.TestCase):
    def comparer(self, nom):
        python = R.transformer(R.charger_recette(nom))
        lua, temps = R.appliquer_lua(nom)
        print("\n  %s (LuaJIT) : %s" % (os.path.basename(nom), temps))
        self.assertEqual(R.differences(python, lua), [])
        return python

    def coherente(self, m):
        ids, smi = set(), []
        for _, d in R.chaque_objet(m):
            if d.get("id"):
                self.assertNotIn(d["id"], ids); ids.add(d["id"])
            if "SMI" in d: smi.append(d["SMI"])
        self.assertEqual(len(smi), len(set(smi)))
        self.assertLess(max(smi), m["savedMapIndex"])
        self.assertEqual(len(m["soundEffectGrid"]), 2 * (m["width"] * m["height"] - 1))
        for _, d in R.chaque_objet(m):
            for k in ("interactionObject", "interactObjectID"):
                if d.get(k): self.assertIn(d[k], ids, k)
            for k in ("lamps", "objectIDs", "cameras", "sprinklers"):
                for v in R.L(d.get(k)): self.assertIn(v, ids, k)

    def test_essai(self):
        m = self.comparer("essai")
        self.coherente(m)
        self.assertEqual(R.L(m["npcs"]), [])
        classes = {g["class"] for g in m["objects"]}
        self.assertFalse({c for c in classes if "trigger" in c} | (classes & {"npc_spawn", "extraction_area", "house_polygon_area"}))
        recette = R.charger_recette("essai")
        for nom, chemin, rate in R.routes(m, recette):
            self.assertIsNotNone(chemin, "%s bouchee au troncon %s" % (nom, rate))

    def test_toutes_les_etapes(self):
        self.coherente(self.comparer(os.path.join(ICI, "sourdine_recette_epreuve.lua")))

    def test_sans_etape_la_carte_est_intacte(self):
        source = R.lire_jeu("iv2_map12")
        m = R.transformer({"source": "iv2_map12"})
        for k in R.COUCHES: self.assertEqual(sorted(map(tuple, m[k])), sorted(map(tuple, source[k])))
        source.update({k: m[k] for k in R.COUCHES}, savedMapIndex=m["savedMapIndex"])
        self.assertEqual(R.differences(source, m), [])


if __name__ == "__main__":
    unittest.main()
