#!/usr/bin/env python3
"""SOURDINE, chapitre 3 : les lieux de la carte (recette sourdine_recette_3.lua), sa grille de guidage et les controles
du trajet au rayon 16 px (route, raccourcis, reprises). Ecrit files/scripts/sourdine_zones_3.lua ; rien n'est ecrit si
un controle echoue. --image sortie.png : la carte construite et ses reperes (textures du jeu : ne se redistribue pas)."""
import os, sys
sys.dont_write_bytecode = True
ICI = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, ICI)
import recette as R
from grilles import grille
from audit import Terrain

SORTIE = os.path.join(ICI, "..", "..", "files", "scripts", "sourdine_zones_3.lua")
SCENES = "c3s1 c3s2 c3s3 c3s4 c3s5 c3s6".split()

# tout en cases de la carte construite ; ecrit en px
PORTE_GRILLE, PORTE_ARENE, PORTE_COUPE_FEU, PORTE_STEVE = (35.5, 70.75), (189.5, 283.5), (292.5, 374.5), (33.5, 378)

# Les portes du trajet : (battant, ouverte une fois passee la scene `apres`, sens de marche, cases pour les controles)
VERROUS = [(PORTE_GRILLE, 1, (0, -1), (34, 69, 38, 73))]
# Les portes qui se referment derriere Sean : (battant, « de l'autre cote », seulement pendant ce combat, cases)
FERMANTES = [
    (PORTE_ARENE, (190, 244, 236, 300), "c3s5", (189, 281, 191, 286)),
    (PORTE_COUPE_FEU, (0, 320, 291, 394), None, (292, 372, 293, 378)),
]

# Les niveaux du sous-sol (rectangles de la recette) et les passages : (nom, boite, arrivee, niveau, cle, titre, son, ouverture)
NIVEAUX = [(0, 241, 74, 279), (79, 241, 169, 296), (0, 281, 81, 313), (175, 241, 241, 303)]
LIENS = [
    ("entree", (72, 51, 75, 54), (5.5, 262), 1, "ds3_etage_1", ("LEVEL 1", "The subjects"), "escalier", None),
    ("charge_1", (68, 270, 71, 273), (105, 247), 2, "ds3_etage_2", ("LEVEL 2", "The cells"), "monte_charge", ("apres", "c3s2")),
    ("charge_2", (154, 271, 157, 274), (5.5, 297), 3, "ds3_etage_3", ("LEVEL 3", "The antidote"), "monte_charge", ("apres", "c3s3")),
    ("descente", (75, 300, 78, 303), (181, 284), 4, "ds3_etage_4", ("LEVEL 4", "The Armoured One"), "monte_charge", ("apres", "c3s4")),
    ("tunnel", (233, 271, 236, 274), (315.5, 324), 0, "ds3_tunnel", ("TUNNEL", "Toward the town"), "monte_charge", ("boss", "c3s5")),
]

