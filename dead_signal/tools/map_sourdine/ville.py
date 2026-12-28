"""La ville de SOURDINE, commune aux trois chapitres : copie de campagne/maquettes/brouillons/ville_v5.py mise en module.

INTERFACE (ne pas casser : les generateurs des chapitres 1 a 3 l'utilisent)
    import ville
    v = ville.construire(ch, donnees=None, graine=None)   # la ville seule, en cases de 16 px, W x H = 866 x 670
    ville.tracer(v)                                      # facultatif : passages, trajet, barrages et decor de la maquette
`ch` = 1, 2 ou 3. `donnees` = dictionnaire comme celui de trajets_v5.py (defaut : donnees_de(ch), lu dans les brouillons).
`v` est un espace de noms : v.C (la carte, moteur.Carte), v.R, v.V (tirages), les masques v.rue, v.chaussee, v.bati, v.eau,
v.PONTS, v.HIDE (planque iv2_hideout recopiee, coin nord-ouest), v.BASE, v.FORET, v.BOIS, v.INTERIEURS, v.EQUIP, v.BLEUS,
v.CH_DATA, et les fonctions v.ouvrir(masque, sol=None), v.vider(masque). Apres tracer : v.TRACES, v.TOUS, v.DEPART,
v.ARRIVEE, v.chemin_r, v.permis, v.ferme_, v.FERMETURES.
Au niveau du module : W, H, VOIES {nom: (ligne, demi-largeur, genre)}, RIVIERE, RAIL, lisse, champ, trait, poly, rect,
disque, tourne, eroder, gonfler, bord, reprendre(C, nom, boite, ox, oy), ecrire(C, chemin, depart).
Une seule carte a la fois : commun.neuve redirige les outils d'ANTIDOTE vers la derniere construite."""
import copy, math, os, random, sys, types
sys.dont_write_bytecode = True
import numpy as np
from PIL import Image, ImageDraw
_ICI = os.path.dirname(os.path.abspath(__file__))
BROUILLONS = os.path.abspath(os.path.join(_ICI, "..", "..", "campagne", "maquettes", "brouillons"))
sys.path.insert(0, BROUILLONS)
from commun import *                                   # noqa: E402,F401,F403
import commun as K                                     # noqa: E402
from moteur import load_gdsmap                         # noqa: E402

W, H = 866, 670


def donnees_de(ch):
    """Le dictionnaire du chapitre tel que la maquette v5 le decrit (brouillons/trajets_v5.py)."""
    d = {}
    with open(os.path.join(BROUILLONS, "trajets_v5.py"), encoding="utf-8") as f: exec(f.read(), {"CH": ch, "D": d})
    return d


def ecrire(C, chemin, depart):
    """Ecrit la carte sans lumiere cuite (essais et brouillons)."""
    C.cuire = lambda: setattr(C, "env", [])
    C.brut("player_spawn", x=depart[0] * 16, y=depart[1] * 16, startAngle=0, virtualHeight=100)
    C.ecrire(chemin)
    return chemin


