#!/usr/bin/env python3
"""SOURDINE, chapitre 1 : les lieux de la carte (recette sourdine_recette_1.lua), sa grille de guidage et les controles
du trajet au rayon 16 px. Ecrit files/scripts/sourdine_zones_1.lua ; rien n'est ecrit si un controle echoue.
Tout est donne ici en cases de la carte finale, ecrit en px."""
import os, sys
sys.dont_write_bytecode = True
ICI = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, ICI)
import recette as R
from grilles import grille
from audit import Terrain

SORTIE = os.path.join(ICI, "..", "..", "files", "scripts", "sourdine_zones_1.lua")
SCENES = "c1s1 c1s1b c1s2 c1s2b c1s3 c1s3b c1s3c c1s4 c1s4b c1s5 c1s6 c1s6b c1s6c".split()

# Les portes du trajet : (x, y) px du battant, ouverte une fois passee la scene `apres` (numero), `vers` : le cote ou
# l'on va ; la porte se referme des qu'on y est. `mur` : les cases du battant, pour les controles.
VERROUS = [
    (848, 1080, 1, (1, 0), (53, 66, 54, 70)),      # sortie de la planque
    (1768, 1116, 2, (0, 1), (108, 69, 114, 71)),   # la rue des voisins
    (2376, 1224, 3, (1, 0), (148, 74, 149, 79)),   # apres le coup de feu
    (3064, 736, 4, (0, -1), (189, 45, 195, 47)),   # la boutique Ferrand (Sean referme)
    (3368, 808, 6, (0, 1), (208, 50, 213, 51)),    # la porte de derriere
    (2504, 1320, 7, (0, 1), (154, 82, 159, 83)),   # la descente vers les chars
    (2920, 2744, 8, (0, 1), (180, 171, 185, 172)), # le barrage
    (3520, 2552, 9, (-1, 0), (219, 158, 221, 161)),# la maison
    (3080, 2776, 10, (0, 1), (191, 173, 195, 174)),# sa porte de derriere
    (2712, 2840, 11, (-1, 0), (169, 175, 170, 180)), # la grille de Steve
    (1384, 1720, 11, (-1, 0), (86, 105, 87, 110)), # le porche ouest
    (844, 1464, 11, (-1, 0), (52, 89, 54, 94)),    # la porte du quai
]

# Les portes qui, une fois ouvertes, le restent (numeros ci-dessus) : les refermer n'apportait rien au jeu et donnait
# le sentiment d'etre enferme. Se referment encore : la planque (1 : sinon on coupe par elle au retour), la boutique (4 : on cogne), la maison (8 : Sean cloue) et les trois
# du retour (10 a 12 : elles sement les sprinteurs).
RESTE = {2, 3, 5, 6, 7, 9}

DEPART = (38.5, 78)
# par scene : but (x, y, rayon px), reprise, portee du but suivant, et le reste
LIEUX = {
    "c1s1": dict(but=(48, 68.5, 48), route=DEPART, steve=(33, 78),
                 points=[(38, 74.5), (31.5, 80), (36, 84.5)]),
    "c1s1b": dict(but=(110.5, 64, 56), route=(55.5, 68.5), indices=[(62, 51)]),
    "c1s2": dict(but=(144, 76, 56), route=(110.5, 72)),
    "c1s2b": dict(but=(165.5, 58, 48), route=(150.5, 76), indices=[(160, 77), (158, 74)],
                  lieux={"pancartes": (156, 76, 144), "porte": (165.5, 68, 64)}),
    "c1s3": dict(but=(192, 34, 40), route=(165.5, 58), dedans=(189, 25, 196, 45), coups=(3064, 736),
                 spawns=[(150, 76), (164, 66), (140, 75)]),
    "c1s3b": dict(but=(210.5, 46, 48), route=(192, 38),
                  points=[(212, 40.5), (221, 40.5), (216.5, 46)]),
    "c1s3c": dict(but=(165.5, 73, 56), route=(212, 46)),
    "c1s4": dict(but=(182, 164, 64), route=(156.5, 86), indices=[(160, 121), (157, 117)],
                 lieux={"chars": (182, 164, 256)}),
    "c1s4b": dict(but=(222.5, 164, 48), route=(182, 175), indices=[(203, 193), (211, 195)],
                  spawns=[(226, 199), (233, 189), (190, 196), (230, 196), (188, 179), (196, 196)]),
    "c1s5": dict(but=(207, 159.5, 72), route=(222.5, 164), points=[(214, 160)],
                 dedans=(190, 152, 218, 172)),
    "c1s6": dict(but=(172, 177.5, 40), route=(192, 176), steve=(172, 176), porte=(2712, 2840),
                 spawns=[(188, 189), (192, 195), (200, 195), (214, 192)]),
    "c1s6b": dict(but=(47, 94, 40), route=(166, 177.5), portee=1400,
                  lieux={"planque": (80, 107, 160)},
                  spawns=[(176, 178), (110, 180), (107, 171), (127, 160), (138, 123), (150, 124), (127, 140),
                          (109, 91)]),
    "c1s6c": dict(but=None, route=(47, 94), steve=(36, 93), points=[(46, 95), (39, 91), (33, 92)],
                  lieux={"steve": (36, 93, 56)}),
}
DORMEURS = [  # (x, y, angle) : ils attendent, hors du fil du trajet
    (57, 61, 180), (111, 46, 180), (109, 66, 270), (130, 74, 0), (144, 77, 180), (164, 66, 90), (204, 31, 90),
    (198, 45, 0), (210, 49, 270), (223, 40, 180), (219, 28, 90), (156, 105, 270), (157, 116, 270), (172, 129, 180),
    (189, 140, 270), (188, 185, 0), (200, 191, 270), (214, 197, 180), (221, 179, 270), (193, 194, 0),
    (223, 154, 90), (206, 176, 0), (120, 123, 0),
]
# les enceintes de chaque etape (l'ambiance : scripts/sourdine_ambiance.lua), en cases
REGIONS = [
    [(0, 53, 53, 102)], [(53, 36, 114, 70)], [(105, 70, 150, 85)], [(148, 24, 190, 85)], [(188, 24, 196, 50)],
    [(196, 24, 228, 51)], [(145, 24, 188, 85)], [(150, 82, 200, 171)], [(180, 171, 236, 212)],
    [(188, 150, 228, 175)], [(169, 172, 230, 181)], [(86, 85, 171, 185)], [(0, 53, 86, 112)],
]


