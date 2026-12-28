"""Fleche de guidage d'ANTIDOTE : aucune n'entre dans un mur ni ne fait reculer, et les points cardinaux dits suivent la route (tools/map_antidote/fleches.py)."""
import os, sys, unittest
ICI = os.path.dirname(os.path.abspath(__file__)); REF = os.path.join(ICI, "..", "..", "..", "_reference")
sys.dont_write_bytecode = True; sys.path.insert(0, os.path.join(ICI, "..", "map_antidote"))
try: import fleches
except ImportError: fleches = None


@unittest.skipUnless(fleches and os.path.exists(fleches.LUA) and os.path.isdir(os.path.join(REF, "game_extracted")), "jeu extrait ou LuaJIT absent")
class Fleches(unittest.TestCase):
    def test_la_fleche_suit_la_route(self):
        route, releves, fautes = fleches.controler()
        self.assertGreater(len(releves), 800); self.assertEqual(sorted(route), sorted(fleches.ORDRE))
        self.assertEqual([(f[0], f[1], int(f[2] / 16), int(f[3] / 16)) for f in fautes], [])
        self.assertEqual(fleches.paroles(route), [])


if __name__ == "__main__":
    unittest.main()
