"""Carte QUARANTAINE : lisible par le jeu, jouable, et identique a ce que produit son generateur."""
import os, sys, tempfile, unittest
ICI = os.path.dirname(os.path.abspath(__file__)); MOD = os.path.join(ICI, "..", "..", "files"); REF = os.path.join(ICI, "..", "..", "..", "_reference")
sys.dont_write_bytecode = True; sys.path[:0] = [os.path.join(REF, "tools"), os.path.join(ICI, "..", "map_antidote")]
try:
    from bitser_py import load_gdsmap
    import carte_quarantaine as Q
except ImportError: load_gdsmap = None
CARTE = os.path.join(MOD, "maps", "quarantine.gdsmap")


@unittest.skipUnless(load_gdsmap, "fichiers locaux du jeu absents")
class CarteQuarantaine(unittest.TestCase):
    @classmethod
    def setUpClass(cls): cls.m = load_gdsmap(CARTE); cls.obj = {g["class"]: g["data"] for g in cls.m["objects"]}

    def test_dimensions_et_index(self):
        W, H = self.m["width"], self.m["height"]
        for i, _ in self.m["tiles"] + self.m["walls"]: self.assertTrue(1 <= i % (W + 1) <= W and 1 <= i // (W + 1) <= H, i)
        self.assertEqual(len(self.m["soundEffectGrid"]), (W * H - 1) * 2)

    def test_listes_lues_sans_verification_par_le_jeu(self):
        """vents.routes et npcs absents : plantages vus en jeu les 23 et 24/12/2026."""
        self.assertIn("routes", self.m["vents"]); self.assertIsInstance(self.m["npcs"], (list, dict))
        for c in ("idlePatrolController", "alertPatrolController"): self.assertIn("routes", self.m[c])

    def test_rien_de_la_campagne(self):
        for k in ("npcs", "cutscenes", "dialogueData", "objectiveData", "scenes", "startingWeapons", "playerCapabilities"): self.assertFalse(self.m[k], k)
        self.assertFalse({"npc_spawn", "objective_pickup", "extraction_area", "cutscene_trigger", "dropped_weapon"} & set(self.obj)); self.assertNotEqual(self.m.get("playlistID"), "ds_ambience")

    def test_arrivees_numerotees_a_la_suite(self):
        """Le mod lit position_marker_u_1, _2... et s'arrete au premier absent."""
        ids = [d["id"] for d in self.obj["position_marker"]]
        self.assertEqual(ids[:32], ["position_marker_u_%d" % i for i in range(1, 33)])
        self.assertEqual(ids[32:], ["ds_cache_%d_%d" % (p, i) for p, n in enumerate((6, 6, 8), 1) for i in range(1, n + 1)] + ["ds_cache_1_%d" % i for i in range(7, 11)])

    def test_carte_large(self): self.assertEqual((self.m["width"], self.m["height"]), (340, 216))

    def test_portes_jamais_verrouillees(self):
        """Le jeu ferme toute porte au chargement, meme notee ouverte (vu en jeu le 24/12/2026) : on ne le pretend pas."""
        self.assertEqual(len(self.obj["door"]), 88)
        for d in self.obj["door"]: self.assertFalse(d["opened"] or d["locked"] or d["key"], d["id"])

    def test_identifiants_uniques(self):
        for k in ("id", "SMI"): v = [d[k] for l in self.obj.values() for d in l]; self.assertEqual(len(v), len(set(v)), k)

    def test_depart_au_centre(self):
        d = self.obj["player_spawn"][0]; self.assertEqual((d["x"], d["y"]), (self.m["width"] * 8, self.m["height"] * 8))

    def test_avant_poste_ferme_par_les_seules_barricades(self):
        """Les angles sont fermes par la carte : les quatre rues barrees (scripts/base.lua), rien ne sort."""
        cx, cy = Q.DEPART[0] * 16, Q.DEPART[1] * 16; avant = list(Q.C.obst)
        try:
            Q.C.obst += [(cx + dx, cy + dy, w, h, 0, "barricade") for dx, dy, w, h in ((0, -176, 200, 16), (0, 176, 200, 16), (-176, 0, 16, 200), (176, 0, 16, 200))]
            T = Q.Terrain(Q.C); vu = T.atteint(T.bloque(Q.RI), Q.DEPART)
            for x, y in Q.ARRIVEES: self.assertFalse(T.pres(vu, x, y, 10), (x, y))
            self.assertLess(vu.sum() // 16, 24 * 24)
        finally: Q.C.obst[:] = avant

    def test_jouable(self): self.assertGreater(Q.controler()["cases"], 5000)

    def test_carte_livree_identique_au_generateur(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "q.gdsmap"); Q.ecrire(p)
            with open(p, "rb") as a, open(CARTE, "rb") as b: self.assertEqual(a.read(), b.read())


if __name__ == "__main__": unittest.main()
