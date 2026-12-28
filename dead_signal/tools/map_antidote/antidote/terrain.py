"""La charpente : couloirs ouverts, facades, canal et ses deux passages, foret, base cloturee. Aucun objet, aucun infecte : les troncons remplissent.
Les couloirs viennent du contrat (outils.TRONCONS). OUVERT = les cases ou l'on marche dehors ; tout ce qui les touche est un mur."""
from antidote.outils import *
R.seed("terrain")
RUELLE, CROIX = 25, []                                       # paves sombres des ruelles du jeu ; carrefours sans pointilles
OUVERT = np.zeros((C.H, C.W), bool)
def ouvrir(x0, y0, x1, y1, t=None):
    OUVERT[y0:y1 + 1, x0:x1 + 1] = True
    if t is not None: C.tapis(x0, y0, x1, y1, t)
def bande(axe, d):
    """Rectangles de demi-largeur d le long d'une ligne brisee, coins compris."""
    return [(min(a, c) - d, min(b, e) - d, max(a, c) + d, max(b, e) + d) for (a, b), (c, e) in zip(axe, axe[1:])]

# ================= sols =================
VILLE, NORD_ = ("T1", "T2", "T3", "T4", "T5"), ("T7", "T8")
C.tapis(150, 128, 420, 199, TERRE); C.tapis(107, 8, 420, 146, TERRE)                                                   # la foret, puis le terrain de la base
for _ in range(260): tache(R.uniform(152, 418), R.choice((R.uniform(148, 198), R.uniform(9, 22))), R.uniform(2, 7), R.uniform(1.6, 4.5), TERRE)   # sans trou noir : le vide se verrait de la route
C.tapis(107, 26, 384, 145, DALLE)
C.tapis(140, 195, 490, 223, DALLE); C.tapis(140, 201, 490, 215, EAU)                                                    # le canal : quais, murets, eau
for y in (200, 216): C.ligne(140, y, 490, y, MURET)
for n, t in TRONCONS.items():                                                                                         # B d'abord, A par-dessus
    for r in bande(t.B, t.demi_b): ouvrir(*r, {"T7": TERRE, "T6": DALLE, "T5": DALLE}.get(n, RUELLE))
    if t.traverse: x, ya, yb = t.traverse, t.A[-2][1] if n != "T7" else 168, t.B[1][1]; ouvrir(x - 3, min(ya, yb), x + 3, max(ya, yb), TERRE if n == "T7" else RUELLE)
ouvrir(218, 218, 426, 232, DALLE)                                                                                       # le quai de T5
for k, r in PLACES.items(): ouvrir(*r, TERRE if k in (7, 8) else DALLE if k in (6, 9) else TROTTOIR)
ouvrir(225, 109, 265, 124, DALLE)                                                                                       # la place d'armes
axes = [[(101, 440), K[1]]] + [t.A for t in TRONCONS.values()]   # le couloir part a x=93 (bande de 8) : pas dans le centre commercial, dont le mur est en x=92
for n, a in zip((None, *TRONCONS), axes):
    for r in bande(a, 7 if n == "T6" else TROTTOIR_A): ouvrir(*r, TERRE if n == "T7" else DALLE if n == "T8" else TROTTOIR)
for k in (1, 2, 3, 4, 5): x0, y0, x1, y1 = PLACES[k]; C.tapis(x0 + 3, y0 + 3, x1 - 3, y1 - 3, ROUTE)
for a in axes:
    for r in bande(a, DEMI_A): C.tapis(*r, ROUTE)
# pointilles, sauf dans les lieux et aux virages
hors = lambda x, y: not any(a <= x <= c and b <= y <= d for a, b, c, d in PLACES.values()) and not any(abs(x - a) < 9 and abs(y - b) < 9 for ax in axes for a, b in ax)
for a in axes:
    for (x0, y0), (x1, y1) in zip(a, a[1:]):
        for k in range(min(x0, x1), max(x0, x1) + 1) if y0 == y1 else range(min(y0, y1), max(y0, y1) + 1):
            x, y = (k, y0) if y0 == y1 else (x0, k)
            if k % 9 < 5 and hors(x, y): C.sol[y, x] = LIGNE_H if y0 == y1 else LIGNE_V

