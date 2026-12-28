#!/usr/bin/env python3
"""SOURDINE, chapitre 2 : les lieux de la carte (recette sourdine_recette_2.lua), sa grille de guidage et les controles
du trajet au rayon 16 px (route, raccourcis, reprises). Ecrit files/scripts/sourdine_zones_2.lua ; rien n'est ecrit si
un controle echoue. --image sortie.png : la carte construite et ses reperes (textures du jeu : ne se redistribue pas)."""
import math, os, sys
sys.dont_write_bytecode = True
ICI = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, ICI)
import recette as R
from grilles import grille
from audit import Terrain

SORTIE = os.path.join(ICI, "..", "..", "files", "scripts", "sourdine_zones_2.lua")
SCENES = "c2s1 c2s2 c2s3 c2s4 c2s5 c2s6".split()
H, Q, MX, MY = 172, 209, 133, 266  # comme en tete de la recette


def h(x, y): return (x + H, y)          # cases d'iv2_map17
def q(x, y): return (x, y + Q)          # cases du quartier (chapitre 1)
def me(x, y): return (x + MX, y + MY)   # cases du metro


PORTE_CHAMBRE, PORTE_PLANQUE = (33.5, 297), (53, 276.5)
PORTE_SAS, PORTE_SOUSSOL, PORTE_CH12, BRECHE = h(108.5, 76.75), h(117.5, 84), h(136.5, 78.75), (319.5, 104.5)
PORTE_ANNEXE, PORTE_TAS = h(163, 147.5), h(139, 171.5)

# Les portes du trajet : (centre du battant, ouverte une fois passee la scene `apres`, sens de marche, les deux sens ?,
# cases du battant pour les controles). `reste` : un cul-de-sac, on revient par la : elle ne se referme pas.
VERROUS = [
    (PORTE_SOUSSOL, 2, (0, 1), True, (*h(116, 83), *h(119, 85))),
    (PORTE_SAS, 3, (0, -1), True, (*h(107, 76), *h(110, 78))),
    (PORTE_CH12, 4, (0, -1), True, (*h(135, 78), *h(138, 80))),
    (BRECHE, 5, (0, 1), False, (318, 104, 321, 105)),
]
# (porte, rectangle « de l'autre cote », scene passee, seulement pendant cette scene, cases)
FERMANTES = [
    (PORTE_PLANQUE, (54, 36 + Q, 134, 80 + Q), 1, None, (52, 275, 54, 278)),
    (PORTE_ANNEXE, (*h(126, 149), *h(172, 170)), 5, "c2s6", (*h(162, 147), *h(165, 149))),
]
TAS_CASES = (*h(138, 171), *h(141, 173))
ARENE = (*h(126, 149), *h(172, 170))

