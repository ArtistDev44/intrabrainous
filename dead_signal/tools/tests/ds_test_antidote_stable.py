"""Carte ANTIDOTE : coherence interne et identite avec les sources.

La carte a ete refaite en entier (500 x 500, quatre etages) : plus rien ne correspond a celle de la 0.7.1, et les empreintes qui comparaient
ses objets un par un ont ete retirees (les parties sauvegardees sur l'ancienne carte sont a recommencer). Quand cette carte sera publiee,
remettre des empreintes par classe : une sauvegarde relie son contenu aux objets par identifiant, le moteur par numero (SMI)."""
import hashlib, json, os, sys, unittest
ICI = os.path.dirname(os.path.abspath(__file__)); RACINE = os.path.join(ICI, "..", "..", ".."); CARTE = os.path.join(RACINE, "dead_signal", "files", "maps", "antidote.gdsmap")
sys.dont_write_bytecode = True; sys.path.insert(0, os.path.join(RACINE, "_reference", "tools"))
try: from bitser_py import load_gdsmap
except ImportError: load_gdsmap = None
SCENES = ["ds_" + c for c in ("intro", "carambolage", "centre", "barrage", "pont", "camp", "perimetre", "bunker", "niveau3", "antidote", "station", "pompage", "retour", "securite", "soin")]


def empreinte(v): return hashlib.sha256(json.dumps(v, sort_keys=True).encode()).hexdigest()[:16]
def listes(m): return {g["class"]: g["data"] for k in ("objects", "npcs") for g in m[k]}


@unittest.skipUnless(load_gdsmap, "lecteur de cartes local absent")
class CarteStable(unittest.TestCase):
    @classmethod
    def setUpClass(cls): cls.m = load_gdsmap(CARTE); cls.listes = listes(cls.m)

    def test_scenes_et_dialogues_presents(self):
        """Le jeu sauvegarde l'identifiant des scenes et des dialogues passes."""
        self.assertEqual([c["id"] for c in self.m["cutscenes"]], SCENES); ids = {d["id"] for d in self.m["dialogueData"]}
        for c, n in (("depart", 2), ("carambolage", 1), ("centre", 1), ("barrage", 1), ("pont", 1), ("camp", 1), ("perimetre", 1), ("bunker", 1), ("niveau3", 1), ("antidote", 3), ("securite", 3), ("hallucinations", 3), ("station", 1), ("pompage", 1), ("retour", 1), ("soin", 5), ("radio_rue", 2), ("radio_pont", 2), ("radio_route", 2), ("radio_bunker", 1)):
            self.assertLessEqual({"ds_%s_%d" % (c, i + 1) for i in range(n)}, ids)

    def test_numeros_et_compteurs(self):
        smi = [d["SMI"] for l in self.listes.values() for d in l]; self.assertEqual(len(smi), len(set(smi)))
        self.assertGreaterEqual(self.m["savedMapIndex"], max(s for s in smi if s != 9001))     # 9001 : Steve, hors compteur
        for c, l in self.listes.items():                     # le jeu numerote la suite a partir de ce compteur : jamais deux fois le meme identifiant
            if c in self.m["objectIDCounter"]: self.assertGreater(self.m["objectIDCounter"][c], max(int(d["id"].rsplit("_", 1)[1]) if d["id"].startswith(c + "_u_") else 0 for d in l), c)

    def test_carte_reconstruite_a_l_identique(self):
        """La carte livree est exactement celle que produisent les sources."""
        sys.path.insert(0, os.path.join(ICI, "..", "map_antidote")); import carte_antidote
        def norme(v):                                        # le fichier ecrit 1.0 comme 1 ; la lumiere est cuite a l'ecriture
            if isinstance(v, dict): return {k: norme(x) for k, x in v.items() if k != "lightData"}
            if isinstance(v, (list, tuple)): return [norme(x) for x in v]
            return int(v) if isinstance(v, float) and v.is_integer() else v
        sources = {**carte_antidote.C.obj, **carte_antidote.C.npc}; self.assertEqual(list(self.listes), list(sources))
        for c, l in self.listes.items(): self.assertEqual(empreinte(norme(l)), empreinte(norme(sources[c])), c)

    def test_sons_muets_pour_les_ennemis(self):
        """Discretion inchangee : seul le vent de la 0.7.1 couvre le bruit du joueur. Fondu depuis 0 : sinon la premiere lecture est plus forte que les suivantes."""
        zones = self.listes["environment_sound"][1:] + self.listes.get("environment_sound_timed", []); self.assertGreaterEqual(len(zones), 11)
        for d in zones: self.assertEqual((d["noise"], d["volume"], d["enabled"], d["roof"]), (0, 0, True, True), d["id"])

    def test_un_son_a_une_seule_source_ne_joue_jamais_deux_fois(self):
        """Grillons et vent n'ont qu'une source dans le moteur : deux zones du meme son se la voleraient. L'ecran fait 640 px de large."""
        g = [d for d in self.listes["environment_sound"] if d["sound"] in ("crickets_loop_soft", "wind_building_loop", "wind_soft_loop_5")]
        for i, a in enumerate(g):
            for b in g[i + 1:]:
                if a["sound"] == b["sound"]: self.assertTrue(max(b["x"] - a["x"] - a["w"], a["x"] - b["x"] - b["w"], b["y"] - a["y"] - a["h"], a["y"] - b["y"] - b["h"]) > 640, (a["id"], b["id"]))


if __name__ == "__main__": unittest.main()