def px(p):
    return "x = %d, y = %d" % (round(p[0] * 16), round(p[1] * 16))


def lua_rect(r):
    return "{ x0 = %d, y0 = %d, x1 = %d, y1 = %d }" % tuple(v * 16 for v in r)


def controler(m):
    T = R.terrain(m)
    erreurs = []

    def libre(fermes):
        return T.bloque(16.0, vide=True, sans=tuple(VERROUS[i][4] for i in fermes))

    def va(b, a, z):
        return T.chemin(b, tuple(a), tuple(z)) is not None

    def buts(s):
        z = LIEUX[s]
        return z.get("points") or [z["but"][:2]]

    ouvert = libre([])
    for n, s in enumerate(SCENES, 1):
        z = LIEUX[s]
        # a l'etape n : ouvertes les portes des scenes faites qu'on n'a pas encore passees (apres == n - 1)
        fermes = [i for i, v in enumerate(VERROUS) if v[2] >= n or v[2] < n - 1 and i + 1 not in RESTE]
        b = libre(fermes)
        ici = [i for i, v in enumerate(VERROUS) if v[2] == n - 1 and i + 1 not in RESTE]
        dernier = z["route"]
        for p in buts(s):
            if not va(b, dernier, p): erreurs.append("%s : but %s hors d'atteinte depuis la reprise" % (s, p))
        if s == "c1s6c" and not va(b, z["route"], z["lieux"]["steve"][:2]): erreurs.append("Steve hors d'atteinte")
        # pas de raccourci : le but d'apres est derriere une porte encore fermee
        # (le barrage et la grille de Steve donnent sur la meme rue : on peut s'en approcher, jamais la franchir)
        if n < len(SCENES) and SCENES[n] != "c1s6" and any(v[2] == n for v in VERROUS):
            for p in buts(SCENES[n]):
                if va(b, z["route"], p): erreurs.append("%s : raccourci vers %s %s" % (s, SCENES[n], p))
        # rien en arriere : la porte passee referme le chemin
        if ici and n > 1 and s != "c1s6":
            apres = libre([i for i, v in enumerate(VERROUS) if v[2] >= n or v[2] <= n - 1 and i + 1 not in RESTE])
            cote = buts(s)[0]
            if va(apres, cote, LIEUX[SCENES[n - 2]]["route"]):
                erreurs.append("%s : on revient a %s par ailleurs" % (s, SCENES[n - 2]))
        for p in buts(s) + [z["route"]] + [e for e in [z.get("steve")] if e]:
            if ouvert[int(p[1] * 4), int(p[0] * 4)]: erreurs.append("%s : %s sur un obstacle" % (s, p))
    for x, y, _ in DORMEURS:
        if T.C.sol[int(y), int(x)] == 0 or ouvert[int(y * 4), int(x * 4)]: erreurs.append("dormeur %d,%d mal pose" % (x, y))
        elif not va(ouvert, DEPART, (x, y)): erreurs.append("dormeur %d,%d isole" % (x, y))
    for s in SCENES:
        for x, y in LIEUX[s].get("spawns", []):
            if ouvert[int(y * 4), int(x * 4)] or not va(ouvert, DEPART, (x, y)):
                erreurs.append("%s : apparition %d,%d inutilisable" % (s, x, y))
    # personne ne marche sur le vide : aucune case atteinte sans sol
    vu = T.atteint(T.bloque(16.0, vide=False), DEPART)
    case = vu.reshape(T.C.H, 4, T.C.W, 4).any((1, 3))
    vide = (case & (T.C.sol == 0))[:, :76].sum()
    if vide: erreurs.append("%d cases de vide praticables pres de la planque" % vide)
    return erreurs