DEPART, GRILLE_NORD = (27, 109), (35.5, 68)  # la grille est verrouillee sur la carte : la campagne l'ouvre
# par scene : reprise, but (x, y, rayon px) et le reste
LIEUX = {
    "c3s1": dict(route=DEPART, but=(35.5, 73.5, 40), door=(35.5, 73.5), indice=(63, 108),
                 spawns=[(64.5, 98.5), (40.5, 96.5), (34.5, 90.5), (48.5, 80.5), (75.5, 98.5), (58, 108), (54.5, 108.5)]),
    "c3s2": dict(route=(35.5, 66), but=(65, 269, 40), points=[(27, 266)], indice=(27, 266),
                 spawns=[(44.5, 45.5), (70, 35), (84.5, 40.5), (60.5, 75.5), (20, 253), (35, 255), (50.5, 258.5), (60, 265)]),
    "c3s3": dict(route=(105, 247), but=(157.5, 263.5, 48), points=[(157.5, 263.5)], indice=(150, 262),
                 etapes=[(128, 265, 96)],
                 spawns=[(98.5, 260.5), (98.5, 276.5), (118, 287), (128, 262), (110, 290), (128, 282), (150, 261), (146, 272)]),
    "c3s4": dict(route=(5.5, 297), but=(63, 297, 48), points=[(63, 297)], indice=(63, 297),
                 spawns=[(21.5, 293.5), (30.5, 302.5), (45.5, 294.5), (60.5, 299.5)]),
    "c3s5": dict(route=(181, 284), but=(315.5, 326, 96), boss=(214, 275), arene=(192, 246, 236, 300),
                 spawns=[(202.5, 290.5), (215, 250), (228.5, 294.5), (195, 275), (224, 256)]),
    "c3s6": dict(route=(315.5, 326), but=(33.5, 375.5, 48), door=PORTE_STEVE,
                 etapes=[(283, 375, 80), (170, 366, 96), (110, 352, 96)],
                 lieux={"coude": (315, 372, 128), "abri": (262, 374, 128), "quai": (200, 366, 160),
                        "sortie": (134, 366, 112), "rue": (80, 335, 160)},
                 spawns=[(315.5, 362), (300, 375), (250, 375), (198.5, 363.5), (160, 366), (120, 366), (110, 345),
                         (80, 336), (62, 345)]),
}
# les infectes caches : ils attendent (x, y, angle, categorie) ; peu, et hors du fil du trajet
DORMEURS = [
    (75, 56, 180, "normal"), (68, 35, 90, "tank"),
    (33, 251, 90, "normal"), (59, 254, 0, "normal"),
    (100, 255, 0, "normal"), (119, 273, 180, "normal"), (150, 273, 270, "sprinter"),
    (229, 294, 270, "normal"),
    (315, 358, 90, "normal"), (205, 362, 0, "normal"), (170, 372, 180, "normal"), (110, 338, 90, "normal"),
]
DOCUMENTS = {"sentinelle": (59.5, 109.5), "antiemeute": (146, 262)}
CACHES = [  # (id, point, balles, soin) : a cote d'un mort
    ("poste", (30.5, 108.5), 8, 0), ("ruelle", (48.5, 106.5), 8, 20), ("atelier", (66.5, 63.5), 8, 20), ("sujets", (60, 264), 8, 0),
    ("armurerie", (148, 264), 10, 20), ("morgue", (66, 298), 6, 20), ("quai_charge", (212, 273), 10, 20),
    ("voie", (315, 341), 8, 0), ("coude", (300, 374), 8, 20), ("faubourg", (63, 343), 8, 0),
]
# l'ambiance : (lieu, rectangle)
AMBIANCE = [
    ("foret", (0, 20, 130, 135)), ("sous_sol", (0, 241, 241, 313)), ("metro", (279, 318, 320, 380)),
    ("station", (134, 347, 238, 381)), ("metro", (238, 347, 279, 381)), ("rue_nuit", (60, 326, 134, 394)),
    ("planque", (0, 340, 60, 394)),
]
# la poursuite du tunnel : depart, fin, chemin (dans le sens de la fuite)
POURSUITE = dict(depart=(315.5, 346, 160), fin=(134, 366, 96),
                 chemin=[(315.5, 323), (315.5, 375), (273.5, 375), (265.5, 370), (251.5, 370), (240, 375), (180, 368), (134, 366)])


def px(p): return "x = %d, y = %d" % (round(p[0] * 16), round(p[1] * 16))
def rc(r): return "{ x0 = %d, y0 = %d, x1 = %d, y1 = %d }" % tuple(round(v * 16) for v in r)
def boite(b): return (b[0], b[1], b[2], b[3])
def niveau(p):
    for i, (x0, y0, x1, y1) in enumerate(NIVEAUX, 1):
        if x0 <= p[0] < x1 and y0 <= p[1] < y1: return i
    return 0