SOLS = C.sol.copy()
# ================= immeubles fermes : quatre murs, rien dedans =================
def rang(x0, y0, x1, y1, murs=(BRIQUE, BRIQUE2, BETON), pas=(14, 27)):
    """Suite d'immeubles qui remplit le rectangle, coupee le long de son grand cote."""
    h = x1 - x0 > y1 - y0; a, fin = (x0, x1) if h else (y0, y1); m = R.randrange(len(murs))
    while a < fin:
        b = a + R.randint(*pas); b = fin if fin - b < pas[0] * .7 else b; m = (m + R.randint(1, max(1, len(murs) - 1))) % len(murs)
        ferme(*((a, y0, b, y1) if h else (x0, a, x1, b)), murs[m]); a = b
# T1 : nord du boulevard, entre les deux passages, sud de la rue des livraisons
rang(133, 398, 284, 422); rang(168, 422, 302, 431); rang(168, 449, 222, 463); rang(230, 449, 302, 463); rang(168, 473, 302, 491); rang(133, 474, 168, 492)
# T2 : la place du carambolage, l'avenue et les cours
rang(284, 353, 303, 422); rang(313, 353, 321, 422); rang(339, 353, 362, 422); rang(348, 422, 368, 490); rang(302, 474, 348, 491)
# T3 : l'hopital a l'ouest de la place, l'ecole au nord
rang(284, 288, 302, 352); rang(302, 288, 409, 308); rang(348, 318, 426, 326); rang(348, 344, 408, 352); rang(409, 344, 426, 366)
# T4
rang(426, 353, 486, 370); rang(468, 270, 486, 353); rang(409, 261, 427, 308); rang(437, 270, 441, 308); rang(459, 270, 468, 308)
# T5 : entrepots sur le quai, facades au sud
rang(218, 233, 318, 243, (BETON, BRIQUE2)); rang(326, 233, 426, 243, (BETON, BRIQUE2)); rang(218, 261, 409, 284); rang(468, 217, 488, 269)
# T6
rang(152, 218, 172, 270); rang(152, 270, 217, 288)
# T8 : casernes entre les deux passages, hangars au nord, batiments le long de la cloture
rang(137, 75, 241, 91, (BRIQUE2, BETON), (22, 36)); rang(249, 75, 351, 91, (BRIQUE2, BETON), (22, 36)); rang(137, 44, 384, 65, (BETON,), (30, 46)); rang(369, 66, 384, 128, (BETON,), (20, 34))
rang(137, 109, 224, 127, (BRIQUE2,), (24, 40)); rang(266, 109, 351, 127, (BRIQUE2,), (24, 40))

# ================= canal : deux passages, le pont et l'ecluse =================
ECLUSE = TRONCONS["T6"].B[0][0]
for y in (200, 216): C.trou(194, y, 206, y); C.trou(ECLUSE - 2, y, ECLUSE + 2, y)
for x in (193, 207): C.ligne(x, 200, x, 216, BARREAUX)
for x in (ECLUSE - 3, ECLUSE + 3): C.ligne(x, 200, x, 216, GARDE)
OUVERT[195:224, 193] = OUVERT[195:224, 207] = False; OUVERT[200:217, ECLUSE + 3:194] = OUVERT[200:217, 208:218] = False; C.tapis(194, 200, 206, 216, TROTTOIR); C.tapis(195, 195, 205, 223, ROUTE)
for y in range(195, 224):
    if y % 9 < 5: C.sol[y, 200] = LIGNE_V
C.tapis(ECLUSE - 2, 200, ECLUSE + 2, 216, DALLE)
C.tapis(140, 195, 172, 199, DALLE); C.tapis(218, 195, 490, 199, DALLE)