DEPART = q(36, 83)
# par scene : reprise, but (x, y, rayon px) et le reste
LIEUX = {
    "c2s1": dict(route=DEPART, but=(*q(59, 59), 64), door=PORTE_CHAMBRE, steve=q(36, 93),
                 lieux={"faubourg": (*q(56, 63), 112)}),
    "c2s2": dict(route=q(59, 59), but=(*h(61.5, 146), 64), points=[h(61.5, 146)], indice=h(61.5, 145),
                 lieux={"faubourg": (*q(110, 62), 112), "bouche": (*me(8, 19), 112), "hall": (*me(26, 19), 112),
                        "quai": (*me(52, 16), 112), "tunnel": (*me(108, 28), 112), "hopital": (*h(103, 242), 144)},
                 etapes=[(*q(111, 76), 96), (*me(30, 18), 96), (*me(120, 19), 96), (*h(103, 236), 112), (*h(104, 156), 112)],
                 spawns=[h(96, 182), h(118, 192), h(88.5, 143.5), h(75, 118)]),
    "c2s3": dict(route=h(61.5, 146), but=(*h(102, 101), 64), points=[h(102, 101)],
                 spawns=[h(72, 81.5), h(96, 83)]),
    "c2s4": dict(route=h(102, 101), but=(*h(98, 62), 64), points=[h(98, 62)], indice=h(116, 62),
                 etapes=[(*h(116, 80), 80)], spawns=[h(72, 81.5), h(92.5, 83), h(140.5, 81)]),
    "c2s5": dict(route=h(98, 64), but=(*h(141, 51), 64), points=[h(141, 51)], indice=h(141, 55), soldat=h(142.5, 50),
                 lieux={"soldat": (*h(141, 53), 112)}, etapes=[(*h(136.5, 75), 64)],
                 spawns=[h(72, 81.5), h(106.5, 85.5), h(147, 83)]),
    "c2s6": dict(route=h(141, 54), but=(*h(140, 180), 64), boss=h(148, 159), arene=ARENE, etapes=[(*h(135, 122), 112)],
                 tas=dict(at=h(139, 169.5), porte=PORTE_TAS, passe=(*h(126, 173), *h(160, 192))),
                 spawns=[h(173, 154.5), h(178, 162)]),
}
# les infectes caches : ils attendent (x, y, angle, categorie) ; peu, et hors du fil du trajet
DORMEURS = [
    (*me(70, 16), 20, "normal"), (*me(92.5, 14), 140, "normal"), (*me(112, 29), 200, "normal"),
    (*h(108, 180), 90, "screamer"), (*h(116, 190), 260, "normal"), (*h(80, 144), 40, "normal"), (*h(96, 162), 90, "normal"),
    (*h(57, 152), 0, "normal"), (*h(60.5, 152.5), 270, "normal"), (*h(72, 110), 180, "normal"), (*h(94.5, 78), 90, "sprinter"),
    (*h(131, 98), 200, "normal"), (*h(118.5, 95.5), 0, "normal"), (*h(102, 106), 60, "sprinter"),
    (*h(96, 58.5), 100, "normal"), (*h(107, 61), 90, "spitter"), (*h(90, 74), 0, "normal"),
    (*h(139.5, 63), 90, "exploder"), (*h(147, 83), 180, "normal"), (*h(125, 123), 300, "normal"), (*h(176.5, 156.5), 180, "normal"),
]
# les enceintes de chaque etape (ambiance), en cases
REGIONS = [
    [(0, 36 + Q, 134, 103 + Q)], [(54, 36 + Q, 134, 103 + Q), (MX, MY, MX + 151, MY + 34), (*h(40, 130), *h(130, 262))],
    [(*h(40, 70), *h(135, 140))], [(*h(85, 50), *h(130, 85))], [(*h(105, 40), *h(160, 110))], [(*h(100, 100), *h(190, 190))],
]
AMBIANCE = [
    ("planque", (0, 60 + Q, 54, 103 + Q)), ("rue_nuit", (54, 36 + Q, 134, 90 + Q)),
    ("station", (MX + 1, MY, MX + 105, MY + 34)), ("metro", (MX + 105, MY, MX + 151, MY + 34)),
    ("rue_nuit", (*h(20, 150), *h(122, 262))), ("sous_sol", (*h(96, 84), *h(136, 108))),
    ("hopital", (*h(44, 55), *h(160, 158))), ("cour", (*h(120, 108), *h(166, 143))),
]
DOCUMENTS = {"livraison": h(95, 170), "infirmiere": h(119, 60), "annexe": h(181, 160)}
CACHES = [  # (id, point, balles, soin) : a cote d'un mort
    ("planque", q(30, 70), 8, 0), ("ruelle", q(75, 47), 6, 20), ("urgences", h(92, 143), 0, 30), ("admissions", h(66, 150), 8, 0),
    ("couloir", h(80, 82), 8, 0), ("soussol", h(114, 95), 6, 20), ("quarantaine", h(122.5, 70), 8, 30), ("cour", h(150, 96), 8, 30),
    ("maternite", h(168, 158), 10, 30),
]


def px(p): return "x = %d, y = %d" % (round(p[0] * 16), round(p[1] * 16))
def rc(r): return "{ x0 = %d, y0 = %d, x1 = %d, y1 = %d }" % tuple(round(v * 16) for v in r)


def tas_brule(C):
    """La porte sous le tas (F6) deverrouillee : la campagne la tient fermee tant que le tas n'a pas brule."""
    x0, y0, x1, y1 = TAS_CASES
    C.portes = [(x, y, s, c, v and not (x0 <= x < x1 and y0 <= y < y1)) for x, y, s, c, v in C.portes]
    return C