# ================= reprise d'une carte du jeu =================
def reprendre(C, nom, boite, ox, oy):
    """Recopie les cases, murs, meubles, vehicules, lampes et portes d'une carte officielle. Ni ennemis ni declencheurs."""
    m = load_gdsmap(os.path.join(RM.RACINE, "_reference", "game_extracted", "maps", nom + ".gdsmap"))
    x0, y0, x1, y1 = boite; S = m["width"] + 1; dx, dy = ox - x0, oy - y0
    C.sol[oy:oy + y1 - y0, ox:ox + x1 - x0] = 0; C.mur[oy:oy + y1 - y0, ox:ox + x1 - x0] = 0
    for cle, dst in (("tiles", C.sol), ("walls", C.mur)):
        for i, t in m[cle]:
            x, y = i % S - 1, i // S - 1
            if x0 <= x < x1 and y0 <= y < y1 and t: dst[y + dy, x + dx] = t
    for g in m["objects"]:
        cl = g["class"]
        if any(s in cl for s in ("trigger", "area", "sound", "marker", "spawn", "light_caster", "keycard_pickup", "objective")): continue
        porte = "door" in cl and "garage" not in cl
        for d in g["data"]:
            if not porte and "quad" not in d and "invisible" not in cl: continue
            w, h = (d["w"], d["h"]) if "w" in d else C.dim.get(d.get("quad"), (0, 0))
            cx, cy = (d["x"], d["y"]) if porte else (d["x"] + w / 2, d["y"] + h / 2)
            if not (x0 <= cx / 16 < x1 and y0 <= cy / 16 < y1): continue
            e = copy.deepcopy(d)
            for k, v in (("x", dx), ("initX", dx), ("y", dy), ("initY", dy)):
                if k in e: e[k] += v * 16
            C.smi += 1; e["SMI"] = C.smi; e["id"] = C._id(cl); C.obj.setdefault(cl, []).append(e)
            if porte:
                e["locked"] = False
                C.portes.append((int(e["x"] // 16), int(e["y"] // 16), "h" if int(d.get("closedRotation", 0)) % 180 == 0 else "v", None, False))
            elif cl.startswith("map_obstacle") or cl in ("closet", "burning_barrel", "weapons_locker", "vending_machine") or "invisible" in cl:
                C.obst.append((cx + dx * 16, cy + dy * 16, w, h, e.get("angle", 0), e.get("quad", "barriere")))


# ================= formes =================
def lisse(pts, ferme=False, pas=2.0):
    """Courbe de Catmull-Rom passant par les points."""
    p = [pts[-1], *pts, pts[0], pts[1]] if ferme else [pts[0], *pts, pts[-1]]
    out = []
    for i in range(1, len(p) - 2):
        a, b, c, d = map(np.array, (p[i - 1], p[i], p[i + 1], p[i + 2])); n = max(2, int(np.hypot(*(c - b)) / pas))
        for k in range(n):
            t = k / n
            q = .5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3)
            out.append((float(q[0]), float(q[1])))
    out.append(out[0] if ferme else tuple(map(float, pts[-1])))
    return out
def champ(l, portee=40):
    """Distance exacte de chaque case a la ligne brisee (infinie au-dela de portee)."""
    D = np.full((H, W), 1e9)
    for (a, b), (c, e) in zip(l, l[1:]):
        x0, x1 = max(0, int(min(a, c) - portee)), min(W, int(max(a, c) + portee + 1)); y0, y1 = max(0, int(min(b, e) - portee)), min(H, int(max(b, e) + portee + 1))
        if x0 >= x1 or y0 >= y1: continue
        Y, X = np.mgrid[y0:y1, x0:x1]; u, v = c - a, e - b; t = np.clip(((X - a) * u + (Y - b) * v) / max(1e-9, u * u + v * v), 0, 1)
        D[y0:y1, x0:x1] = np.minimum(D[y0:y1, x0:x1], np.hypot(X - a - t * u, Y - b - t * v))
    return D
def trait(l, d): return champ(l, d + 2) <= d
def poly(pts):
    im = Image.new("1", (W, H)); ImageDraw.Draw(im).polygon([tuple(p) for p in pts], fill=1); return np.asarray(im).astype(bool).copy()
def rect(x0, y0, x1, y1): m = np.zeros((H, W), bool); m[max(0, y0):y1 + 1, max(0, x0):x1 + 1] = True; return m
r = rect
def disque(x, y, rr): Y, X = np.mgrid[0:H, 0:W]; return np.hypot(X - x, Y - y) <= rr
def tourne(cx, cy, w, h, a): c, s = math.cos(a), math.sin(a); return [(cx + c * u - s * v, cy + s * u + c * v) for u, v in ((-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2))]
def voisins(m, diag, ou):
    p = np.pad(m, 1); out = m.copy()
    for a, b in ((0, 1), (2, 1), (1, 0), (1, 2)) + (((0, 0), (0, 2), (2, 0), (2, 2)) if diag else ()): out = ou(out, p[a:a + H, b:b + W])
    return out
def eroder(m, n=1):
    for _ in range(n): m = voisins(m, True, np.logical_and)
    return m
def gonfler(m, n=1):
    for _ in range(n): m = voisins(m, False, np.logical_or)
    return m
def bord(m): return m & ~eroder(m)


# ================= la ville : les voies =================
VOIES = {}
def voie(nom, pts, d, genre="rue", ferme=False): VOIES[nom] = (lisse(pts, ferme), d, genre)
voie("faubourg", [(112, 71), (140, 73), (163, 87), (178, 112), (194, 140), (212, 160), (226, 172)], 7, "av")
voie("rempart", [(226, 172), (262, 154), (306, 151), (342, 170), (359, 206), (357, 252), (337, 290), (300, 307), (258, 309), (217, 293), (194, 258), (193, 216), (207, 189)], 10, "bd", True)
voie("tanneurs", [(226, 172), (242, 194), (235, 214), (250, 229), (272, 232)], 4)
voie("grandrue", [(193, 224), (220, 225), (246, 237), (272, 232), (297, 221), (323, 229), (358, 222)], 5)
voie("orfevres", [(272, 232), (281, 207), (270, 188), (284, 168), (290, 153)], 3.5)
voie("saintjean", [(272, 232), (261, 253), (269, 272), (255, 290), (258, 309)], 3.5)
voie("cloche", [(297, 221), (313, 243), (305, 266), (321, 283), (337, 290)], 3.5)
voie("puits", [(220, 225), (214, 250), (232, 263), (261, 253)], 3.5)
voie("lanterne", [(323, 229), (327, 196), (343, 183), (342, 170)], 3.5)
voie("coutures", [(242, 194), (262, 189), (281, 207), (305, 196), (327, 196)], 3.5)
voie("venelle", [(232, 263), (235, 286), (255, 290)], 3)
voie("moines", [(261, 253), (287, 248), (305, 266)], 3)
voie("quai", [(74, 88), (86, 112), (112, 140), (132, 180), (152, 232), (170, 252), (194, 258)], 5)
voie("routebase", [(342, 170), (362, 152), (390, 143), (422, 140), (453, 149), (500, 130), (560, 106), (610, 113), (650, 141), (682, 173), (712, 185), (744, 180), (760, 168), (764, 152), (764, 140)], 7, "av")
voie("pontcentre", [(358, 222), (390, 222), (428, 208), (452, 205)], 8, "av")
voie("etoile_ne", [(452, 205), (492, 176), (542, 152), (600, 143), (650, 141)], 7, "av")
voie("forets", [(452, 205), (520, 215), (582, 208), (640, 223), (702, 226), (762, 232), (820, 246), (870, 238)], 7, "av")
voie("etoile_se", [(452, 205), (490, 244), (522, 292)], 7, "av")
voie("etoile_s", [(452, 205), (443, 250), (438, 291)], 6)
voie("etoile_n", [(452, 205), (458, 150), (476, 92), (494, 40), (500, -12)], 7, "av")
voie("hopital", [(300, 307), (344, 313), (380, 305), (430, 293), (492, 291), (560, 296), (622, 283), (700, 268), (770, 264), (870, 280)], 10, "bd")
voie("gare", [(258, 309), (263, 326), (273, 343)], 8, "av")
voie("nord", [(178, 112), (221, 95), (272, 101), (330, 91), (389, 100), (440, 90), (476, 92)], 5)
voie("moulins", [(262, 154), (254, 118), (263, 62), (250, -12)], 5)
voie("vignes", [(330, 91), (338, 56), (366, 30), (372, -12)], 4)
voie("coteau", [(221, 95), (208, 64), (222, 36), (263, 40), (300, 26), (338, 56)], 3.5)
voie("sud", [(217, 293), (214, 330), (222, 368), (221, 416), (202, 468), (188, 530), (176, 680)], 6)
voie("parallele", [(-10, 412), (60, 404), (140, 420), (221, 416), (300, 436), (330, 470), (324, 520), (350, 600), (356, 680)], 4)
voie("lot1", [(140, 420), (112, 448), (116, 486), (150, 504), (188, 492), (202, 468)], 3.5)
voie("lot2", [(60, 404), (44, 440), (62, 470), (50, 502)], 3)
voie("lot3", [(221, 416), (256, 462), (246, 500), (270, 520), (306, 506), (300, 470), (256, 462)], 3.5)
voie("lot4", [(188, 530), (130, 540), (96, 520), (60, 540), (20, 530), (-10, 545)], 3.5)
voie("lot5", [(500, 130), (512, 96), (540, 74), (580, 78), (592, 50), (570, 30), (540, 40), (540, 74)], 3.5)
voie("lot6", [(580, 78), (620, 88), (610, 113)], 3.5)
voie("zi", [(440, 291), (452, 330), (432, 400), (452, 456), (430, 540), (440, 680)], 6)
voie("zi2", [(622, 283), (668, 330), (660, 400), (700, 440), (690, 520)], 6)
voie("est", [(522, 292), (560, 250), (640, 223)], 4)
RIVIERE = lisse([(462, -12), (428, 56), (392, 104), (382, 166), (389, 224), (374, 284), (342, 332), (288, 372), (238, 424), (164, 466), (86, 492), (-12, 500)])
RAIL = lisse([(-12, 372), (110, 382), (200, 366), (268, 358), (330, 366), (392, 400), (444, 462), (560, 480), (690, 466), (880, 470)])
ALLEES = []



def construire(ch, donnees=None, graine=None):
    CH = ch
    C = neuve(W, H, 100 + CH if graine is None else graine); R = C.rng; V = random.Random(2027)   # V : la ville, la meme partout
    HIDE = rect(0, 0, 119, 119)
    BASE = rect(726, 18, 847, 155)
    FORET = poly([(642, -5), (870, -5), (870, 268), (760, 250), (700, 250), (652, 190), (676, 120), (636, 66)])

    chaussee = np.zeros((H, W), bool); rue = np.zeros((H, W), bool); d_rue = np.full((H, W), 1e9); nom_rue = {}
    for nom, (l, d, g) in VOIES.items():
        D = champ(l, d + 26); rue |= D <= d; chaussee |= D <= (d * .62 if g != "rue" else d * .6); d_rue = np.minimum(d_rue, D - d)

    def place(pts):
        nonlocal rue
        m = poly(pts); rue |= m; return m
    PL_MARCHE = place([(258, 221), (284, 217), (294, 234), (278, 249), (260, 243)])
    PL_PORTE = place([(216, 160), (240, 162), (240, 180), (224, 188), (212, 176)])
    PL_ETOILE = disque(452, 205, 25); rue |= PL_ETOILE; chaussee |= PL_ETOILE & ~disque(452, 205, 14)
    PL_GARE = place([(252, 334), (292, 336), (294, 351), (248, 350)])
    PL_HOPITAL = place([(496, 298), (556, 300), (550, 312), (500, 312)])

    eau_d = champ(RIVIERE, 24); rail_d = champ(RAIL, 16)
    eau = eau_d <= 9; quai = eau_d <= 14; voie_f = rail_d <= 8
    PONTS = np.zeros((H, W), bool)
    for nom in ("routebase", "pontcentre", "hopital", "nord"): PONTS |= trait(VOIES[nom][0], VOIES[nom][1])
    NIVEAU = trait(VOIES["sud"][0], 6) | trait(VOIES["zi"][0], 6) | trait(VOIES["zi2"][0], 6)
    rue &= ~(voie_f & ~NIVEAU) & ~(eau & ~PONTS) & ~HIDE & ~BASE
    rue |= trait([(112, 71), (126, 71)], 7)
    rue[566:] = False
    if CH == 3: rue[290:513, 650:853] = False
    BOIS = poly([(0, 0), (162, -2), (138, 26), (146, 50), (124, 60), (130, 84), (112, 100), (121, 122), (92, 126), (70, 150), (44, 134), (16, 152), (-2, 140)]) & ~HIDE & ~rue

    # ---- equipements (contours irreguliers) ----
    EQUIP = {
        "Cathédrale": poly([(294, 233), (322, 241), (316, 262), (292, 256)]),
        "Parc": poly([(398, 246), (424, 236), (428, 270), (412, 286), (390, 288), (396, 262)]),
        "Jardin public": poly([(294, 108), (340, 100), (372, 116), (366, 138), (330, 142), (300, 134)]),
        "Stade": disque(150, 34, 1),
        "Cimetière": poly([(128, 112), (160, 122), (168, 160), (146, 170), (132, 140)]),
        "Gare": poly(tourne(232, 385, 50, 13, -.02)),
        "Hôpital": r(456, 306, 652, 450),
        "École": poly([(160, 270), (186, 276), (180, 306), (154, 298)]),
        "Marché couvert": poly([(540, 164), (578, 160), (588, 188), (552, 198)]),
    }
    Y_, X_ = np.mgrid[0:H, 0:W]
    EQUIP["Stade"] = ((X_ - 170) / 38) ** 2 + ((Y_ - 34) / 25) ** 2 <= 1
    for k in EQUIP:
        if k != "Hôpital": EQUIP[k] &= ~(rue | quai | voie_f)
    voie_f &= ~EQUIP["Hôpital"]; rue &= ~(EQUIP["Hôpital"] & ~PL_HOPITAL)

    # ---- donnees du chapitre ----
    CH_DATA = donnees_de(CH) if donnees is None else donnees
    BLEUS = dict(CH_DATA["bleus"]); SPEC = CH_DATA.get("route"); INTERIEURS = {k: poly(v) for k, v in CH_DATA.get("interieurs", {}).items()}
    TITRE, CADRE, NOMS = CH_DATA.get("titre"), CH_DATA.get("cadre"), CH_DATA.get("noms")

    special = HIDE | BASE
    if CH == 3: special |= rect(650, 290, 852, 512)
    for m in list(EQUIP.values()) + list(INTERIEURS.values()): special |= m
    traverses = np.zeros((H, W), bool)
    for l in BLEUS.values(): traverses |= trait(l, 3.5)
    libre = rect(0, 0, W - 1, 565) & ~(rue | quai | voie_f | special | traverses | FORET | BOIS)

    # ---- le bati : une parcelle par portion de facade, mitoyenne dans le centre, pavillons de biais en peripherie ----
    C.sol[rect(0, 0, W - 1, 565)] = O.HERBE
    centre_ = lambda x, y: math.hypot(x - 300, y - 225)
    germes = []
    for nom, (l, d, g) in VOIES.items():
        s = 0.0; prochain = 4.0
        for (a, b), (c, e) in zip(l, l[1:]):
            L = math.hypot(c - a, e - b); s += L
            if s < prochain or L == 0: continue
            dense = centre_(c, e) < 110
            prochain = s + (V.uniform(8, 15) if dense else V.uniform(11, 20))
            u, v = (c - a) / L, (e - b) / L
            for cote in (-1, 1): germes.append((c - v * cote * (d + 6), e + u * cote * (d + 6), math.atan2(v, u), dense, centre_(c, e)))
    plus_pres = np.full((H, W), 1e9); parcelle = np.zeros((H, W), int)
    for i, (x, y, *_) in enumerate(germes, 1):
        x0, x1, y0, y1 = max(0, int(x) - 24), min(W, int(x) + 25), max(0, int(y) - 24), min(H, int(y) + 25)
        if x0 >= x1 or y0 >= y1: continue
        dd = np.hypot(X_[y0:y1, x0:x1] - x, Y_[y0:y1, x0:x1] - y); z = dd < plus_pres[y0:y1, x0:x1]
        plus_pres[y0:y1, x0:x1][z] = dd[z]; parcelle[y0:y1, x0:x1][z] = i
    bati = np.zeros((H, W), bool); pavillon = np.zeros((H, W), bool); style = np.zeros((H, W), int)
    for i, (x, y, a, dense, dc) in enumerate(germes, 1):
        if not (0 <= x < W and 0 <= y < H): continue
        moi = (parcelle == i) & libre
        if not moi.any(): continue
        if dense:
            m = moi & (d_rue > 0) & (d_rue <= V.choice((10, 12, 14, 17)))
        elif dc < 190:
            m = moi & (d_rue > 1) & (d_rue <= V.choice((11, 13, 15))) if V.random() < .85 else np.zeros_like(moi)
            m &= eroder(moi | ~libre)
        else:                                                               # pavillon tourne selon sa rue, avec jardin
            m = poly(tourne(x, y, V.randint(9, 13), V.randint(8, 11), a + V.uniform(-.12, .12))) & libre & (d_rue > 2)
            if m.sum() < 45: continue
            pavillon |= m
        bati |= m; parcelle[m] = i; style[m] = i
    ids, tailles = np.unique(style[bati], return_counts=True)
    bati &= np.isin(style, ids[tailles >= 28])
    C.sol[libre & (d_rue <= 18) & ~bati] = 1333
    C.sol[libre & pavillon] = O.HERBE
    jardins = libre & ~bati
    C.sol[bati] = 75
    p = np.pad(np.where(bati, style, -1), 1); diff = np.zeros((H, W), bool)
    for a, b in ((0, 1), (2, 1), (1, 0), (1, 2)): diff |= p[a:a + H, b:b + W] != p[1:-1, 1:-1]
    C.mur[bati & diff] = np.where(style[bati & diff] % 2 == 0, O.BRIQUE, O.BRIQUE2)
    axes = np.zeros((H, W), bool)
    for nom in ("faubourg", "rempart", "grandrue", "pontcentre", "gare"): axes |= trait(VOIES[nom][0], VOIES[nom][1])
    commerces = bati & (C.mur > 0) & gonfler(axes | PL_MARCHE | PL_ETOILE, 2)
    C.mur[commerces] = O.VITRE

    def batiment(m, sol=75, mur=O.BETON): C.sol[m] = sol; C.mur[m] = 0; C.mur[bord(m)] = mur
    def arbres(m, n, quads=O.ARBRES[:4]):
        ys, xs = np.nonzero(eroder(m, 2))
        for i in V.sample(range(len(xs)), min(n, len(xs))): C.pose(V.choice(quads), xs[i], ys[i], V.uniform(0, 4), "map_decor")
    def parking(cx, cy, w, h, a=0.0, taux=.5):
        m = poly(tourne(cx, cy, w, h, a)) & ~(rue | quai | voie_f); C.sol[m] = 1067; C.mur[m] = 0
        c, s = math.cos(a), math.sin(a)
        for u in range(int(-w / 2) + 5, int(w / 2) - 3, 7):
            for v in range(int(-h / 2) + 6, int(h / 2) - 4, 12):
                x, y = cx + c * u - s * v, cy + s * u + c * v
                if V.random() < taux and m[int(y), int(x)]: C.pose(V.choice(t1.SOBRES), x, y, a / 1.5708 + V.choice((0, 2)), "map_obstacle")
    GRANDS = []
    def grand(cx, cy, w, h, a, mur=O.BRIQUE2):
        m = poly(tourne(cx, cy, w, h, a)) & ~(rue | quai | voie_f | traverses)
        if m.sum() > 80: batiment(m, 75, mur); GRANDS.append(m); bati[m] = False

    # ---- zone industrielle (grandes parcelles) et champs ----
    zi = (poly([(455, 488), (700, 478), (870, 484), (870, 560), (455, 560)]) | poly([(668, 290), (870, 300), (870, 462), (700, 456), (676, 400), (686, 340)])
          | poly([(350, 420), (424, 400), (436, 540), (350, 540)])) & ~(rue | quai | voie_f)
    C.mur[zi] = 0; C.sol[zi] = 1333; bati &= ~zi
    for cx, cy, w, h, a in ((396, 440, 44, 26, .5), (392, 500, 52, 30, .12), (500, 520, 58, 30, -.05), (586, 522, 46, 36, -.05), (660, 516, 30, 44, .2),
                            (716, 330, 44, 30, .14), (784, 342, 58, 36, .08), (728, 392, 36, 44, -.3), (800, 420, 64, 30, -.04), (762, 520, 70, 34, .03)):
        grand(cx, cy, w, h, a)
    parking(726, 440, 40, 22, -.1); parking(540, 510, 22, 40, 0)
    for i, (cx, cy) in enumerate(((830, 312), (840, 358), (842, 520), (660, 556))):
        for k in range(5): C.pose("container_big_1" + V.choice(("", "_g", "_y")), cx - 8 + 5 * k, cy + V.randint(-3, 3), V.uniform(-.15, .15))
    champs = (poly([(-5, 130), (64, 134), (96, 176), (108, 250), (92, 340), (-5, 352)]) | poly([(-5, 515), (60, 552), (150, 556), (170, 675), (-5, 675)])) & ~(rue | quai | voie_f | special | traverses)
    C.mur[champs] = 0; bati &= ~champs
    for k, coins in enumerate(([(-5, 130), (60, 134), (90, 180), (-5, 196)], [(-5, 196), (90, 180), (106, 244), (-5, 262)], [(-5, 262), (106, 244), (96, 310), (-5, 322)], [(-5, 322), (96, 310), (92, 340), (-5, 352)])):
        m = poly(coins) & champs; C.sol[m] = O.TERRE if k % 2 == 0 else O.HERBE; C.mur[bord(m)] = O.HAIE

    # ---- rues, riviere, voie ferree ----
    C.sol[rue] = O.TROTTOIR; C.sol[chaussee & rue] = 1067
    for nom, (l, d, g) in VOIES.items():
        if g == "rue": continue
        axe = trait(l, .7) & rue & ~PL_ETOILE; yy, xx = np.nonzero(axe); k = ((xx + yy) % 9) < 5; C.sol[yy[k], xx[k]] = O.LIGNE_H
    for m in (PL_MARCHE, PL_PORTE, PL_GARE, PL_HOPITAL): C.sol[m & rue] = O.DALLE
    C.sol[quai & ~rue & ~HIDE] = O.DALLE; C.mur[quai & ~rue] = 0
    C.sol[eau & ~PONTS] = O.EAU; C.mur[eau & ~PONTS] = 0; C.mur[(eau_d > 9) & (eau_d <= 10.6) & ~PONTS & ~rue] = O.MURET
    C.sol[voie_f & ~rue] = O.TERRE; C.mur[voie_f & ~rue] = 0
    for dv in (-3.5, 3.5): C.sol[trait([(x, y + dv) for x, y in RAIL], .6) & voie_f & ~eau] = O.LIGNE_H
    C.mur[(rail_d > 8) & (rail_d <= 9.4) & ~rue & ~quai & ~special] = O.MURET
    ilot = disque(452, 205, 11); C.sol[ilot] = O.HERBE; C.mur[bord(ilot)] = O.MURET; C.pose("Tree_big_1", 452, 205, .4, "map_decor")
    C.pose("Tree_big_1", 270, 229, 1.1, "map_decor")

    # ---- la planque du jeu, dans son coin, avec sa route et ses bois morts ----
    reprendre(C, "iv2_hideout", (0, 0, 120, 120), 0, 0)
    C.sol[rect(0, 0, 119, 119) & (C.sol == 0)] = O.TERRE

    C.sol[BOIS] = O.TERRE; C.mur[BOIS] = 0; bati &= ~BOIS
    ys_, xs_ = np.nonzero(BOIS)
    for i_ in V.sample(range(len(xs_)), min(260, len(xs_))):
        if not traverses[ys_[i_], xs_[i_]]: C.pose(V.choice(O.MORTS_BOIS), xs_[i_], ys_[i_], V.uniform(0, 4), "map_decor")

    # ---- equipements ----
    def peint(nom, sol, mur=None):
        m = EQUIP[nom]; C.sol[m] = sol; C.mur[m] = 0; bati[m] = False
        if mur: C.mur[bord(m)] = mur
        return m
    peint("Cathédrale", 1333); nef = poly([(296, 238), (316, 243), (314, 250), (322, 252), (319, 260), (312, 258), (309, 266), (300, 263), (303, 255), (294, 253)]); batiment(nef, 893)
    parc = peint("Parc", O.HERBE, O.GRILLE); arbres(parc, 70)
    j_ = peint("Jardin public", O.HERBE, O.GRILLE); C.sol[trait(lisse([(300, 126), (322, 110), (340, 126), (366, 120)]), 2) & j_] = O.TERRE; arbres(j_, 45)
    s_ = peint("Stade", 1333, O.GRILLE); C.sol[((X_ - 170) / 28) ** 2 + ((Y_ - 34) / 17) ** 2 <= 1] = O.TERRE; C.sol[((X_ - 170) / 23) ** 2 + ((Y_ - 34) / 12) ** 2 <= 1] = O.HERBE
    cim = peint("Cimetière", O.TERRE, O.MURET); arbres(cim, 22, O.MORTS_BOIS)
    for y in range(124, 166, 7):
        for x in range(132, 166, 5):
            if eroder(cim, 3)[y, x]: C.mur[y, x:x + 2] = O.MURET
    peint("Gare", 929, O.BETON)
    for x_, y_ in ((192, 368), (216, 366), (300, 359), (324, 362), (346, 372)): C.pose("container_big_1" + V.choice(("", "_g", "_y")), x_, y_, 1)
    e_ = peint("École", 1333, O.GRILLE); batiment(eroder(e_, 5), 929); GRANDS.append(eroder(e_, 5))
    mc = peint("Marché couvert", O.DALLE); batiment(eroder(mc, 4), 1333); GRANDS.append(eroder(mc, 4))
    parking(318, 346, 26, 18, .15); parking(226, 344, 16, 20, -.1); parking(478, 262, 24, 22, .7)

    # ---- l'hopital, sur le boulevard : parvis, parking, batiment en peigne ----
    h_ = peint("Hôpital", O.DALLE, O.GRILLE)
    HX, HY = 20, -36
    def hr(x0, y0, x1, y1): return rect(x0 + HX, y0 + HY, x1 + HX, y1 + HY)
    urg = hr(478, 374, 540, 402); tour = disque(586 + HX, 392 + HY, 19)
    hbati = urg | hr(440, 374, 470, 476) | hr(440, 446, 604, 476) | hr(568, 392, 604, 476) | tour | hr(470, 378, 478, 398)
    batiment(hbati, 932)
    for x in range(454, 600, 22): C.mur[hr(x, 447, x, 455) | hr(x, 466, x, 475)] = O.BETON
    for y in range(392, 446, 20): C.mur[hr(441, y, 451, y) | hr(461, y, 469, y)] = O.BETON
    for x in (496, 518): C.mur[hr(x, 375, x, 388)] = O.BETON
    C.mur[hr(534, 447, 534, 454) | hr(534, 468, 534, 475) | hr(552, 447, 552, 454) | hr(552, 468, 552, 475)] = O.BETON
    parking(556 + HX, 406 + HY, 18, 64, 0, .7); parking(608 + HX, 356 + HY, 34, 26, 0, .8)
    jar = hr(476, 410, 540, 440); C.sol[jar] = O.HERBE; arbres(jar, 24)
    C.sol[disque(612 + HX, 430 + HY, 10)] = 1067; C.sol[hr(609, 424, 610, 436) | hr(614, 424, 615, 436) | hr(610, 429, 614, 430)] = O.LIGNE_H
    C.mur[hr(495, 338, 515, 346) | rect(498, 302, 540, 312)] = 0; C.sol[hr(497, 336, 513, 372)] = 1067
    for x in (442, 522, 552): t6.tente(x + HX, 348 + HY, x + 12 + HX, 356 + HY, 1333, (("s", 1),))
    for x in range(446, 600, 9):
        for y in (450, 473):
            if not 500 < x < 512: C.pose("bed_7", x + HX, y + HY)
    for y in range(382, 442, 10): C.pose("bed_7", 444 + HX, y + HY, 1)
    for x in range(484, 536, 9): C.pose("Chair_1", x + HX, 379 + HY); C.pose("Chair_1", x + HX, 398 + HY)
    for a in np.linspace(0, 6.28, 13)[:-1]: C.pose("bed_7", 586 + HX + 13 * np.cos(a), 392 + HY + 13 * np.sin(a), a / 1.5708 + 1)

    # ---- la foret et la base (plan repris de iv2_map17_side), au bout de la route ----
    foret_ = FORET & ~rue
    C.sol[foret_] = O.TERRE; C.mur[foret_] = 0; bati &= ~FORET
    reprendre(C, "iv2_map17_side", (24, 22, 146, 160), 726, 18)
    C.sol[BASE & (C.sol == 0)] = O.TERRE; C.sol[BASE & (C.sol == 1069)] = O.TERRE
    C.sol[trait([(764, 140), (764, 160)], 4)] = 1067; C.mur[trait([(764, 154), (764, 162)], 4)] = 0

    # ---- interieurs traverses par le trajet ----
    for m in INTERIEURS.values(): batiment(m, 893, O.BRIQUE); bati[m] = False
    exec(CH_DATA.get("meubler", ""), dict(globals(), C=C, R=R, V=V, CH=CH))


    def ouvrir(m, sol=None):
        C.mur[m] = 0; C.sol[m & np.isin(C.sol, (0, 1069))] = 1333
        if sol is not None: C.sol[m] = sol
        def pris(o):
            cx, cy, w, h, a, _ = o; c, s = abs(math.cos(a)), abs(math.sin(a)); ex, ey = (c * w + s * h) / 32, (s * w + c * h) / 32
            return m[max(0, int(cy / 16 - ey)):min(H, int(cy / 16 + ey) + 1), max(0, int(cx / 16 - ex)):min(W, int(cx / 16 + ex) + 1)].any()
        morts = [o for o in C.obst if pris(o)]; C.obst[:] = [o for o in C.obst if not pris(o)]
        for classe, l in C.obj.items():
            if "door" in classe: continue
            def part(d):
                if "quad" not in d: return False
                w, h = (d["w"], d["h"]) if "w" in d else C.dim.get(d["quad"], (0, 0)); px, py = d["x"] + w / 2, d["y"] + h / 2
                return any(abs(px - o[0]) < 3 and abs(py - o[1]) < 3 for o in morts)
            l[:] = [d for d in l if not part(d)]

    def vider(m):                                                          # les plans en sous-sol : rien de la ville ne doit y rester
        C.sol[m] = 0; C.mur[m] = 0; C.obst[:] = [o for o in C.obst if not m[min(H - 1, int(o[1] / 16)), min(W - 1, int(o[0] / 16))]]
        for classe, l in C.obj.items(): l[:] = [d for d in l if not m[max(0, min(H - 1, int(d["y"] / 16) + 1)), max(0, min(W - 1, int(d["x"] / 16) + 1))]]
        bati[m] = False

    # sous-sol : metro (briques de tools/map_sourdine/metro.py) et bunker
    if CH == 3: vider(rect(650, 290, 852, 512))
    vider(rect(0, 568, W - 1, H - 1))
    for m, sol, meubles in CH_DATA.get("sous_sol", []):
        C.sol[m] = sol; C.mur[m] = 0; C.mur[bord(m)] = O.BETON
        ys, xs = np.nonzero(eroder(m, 3))
        for x, y in zip(xs, ys):
            if meubles and x % 9 == 0 and y % 8 == 0:
                q = V.choice(meubles)
                if not C._chevauche(x * 16, y * 16, 40, 40, 3): C.pose(q, x, y, 0)
    for l in CH_DATA.get("galeries", []):
        autour = trait(l, 5.5) & (C.sol == 0); C.sol[autour] = 1140; C.mur[autour & ~trait(l, 4)] = O.BETON; ouvrir(trait(l, 4), 1140)
    METRO = CH_DATA.get("metro")
    if METRO:
        sys.path.insert(0, os.path.join(DS, "tools", "map_sourdine"))
        import metro as M_
        for q_ in ("thug_death_1_15",):
            if q_ not in C.dim: M_._corps.__defaults__ = ("merc", 0); C.dim[q_] = C.dim["merc_death_1_15"]
        ox, oy = METRO
        M_.bouche(C, ox + 1, oy - 3); M_.hall(C, ox + 19, oy - 3); M_.quai(C, ox + 45, oy); M_.tunnel(C, ox + 105, oy + 12); M_.local_technique(C, ox + 115, oy + 3); M_.sortie(C, ox + 137, oy - 7)
        C.tapis(ox + 143, oy + 13, ox + 148, oy + 13, M_.BALLAST); C.trou(ox + 143, oy + 12, ox + 148, oy + 12); C.mur[oy + 13:oy + 19, ox + 145] = O.BETON; C.mur[oy + 13, ox + 143:ox + 149] = 0
        ouvrir(rect(ox + 123, oy + 14, ox + 129, oy + 17)); ouvrir(rect(ox + 31, oy + 5, ox + 35, oy + 7))       # allees de 20 px des briques : le joueur en fait 30
        C.obst[:] = [o for o in C.obst if not (o[1] > 570 * 16 and o[5].startswith("Trash_bag"))]
        for bx, by in CH_DATA["bouches"]:
            C.sol[rect(bx - 7, by - 5, bx + 7, by + 4)] = 1333; C.mur[rect(bx - 7, by - 5, bx + 7, by - 5) | rect(bx - 7, by + 4, bx + 7, by + 4)] = O.MURET
            M_._marches(C, bx - 3, by, 3); M_.image(C, "ds_metro_totem", bx + 9, by - 3, depth=60, hauteur=200)

    return types.SimpleNamespace(**{k: v for k, v in locals().items() if k not in ("donnees", "graine", "ch")})


def tracer(v):
    """La route, les passages, les barrages et le decor de la maquette, poses dans v.C."""
    ville_ = v
    C, R, V, CH, CH_DATA, BLEUS, INTERIEURS = v.C, v.R, v.V, v.CH, v.CH_DATA, v.BLEUS, v.INTERIEURS
    rue, chaussee, eau, bati, jardins, champs, zi, commerces = v.rue, v.chaussee, v.eau, v.bati, v.jardins, v.champs, v.zi, v.commerces
    HIDE, BASE, FORET, BOIS, traverses = v.HIDE, v.BASE, v.FORET, v.BOIS, v.traverses
    PL_MARCHE, PL_PORTE, PL_ETOILE, PL_GARE, ouvrir = v.PL_MARCHE, v.PL_PORTE, v.PL_ETOILE, v.PL_GARE, v.ouvrir
    batiment, arbres = v.batiment, v.arbres
    bati = bati.copy()
    # le trajet : portions de rues, lignes droites, et chemins calcules sur la grille (planque, base, metro)
    def longueur(l): return sum(math.dist(a, b) for a, b in zip(l, l[1:]))
    def portion(nom, a, b):
        l = VOIES[nom][0]; i = min(range(len(l)), key=lambda k: math.dist(l[k], a)); j = min(range(len(l)), key=lambda k: math.dist(l[k], b))
        ch = l[i:j + 1] if i <= j else l[j:i + 1][::-1]
        if math.dist(l[0], l[-1]) < 1:                                       # voie fermee : le plus court des deux sens
            autre = (l[i:] + l[1:j + 1]) if j < i else (l[j:] + l[1:i + 1])[::-1]
            if longueur(autre) < longueur(ch): ch = autre
        return ch[::3] + [ch[-1]]
    def simplifier(ch, tol=1.5):
        (x0, y0), (x1, y1) = ch[0], ch[-1]; L = math.hypot(x1 - x0, y1 - y0) or 1
        d = [abs((x1 - x0) * (y0 - y) - (x0 - x) * (y1 - y0)) / L for x, y in ch]; k = int(np.argmax(d))
        return simplifier(ch[:k + 1], tol) + simplifier(ch[k:], tol)[1:] if d[k] > tol and 0 < k < len(ch) - 1 else [ch[0], ch[-1]]
    def calcule(pts):
        T_ = audit.Terrain(C); b_ = K._bloque(C); res = [pts[0]]
        for a, z in zip(pts, pts[1:]):
            ch = T_.chemin(b_, a, z)
            if not ch: sys.exit("pas de chemin de %s a %s" % (a, z))
            res += simplifier([tuple(map(float, q)) for q in ch])[1:-1] + [z]
        return res
    quai_ = rect(73, 72, 75, 88); C.mur[quai_] = 0                          # la porte sud de la planque, degagee de ses caisses
    C.obst[:] = [o for o in C.obst if not (71 * 16 < o[0] < 78 * 16 and 71 * 16 < o[1] < 89 * 16)]
    for cl_, l_ in C.obj.items():
        if "door" not in cl_: l_[:] = [o for o in l_ if not ("quad" in o and 70 * 16 < o["x"] < 78 * 16 and 71 * 16 < o["y"] < 88 * 16 and "obstacle" in cl_)]
    TRACES = {}                                                              # "route" et "retour" : listes de morceaux continus
    for nom in ("route", "retour"):
        morceaux = [[]]
        for it in CH_DATA.get(nom, []):
            if it[0] == "saut": morceaux.append([]); continue
            if it[0] == "rue": pts = portion(it[1], it[2], it[3])
            elif it[0] == "A": pts = calcule(it[1:])
            else: pts = list(it[1:])
            morceaux[-1] += [tuple(p) for p in pts if not morceaux[-1] or math.dist(p, morceaux[-1][-1]) > .5]
        TRACES[nom] = [m for m in morceaux if len(m) > 1]
    TOUS = TRACES["route"] + TRACES["retour"]
    SAUTS = []
    for nom in ("route", "retour"):
        for a, b in zip(TRACES[nom], TRACES[nom][1:]): SAUTS.append((a[-1], b[0]))
    if TRACES["retour"]: SAUTS.append((TRACES["route"][-1][-1], TRACES["retour"][0][0]))
    SAUTS = [(a, b) for a, b in SAUTS if math.dist(a, b) > 3]
    C.sauts = [(a[0], a[1], b[0], b[1]) for a, b in SAUTS]
    DEPART, ARRIVEE = TOUS[0][0], TOUS[-1][-1]

    SOUS = rect(0, 570, W - 1, H - 1) | rect(650, 290, 852, 512) & (CH == 3)
    GREFFE = HIDE | BASE | SOUS
    def segments_surface():
        for l in TOUS:
            for a, b in zip(l, l[1:]):
                if not (GREFFE[int(a[1]), int(a[0])] and GREFFE[int(b[1]), int(b[0])]): yield [a, b]
    chemin_r = np.zeros((H, W), bool); permis = np.zeros((H, W), bool)
    for l in BLEUS.values():
        m = trait(l, 2.6); hors = m & ~rue & ~GREFFE; ouvrir(m); C.sol[hors & (C.sol != 893)] = TE.RUELLE
        C.mur[trait(l, 3.9) & ~m & bati & (C.mur == 0) & ~traverses] = O.BRIQUE
        chemin_r |= m; permis |= trait(l, 6)
    for s in segments_surface(): ouvrir(trait(s, 3.5)); chemin_r |= trait(s, 3.5); permis |= trait(s, 13)
    for l in TOUS:
        for a, b in zip(l, l[1:]): chemin_r |= trait([a, b], 3.5)
    for m in INTERIEURS.values(): permis |= gonfler(m)
    for p_ in (PL_MARCHE, PL_PORTE, PL_ETOILE, PL_GARE):
        if (p_ & chemin_r).any(): permis |= gonfler(p_)
    ferme_ = gonfler(permis, 2) & ~permis & ~GREFFE & (C.mur == 0) & ~np.isin(C.sol, (0, 1069))    # ferme tout ce qui sort du couloir permis
    C.mur[ferme_] = O.MURET
    C.mur[ferme_ & FORET & ~rue] = O.FOURRE
    C.sol[trait([(770, 248), (866, 238)], 4) & FORET] = 1067

    # ================= decor =================
    loin = gonfler(chemin_r, 3)
    def le_long(l, pas, ecart):
        s = 0.0
        for (a, b), (c, d) in zip(l, l[1:]):
            L = math.hypot(c - a, d - b); s += L
            if s < pas or L == 0: continue
            s = 0.0; u, v = (c - a) / L, (d - b) / L
            for e in ecart:
                x, y = c - v * e, d + u * e
                if 0 <= int(x) < W and 0 <= int(y) < 570 and rue[int(y), int(x)] and not loin[int(y), int(x)]: yield x, y, u, v
    for nom, (l, d, g) in VOIES.items():
        if g == "bd":
            for x, y, *_ in le_long(l, 14, (-(d - 1.5), d - 1.5)): C.pose(V.choice(O.ARBRES[:4]), x, y, V.uniform(0, 4), "map_decor")
        for x, y, u, v in le_long(l, 17, (d * .4, -d * .4) if d >= 6 else (d * .3,)):
            if V.random() < .3 and not eau[int(y), int(x)]: C.pose(V.choice(t1.SOBRES), x, y, math.atan2(-u, v) / 1.5708, "map_obstacle")
    arbres(jardins & ~GREFFE & ~FORET & ~champs & ~zi, 1400)
    ys, xs = np.nonzero(FORET & ~BASE & ~rue & ~loin & (C.mur == 0))
    for i in V.sample(range(len(xs)), min(1300, len(xs))): C.pose(V.choice(O.MORTS_BOIS + O.ARBRES[:3]), xs[i], ys[i], V.uniform(0, 4), "map_decor")
    def paquets(m):
        reste = set(zip(*np.nonzero(m)))
        while reste:
            p = [reste.pop()]
            for y, x in p:
                for a in (-1, 0, 1):
                    for b in (-1, 0, 1):
                        if (y + a, x + b) in reste: reste.remove((y + a, x + b)); p.append((y + a, x + b))
            yield np.array(p)
    FERMETURES = []                                                          # les barrages visibles : la ou le mur coupe une rue
    for p in sorted(paquets(ferme_ & rue), key=lambda p: (p[:, 1].mean(), p[:, 0].mean())):
        if len(p) < 6: continue
        c = p.mean(0); u = np.linalg.svd(p - c, full_matrices=False)[2][0]; t = (p - c) @ u
        a, b = (c[1] + u[1] * t.min(), c[0] + u[0] * t.min()), (c[1] + u[1] * t.max(), c[0] + u[0] * t.max())
        if math.dist(a, b) < 22: FERMETURES.append((a, b))
    for i, ((a, b), (c, d)) in enumerate(FERMETURES):
        L = math.hypot(c - a, d - b); ang = math.atan2(d - b, c - a) / 1.5708
        for k in range(max(1, int(L / 7))):
            f = (k + .5) / max(1, int(L / 7)); x, y = a + (c - a) * f, b + (d - b) * f
            if i % 4 == 0: t1.auto(R.choice(t1.VIVES + t1.SOBRES), x, y, ang + R.uniform(-.5, .5), .3)
            elif i % 4 == 1:
                A.voiture_brulee(C, x, y, ang + R.uniform(-.3, .3))
                if k == 1: C.feu(x, y + 2)
            elif i % 4 == 2: A.sacs(C, x, y, ang); A.barbeles(C, x, y + 3, ang)
            else: C.pose("container_big_1" + R.choice(("", "_g", "_y")), x, y, ang + 1 + R.uniform(-.2, .2))
    semer(C, O.PAPIERS + O.TACHES + O.VERRE, 130, 60, 660, 460, 600)
    net = np.zeros((H, W), bool)                                             # rien du decor ne deborde sur un passage
    for s in segments_surface(): net |= trait(s, 3.5)
    for l in BLEUS.values(): net |= trait(l, 2.6) & ~GREFFE
    ouvrir(net)

    for k, val in list(locals().items()):
        if k not in ("v", "ville_"): setattr(ville_, k, val)
    return ville_