def controler(m):
    T = R.terrain(m)
    erreurs = []
    passages = [v[3] for v in VERROUS] + [f[3] for f in FERMANTES]
    nv = len(VERROUS)

    def libre(fermes, vide=True): return T.bloque(16.0, vide=vide, sans=tuple(passages[i] for i in fermes))
    def va(b, a, z): return T.chemin(b, tuple(a), tuple(z)) is not None

    ouvert = libre([])

    def va_par(b, a, z, scene):
        """De a a z a pied, en empruntant les passages deja ouverts a cette scene."""
        vus, file = set(), [tuple(a)]
        while file:
            p = file.pop()
            if niveau(p) == niveau(z) and va(b, p, z): return True
            for nom, box, arrivee, vers, _, _, _, garde in LIENS:
                centre = ((box[0] + box[2]) / 2, (box[1] + box[3]) / 2)
                if nom in vus or (garde and int(garde[1][-1]) > scene - (garde[0] == "apres")): continue
                if niveau(p) == niveau(centre) and va(b, p, centre):
                    vus.add(nom); file.append(arrivee)
        return False

    for n, s in enumerate(SCENES, 1):
        z = LIEUX[s]
        fermes = [i for i, v in enumerate(VERROUS) if v[1] >= n]
        b = libre(fermes)
        buts = (z.get("points") or []) + [z["but"][:2]]
        for p in buts:
            if not va_par(b, z["route"], p, n): erreurs.append("%s : but %s hors d'atteinte depuis la reprise" % (s, p))
        for cle in ("indice", "boss"):
            if cle in z and not va_par(b, z["route"], z[cle], n): erreurs.append("%s : %s hors d'atteinte" % (s, cle))
        for p in [e[:2] for e in z.get("etapes", [])]:
            if not va_par(b, z["route"], p, n): erreurs.append("%s : reprise %s hors d'atteinte" % (s, p))
        for p in buts + [z["route"]]:
            if ouvert[int(p[1] * 4), int(p[0] * 4)]: erreurs.append("%s : %s sur un obstacle" % (s, p))
        # pas de raccourci : le but de la scene suivante ne se rejoint pas avant celle-ci
        if n < len(SCENES) and s != "c3s5":  # le Blinde mort ouvre le tunnel : le but est deja la voie
            apres = LIEUX[SCENES[n]]
            if va_par(b, z["route"], (apres.get("points") or [apres["but"][:2]])[0], n):
                erreurs.append("%s : raccourci vers %s" % (s, SCENES[n]))
    # la grille de la base : fermee, le bunker est hors d'atteinte
    if va(libre([0]), DEPART, (73, 53)): erreurs.append("on contourne la grille de la base")
    # les boites des passages se rejoignent, et leur arrivee n'est pas dans un passage
    for nom, box, arrivee, vers, *_ in LIENS:
        centre = ((box[0] + box[2]) / 2, (box[1] + box[3]) / 2)
        if ouvert[int(centre[1] * 4), int(centre[0] * 4)]: erreurs.append("passage %s sur un obstacle" % nom)
        if ouvert[int(arrivee[1] * 4), int(arrivee[0] * 4)]: erreurs.append("arrivee de %s sur un obstacle" % nom)
        if niveau(arrivee) != vers: erreurs.append("%s arrive au niveau %d, pas %d" % (nom, niveau(arrivee), vers))
        for n2, b2, *_ in LIENS:
            if b2[0] <= arrivee[0] < b2[2] and b2[1] <= arrivee[1] < b2[3]: erreurs.append("%s arrive dans %s" % (nom, n2))
    def atteignable(p):
        departs = [DEPART, GRILLE_NORD] + [l[2] for l in LIENS]
        return any(niveau(d) == niveau(p) and va(ouvert, d, p) for d in departs)

    for x, y, _, _ in DORMEURS:
        if T.C.sol[int(y), int(x)] == 0 or ouvert[int((y + .5) * 4), int((x + .5) * 4)]: erreurs.append("dormeur %s mal pose" % ((x, y),))
        elif not atteignable((x + .5, y + .5)): erreurs.append("dormeur %s isole" % ((x, y),))
    for s in SCENES:
        for p in LIEUX[s].get("spawns", []):
            if ouvert[int(p[1] * 4), int(p[0] * 4)] or not atteignable(p): erreurs.append("%s : apparition %s inutilisable" % (s, p))
    for nom, p in list(DOCUMENTS.items()) + [(c[0], c[1]) for c in CACHES]:
        if not atteignable(p): erreurs.append("%s %s hors d'atteinte" % (nom, p))
    # personne ne marche sur le vide dans ce que la recette ajoute (sous-sols, voie, metro, rues)
    for d in [l[2] for l in LIENS] + [(134, 366), (33.5, 375.5)]:
        vu = T.atteint(T.bloque(16.0, vide=False), d)
        case = vu.reshape(T.C.H, 4, T.C.W, 4).any((1, 3))
        vide = case & (T.C.sol == 0) & (T.C.mur == 0)
        neuf = int(vide[241:314].sum()) + int(vide[318:381, 134:].sum())
        if neuf: erreurs.append("%d cases de vide praticables depuis %s" % (neuf, d))
    return erreurs