# ================= foret et cloture =================
# les bords de la route, du sentier et des lieux K7 et K8 : un fourre bas, qui n'arrete ni la vue ni les tirs
bois_ = np.zeros_like(OUVERT); bois_[147:200, 150:420] = True
C.cadre(107, 25, 385, 146, GRILLE); C.trou(107, 38, 107, 114); C.trou(352, 146, 368, 146); C.ligne(107, 25, 107, 37, GRILLE)

# ================= bords : toute case qui touche un couloir est fermee =================
C.sol[OUVERT & (C.sol == 0)] = SOLS[OUVERT & (C.sol == 0)]                                                            # un immeuble ne deborde jamais sur un couloir
C.mur[OUVERT & (C.mur != GRILLE) & ~np.isin(C.mur, (BARREAUX, GARDE))] = 0
p = np.pad(OUVERT, 1); touche = np.zeros_like(OUVERT)
for a in (-1, 0, 1):
    for b in (-1, 0, 1): touche |= p[1 + a:p.shape[0] - 1 + a, 1 + b:p.shape[1] - 1 + b]
vide = touche & ~OUVERT & (C.mur == 0); C.mur[vide & bois_] = FOURRE; C.sol[vide & bois_] = TERRE; C.mur[vide & ~bois_] = BRIQUE


# ================= la voie libre =================
# Chaque troncon finit par « degager(...) » : une tranche sur deux de la route est degagee, vehicules et barrages ranges sur les cotes.
# Aucun tirage au sort : le reste du troncon ne bouge pas.
PART_DEGAGEE, PAS_DEGAGE = .6, 26                            # voir degager
ROULANT = ("Car_", "car_", "police", "roadblock", "container", "Container", "ambulance", "ds_", "barbeles", "street_dumpster")   # vehicules et barrages : jamais un meuble
_RAMASSE = ("bandage", "armor", "dropped_weapon", "ammo_pickup", "keycard", "objective_pickup")


def _boite(o):
    """Demi-largeur et demi-hauteur (cases) du rectangle droit qui contient l'obstacle o."""
    c, s = abs(C.cos(o[4])), abs(C.sin(o[4])); return (c * o[2] + s * o[3]) / 32, (s * o[2] + c * o[3]) / 32
def _dedans(o, px, py, marge):
    cx, cy, w, h, a, _ = o; dx, dy = px - cx, py - cy
    return abs(dx * C.cos(a) + dy * C.sin(a)) < w / 2 + marge and abs(-dx * C.sin(a) + dy * C.cos(a)) < h / 2 + marge
def _touche(p, q, marge):
    dx, dy = q[0] - p[0], q[1] - p[1]
    axes = [(C.cos(o[4]), C.sin(o[4]), o[2] / 2) for o in (p, q)] + [(-C.sin(o[4]), C.cos(o[4]), o[3] / 2) for o in (p, q)]
    return all(abs(dx * u + dy * v) <= sum(abs(u * a + v * b) * r for a, b, r in axes) + marge for u, v, _ in axes)
def _images(o):
    """(liste, objet) : ce qui est dessine avec l'obstacle o (son image, ce qui est pose sur son toit, sa lampe de feu)."""
    r = []
    for classe, l in C.obj.items():
        for d in l:
            if "quad" not in d: continue
            w, h = (d["w"], d["h"]) if "w" in d else C.dim.get(d["quad"], A.IMAGES.get(d["quad"], (0, 0))); x, y = d["x"] + w / 2, d["y"] + h / 2
            propre = (d["quad"] == o[5] or (o[5] == "barbeles" and d["quad"].startswith("ds_wire"))) and abs(x - o[0]) < 1.5 and abs(y - o[1]) < 1.5
            toit = classe == "map_decor" and d.get("depth") in (40, 51, 52, 53, 54) and d.get("virtualHeight") in (160, 300) and _dedans(o, x, y, 0)
            if propre or toit: r.append((l, d))
    return r
def _feu(d, dx, dy):
    lumiere = d.get("lightData")
    for i, l in enumerate(C.lampes):
        if l[0] is lumiere: l[0]["x"] += dx; l[0]["y"] += dy; C.lampes[i] = (l[0], l[1] + dx, l[2] + dy, *l[3:])
