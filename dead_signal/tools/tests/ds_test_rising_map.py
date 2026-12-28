"""Mutator Morts qui se relevent : corps choisis sur la vraie carte ANTIDOTE, par le vrai code Lua."""
import os, re, subprocess, sys, tempfile, unittest
ICI = os.path.dirname(os.path.abspath(__file__)); RACINE = os.path.join(ICI, "..", "..", ".."); MOD = os.path.join(ICI, "..", "..", "files")
sys.dont_write_bytecode = True; sys.path.insert(0, os.path.join(RACINE, "_reference", "tools"))
try: from bitser_py import load_gdsmap
except ImportError: load_gdsmap = None
LUAJIT = os.environ.get("LJ") or os.environ.get("LUAJIT") or os.path.join(RACINE, "_reference", "luajit-src", "src", "luajit")
BUTIN = ("ammo_pickup", "bandage", "armor", "dropped_weapon")
SCRIPT = """
package.path = %r .. '/?.lua;' .. package.path
local world = { objects = dofile(%r), mapObjectDataBySMI = {} }
for _, o in ipairs(world.objects) do
	o.getCenter = function(self) return self.x, self.y end
	world.mapObjectDataBySMI[o.id] = o
end
local antidote = require('scripts/antidote')
local list, gone = antidote.wakingBodies(world)
print(gone)
for _, o in ipairs(list) do print(o.id) end
"""


@unittest.skipUnless(load_gdsmap and os.path.exists(LUAJIT), "lecteur de cartes ou luajit local absent")
class CorpsAntidote(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        carte = load_gdsmap(os.path.join(MOD, "maps", "antidote.gdsmap"))
        cls.objets = [(g["class"], d) for g in carte["objects"] for d in g["data"]]
        cls.corps = {d["id"]: d for c, d in cls.objets if c == "map_decor" and re.search(r"_death_\d+_\d+$", str(d.get("quad")))}
        with tempfile.TemporaryDirectory() as dossier:
            liste, script = os.path.join(dossier, "objets.lua"), os.path.join(dossier, "corps.lua")
            with open(liste, "w", encoding="utf-8") as f:
                f.write("return {\n" + "".join("{ class = '%s', id = '%s', quad = '%s', x = %r, y = %r },\n" % (c, d["id"], d.get("quad"), d["x"], d["y"])
                                               for c, d in cls.objets if c in BUTIN or d["id"] in cls.corps) + "}\n")
            with open(script, "w", encoding="utf-8") as f: f.write(SCRIPT % (MOD, liste))
            sortie = subprocess.run([LUAJIT, script], capture_output=True, text=True, check=True).stdout.split()
        cls.releves, cls.choix = int(sortie[0]), [cls.corps[i] for i in sortie[1:]]

    def test_assez_de_corps_et_aucun_deja_releve(self):
        self.assertEqual(self.releves, 0); self.assertGreaterEqual(len(self.choix), 12)
        self.assertEqual(len(self.choix), len({d["id"] for d in self.choix}))

    def test_jamais_le_premier_corps_du_trajet(self):
        depart = next(d for c, d in self.objets if c == "player_spawn")
        premier = min(self.corps.values(), key=lambda d: (d["x"] - depart["x"]) ** 2 + (d["y"] - depart["y"]) ** 2)
        self.assertNotIn(premier["id"], {d["id"] for d in self.choix})

    def test_du_materiel_a_cote_de_chacun(self):
        butin = [d for c, d in self.objets if c in BUTIN]
        for corps in self.choix:
            self.assertTrue(any((b["x"] - corps["x"]) ** 2 + (b["y"] - corps["y"]) ** 2 <= 60 ** 2 for b in butin), corps["id"])

    def test_repartis_sur_tout_le_trajet(self):
        """Le trajet va du sud-ouest au nord-est puis au nord-ouest : des corps dans chaque moitie."""
        largeur = max(d["x"] for d in self.corps.values()); hauteur = max(d["y"] for d in self.corps.values())
        for cle, borne in (("x", largeur / 2), ("y", hauteur / 2)):
            self.assertTrue(any(d[cle] < borne for d in self.choix) and any(d[cle] > borne for d in self.choix), cle)


if __name__ == "__main__":
    unittest.main()
