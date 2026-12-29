#!/usr/bin/env python3
"""DEAD SIGNAL - carte ANTIDOTE : du centre commercial au bunker, a travers la ville. Aucune vague.
Depart en bas a gauche, bunker de quatre etages en haut a gauche (antidote/etages.py), retour par la meme route. Un fichier par grand lieu dans antidote/.
Genere files/maps/antidote.gdsmap, files/maps/antidote_localization.lua et files/scripts/antidote_data.lua. Lit _reference/ (jeu extrait, jamais redistribue).
Usage : python3 carte_antidote.py [--sans-cuisson]"""
import json, os, sys
import passages
from moteur import RACINE
from antidote.outils import C, CENTRE, PLACES, arme, poser_reserves
from antidote.etages import MARCHE_ARMURERIE, MARCHE_EGOUTS, MITRAILLEUSE, ARMURERIE, BATIMENT_SORTIE, CAGE, CARTES, EGOUTS, EGOUTS_BOITE, ETAGES, LOCAL, SAS, boite, module
from antidote import terrain, centre, bunker  # noqa: F401  la charpente
from antidote import t1, t2, t3, t4, t5, t6, t7, t8  # noqa: F401  un fichier par troncon ; chacun n'ecrit que dans ses zones (outils.TRONCONS)
from antidote import egouts  # noqa: F401  centre de securite et egouts : le retour
from antidote import siege
from audit import auditer, charpente, guide_lua, reserves_lua
from recit import DIALOGUES, OBJECTIFS, TEXTES, cinematiques, localisation, pensees_lua, radio_lua, recit_lua, fin_lua

def soldats(C):
    """Infectes en allure de soldat : les zombies classiques tombes a moins de 9 cases d'un corps en tenue militaire."""
    corps = [(x, y) for x, y, qui in C.morts if qui in ("merc", "bodyg")]
    return [d["id"] for d in C.npc.get("goon", []) if C.categories.get(d["id"]) == "normal" and any(C.hypot(d["x"] / 16 - x, d["y"] / 16 - y) < 9 for x, y in corps)]

# ================= depart, Steve, scenes et objectifs =================
def scene(cid, x0, y0, x1, y1, apres=""): C.zone("cutscene_trigger", x0, y0, x1, y1, cutsceneID=cid, cutsceneRequirement=apres)
s = json.loads(json.dumps(C.steve)); s.update(x=10.6 * 16, y=202.4 * 16, startX=10.6 * 16, startY=202.4 * 16, viewAngle=0, startViewAngle=0, id="steve")
C.smi += 1; s["SMI"] = C.smi          # un numero a lui : le 9001 ecrit en dur retombait sur une decalcomanie de la grande carte
C.zone("extraction_area", 44, 418, 58, 431, isReturn=False)                                                   # la chambre de Steve
with C.decale(*CENTRE):
    C.npc["steve_dummy"] = [s]; C.brut("player_spawn", x=12.6 * 16, y=202.4 * 16, startAngle=0, virtualHeight=100)      # dans la chambre, au chevet de Steve, face a la porte
    scene("ds_intro", 10, 200, 16, 206); scene("ds_soin", 6, 197, 20, 210, "ds_antidote")