def _zones_libres(g):
    """Numero de la zone libre (4 voisins) de chaque case praticable d'une petite grille bloquee g ; 0 = obstacle."""
    W = g.shape[1] + 2; libre = np.pad(~g, 1).ravel().tolist(); num = [0] * len(libre); n = 0
    for d in range(len(libre)):
        if not libre[d] or num[d]: continue
        n += 1; num[d] = n; pile = [d]
        while pile:
            c = pile.pop()
            for v in (c - 1, c + 1, c - W, c + W):
                if libre[v] and not num[v]: num[v] = n; pile.append(v)
    return np.array(num).reshape(g.shape[0] + 2, W)[1:-1, 1:-1]
def _coupe(avant, apres, autres):
    """Ranger ferme-t-il un passage ? Autour des deux places, au rayon du joueur (17 px, pas de 4 px) : deux points du bord du cadre qui
    communiquaient obstacle en place (avant) doivent communiquer encore (apres)."""
    from audit import _peindre, bandes                      # importe ici : audit n'importe la charpente qu'en differe
    boites = [(o, _boite(o)) for o in (*avant, *apres)]
    x0 = max(0, int(min(o[0] / 16 - e[0] for o, e in boites)) - 14); y0 = max(0, int(min(o[1] / 16 - e[1] for o, e in boites)) - 14)
    x1 = min(C.W, int(max(o[0] / 16 + e[0] for o, e in boites)) + 15); y1 = min(C.H, int(max(o[1] / 16 + e[1] for o, e in boites)) + 15)
    base = np.zeros(((y1 - y0) * 4, (x1 - x0) * 4), bool)
    mur = (C.mur[y0:y1, x0:x1] > 0) | np.isin(C.sol[y0:y1, x0:x1], (0, 1069))
    for x, y, sens, *_ in C.portes:                          # une porte s'ouvre
        for k in (-1, 0, 1):
            i, j = (x + k, y) if sens == "h" else (x, y + k)
            if x0 <= i < x1 and y0 <= j < y1: mur[j - y0, i - x0] = False
    for x, y, l in bandes(mur): _peindre(base, (x + l / 2) * 16, y * 16 + 8, l * 16, 16, 0, 17.0)
    pres = lambda o: o[0] / 16 + _boite(o)[0] > x0 - 1 and o[0] / 16 - _boite(o)[0] < x1 + 1 and o[1] / 16 + _boite(o)[1] > y0 - 1 and o[1] / 16 - _boite(o)[1] < y1 + 1
    for o in autres:
        if pres(o): _peindre(base, o[0] - x0 * 16, o[1] - y0 * 16, o[2], o[3], o[4], 17.0)
    grilles = []
    for groupe in (avant, apres):
        g = base.copy()
        for o in groupe: _peindre(g, o[0] - x0 * 16, o[1] - y0 * 16, o[2], o[3], o[4], 17.0)
        grilles.append(_zones_libres(g))
    a, b = grilles
    bord = np.zeros_like(base); bord[0] = bord[-1] = True; bord[:, 0] = bord[:, -1] = True
    ouvert = lambda g: np.isin(g, np.unique(g[bord & (g > 0)]))          # relie au bord du cadre
    if (ouvert(a) & (b > 0) & ~ouvert(b)).sum() > 6: return True           # une poche se referme : butin ou infecte mure
    bord &= (a > 0) & (b > 0)
    vu = {}
    for i, j in zip(a[bord], b[bord]):
        if vu.setdefault(i, j) != j: return True
    return False
def _retirer(o, images):
    C.obst.remove(o)
    for l, d in images:
        if any(e is d for e in l): l[:] = [e for e in l if e is not d]
    if o[5] == "barbeles":                                  # le mur transparent des barbeles : il part avec eux
        l = C.obj.get("invisible_wall_seethrough", []); l[:] = [d for d in l if not (abs(d["x"] + d["w"] / 2 - o[0]) < 1.5 and abs(d["y"] + d["h"] / 2 - o[1]) < 1.5)]
    l = C.lampes; l[:] = [e for e in l if not any(d.get("lightData") is e[0] for _, d in images)]


