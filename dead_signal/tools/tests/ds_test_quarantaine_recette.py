"""La recette QUARANTAINE (files/scripts/quarantaine_recette.lua) sur la carte DLC iv1_5
« Repurposed Factory » : le module Lua du mod (scripts/sourdine_carte.lua) et son double Python
(outils/map_sourdine/recette.py) rendent la meme carte, et la recette tient ses promesses :
campagne videe, depart dans la composante principale au niveau corps, marqueurs
position_marker_u_1..N sans trou dans cette composante, bande nord condamnee.

Demande le jeu extrait (_reference/), LuaJIT, numpy, Pillow et la copie de travail
diagnostics/quarantaine_refonte/iv1_5.gdsmap (rien n'est copie dans _reference/).
Lancer sous verrou : flock diagnostics/carte/python.lock python3 -B -m unittest \
    dead_signal/tools/tests/ds_test_quarantaine_recette.py
"""
import os, sys, unittest

ICI = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.join(ICI, "..", "map_sourdine"))
try:
    import numpy  # noqa: F401
    import PIL.Image  # noqa: F401
    import recette as R
    try:
        IV1_5 = R.chemin_source("dlc/iv1_campaign_remaster/assets/maps/iv1_5")
    except AssertionError:
        IV1_5 = None
    PRET = os.path.isdir(R.CARTES) and IV1_5 is not None
except ImportError:
    PRET = False

SOURCE = "dlc/iv1_campaign_remaster/assets/maps/iv1_5"
DEPART = (111.125, 69.125)          # cases, cf. recette
N_MARQUEURS = 30


def objets(m, classe):
    return [d for g in R.L(m.get("objects")) if g["class"] == classe for d in R.L(g["data"])]


