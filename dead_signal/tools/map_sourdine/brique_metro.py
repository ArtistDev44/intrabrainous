#!/usr/bin/env python3
"""SOURDINE : le metro du chapitre 2 (metro.py) en donnees Lua, pour que la recette le greffe comme une carte
(files/scripts/sourdine_brique_metro.lua). Notre dessin seulement, rien n'est tire de la carte du chapitre.
Avant la sortie, la station est Saint-Paul (la ligne : Saint-Paul, Hopital, Base). A relancer si metro.py change."""
import os, sys, tempfile
sys.dont_write_bytecode = True
ICI = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, ICI)
import metro
from moteur import load_gdsmap

SORTIE = os.path.join(ICI, "..", "..", "files", "scripts", "sourdine_brique_metro.lua")
CHAMPS = ("width", "height", "tiles", "walls", "roofs", "soundEffectGrid", "envLightObstructors", "objects", "vents", "wires")


def lua(v):
    if v is None: return "nil"
    if isinstance(v, bool): return "true" if v else "false"
    if isinstance(v, (int, float)): return repr(int(v)) if v == int(v) else repr(float(v))
    if isinstance(v, str): return "'%s'" % v.replace("\\", "\\\\").replace("'", "\\'").replace("\n", "\\n")
    if isinstance(v, (list, tuple)): return "{%s}" % ",".join(map(lua, v))
    return "{%s}" % ",".join("[%s]=%s" % (lua(k), lua(x)) for k, x in v.items())


def carte():
    C = metro.carte_essai()
    print(metro.controler(C))
    with tempfile.TemporaryDirectory() as d:
        chemin = os.path.join(d, "metro.gdsmap")
        C.ecrire(chemin, cutscenes=[], dialogueData=[], objectiveData=[])
        lu = load_gdsmap(chemin)
    m = {k: lu[k] for k in CHAMPS if lu.get(k) is not None}
    m["envLight"] = {"lightData": lu["envLight"]["lightData"]}
    m["npcs"] = []
    for g in m["objects"]:
        for d in g["data"]:
            if d.get("quad") == "ds_metro_sign_name" and d["x"] < 132 * 16: d["quad"] = "ds_metro_sign_saintpaul"
    return m


if __name__ == "__main__":
    m = carte()
    with open(SORTIE, "w", encoding="utf-8", newline="\n") as f:
        f.write("-- SOURDINE, chapitre 2 : le metro, genere par tools/map_sourdine/brique_metro.py (ne pas retoucher a la main).\n"
                "-- Greffe par scripts/sourdine_recette_2.lua.\nreturn " + lua(m) + "\n")
    print("brique ecrite : %dx%d, %d objets, %d Ko" % (m["width"], m["height"], sum(len(g["data"]) for g in m["objects"]), os.path.getsize(SORTIE) // 1024))