def ecrire(m):
    o = ["-- SOURDINE, chapitre 1 : genere par tools/map_sourdine/zones_chapitre1.py (ne pas retoucher a la main). Tout est en px.",
         "-- verrous : les portes du trajet (scripts/sourdine_campaign.lua, stepVerrous) ; regions : l'enceinte de chaque",
         "-- etape (ambiance) ; dormeurs : les infectes caches. Par scene : but, route (reprise), exit, lieux, spawns, steve.",
         "return {", "\tcategories = {},", "\tverrous = {"]
    for i, (x, y, apres, (dx, dy), _) in enumerate(VERROUS, 1):
        o.append("\t\t{ x = %d, y = %d, apres = %d, dx = %d, dy = %d%s }," % (x, y, apres, dx, dy,
                 ", reste = true" if i in RESTE else ""))
    o += ["\t},", "\tdormeurs = {"]
    for x, y, a in DORMEURS:
        o.append("\t\t{ %s, angle = %d, category = 'normal' }," % (px((x + .5, y + .5)), a))
    o += ["\t},", "\tregions = {"]
    for rects in REGIONS:
        o.append("\t\t{ %s }," % ", ".join(lua_rect(r) for r in rects))
    o.append("\t},")
    for n, s in enumerate(SCENES, 1):
        z = LIEUX[s]
        o.append("\t%s = { etape = %d," % (s, n))
        if z["but"]: o.append("\t\t%s, r = %d," % (px(z["but"]), z["but"][2]))
        o.append("\t\troute = { { %s } }," % px(z["route"]))
        for cle in ("steve",):
            if cle in z: o.append("\t\t%s = { %s }," % (cle, px(z[cle])))
        if "porte" in z: o.append("\t\tdoor = { x = %d, y = %d }," % z["porte"])
        if "coups" in z: o.append("\t\tcoups = { x = %d, y = %d }," % z["coups"])
        if "portee" in z: o.append("\t\tportee = %d," % z["portee"])
        if "dedans" in z: o.append("\t\tdedans = %s," % lua_rect(z["dedans"]))
        for cle in ("points", "indices"):
            if cle in z: o.append("\t\t%s = { %s }," % (cle, ", ".join("{ %s }" % px(p) for p in z[cle])))
        if "lieux" in z:
            o.append("\t\tlieux = { %s }," % ", ".join("%s = { %s, r = %d }" % (k, px(v), v[2]) for k, v in z["lieux"].items()))
        kind = "sprinter" if s == "c1s6b" else "normal"
        o.append("\t\tspawns = { %s }," % ", ".join("{ %s, kind = '%s' }" % (px(p), kind) for p in z.get("spawns", [])))
        o.append("\t},")
    # la fleche et le plan : les trois troncons de la recette
    routes = [r[1:] for r in R.charger_recette("1")["routes"]]
    g = grille(R.terrain(m).C, Terrain, routes)
    assert g.startswith("return {") and g.rstrip().endswith("}")
    # les portes du trajet dans la grille : fermees pour la fleche tant que la campagne ne les dit pas ouvertes
    portes = ", ".join("{ 'v%d', %d, %d, %d, %d }" % (i, x0 * 2, y0 * 2, x1 * 2 - 1, y1 * 2 - 1)
                       for i, (_, _, _, _, (x0, y0, x1, y1)) in enumerate(VERROUS, 1))
    assert "doors = {}" in g
    g = g.replace("doors = {}", "doors = { %s }" % portes)
    o.append("\tguide = " + g[len("return "):].rstrip() + ",")
    o.append("}")
    with open(SORTIE, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(o) + "\n")


if __name__ == "__main__":
    carte = R.transformer(R.charger_recette("1"))
    fautes = controler(carte)
    for f in fautes: print("ECHEC", f)
    if fautes: sys.exit(1)
    ecrire(carte)
    print("zones du chapitre 1 ecrites : trajet, portes et reprises verifies au rayon 16 px")