@unittest.skipUnless(PRET, "jeu extrait, numpy, Pillow, LuaJIT ou copie iv1_5.gdsmap absents")
class QuarantaineRecette(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.recette = R.charger_recette("quarantaine_recette")
        cls.m = R.transformer(cls.recette)
        cls.lua, cls.temps = R.appliquer_lua("quarantaine_recette")

    def test_equivalence_lua_python(self):
        print("\n  quarantaine_recette (LuaJIT) : %s" % self.temps)
        self.assertEqual(R.differences(self.m, self.lua), [])

    def test_coherente(self):
        m = self.m
        ids, smi = set(), []
        for _, d in R.chaque_objet(m):
            if d.get("id"):
                self.assertNotIn(d["id"], ids); ids.add(d["id"])
            if "SMI" in d: smi.append(d["SMI"])
        # NB : iv1_5 (port DLC) a nativement des SMI partages (ex. 1058 objets portent le SMI
        # 2383 = savedMapIndex d'origine) ; on ne controle donc pas l'unicite globale, absente
        # deja dans la source. Les SMI des objets POSES par la recette doivent etre neufs.
        self.assertLess(max(smi), m["savedMapIndex"])
        brut = R.lire_jeu(SOURCE)
        max_brut = max([brut.get("savedMapIndex", 0)] +
                       [d["SMI"] for _, d in R.chaque_objet(brut) if "SMI" in d])
        poses = [d["SMI"] for d in objets(m, "position_marker")]
        self.assertEqual(len(poses), len(set(poses)), "SMI des marqueurs poses uniques")
        self.assertGreater(min(poses), max_brut, "SMI des marqueurs poses apres ceux de la source")
        self.assertEqual(len(m["soundEffectGrid"]), 2 * (m["width"] * m["height"] - 1))
        for _, d in R.chaque_objet(m):
            for k in ("interactionObject", "interactObjectID"):
                if d.get(k): self.assertIn(d[k], ids, k)
            for k in ("lamps", "objectIDs", "cameras", "sprinklers"):
                for v in R.L(d.get(k)): self.assertIn(v, ids, k)

    def test_campagne_videe(self):
        m = self.m
        self.assertEqual(R.L(m["npcs"]), [], "plus aucun PNJ (44 goon retires)")
        classes = {g["class"] for g in R.L(m["objects"])}
        self.assertFalse({c for c in classes if "trigger" in c}, "plus aucun declencheur")
        self.assertFalse(classes & {"npc_spawn", "extraction_area", "house_polygon_area",
                                    "cover_point", "point_of_interest", "security_camera",
                                    "security_monitor", "mod_blueprint"})
        for k in ("cutscenes", "scenes", "objectiveData", "dialogueData", "talkTextData"):
            self.assertEqual(R.L(m.get(k)), [], k)

    def test_marqueurs_numerotes_sans_trou(self):
        pm = objets(self.m, "position_marker")
        # tri NUMERIQUE (u_2 avant u_10) : collectSpawnPoints lit u_1, u_2, ... et s'arrete au trou
        pm.sort(key=lambda d: int(d["id"].rsplit("_u_", 1)[1]))
        ids = [d["id"] for d in pm]
        self.assertEqual(ids, ["position_marker_u_%d" % i for i in range(1, N_MARQUEURS + 1)],
                         "collectSpawnPoints lit u_1..u_N et s'arrete au premier trou")
        attendus = {}
        for e in R.L(self.recette.get("etapes")):
            a = R.arguments(e)
            if a.get(0) == "objet" and a.get("classe") == "position_marker":
                attendus[a["id"]] = (a["x"], a["y"])
        self.assertEqual(len(attendus), N_MARQUEURS)
        for d in pm:
            x, y = attendus[d["id"]]
            self.assertEqual((d["x"], d["y"]), (x * 16, y * 16), d["id"])
        self.assertEqual(self.m["objectIDCounter"]["position_marker"], N_MARQUEURS)

    def test_depart(self):
        ps = objets(self.m, "player_spawn")
        self.assertEqual(len(ps), 1)
        self.assertEqual((ps[0]["x"], ps[0]["y"]), (DEPART[0] * 16, DEPART[1] * 16))
        self.assertEqual(ps[0]["startAngle"], 2.0)

    def test_depart_et_marqueurs_dans_la_composante_principale(self):
        # corps de 14 px (audit.py) : la composante principale, graine au centre de la carte
        T = R.terrain(self.m)
        b = T.bloque(14.0)
        vu = T.atteint(b, (125.0, 125.0))

        def dedans(x, y):
            p = T.poser(b, float(x), float(y), q=8)
            self.assertIsNotNone(p, "aucune cellule libre pres de %s,%s" % (x, y))
            return bool(vu[p[0], p[1]])

        self.assertTrue(dedans(*DEPART), "depart hors de la composante principale (corps 14 px)")
        for d in objets(self.m, "position_marker"):
            self.assertTrue(dedans(d["x"] / 16, d["y"] / 16), d["id"] + " hors composante principale")
        # l'ancien spawn (bande nord) n'est PAS dans la composante principale : c'est pourquoi
        # la recette deplace le depart
        self.assertFalse(dedans(210.0, 26.6), "la bande nord ne doit pas etre dans la composante principale")

    def test_bande_nord_condamnee(self):
        poignees = [d["id"] for d in objets(self.m, "interaction_handle")]
        self.assertNotIn("interaction_handle_u_5", poignees, "poignee du garage nord retiree")
        self.assertEqual(len(poignees), 6)
        garages = {d["id"]: d for d in objets(self.m, "door_garage")}
        self.assertEqual(len(garages), 5)
        g4 = garages["door_garage_u_4"]        # le garage (143.9, 44.9) de la bande nord
        self.assertFalse(g4.get("opened"), "le garage nord reste ferme")
        self.assertFalse(g4.get("interactionObject"), "la reference a la poignee retiree est nettoyee")

    def test_routes_praticables(self):
        routes = R.routes(self.m, self.recette)
        self.assertEqual(len(routes), 26, "26 routes (u_18, u_24, u_27, u_29 ne passent qu'au corps 14 px)")
        for nom, chemin, rate in routes:
            self.assertIsNotNone(chemin, "%s bouchee au troncon %s" % (nom, rate))


if __name__ == "__main__":
    unittest.main()