def controler(m):
    T = R.terrain(m)
    erreurs = []
    passages = [v[4] for v in VERROUS] + [f[4] for f in FERMANTES] + [TAS_CASES]
    nv, nf = len(VERROUS), len(FERMANTES)

    def libre(fermes, vide=True, rayon=16.0):
        return T.bloque(rayon, vide=vide, sans=tuple(passages[i] for i in fermes))

    def va(b, a, z): return T.chemin(b, tuple(a), tuple(z)) is not None

    def buts(s):
        z = LIEUX[s]
        return (z.get("points") or []) + [z["but"][:2]]

    ouvert = libre([])
    for n, s in enumerate(SCENES, 1):
        z = LIEUX[s]
        # a l'etape n : les verrous non encore ouverts sont fermes, ainsi que les portes deja refermees derriere Sean
        fermes = [i for i, v in enumerate(VERROUS) if v[1] >= n or (not v[3] and v[1] < n - 1)]
        fermes += [nv + i for i, f in enumerate(FERMANTES) if f[3] is None and n > f[2] + 1]
        if n < len(SCENES): fermes.append(nv + nf)  # la porte sous le tas
        b = libre(fermes)
        dernier = z["route"]
        for p in buts(s):
            if not va(b, dernier, p): erreurs.append("%s : but %s hors d'atteinte depuis la reprise" % (s, p))
        for cle in ("indice", "boss", "soldat"):
            if cle in z and cle != "soldat" and not va(b, z["route"], z[cle]): erreurs.append("%s : %s hors d'atteinte" % (s, cle))
        for p in [e[:2] for e in z.get("etapes", [])]:
            if not va(b, z["route"], p): erreurs.append("%s : etape %s hors d'atteinte" % (s, p))
        # pas de raccourci : ce que les scenes suivantes demandent derriere une porte encore fermee reste hors d'atteinte
        for i, v in enumerate(VERROUS):
            if v[1] >= n:
                apres = SCENES[v[1]]
                for p in LIEUX[apres].get("points", []):
                    if va(b, z["route"], p): erreurs.append("%s : raccourci vers %s %s" % (s, apres, p))
        # la porte sud (sous le tas) n'est pas une entree
        for p in buts(s) + [z["route"]] + ([z["steve"]] if "steve" in z else []):
            if ouvert[int(p[1] * 4), int(p[0] * 4)]: erreurs.append("%s : %s sur un obstacle" % (s, p))
    # la planque refermee derriere Sean : rien de la suite n'y retourne, et la suite reste ouverte
    b = libre([nv])
    if va(b, LIEUX["c2s2"]["route"], DEPART): erreurs.append("la porte de la planque ne ferme rien")
    if va(libre([]), DEPART, q(36, 93)) and va(T.bloque(16.0), DEPART, q(36, 93)): erreurs.append("on entre chez Steve")
    # apres le boss, la sortie est la porte sous le tas : la breche s'est refermee derriere Sean
    brule = Terrain(tas_brule(R.terrain(m).C))
    if brule.chemin(brule.bloque(16.0, sans=(passages[3],)), h(148, 159), LIEUX["c2s6"]["but"][:2]) is None:
        erreurs.append("c2s6 : la sortie ne se rejoint pas par la porte sous le tas")
    # l'ordre de la route est force : chaque lieu oblige coupe le depart de la sortie
    fin = LIEUX["c2s6"]["but"][:2]
    for nom, rect in (("tourniquets", (MX + 32.5, MY + 9, MX + 34, MY + 29)), ("rame", (MX + 62, MY + 25, MX + 82, MY + 31)),
                      ("local technique", (MX + 116, MY + 16, MX + 134, MY + 23.6)), ("volet des urgences", (*h(98, 154), *h(103, 162))),
                      ("porte de secours", passages[3]), ("porte de l'annexe", passages[nv + 1])):
        sans = T.bloque(16.0, sans=(rect,))
        if va(sans, DEPART, h(148, 159)): erreurs.append("raccourci : on evite « %s »" % nom)
    if not va(libre([]), DEPART, fin): erreurs.append("la sortie est hors d'atteinte")
    for x, y, _, _ in DORMEURS:
        if T.C.sol[int(y), int(x)] == 0 or ouvert[int(y * 4), int(x * 4)]: erreurs.append("dormeur %d,%d mal pose" % (x, y))
        elif not va(ouvert, DEPART, (x, y)): erreurs.append("dormeur %d,%d isole" % (x, y))
    for s in SCENES:
        for p in LIEUX[s].get("spawns", []):
            if ouvert[int(p[1] * 4), int(p[0] * 4)] or not va(ouvert, DEPART, p): erreurs.append("%s : apparition %s inutilisable" % (s, p))
    for nom, p in list(DOCUMENTS.items()) + [(c[0], c[1]) for c in CACHES]:
        if not va(ouvert, DEPART, p): erreurs.append("%s %s hors d'atteinte" % (nom, p))
    # personne ne sort du decor : aucune case atteinte sans sol
    vu = T.atteint(T.bloque(16.0, vide=False), DEPART)
    case = vu.reshape(T.C.H, 4, T.C.W, 4).any((1, 3))
    vide = case & (T.C.sol == 0) & (T.C.mur == 0)
    # comme au chapitre 1 : la planque, puis ce que la recette ajoute (le metro et son raccord) ; ailleurs, les
    # cartes du jeu ont leurs propres bords
    neuf = sum(int(vide[y0:y1, x0:x1].sum()) for x0, y0, x1, y1 in ((0, 36 + Q, 76, 104 + Q), (MX + 1, 250, H + 115, MY + 34)))
    if neuf: erreurs.append("%d cases de vide praticables pres de la planque ou du metro" % neuf)
    return erreurs