def degager(nom, voies, part=PART_DEGAGEE, pas=PAS_DEGAGE, large=5.0, tout=False):
    """voies : segments droits (x0, y0, x1, y1) en cases, l'axe de la bande libre, large de large cases. Le long de chaque voie, seuls les obstacles
    des premieres part x pas cases de chaque tranche de pas cases sont ranges : le reste garde son slalom (demande du joueur : des detours, deux fois moins).
    tout=True (passage B, a travers les batiments) : les meubles aussi sont ranges."""
    bandes_ = [(min(a, c) - (large / 2), min(b, d) - (large / 2), max(a, c) + (large / 2), max(b, d) + (large / 2), b == d, (b if b == d else a)) for a, b, c, d in voies]
    def genante(o, partout=True):
        """La premiere bande ou l'obstacle depasse : (horizontale, axe), ou None. partout=False : seulement dans les tranches a degager."""
        cx, cy = o[0] / 16, o[1] / 16; ex, ey = _boite(o)
        for x0, y0, x1, y1, h, m in bandes_:
            if cx + ex > x0 + .05 and cx - ex < x1 - .05 and cy + ey > y0 + .05 and cy - ey < y1 - .05 and (partout or ((cx - x0) if h else (cy - y0)) % pas < part * pas): return h, m
    zones = TRONCONS[nom].zones
    portes = [(x * 16 + 8, y * 16 + 8) for x, y, *_ in C.portes]
    fixes = [(d["x"], d["y"]) for c in _RAMASSE for d in C.obj.get(c, [])] + [(d["x"], d["y"]) for l in C.npc.values() for d in l] + [(x * 16, y * 16) for a in C.sauts for x, y in (a[:2], a[2:])]
    def libre(o, autres):
        cx, cy = o[0], o[1]; ex, ey = _boite(o)
        if not any(a + .1 <= cx / 16 - ex and cx / 16 + ex <= c + .9 and b + .1 <= cy / 16 - ey and cy / 16 + ey <= d + .9 for a, b, c, d in zones): return False
        for j in range(int(cy / 16 - ey), int(cy / 16 + ey) + 1):
            for i in range(int(cx / 16 - ex), int(cx / 16 + ex) + 1):
                if (C.mur[j, i] or C.sol[j, i] in (0, 1069)) and _touche(o, (i * 16 + 8, j * 16 + 8, 16, 16, 0, ""), -1): return False
        for p in autres:                                        # ni fente qui a l'air de passer : on touche, ou on laisse deux cases
            if _touche(o, p, 32) and not _touche(o, p, 7): return False
        for j in range(max(0, int(cy / 16 - ey) - 2), min(C.H, int(cy / 16 + ey) + 3)):
            for i in range(max(0, int(cx / 16 - ex) - 2), min(C.W, int(cx / 16 + ex) + 3)):
                if C.mur[j, i]:
                    mur_ = (i * 16 + 8, j * 16 + 8, 16, 16, 0, "")
                    if _touche(o, mur_, 32) and not _touche(o, mur_, 7): return False
        return not genante(o) and not any(_dedans(o, x, y, 64) for x, y in portes) and not any(_dedans(o, x, y, 20) for x, y in fixes) and not any(_touche(o, p, 1) for p in autres)
    def bouche_un_trou(o):
        """Pose sur le vide ou l'eau (le char dans la breche du pont) : il y reste."""
        ex, ey = _boite(o)
        return any(C.sol[j, i] in (0, 1069) and _touche(o, (i * 16 + 8, j * 16 + 8, 16, 16, 0, ""), -1) for j in range(int(o[1] / 16 - ey), int(o[1] / 16 + ey) + 1) for i in range(int(o[0] / 16 - ex), int(o[0] / 16 + ex) + 1))
    bilan = [0, 0]
    for _ in range(len(C.obst)):
        o = next((o for o in C.obst if (tout or o[5].startswith(ROULANT)) and genante(o, False) and not bouche_un_trou(o) and any(a <= o[0] / 16 < c + 1 and b <= o[1] / 16 < d + 1 for a, b, c, d in zones)), None)
        if o is None: break
        h, m = genante(o, False); demi = large / 2
        groupe = [o]
        for p in groupe:                                       # ce qui est emboite (remorque sur son camion) part d'un bloc
            groupe += [q for q in C.obst if not any(q is g or q == g for g in groupe) and _touche(p, q, -14) and q[5] != "barbeles" and p[5] != "barbeles"]
        images = []
        for p in groupe: images += [(l, d) for l, d in _images(p) if not any(e is d for _, e in images)]
        if o[5] == "barbeles":
            for _, d in images:
                if d["quad"].startswith("ds_wire_") and "down" not in d["quad"]: d.update(quad="ds_wire_down_1", depth=20, virtualHeight=5)      # la foule les a couches
            _retirer(o, []); bilan[1] += 1; continue
        autres = [q for q in C.obst if not any(q is g for g in groupe)]
        perp = lambda p: p[1 if h else 0] / 16
        cote = 1 if perp(o) >= m else -1
        essais = []
        for quart in (0, 1) if len(groupe) == 1 else (0,):
            t = quart * C.pi / 2
            for sens in (cote, -cote):
                for recul in (0, .6, 1.2):
                    for glisse in (0, 1, -1, 2, -2, 3, -3, 4.5, -4.5, 6, -6, 8, -8):
                        essais.append((quart * 2 + (sens != cote) * 3 + recul + abs(glisse) * .5, t, sens, recul, glisse))
        for _, t, sens, recul, glisse in sorted(essais):
            nouveau = [(p[0], p[1], p[2], p[3], p[4] + t, p[5]) for p in groupe]
            bords = [(perp(p) - _boite(p)[1 if h else 0], perp(p) + _boite(p)[1 if h else 0]) for p in nouveau]
            d = (m + demi + .15 + recul - min(b for b, _ in bords)) if sens > 0 else (m - demi - .15 - recul - max(b for _, b in bords))
            dx, dy = (glisse * 16, d * 16) if h else (d * 16, glisse * 16)
            nouveau = [(p[0] + dx, p[1] + dy, *p[2:]) for p in nouveau]
            if all(libre(p, autres) for p in nouveau) and not _coupe(groupe, nouveau, autres):
                for p, q in zip(groupe, nouveau): C.obst[next(i for i, x in enumerate(C.obst) if x is p)] = q
                for _, im in images:
                    w, haut = (im["w"], im["h"]) if "w" in im else C.dim.get(im["quad"], A.IMAGES.get(im["quad"], (0, 0))); rx, ry = im["x"] + w / 2 - o[0], im["y"] + haut / 2 - o[1]
                    if t: rx, ry = -ry, rx; im["angle"] += t
                    nx, ny = o[0] + rx + dx - w / 2, o[1] + ry + dy - haut / 2; _feu(im, nx - im["x"], ny - im["y"]); im["x"], im["y"] = nx, ny
                bilan[0] += 1; break
        else:
            for p in groupe: _retirer(p, images if p is groupe[0] else [])
            bilan[1] += 1
    else: raise SystemExit("degager %s : ne converge pas" % nom)
    return bilan