for cid, but, r in (("ds_bunker", "ds_zone_bunker", SAS), ("ds_niveau3", "ds_zone_niveau3", CAGE[3])): scene(cid, *r); C.zone("generic_trigger", *r)["id"] = but
# a l'entree des lieux de regroupement, sur toute leur largeur : on y passe par A comme par B
def entree(k, cote, e=3): x0, y0, x1, y1 = PLACES[k]; return {"ouest": (x0, y0, x0 + e, y1 + 1), "est": (x1 + 1 - e, y0, x1 + 1, y1 + 1), "sud": (x0, y1 + 1 - e, x1 + 1, y1 + 1), "nord": (x0, y0, x1 + 1, y0 + e)}[cote]
for cid, k, cote in (("ds_carambolage", 2, "ouest"), ("ds_centre", 3, "sud"), ("ds_barrage", 4, "ouest"), ("ds_pont", 6, "est"), ("ds_camp", 7, "sud")): scene(cid, *entree(k, cote))
scene("ds_perimetre", 351, 143, 370, 147)                                                                      # le portail de la base
scene("ds_retour", 104, 420, 113, 425, "ds_antidote")                                                                      # au retour, en sortant du local de pompage
# le centre de securite : en s'avancant depuis le monte-charge, Sean voit les vagues sur les ecrans et s'enferme (recit.cinematiques) ; ouvre l'escalier des egouts
scene("ds_securite", ARMURERIE[0] + 1, ARMURERIE[1] + 1, ARMURERIE[0] + 17, ARMURERIE[3] - 4, "ds_antidote")
# la mitrailleuse que Sean prend dans la scene ds_securite (recit.cinematiques)
arme("ak47", "7.62x39MM", 30)(*MITRAILLEUSE); C.obj["dropped_weapon"][-1]["id"] = "ds_mitrailleuse"
x0, y0, x1, y1 = EGOUTS["station"]; scene("ds_station", x1 - 6, y0, x1, y1 + 1, "ds_securite")                               # a l'entree (est) de la station de depollution
scene("ds_pompage", BATIMENT_SORTIE[0] + 1, BATIMENT_SORTIE[1] + 1, BATIMENT_SORTIE[2] - 1, BATIMENT_SORTIE[3] - 1, "ds_antidote")      # en remontant des egouts : ou l'on est
C.brut("position_marker", x=100 * 16, y=442 * 16, virtualHeight=100)["id"] = "ds_repere_route"

# ================= sons du jeu =================
# le vent vient du centre de la carte : plein jusqu'aux coins (5657 px), sinon muet dans la planque et au bunker (1400, regle pour l'ancienne carte de 220 cases)
C.brut("environment_sound", x=0, y=0, w=C.W * 16, h=C.H * 16, sound="wind_soft_loop_5", volume=1, noise=60, roof=True, enabled=True, inverseStop=True, fadeInSpeed=1, fadeOutSpeed=.5, fadeRange=1400, fadeRangeBegin=5700, virtualHeight=100)
C.son("crickets_loop_soft", 93, 400, 133, 470); C.son("crickets_loop_soft", 150, 128, 400, 194)               # parking, foret : eloignes, le moteur n'a qu'une source pour ce son
C.son("water_shore_loop", 158, 190, 220, 226, plein=100, portee=210)                                           # le canal, entre l'ecluse et le pont
with C.decale(*CENTRE): C.son("wind_building_loop", 5, 196, 54, 236, dedans=True)
# le bunker : ventilation aux trois premiers etages, groupes electrogenes au -2, frigo de la cuisine au -1. Au -3, plus de ventilation : le silence et des gouttes.
# Une boucle n'a qu'une source dans le moteur : une seule zone de ventilation d'un bout a l'autre des trois etages. Avec une zone par etage,
# celle qu'on quitte par l'escalier coupait, en finissant son fondu, le son de celle ou l'on arrive. Entre les etages : ni toit ni passage.
def fin(r): return r[0], r[1], r[2] + 1, r[3] + 1
C.son("wind_building_loop", *fin((*boite(ETAGES[0])[:2], *boite(ETAGES[2])[2:])), dedans=True)
C.son("generator_loop", *fin(module(ETAGES[2], 0, 0, 2, 2)), plein=48, portee=240, dedans=True)
C.son("fridge_loop", *fin(module(ETAGES[1], 0, 4, 2, 1)), plein=24, portee=150, dedans=True)
x0, y0, x1, y1 = fin(boite(ETAGES[3]))
for k in range(4): C.son("water_drip", x0, y0 + k * 18, x1, min(y1, y0 + (k + 1) * 18), dedans=True, rythme=(3, 8))
gx0, gy0, gx1, gy1 = EGOUTS_BOITE
for x0 in range(gx0, gx1, 41): C.son("water_drip", x0, gy0 + 1, min(gx1, x0 + 41), gy1, dedans=True, rythme=(2, 6))       # les egouts : des gouttes, et l'eau qui court
C.son("water_shore_loop", gx0, gy0 + 1, gx1, gy1, dedans=True)
poser_reserves(); C.bordures()
FRANCHIS = passages.franchissables(C)   # ce qui a l'air d'etre du sol n'arrete plus
RETOUCHES = passages.corriger(C)   # plus aucun intervalle qui a l'air de passer : on le ferme, on l'elargit ou on le bouche (passages.py)
passages.au_sol(C)   # apres les retouches, qui deplacent les toits avec leur vehicule