def ecrire(m):
    o = ["-- SOURDINE, chapitre 3 : genere par tools/map_sourdine/zones_chapitre3.py (ne pas retoucher a la main). Tout est en px.",
         "-- verrous : les portes du trajet ; fermantes : refermees derriere Sean ; floors : les niveaux et leurs passages",
         "-- (scripts/floors.lua). Par scene : but, route (reprise), etapes, lieux, spawns.",
         "return {", "\tcategories = {},", "\tverrous = {"]
    for p, apres, (dx, dy), _ in VERROUS:
        o.append("\t\t{ %s, apres = %d, dx = %d, dy = %d }," % (px(p), apres, dx, dy))
    o += ["\t},", "\tfermantes = {"]
    for p, dedans, tant, _ in FERMANTES:
        o.append("\t\t{ %s, dedans = %s%s }," % (px(p), rc(dedans), ", tant = '%s'" % tant if tant else ""))
    o += ["\t},", "\tfloors = {", "\t\tlevels = {"]
    o += ["\t\t\t%s," % rc(r) for r in NIVEAUX]
    o += ["\t\t},", "\t\tlinks = {"]
    for nom, box, arrivee, vers, cle, titre, son, garde in LIENS:
        r = rc(boite(box))[2:-2]
        o.append("\t\t\t{ name = '%s', %s, %s, to = %d, sound = '%s', key = '%s', title = { '%s', '%s' }%s }," % (
            nom, r, px(arrivee), vers, son, cle, titre[0], titre[1], ", %s = '%s'" % garde if garde else ""))
    o += ["\t\t},", "\t},", "\tdormeurs = {"]
    for x, y, a, cat in DORMEURS:
        o.append("\t\t{ %s, angle = %d, category = '%s' }," % (px((x + .5, y + .5)), a, cat))
    o.append("\t},")
    o.append("\tambiance = { %s }," % ", ".join("{ lieu = '%s', rect = %s }" % (l, rc(r)) for l, r in AMBIANCE))
    o += ["\tsurvie = {",
          "\t\tdocuments = { %s }," % ", ".join("{ id = '%s', %s }" % (k, px(p)) for k, p in DOCUMENTS.items()),
          "\t\tcaches = { %s }," % ", ".join("{ id = '%s', %s, balles = %d%s }" % (k, px(p), b, ", soin = %d" % s if s else "") for k, p, b, s in CACHES),
          "\t\tpoursuite = { scene = 'c3s6', depart = { %s, r = %d }, fin = { %s, r = %d }, total = 24, vivants = 6," % (
              px(POURSUITE["depart"]), POURSUITE["depart"][2], px(POURSUITE["fin"]), POURSUITE["fin"][2]),
          "\t\t\tchemin = { %s } }," % ", ".join("{ %s }" % px(p) for p in POURSUITE["chemin"]),
          "\t\tendormis = { %s }," % ", ".join("{ %s, angle = %d, category = '%s' }" % (px((x + .5, y + .5)), a, c) for x, y, a, c in DORMEURS),
          "\t},"]
    for n, s in enumerate(SCENES, 1):
        z = LIEUX[s]
        o.append("\t%s = { etape = %d, %s, r = %d, portee = 1100," % (s, n, px(z["but"]), z["but"][2]))
        o.append("\t\troute = { { %s } }," % px(z["route"]))
        for cle in ("door", "indice", "boss"):
            if cle in z: o.append("\t\t%s = { %s }," % (cle, px(z[cle])))
        if "points" in z: o.append("\t\tpoints = { %s }," % ", ".join("{ %s }" % px(p) for p in z["points"]))
        if "arene" in z: o.append("\t\tarene = %s," % rc(z["arene"]))
        if "lieux" in z:
            o.append("\t\tlieux = { %s }," % ", ".join("%s = { %s, r = %d }" % (k, px(v), v[2]) for k, v in z["lieux"].items()))
        if "etapes" in z:
            o.append("\t\tetapes = { %s }," % ", ".join("{ %s, r = %d }" % (px(v), v[2]) for v in z["etapes"]))
        o.append("\t\tspawns = { %s }," % ", ".join("{ %s, kind = '%s' }" % (px(p), "sprinter" if i % 4 == 3 else "normal")
                                                    for i, p in enumerate(z.get("spawns", []))))
        o.append("\t},")
    routes = [r[1:] for r in R.charger_recette("3")["routes"]]
    # les portes du trajet sont libres dans la grille : la campagne les ferme (guide.doors), pas la carte
    C = R.terrain(m).C
    C.portes = [(x, y, s, cle, verrou and not any(c[0] <= x < c[2] and c[1] <= y < c[3] for *_, c in VERROUS))
                for x, y, s, cle, verrou in C.portes]
    g = grille(C, Terrain, routes)
    assert g.startswith("return {") and g.rstrip().endswith("}") and "doors = {}" in g
    portes = ", ".join("{ 'v%d', %d, %d, %d, %d }" % (i, c[0] * 2, c[1] * 2, c[2] * 2 - 1, c[3] * 2 - 1)
                       for i, (*_, c) in enumerate(VERROUS, 1))
    o.append("\tguide = " + g.replace("doors = {}", "doors = { %s }" % portes)[len("return "):].rstrip() + ",")
    o.append("}")
    with open(SORTIE, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(o) + "\n")