def retirer(*points):
    """Retire l'obstacle (et son image) dont le centre est en (x, y) cases : ceux qui, voisins d'un obstacle range, laissaient une fente."""
    for x, y in points:
        o = min(C.obst, key=lambda o: C.hypot(o[0] / 16 - x, o[1] / 16 - y)); assert C.hypot(o[0] / 16 - x, o[1] / 16 - y) < .9, "plus d'obstacle en %s,%s" % (x, y)
        _retirer(o, _images(o))


# ================= les infectes qui attendent a l'interieur =================
# Demande du joueur : moins de paquets dans la rue, davantage d'infectes qui attendent dans les pieces et se levent quand on passe.
# Aucun n'est ajoute ni retire : des infectes de la rue, les plus serres d'abord, sont deplaces dans les pieces voisines du meme troncon.
def _pieces(zones):
    """Les pieces couvertes des zones : listes de cases sous un toit, separees par les murs et les portes."""
    seuils = {(x + k, y) if sens == "h" else (x, y + k) for x, y, sens, *_ in C.portes for k in (-1, 0, 1)}
    reste = {(x, y) for x0, y0, x1, y1 in zones for y in range(y0, y1 + 1) for x in range(x0, x1 + 1) if C.toit[y, x] and not C.mur[y, x] and (x, y) not in seuils}
    while reste:
        piece = [reste.pop()]
        for x, y in piece:
            for v in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if v in reste: reste.remove(v); piece.append(v)
        yield sorted(piece), seuils