# Les explosifs sont les plus dangereux : rares, et seulement en fin de parcours. Quatre au dernier niveau
# du bunker, deux avant la sortie des egouts ; les autres deviennent des classiques.
EXPLOSIFS = {"goon_u_%d" % n for n in (94, 105, 111, 124, 424, 506)}

if __name__ == "__main__":
    charpente(C)
    if "--charpente" in sys.argv: sys.exit()  # les seuls passages, sans rien ecrire : pour remplir un troncon
    print("rendus franchissables :", FRANCHIS)
    print("faux passages retouches :", {k: v for k, v in RETOUCHES.items() if k != "restent"})
    auditer(C); F = os.path.join(RACINE, "dead_signal", "files"); EN = {cle: en for cle, _, en in TEXTES}
    if "--sans-cuisson" in sys.argv: C.cuire = lambda: setattr(C, "env", [])
    C.ecrire(os.path.join(F, "maps", "antidote.gdsmap"), dialogueData=[dict(d) for d in DIALOGUES], objectiveData=OBJECTIFS(C.obj["objective_pickup"][0]["id"]), cutscenes=cinematiques([(x * 16, y * 16) for x, y in siege.CAMERA], "ds_mitrailleuse", *([(x * 16, y * 16) for x, y in points] for points in (MARCHE_ARMURERIE, MARCHE_EGOUTS))),
             keycardNames=[{"id": k, "locTextEnglish": EN["ds_carte_" + k], "locKey": "ds_carte_" + k, "locTextLowercaseEnglish": EN["ds_carte_" + k + "_min"], "locKeyLowercase": "ds_carte_" + k + "_min"} for k in (*CARTES, "blindage")],
             playerCapabilities=["LOCKPICK", "NVG"], camera={"mX": .5, "mY": .5, "x": 87 * 16 - 800, "y": 440 * 16 - 500})
    with open(os.path.join(F, "scripts", "antidote_data.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Genere par tools/map_antidote/carte_antidote.py : categorie de zombie de chaque ennemi place, ecran d'introduction (scripts/intro.lua), fin heureuse (scripts/ending.lua), remarques et appels radio (scripts/radio.lua), chemin suivi par la fleche (scripts/guide.lua), hordes du retour (scripts/far_sleep.lua), etages du bunker (scripts/floors.lua).\nreturn {\n\tcategories = {\n")
        for k, v in C.categories.items(): f.write("\t\t%s = '%s',\n" % (k, "normal" if v == "exploder" and k not in EXPLOSIFS else v))
        f.write("\t},\n\tsoldiers = {\n")
        for k in soldats(C): f.write("\t\t%s = true,\n" % k)
        f.write("\t},\n\tradio = %s,\n\tthoughts = %s,\n\tstory = %s,\n\tending = %s,\n\tguide = %s,\n\treserves = %s,\n\tfloors = %s,\n\tsiege = %s,\n\tmarch = %s,\n}\n" % (radio_lua(), pensees_lua(C), recit_lua(), fin_lua(), guide_lua(C), reserves_lua(C), bunker.etages_lua(), siege.lua(),
            "{ gun = { x = %g, y = %g }, combat = { x = %g, y = %g } }" % tuple(v * 16 for v in (*MITRAILLEUSE, *MARCHE_EGOUTS[-1]))))
    open(os.path.join(F, "maps", "antidote_localization.lua"), "w", encoding="utf-8", newline="\n").write(localisation())