def ecrire(m):
    o = ["-- SOURDINE, chapitre 2 : genere par tools/map_sourdine/zones_chapitre2.py (ne pas retoucher a la main). Tout est en px.",
         "-- verrous : les portes du trajet (reste : elle ne se referme pas) ; fermantes : refermees derriere Sean ;",
         "-- regions : l'enceinte de chaque etape ; dormeurs : les infectes caches. Par scene : but, route (reprise), etapes.",
         "return {", "\tcategories = {},", "\tverrous = {"]
    for p, apres, (dx, dy), reste, _ in VERROUS:
        o.append("\t\t{ %s, apres = %d, dx = %d, dy = %d%s }," % (px(p), apres, dx, dy, ", reste = true" if reste else ""))
    o += ["\t},", "\tfermantes = {"]
    for p, dedans, apres, tant, _ in FERMANTES:
        o.append("\t\t{ %s, dedans = %s, apres = %d%s }," % (px(p), rc(dedans), apres, ", tant = '%s'" % tant if tant else ""))
    o += ["\t},", "\tdormeurs = {"]
    for x, y, a, cat in DORMEURS:
        o.append("\t\t{ %s, angle = %d, category = '%s' }," % (px((x, y)), a, cat))
    o += ["\t},", "\tregions = {"]
    o += ["\t\t{ %s }," % ", ".join(map(rc, rects)) for rects in REGIONS]
    o += ["\t},", "\tambiance = { %s }," % ", ".join("{ lieu = '%s', rect = %s }" % (l, rc(r)) for l, r in AMBIANCE)]
    o += ["\tsurvie = {",
          "\t\tdocuments = { %s }," % ", ".join("{ id = '%s', %s }" % (k, px(p)) for k, p in DOCUMENTS.items()),
          "\t\tcaches = { %s }," % ", ".join("{ id = '%s', %s, balles = %d%s }" % (k, px(p), b, ", soin = %d" % s if s else "") for k, p, b, s in CACHES),
          "\t\tendormis = { %s }," % ", ".join("{ %s, angle = %d, category = '%s' }" % (px((x, y)), a, c) for x, y, a, c in DORMEURS),
          "\t},"]
    for n, s in enumerate(SCENES, 1):
        z = LIEUX[s]
        o.append("\t%s = { etape = %d, %s, r = %d, portee = 1100," % (s, n, px(z["but"]), z["but"][2]))
        o.append("\t\troute = { { %s } }," % px(z["route"]))
        for cle in ("door", "steve", "indice", "boss", "soldat"):
            if cle in z: o.append("\t\t%s = { %s }," % (cle, px(z[cle])))
        if "points" in z: o.append("\t\tpoints = { %s }," % ", ".join("{ %s }" % px(p) for p in z["points"]))
        if "arene" in z: o.append("\t\tarene = %s," % rc(z["arene"]))
        if "tas" in z:
            t = z["tas"]
            o.append("\t\ttas = { %s, porte = { %s }, passe = %s }," % (px(t["at"]), px(t["porte"]), rc(t["passe"])))
        if "lieux" in z:
            o.append("\t\tlieux = { %s }," % ", ".join("%s = { %s, r = %d }" % (k, px(v), v[2]) for k, v in z["lieux"].items()))
        if "etapes" in z:
            o.append("\t\tetapes = { %s }," % ", ".join("{ %s, r = %d }" % (px(v), v[2]) for v in z["etapes"]))
        o.append("\t\tspawns = { %s }," % ", ".join("{ %s, kind = 'normal' }" % px(p) for p in z.get("spawns", [])))
        o.append("\t},")
    routes = [r[1:] for r in R.charger_recette("2")["routes"]]
    g = grille(tas_brule(R.terrain(m).C), Terrain, routes)
    assert g.startswith("return {") and g.rstrip().endswith("}") and "doors = {}" in g
    portes = ", ".join("{ 'v%d', %d, %d, %d, %d }" % (i, round(c[0] * 2), round(c[1] * 2), round(c[2] * 2) - 1, round(c[3] * 2) - 1)
                       for i, (*_, c) in enumerate(VERROUS, 1))
    o.append("\tguide = " + g.replace("doors = {}", "doors = { %s }" % portes)[len("return "):].rstrip() + ",")
    o.append("}")
    with open(SORTIE, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(o) + "\n")