def abriter(nom, part, par_piece=3, loin=34):
    """part : proportion des infectes du troncon a avoir sous un toit, au mieux ; par_piece : au plus par piece ; loin : deplacement maximal, en cases."""
    import random
    from audit import Terrain, cles_de, RI                  # importe ici : audit n'importe la charpente qu'en differe
    tirage = random.Random("abri " + nom); zones = TRONCONS[nom].zones; T = Terrain(C); sx, sy = 12.6 + CENTRE[0], 202.4 + CENTRE[1]         # la planque (carte_antidote.py, pose apres les troncons)
    ici = lambda d: any(a <= d["x"] / 16 < c + 1 and b <= d["y"] / 16 < e + 1 for a, b, c, e in zones)
    tous = C.npc.get("goon", []); miens = [d for d in tous if ici(d)]; sous = lambda d: bool(C.toit[int(d["y"] / 16), int(d["x"] / 16)])
    vi = T.atteint(T.bloque(RI, cles_de(C), True), (sx, sy))
    pieces = [(p, s) for p, s in _pieces(zones) if len(p) >= 12]
    dans_piece = [{*p} for p, _ in pieces]; occupe = [sum((int(d["x"] / 16), int(d["y"] / 16)) in p for d in tous) for p in dans_piece]
    but = int(part * len(miens) + .5); deja = sum(map(sous, miens))
    voisins = lambda d: sum(C.hypot(d["x"] - e["x"], d["y"] - e["y"]) < 6 * 16 for e in miens)
    refuses = set()
    while deja < but:
        rue = [d for d in miens if not sous(d) and d["id"] not in refuses and C.categories.get(d["id"]) != "tank"]
        if not rue: break
        d = max(rue, key=lambda d: (voisins(d), d["id"])); x, y = d["x"] / 16, d["y"] / 16
        for i in sorted(range(len(pieces)), key=lambda i: (occupe[i] > 0, min(C.hypot(a - x, b - y) for a, b in pieces[i][0]))):
            cases, seuils = pieces[i]
            if occupe[i] >= min(par_piece, 1 + len(cases) // 30) or min(C.hypot(a - x, b - y) for a, b in cases) > loin: continue
            places = list(cases); tirage.shuffle(places)
            place = next(((a + .5, b + .5) for a, b in places[:80] if C.libre(a + .5, b + .5) and all(C.hypot(a + .5 - e["x"] / 16, b + .5 - e["y"] / 16) > 2.5 for e in tous)
                          and all(C.hypot(a - u, b - v) > 2.5 for u, v in seuils) and C.hypot(a + .5 - sx, b + .5 - sy) >= 25 and T.pres(vi, a + .5, b + .5, 10)), None)
            if place:
                X, Y = place; d.update(x=X * 16, y=Y * 16, startX=X * 16, startY=Y * 16, destPos={"curX": int(X) + 1, "curY": int(Y) + 1, "x": int(X) + 1, "y": int(Y) + 1, "idx": 0})
                occupe[i] += 1; deja += 1; break
        else: refuses.add(d["id"])
    return deja, len(miens)