REPERES = [(DEPART, "La route ouest : arrivée"), ((63, 108), "Le poste de garde : le plan des avenues"),
           ((35.5, 72), "La grille sud, le badge du soldat"), ((73, 53), "Le monte-charge du bunker"),
           ((27, 266), "Niveau 1, les sujets : la bande"), ((157, 264), "Niveau 2, les cellules : appeler le monte-charge"),
           ((63, 297), "Niveau 3 : l'antidote"), ((214, 275), "Niveau 4 : le Blindé"),
           ((315.5, 340), "La voie de l'armée : quatre minutes"), ((200, 366), "Métro Saint-Paul"),
           ((80, 336), "Les rues du chapitre 1"), ((33.5, 378), "La porte de Steve")]


def image(m, sortie):
    """La surface, les sous-sols et le retour, a l'echelle 1/2, avec la route, les portes et les infectes caches."""
    from PIL import Image, ImageDraw, ImageFont
    import render_map as RM
    tex = RM.Textures([os.path.join(ICI, "..", "..", "files", "textures", "world")])
    im = RM.render(m, RM.registre(), tex=tex).convert("RGB")
    im = Image.eval(im, lambda v: min(255, int(v * 1.3)))
    d = ImageDraw.Draw(im)
    T = R.terrain(m); libre = T.bloque(16.0)
    for route in R.L(R.charger_recette("3")["routes"]):
        for a, z in zip(route[1:], route[2:]):
            c = T.chemin(libre, tuple(a), tuple(z))
            if c: d.line([(x * 16, y * 16) for x, y in c], fill=(255, 200, 60), width=7)
    # les sous-sols : de l'arrivee au but et au passage suivant
    for a, z in [((5.5, 262), (27, 266)), ((27, 266), (65, 269)), ((65, 269), (69.5, 271.5)), ((105, 247), (157.5, 263.5)),
                 ((157.5, 263.5), (155.5, 272.5)), ((5.5, 297), (63, 297)), ((63, 297), (76.5, 301.5)),
                 ((181, 284), (214, 275)), ((214, 275), (234.5, 272.5))]:
        c = T.chemin(libre, a, z)
        if c: d.line([(x * 16, y * 16) for x, y in c], fill=(255, 200, 60), width=7)
    for x, y, _, _ in DORMEURS: d.ellipse((x * 16 - 9, y * 16 - 9, x * 16 + 9, y * 16 + 9), fill=(200, 50, 110), outline=(255, 255, 255))
    for p in [VERROUS[0][0]] + [f[0] for f in FERMANTES]:
        d.rectangle((p[0] * 16 - 30, p[1] * 16 - 30, p[0] * 16 + 30, p[1] * 16 + 30), outline=(240, 60, 50), width=6)
    police = lambda t: ImageFont.truetype("DejaVuSans-Bold.ttf", t)
    for i, (p, _) in enumerate(REPERES, 1):
        X, Y = p[0] * 16, p[1] * 16
        d.ellipse((X - 34, Y - 34, X + 34, Y + 34), fill=(30, 30, 36), outline=(255, 205, 60), width=5)
        d.text((X, Y), str(i), font=police(36), fill=(255, 205, 60), anchor="mm")
    d.text((2200, 500), "SOURDINE, chapitre 3 construit", font=police(110), fill=(255, 255, 255), anchor="lm")
    for i, (_, t) in enumerate(REPERES, 1):
        d.text((2200, 600 + i * 100), "%d. %s" % (i, t), font=police(68), fill=(230, 232, 236), anchor="lm")
    d.text((2200, 600 + 14 * 100), "Jaune : route. Rouge : portes du trajet. Rose : infectés cachés.", font=police(56), fill=(180, 186, 196), anchor="lm")
    im.resize((im.width // 2, im.height // 2), Image.LANCZOS).save(sortie, optimize=True)


if __name__ == "__main__":
    carte = R.transformer(R.charger_recette("3"))
    fautes = controler(carte)
    for f in fautes: print("ECHEC", f)
    if fautes: sys.exit(1)
    ecrire(carte)
    print("zones du chapitre 3 ecrites : trajet, portes et reprises verifies au rayon 16 px")
    if "--image" in sys.argv: image(carte, sys.argv[sys.argv.index("--image") + 1])