REPERES = [(q(33.5, 88), "La planque : enfermer Steve"), (q(85, 46), "Les rues du chapitre 1"), (me(10, 19), "Station Saint-Paul"),
           (me(70, 28), "La rame arrêtée"), (me(125, 19), "Le local technique"), (h(104, 190), "Sortie Hôpital, parvis de tri"),
           (h(90, 150), "Urgences"), (h(64, 146), "Admissions : le registre"), (h(102, 101), "Aile est : le courant"),
           (h(108, 62), "Quarantaine"), (h(141, 51), "Chambre 12 : le soldat"), (h(148, 104), "Porte de secours"),
           (h(150, 159), "La Couveuse"), (h(139, 171.5), "Le tas, la sortie")]


def image(m, sortie):
    from PIL import Image, ImageDraw, ImageFont
    import render_map as RM
    tex = RM.Textures([os.path.join(ICI, "..", "..", "files", "textures", "world")])
    im = RM.render(m, RM.registre(), tex=tex).convert("RGB")
    im = Image.eval(im, lambda v: min(255, int(v * 1.3)))
    d = ImageDraw.Draw(im)
    T = Terrain(tas_brule(R.terrain(m).C)); libre = T.bloque(16.0, sans=())
    for route in R.L(R.charger_recette("2")["routes"]):
        for a, z in zip(route[1:], route[2:]):
            c = T.chemin(libre, tuple(a), tuple(z))
            if c: d.line([(x * 16, y * 16) for x, y in c], fill=(255, 200, 60), width=7)
    for x, y, _, _ in DORMEURS: d.ellipse((x * 16 - 9, y * 16 - 9, x * 16 + 9, y * 16 + 9), fill=(200, 50, 110), outline=(255, 255, 255))
    for p, *_ in VERROUS + FERMANTES + [(PORTE_TAS,)]:
        d.rectangle((p[0] * 16 - 26, p[1] * 16 - 26, p[0] * 16 + 26, p[1] * 16 + 26), outline=(240, 60, 50), width=6)
    police = lambda t: ImageFont.truetype("DejaVuSans-Bold.ttf", t)
    for i, (p, _) in enumerate(REPERES, 1):
        X, Y = p[0] * 16, p[1] * 16
        d.ellipse((X - 34, Y - 34, X + 34, Y + 34), fill=(30, 30, 36), outline=(255, 205, 60), width=5)
        d.text((X, Y), str(i), font=police(36), fill=(255, 205, 60), anchor="mm")
    d.text((40, 60), "SOURDINE, chapitre 2 construit : la planque, le métro, l'hôpital", font=police(96), fill=(255, 255, 255), anchor="lm")
    for i, (_, t) in enumerate(REPERES, 1):
        d.text((60, 220 + i * 84), "%d. %s" % (i, t), font=police(58), fill=(230, 232, 236), anchor="lm")
    d.text((60, 220 + 16 * 84), "Jaune : route. Rouge : portes du trajet. Rose : infectés cachés.", font=police(48), fill=(180, 186, 196), anchor="lm")
    im.resize((im.width // 2, im.height // 2), Image.LANCZOS).save(sortie, optimize=True)


if __name__ == "__main__":
    carte = R.transformer(R.charger_recette("2"))
    fautes = controler(carte)
    for f in fautes: print("ECHEC", f)
    if fautes: sys.exit(1)
    ecrire(carte)
    print("zones du chapitre 2 ecrites : trajet, portes et reprises verifies au rayon 16 px")
    if "--image" in sys.argv: image(carte, sys.argv[sys.argv.index("--image") + 1])
