#!/usr/bin/env python3
"""Faux passages : un intervalle visible entre deux obstacles, que le joueur croit pouvoir franchir et ne peut pas.

Mesures du jeu (_reference/api_dump) :
- le joueur est un cercle de 32 px : entity.hitboxW = 32 par defaut (entity.lua), player_controller.lua ne le change pas, actor.lua en fait
  un cercle de rayon hitboxW / 2 (les infectes : 24, goon.lua) ;
- un map_obstacle est un rectangle de la taille de l'image, ou de sizeOverride[image] (map_obstacle.lua ; scripts/world_art.lua pour les
  images du mod), centre en (x + largeur / 2, y + hauteur / 2) et tourne avec l'objet ; c'est le w, h enregistre dans la carte.
Un cas : entre les IMAGES de deux obstacles, ECART_MIN a PASSABLE px de vide, le joueur present des deux cotes, et les COLLISIONS a moins de PASSABLE.

Usage : python3 passages.py [carte.gdsmap ...] [--images dossier]      Code de sortie 1 si un cas reste."""
import json, math, os, re, sys
import numpy as np
from PIL import Image

ICI = os.path.dirname(os.path.abspath(__file__)); RACINE = os.path.abspath(os.path.join(ICI, "..", "..", ".."))
RAYON = 16.0                       # px : rayon du joueur
PASSABLE = 34.0                    # px : a 32 le cercle ne passe qu'au pixel pres
ECART_MIN = 10.0                   # px : au-dessous, l'intervalle n'a pas l'air d'un passage
ALENTOUR = 44.0                    # px : de chaque cote de l'intervalle, le joueur doit pouvoir se tenir a cette distance
SOLIDES = ("map_obstacle", "map_obstacle_aim", "map_obstacle_visblocker", "closet", "weapons_locker", "vending_machine", "burning_barrel", "dumpster")
INVISIBLES = ("invisible_wall", "invisible_wall_seethrough", "invisible_wall_sightblock", "invisible_wall_seethrough_player")
RAMASSE = ("bandage", "armor", "dropped_weapon", "ammo_pickup", "keycard", "objective_pickup")
PAS = 2                            # px : grille des centres du joueur

_textures = None


def textures():
    global _textures
    if _textures is None:
        from render_map import Textures
        _textures = Textures([os.path.join(RACINE, "dead_signal", "files", "textures", "world")])
    return _textures


class Element:
    """Un obstacle : boite de collision (cx, cy, w, h, angle) en px et masque de ce qui se voit (coin haut gauche x0, y0)."""
    def __init__(s, nom, boite, objet=None, masque=None):
        s.nom, s.boite, s.objet = nom, boite, objet; cx, cy, w, h, a = boite
        if masque is None:                                   # pas d'image (mur, mur invisible) : on voit la boite
            c, n = abs(math.cos(a)), abs(math.sin(a)); W, H = max(1, round(c * w + n * h)), max(1, round(n * w + c * h))
            if abs(c * n) < 1e-6: masque = np.ones((H, W), bool)
            else:
                X, Y = np.meshgrid(np.arange(W) + .5 - W / 2, np.arange(H) + .5 - H / 2); c, n = math.cos(a), math.sin(a); masque = (abs(X * c + Y * n) <= w / 2) & (abs(Y * c - X * n) <= h / 2)
        s.masque = masque; s.x0, s.y0 = round(cx - masque.shape[1] / 2), round(cy - masque.shape[0] / 2)
        p = np.pad(masque, 1); bord = masque & ~(p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]); j, i = np.nonzero(bord)
        s.pts = np.stack([i + s.x0 + .5, j + s.y0 + .5], 1).astype(np.float32)
        ys, xs = np.nonzero(masque); s.boite_vue = (s.x0 + xs.min(), s.y0 + ys.min(), s.x0 + xs.max() + 1, s.y0 + ys.max() + 1) if len(xs) else (s.x0, s.y0, s.x0, s.y0)


def _image(d):
    """Masque de l'image de l'objet, tournee comme en jeu ; None si l'image manque."""
    im = textures().get(d.get("quad")) if isinstance(d.get("quad"), str) else None
    if im is None: return None
    a = im.getchannel("A").point(lambda v: 255 if v > 90 else 0)
    if d.get("angle"): a = a.rotate(-math.degrees(d["angle"]), expand=True, resample=Image.NEAREST)
    return np.asarray(a) > 0


def boite(d):
    """Boite de collision d'un objet de la carte."""
    w, h = d.get("w"), d.get("h")
    if not (w and h): w, h = textures().get(d["quad"]).size
    return d["x"] + w / 2, d["y"] + h / 2, w, h, d.get("angle", 0)


def elements(obj):
    """obj : {classe: [objets]}. Tout ce qui arrete le joueur ou a l'air de l'arreter, hors murs."""
    r = []
    for c in SOLIDES:
        for d in obj.get(c, []): r.append(Element(d["quad"], boite(d), (c, d), _image(d)))
    for c in INVISIBLES:
        for d in obj.get(c, []): r.append(Element(c, (d["x"] + d["w"] / 2, d["y"] + d["h"] / 2, d["w"], d["h"], 0), (c, d)))
    for d in obj.get("map_decor", []):                         # les barbeles debout : une image sur un mur invisible
        q = d.get("quad", "")
        if q.startswith("ds_wire_") and "down" not in q and (m := _image(d)) is not None:
            h_, w_ = m.shape; im = textures().get(q); r.append(Element(q, (d["x"] + im.width / 2, d["y"] + im.height / 2, 0, 0, 0), ("image", d), m))
    for d in obj.get("door_garage", []): r.append(Element("garage", (d["x"], d["y"], 112, 12, d.get("angle", 0) or math.pi / 2), ("door_garage", d)))
    return r


def peindre(b, cx, cy, w, h, a, r, pas=PAS):
    """Interdit les centres a moins de r d'un rectangle oriente (grille au pas de PAS)."""
    H, W = b.shape; c, s = abs(math.cos(a)), abs(math.sin(a)); ex, ey = (c * w + s * h) / 2 + r, (s * w + c * h) / 2 + r
    x0, x1, y0, y1 = max(0, int((cx - ex) // pas)), min(W, int((cx + ex) // pas) + 1), max(0, int((cy - ey) // pas)), min(H, int((cy + ey) // pas) + 1)
    if x0 >= x1 or y0 >= y1: return
    X, Y = np.meshgrid(np.arange(x0, x1) * pas + pas / 2 - cx, np.arange(y0, y1) * pas + pas / 2 - cy); c, s = math.cos(a), math.sin(a)
    b[y0:y1, x0:x1] |= np.hypot(np.maximum(abs(X * c + Y * s) - w / 2, 0), np.maximum(abs(Y * c - X * s) - h / 2, 0)) < r


# ================= l'autre sens : une image solide sous laquelle on passe =================
# Le joueur (rayon 16) est dessine plus large que son corps : ce qui est peint PAR-DESSUS lui le recouvre au contact, et il a
# l'air de passer dessous. Les voitures du jeu sont peintes a la profondeur 30, sous lui ; le jeu peint ses conteneurs a 50.
VEHICULES = ("container_", "Container_", "ds_truck", "ds_apc", "ds_tank", "police_car", "Car_")
AU_SOL = 34                      # profondeur maximale d'un vehicule et de ce qui est pose dessus
DEPASSE = 12                     # px d'image hors de toute collision a partir desquels on voit le joueur la traverser
CANONS = ("ds_tank",)            # le canon d'un char est en l'air : sa seule image a depasser
FERMEES = {"Car_1_var_2": "Car_1_var_1", "Car_1_var_3": "Car_1_var_1", "Car_2_var_1": "Car_2", "Car_2_var_2": "Car_2"}   # portieres ouvertes : 19 px sans collision de chaque cote


def _dans(px, py, b, marge=0):
    cx, cy, w, h, a = b; c, s = math.cos(a), math.sin(a)
    return abs((px - cx) * c + (py - cy) * s) <= w / 2 + marge and abs((py - cy) * c - (px - cx) * s) <= h / 2 + marge


def _dessus(obj):
    """Les images posees sur un vehicule (toit, vitres, portes d'un bus) : (objet, masque)."""
    boites = [boite(d) for d in obj.get("map_obstacle", []) if str(d.get("quad", "")).startswith(VEHICULES)]
    for d in obj.get("map_decor", []):
        q = d.get("quad"); im = textures().get(q) if isinstance(q, str) else None
        if im is None or q.lower().startswith("tree") or d.get("depth", 0) <= 30: continue
        if any(_dans(d["x"] + im.width / 2, d["y"] + im.height / 2, b) for b in boites if abs(b[0] - d["x"]) < 300 and abs(b[1] - d["y"]) < 300): yield d, im


def au_sol(C):
    """Vehicules, ce qu'ils portent, barbeles et mitrailleuses : peints sous le joueur ; portieres ouvertes refermees."""
    dessus = [d for d, _ in _dessus(C.obj)]
    for d in dessus: d["depth"] = min(d["depth"] - 20, AU_SOL) if d["depth"] >= 50 else 31
    for d in C.obj.get("map_obstacle", []):
        q = d["quad"]
        if q in FERMEES:
            x, y = d["x"] + d["w"] / 2, d["y"] + d["h"] / 2
            C.obst[:] = [(*o[:5], FERMEES[q]) if o[5] == q and abs(o[0] - x) < 1 and abs(o[1] - y) < 1 else o for o in C.obst]; d["quad"] = FERMEES[q]
        if q.startswith(VEHICULES) and d["depth"] > 30: d["depth"] = max(30, d["depth"] - 20)
    for d in C.obj.get("map_decor", []):
        if str(d.get("quad", "")).startswith(("ds_wire_", "ds_mg_nest")): d["depth"] = 30


def recouvrements(obj):
    """Les endroits ou le joueur passerait sous une image : [(texte, x en cases, y en cases)]."""
    r = []; els = elements(obj); dessus = list(_dessus(obj))
    boites = [e.boite for e in els if e.boite[2]]
    for c in SOLIDES:
        for d in obj.get(c, []):
            if str(d.get("quad", "")).startswith(VEHICULES) and d.get("depth", 0) > AU_SOL: r.append(("%s peint au-dessus du joueur (profondeur %d)" % (d["quad"], d["depth"]), d["x"] / 16, d["y"] / 16))
    for d, _ in dessus:
        if d["depth"] > AU_SOL: r.append(("%s pose sur un vehicule, peint au-dessus du joueur (profondeur %d)" % (d["quad"], d["depth"]), d["x"] / 16, d["y"] / 16))
    images = [(e.nom, e.masque, e.x0, e.y0, e.boite[0], e.boite[1]) for e in els if e.objet and e.objet[0] in SOLIDES and not e.nom.startswith(CANONS)]
    for d, im in dessus:
        m = _image(d); cx, cy = d["x"] + im.width / 2, d["y"] + im.height / 2; images.append((d["quad"], m, round(cx - m.shape[1] / 2), round(cy - m.shape[0] / 2), cx, cy))
    for nom, m, x0, y0, cx, cy in images:
        ys, xs = np.nonzero(m); X, Y = xs + x0 + .5, ys + y0 + .5; hors = np.ones(len(X), bool)
        for bx, by, w, h, a in boites:
            if abs(bx - cx) > 300 or abs(by - cy) > 300: continue
            c, s = math.cos(a), math.sin(a); dx, dy = X - bx, Y - by
            hors &= np.hypot(np.maximum(abs(dx * c + dy * s) - w / 2, 0), np.maximum(abs(dy * c - dx * s) - h / 2, 0)) > DEPASSE
        if hors.sum() > 20: r.append(("%s depasse de sa collision" % nom, cx / 16, cy / 16))
    return r


def inonder(bloque, graines):
    """Cellules libres reliees (4 voisins) a l'une des graines (j, i)."""
    vu = np.zeros_like(bloque); H, W = bloque.shape; pile = []
    for j, i in graines:
        if 0 <= j < H and 0 <= i < W and not bloque[j, i]: pile.append((j, i))
    while pile:
        j, i = pile.pop()
        if vu[j, i]: continue
        l = bloque[j]; g = np.nonzero(l[:i])[0]; d = np.nonzero(l[i:])[0]; k = g[-1] + 1 if len(g) else 0; f = i + d[0] if len(d) else W
        vu[j, k:f] = True
        for a in (j - 1, j + 1):
            if 0 <= a < H:
                z = np.nonzero(~bloque[a, k:f] & ~vu[a, k:f])[0]
                if len(z): pile += [(a, k + int(t)) for t in z[np.r_[True, np.diff(z) > 1]]]
    return vu


class Carte:
    """murs, vide : grilles de cases (bool). obj : {classe: [objets]}. graines : points (px) ou le joueur va."""
    def __init__(s, murs, vide, obj, graines, portes=()):
        s.murs, s.vide, s.obj = murs, vide, obj; s.H, s.W = murs.shape; s.els = elements(obj)
        # une porte s'ouvre (le joueur passe) mais se voit : son seuil n'est pas un intervalle
        murs = murs.copy(); vus_ = murs.copy()
        for x, y, sens in portes:
            seuil = (slice(y, y + 1), slice(x - 1, x + 2)) if sens == "h" else (slice(y - 1, y + 2), slice(x, x + 1))
            murs[seuil] = False; vus_[seuil] = True
        s.murs, s.murs_vus = murs, vus_; s.graines = [(int(y // PAS), int(x // PAS)) for x, y in graines]
        s.bloque = s._bloquer(0, 0, s.W, s.H, s.els)
        s.libre = inonder(s.bloque, s.graines)
        s.vu = np.zeros((s.H * 16, s.W * 16), bool)             # ce qui se voit, au pixel
        s._montrer(0, 0, s.W, s.H, s.els)
        # les murs qui peuvent border un intervalle
        p = np.pad(murs, 1); bord = murs & ~(p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:])
        s.tuiles = {(int(x), int(y)): Element("mur", (x * 16 + 8, y * 16 + 8, 16, 16, 0)) for y, x in np.argwhere(bord)}

    def _bloquer(s, x0, y0, x1, y1, els, pas=PAS, rayon=RAYON):
        """Centres interdits au joueur dans le rectangle de cases [x0, x1[ x [y0, y1[."""
        P = 16 // pas; b = np.zeros(((y1 - y0) * P, (x1 - x0) * P), bool); X0, Y0 = max(0, x0 - 1), max(0, y0 - 1)
        plein = (s.murs | s.vide)[Y0:y1 + 1, X0:x1 + 1]
        for j in range(plein.shape[0]):
            z = np.nonzero(plein[j])[0]
            if len(z):
                for t in np.split(z, np.nonzero(np.diff(z) > 1)[0] + 1): peindre(b, (t[0] + t[-1] + 1) * 8 + (X0 - x0) * 16, (j + Y0 - y0) * 16 + 8, len(t) * 16, 16, 0, rayon, pas)
        for e in els:
            if e.boite[2]: peindre(b, e.boite[0] - x0 * 16, e.boite[1] - y0 * 16, *e.boite[2:], rayon, pas)
        return b

    def _montrer(s, x0, y0, x1, y1, els):
        """Redessine ce qui se voit dans le rectangle de cases."""
        X0, Y0, X1, Y1 = x0 * 16, y0 * 16, x1 * 16, y1 * 16; s.vu[Y0:Y1, X0:X1] = np.kron(s.murs_vus[y0:y1, x0:x1], np.ones((16, 16), bool))
        for e in els:
            h, w = e.masque.shape; a, b = max(X0, e.x0), max(Y0, e.y0); c, d = min(X1, e.x0 + w), min(Y1, e.y0 + h)
            if a < c and b < d: s.vu[b:d, a:c] |= e.masque[b - e.y0:d - e.y0, a - e.x0:c - e.x0]

    def voisins(s, x0, y0, x1, y1):
        """Les elements qui touchent le rectangle (px)."""
        return [e for e in s.els if e.boite_vue[0] - 24 < x1 and e.boite_vue[2] + 24 > x0 and e.boite_vue[1] - 24 < y1 and e.boite_vue[3] + 24 > y0]

    def _voit(s, a, b):
        n = int(math.hypot(b[0] - a[0], b[1] - a[1])) + 1
        t = np.arange(n + 1) / n
        x = np.clip((a[0] + (b[0] - a[0]) * t).astype(int), 0, s.vu.shape[1] - 1); y = np.clip((a[1] + (b[1] - a[1]) * t).astype(int), 0, s.vu.shape[0] - 1)
        return not s.vu[y, x].any()

    def _ouverts(s, m, n):
        """Le joueur peut-il se tenir des deux cotes du milieu m, le long de la direction n de l'intervalle ?"""
        r = ALENTOUR; y0, y1 = max(0, int((m[1] - r) // PAS)), int((m[1] + r) // PAS) + 1; x0, x1 = max(0, int((m[0] - r) // PAS)), int((m[0] + r) // PAS) + 1
        j, i = np.nonzero(s.libre[y0:y1, x0:x1])
        if not len(j): return False
        X = (i + x0 + .5) * PAS; Y = (j + y0 + .5) * PAS; dx, dy = X - m[0], Y - m[1]; d = np.hypot(dx, dy); long = dx * n[0] + dy * n[1]
        for cote in (1, -1):
            k = np.nonzero((d <= r) & (long * cote >= 8) & (long * cote >= .7 * d))[0]
            if not any(s._voit(m, (X[t], Y[t])) for t in k[np.argsort(d[k])][::6][:40]): return False
        return True

    def _relies(s, a, b):
        """Deux murs que d'autres murs relient, cases voisines ou en coin : rien ne passe entre eux, ca se voit."""
        A = (int(a.boite[0] // 16), int(a.boite[1] // 16)); B = (int(b.boite[0] // 16), int(b.boite[1] // 16))
        x0, x1 = min(A[0], B[0]), max(A[0], B[0]); y0, y1 = min(A[1], B[1]), max(A[1], B[1]); vus, pile = {A}, [A]
        while pile:
            x, y = pile.pop()
            for u in range(max(x0, x - 1), min(x1, x + 1) + 1):
                for v in range(max(y0, y - 1), min(y1, y + 1) + 1):
                    if (u, v) not in vus and s.murs_vus[v, u]: vus.add((u, v)); pile.append((u, v))
        return B in vus

    def _cas(s, a, b):
        """Le faux passage entre a et b, ou None."""
        if a.nom == "mur" == b.nom and s._relies(a, b): return None
        A, B = a.boite_vue, b.boite_vue
        ex, ey = max(0, A[0] - B[2], B[0] - A[2]), max(0, A[1] - B[3], B[1] - A[3])
        if math.hypot(ex, ey) >= PASSABLE: return None
        # on ne compare que les bords proches de l'autre obstacle
        pa = a.pts[(a.pts[:, 0] > B[0] - PASSABLE) & (a.pts[:, 0] < B[2] + PASSABLE) & (a.pts[:, 1] > B[1] - PASSABLE) & (a.pts[:, 1] < B[3] + PASSABLE)]
        pb = b.pts[(b.pts[:, 0] > A[0] - PASSABLE) & (b.pts[:, 0] < A[2] + PASSABLE) & (b.pts[:, 1] > A[1] - PASSABLE) & (b.pts[:, 1] < A[3] + PASSABLE)]
        if not (len(pa) and len(pb)): return None
        d = np.hypot(pa[:, None, 0] - pb[None, :, 0], pa[:, None, 1] - pb[None, :, 1]); ecart = float(d.min()) - 1
        if not ECART_MIN <= ecart < PASSABLE: return None
        if _ecart_boites(a.boite, b.boite) >= PASSABLE: return None
        # parmi les paires les plus proches, celle du milieu : deux bords paralleles s'affrontent sur toute une longueur
        i, j = np.nonzero(d <= d.min() + 1.5); milieux = (pa[i] + pb[j]) / 2; c = milieux.mean(0)
        essais = [int(np.argmin(np.hypot(*(milieux - c).T))), 0, len(i) - 1]
        for k in essais:
            p, q = pa[i[k]], pb[j[k]]; L = math.dist(p, q); u = (q - p) / L
            if not s._voit(p + u * 1.6, q - u * 1.6): continue
            m = (p + q) / 2; n = (-u[1], u[0])
            if s._ouverts(m, n): return {"ecart": round(ecart), "x": float(m[0]), "y": float(m[1]), "a": a, "b": b, "pa": p, "pb": q}
        return None

    def cas(s, els=None):
        """Tous les faux passages (ou seulement ceux des elements els), un par endroit, du plus large au plus etroit."""
        cases = {}; R = 64
        def ranger(e):
            x0, y0, x1, y1 = e.boite_vue
            return [(i, j) for i in range(int((x0 - PASSABLE) // R), int((x1 + PASSABLE) // R) + 1) for j in range(int((y0 - PASSABLE) // R), int((y1 + PASSABLE) // R) + 1)]
        liste = s.els
        if els is not None and len(els):                          # seuls les environs comptent
            liste = s.voisins(min(e.boite_vue[0] for e in els) - PASSABLE, min(e.boite_vue[1] for e in els) - PASSABLE, max(e.boite_vue[2] for e in els) + PASSABLE, max(e.boite_vue[3] for e in els) + PASSABLE)
        for k, e in enumerate(liste):
            for c in ranger(e): cases.setdefault(c, []).append(k)
        voulu = None if els is None else {id(e) for e in els}; trouves, vus = [], set()
        for k, e in enumerate(liste):
            x0, y0, x1, y1 = e.boite_vue
            for c in ranger(e):
                for l in cases.get(c, []):
                    f = liste[l]
                    if l <= k or (k, l) in vus or (voulu is not None and id(e) not in voulu and id(f) not in voulu): continue
                    vus.add((k, l))
                    if r := s._cas(e, f): trouves.append(r)
            if voulu is not None and id(e) not in voulu: continue
            for y in range(int((y0 - PASSABLE) // 16), int((y1 + PASSABLE) // 16) + 1):
                for x in range(int((x0 - PASSABLE) // 16), int((x1 + PASSABLE) // 16) + 1):
                    if (x, y) in s.tuiles and (r := s._cas(e, s.tuiles[x, y])): trouves.append(r)
        if els is None:                                          # entre deux murs
            for (x, y), a in s.tuiles.items():
                for dx in range(0, 4):
                    for dy in range(-3 if dx else 2, 4):
                        b = s.tuiles.get((x + dx, y + dy))
                        if b is not None and max(dx, abs(dy)) >= 2 and (r := s._cas(a, b)): trouves.append(r)
        # un seul par endroit
        r = []
        for c in sorted(trouves, key=lambda c: (-c["ecart"], c["x"], c["y"])):
            if all(math.hypot(c["x"] - d["x"], c["y"] - d["y"]) > 40 for d in r): r.append(c)
        return r


def _coins(o):
    cx, cy, w, h, t = o; c, s = math.cos(t), math.sin(t)
    return [(cx + u * c - v * s, cy + u * s + v * c) for u, v in ((-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2))]


def _ecart_boites(a, b):
    """Distance entre deux rectangles orientes (px), du coin de l'un au bord de l'autre ; une boite vide (image seule) ne bloque rien."""
    if not (a[2] and b[2]): return PASSABLE
    d = 1e9
    for p, q in ((_coins(a), _coins(b)), (_coins(b), _coins(a))):
        for k in range(4):
            x0, y0 = q[k - 1]; ux, uy = q[k][0] - x0, q[k][1] - y0; L = ux * ux + uy * uy or 1
            for x, y in p:
                t = min(1, max(0, ((x - x0) * ux + (y - y0) * uy) / L)); e = math.hypot(x - x0 - t * ux, y - y0 - t * uy)
                if e < d: d = e
    return d


def decrire(c): return "%2d px entre %s et %s vers %.1f,%.1f" % (c["ecart"], c["a"].nom, c["b"].nom, c["x"] / 16, c["y"] / 16)


# ================= ce qui a l'air d'etre du sol n'arrete pas =================
# Plat, bas ou feuillage (debris, cartons, palettes, sacs, matelas, buissons, arbres, escalier) : l'image reste, la collision part.
# Murs, vehicules, meubles, barrieres, sacs de sable, herissons et barbeles debout restent des obstacles.
AU_RAS = re.compile(r"(Trash_bag_|[Cc]ardboard_|Pallet_(2|3|5|7|8|11|12)$|street_pavement_pallet_|street_slate_|Pile_wood_|jack_2$|pallet_jack_|industrial_stepladder_4$|"
                    r"lab_gas_cylinder_[23]_[56]$|warehouse_bags_|warehouse_barrel_2$|welding_machine_|log_holder_|tire_1$|roadblock_(1|9|11)$|Chair_fell$|mattress_single_|"
                    r"staircase_|closet_office_doors_|bush_)")
FEUILLAGE = re.compile(r"[Tt]ree_")
# Portique a conteneurs : une poutre et un fut dans une image a moitie vide. (x0, y0, x1, y1) px de l'image.
PORTIQUE = ((0, 30, 153, 75), (32, 75, 121, 280))


def franchissables(C):
    """Passe sur la carte du generateur, avant corriger. Rend le compte par image de ce qui a perdu sa collision."""
    bilan = {}; gardes = []; partis = []
    for d in C.obj.get("map_obstacle", []):
        q = d["quad"]
        if not (AU_RAS.match(q) or FEUILLAGE.match(q) or q == "container_crane_1"): gardes.append(d); continue
        W, H = (d["w"], d["h"]) if d.get("w") and d.get("h") else C.dim[q]
        cx, cy = d["x"] + W / 2, d["y"] + H / 2; partis.append((cx, cy, q)); bilan[q] = bilan.get(q, 0) + 1
        classe = "map_decor_fade" if FEUILLAGE.match(q) and q in C.cat.get("map_decor_fade", {}) else "map_decor"
        neuf = {k: v for k, v in d.items() if k not in ("id", "w", "h", "lightData")}
        haut = classe == "map_decor_fade" or q == "container_crane_1"
        neuf.update(depth=50 if classe == "map_decor_fade" else 30 if haut else 20, virtualHeight=300 if haut else 5)
        C.obj.setdefault(classe, []).append({"id": C._id(classe), **neuf})
        if q == "container_crane_1":
            t = round(d.get("angle", 0) / (math.pi / 2)) % 4
            for x0, y0, x1, y1 in PORTIQUE:
                u, v, w, h = (x0 + x1) / 2 - W / 2, (y0 + y1) / 2 - H / 2, x1 - x0, y1 - y0
                for _ in range(t): u, v, w, h = -v, u, h, w
                C.obst.append((cx + u, cy + v, w, h, 0, "portique")); C.brut("invisible_wall_seethrough", x=cx + u - w / 2, y=cy + v - h / 2, w=w, h=h, virtualHeight=1)
    if "map_obstacle" in C.obj: C.obj["map_obstacle"] = gardes
    C.obst[:] = [o for o in C.obst if not any(o[5] == q and abs(o[0] - x) < 1 and abs(o[1] - y) < 1 for x, y, q in partis)]
    # troncs d'arbres : un mur invisible de 12 px sous le feuillage
    troncs = [d for d in C.obj.get("invisible_wall_seethrough", []) if d["w"] == 12 and d["h"] == 12]
    if troncs:
        C.obj["invisible_wall_seethrough"] = [d for d in C.obj["invisible_wall_seethrough"] if not (d["w"] == 12 and d["h"] == 12)]
        C.obst[:] = [o for o in C.obst if not (o[2] == 12 and o[3] == 12 and o[5] == "barbeles")]; bilan["tronc invisible"] = len(troncs)
    return bilan


def bloquants_au_ras(obj):
    """Ce qui arrete le joueur alors qu'on croit marcher dessus : [(image, x, y en cases)]. Vide sur une carte livree."""
    r = [(d["quad"], d["x"] / 16, d["y"] / 16) for c in SOLIDES for d in obj.get(c, [])
         if isinstance(d.get("quad"), str) and (AU_RAS.match(d["quad"]) or FEUILLAGE.match(d["quad"]) or d["quad"] == "container_crane_1")]
    return r + [("tronc invisible", d["x"] / 16, d["y"] / 16) for d in obj.get("invisible_wall_seethrough", []) if d["w"] == 12 and d["h"] == 12]


# ================= la correction, dans le generateur =================
# Dans l'ordre : coller l'un contre l'autre (ne change aucun chemin), ecarter de PASSABLE, retirer un petit objet, sinon boucher avec un objet du decor.
MOBILES = ("map_obstacle", "map_obstacle_aim", "closet", "vending_machine", "burning_barrel")
# des volumes qu'on voit tels : jamais un objet d'AU_RAS
BOUCHONS_PIECE = ("Barrel_top_1", "Box_2", "cabinet", "locker_1", "Box_1x2_5", "box_wood_3")
BOUCHONS_RUE = ("barrel_3", "Barrel_top_1", "Box_2", "street_dumpster_1", "box_wood_3", "street_water_container_1")
RETIRABLES = ("ds_hedgehog", "Box_", "box_", "cardboard", "Cardboard", "Chair", "chair", "Trash", "trash", "tire", "barrel_", "Pallet", "street_pavement_pallet", "wooden_box", "Stool", "stool")
MARGE = 14                                                   # cases autour d'une retouche ou les chemins sont reverifies


def _zones(g):
    """Numero de la zone libre (4 voisins) de chaque cellule d'une grille bloquee g ; 0 = obstacle."""
    pere = [0]; lignes = []; avant = []
    def racine(i):
        while pere[i] != i: pere[i] = pere[pere[i]]; i = pere[i]
        return i
    for l in g:
        bords = np.flatnonzero(np.diff(np.r_[True, l, True])).tolist(); ici = []; k = 0
        for x0, x1 in zip(bords[::2], bords[1::2]):
            n = 0
            while k < len(avant) and avant[k][1] <= x0: k += 1
            q = k
            while q < len(avant) and avant[q][0] < x1:
                m = racine(avant[q][2])
                if not n: n = m
                elif m != n: pere[m] = n
                q += 1
            if not n: n = len(pere); pere.append(n)
            ici.append((x0, x1, n))
        lignes.append(ici); avant = ici
    r = np.zeros(g.shape, np.int32)
    for j, ici in enumerate(lignes):
        for x0, x1, n in ici: r[j, x0:x1] = racine(n)
    return r


def _separe(a, b, bord):
    """Deux sorties du cadre qui communiquaient (zones a) ne communiquent plus (zones b)."""
    vers = {}; k = bord & (a > 0) & (b > 0)
    for i, j in zip(a[k].tolist(), b[k].tolist()):
        if vers.setdefault(i, j) != j: return True
    return False


def _couloirs(C):
    """Les cases a fermer pour ne garder qu'un passage (A, puis B) de chaque troncon, comme audit.charpente."""
    from antidote.outils import PLACES, TRONCONS
    from antidote.terrain import bande
    def zone(rects):
        m = np.zeros((C.H, C.W), bool)
        for x0, y0, x1, y1 in rects: m[y0:y1 + 1, x0:x1 + 1] = True
        return m
    places = zone(PLACES.values()); r = []; fermees = np.zeros((C.H, C.W), bool)      # charpente : les portes verrouillees restent closes
    for x, y, sens, cle, verrou in C.portes:
        if cle or verrou: fermees[(slice(y, y + 1), slice(x - 1, x + 2)) if sens == "h" else (slice(y - 1, y + 2), slice(x, x + 1))] = True
    fermees |= (C.sol == 1069) & ~C.gue
    for t in TRONCONS.values():
        a, b = zone(bande(t.A, 8)), zone(bande(t.B, t.demi_b)); tr = zone([(t.traverse - 3, min(p[1] for p in t.A + t.B), t.traverse + 3, max(p[1] for p in t.A + t.B))]) if t.traverse else zone([])
        r += [((b & ~a | tr & ~a) & ~places) | fermees, ((a & ~b | tr & ~b) & ~places) | fermees]
    return r


class Retouche:
    def __init__(s, C, couloirs=True, reserve=()):
        s.C = C
        s.couloirs = _couloirs(C) if couloirs else []; s.infectes = [(d["x"], d["y"]) for d in C.npc.get("goon", [])]; s.K = depuis_generateur(C); s.eau = (C.sol == 1069) & ~C.gue
        s.fixes = [(d["x"], d["y"], 26) for d in C.npc.get("goon", [])]                                # (x, y, distance libre a garder) en px
        s.fixes += [(d["x"] + 8, d["y"] + 8, 22) for c in (*RAMASSE, "position_marker", "player_spawn") for d in C.obj.get(c, [])]
        s.fixes += [(x * 16 + 8, y * 16 + 8, 44) for x, y, *_ in C.portes]
        s.fixes += [(x * 16, y * 16, 40) for a in C.sauts for x, y in (a[:2], a[2:])]
        s.fixes += [(x * 16, y * 16, 20) for _, _, places in C.hordes for x, y in places.values()] + list(reserve)

    # --- essais ---
    def _fenetre(s, boites):
        x0 = max(0, int(min(b[0] for b in boites) // 16) - MARGE); y0 = max(0, int(min(b[1] for b in boites) // 16) - MARGE)
        x1 = min(s.K.W, int(max(b[2] for b in boites) // 16) + MARGE + 1); y1 = min(s.K.H, int(max(b[3] for b in boites) // 16) + MARGE + 1)
        return x0, y0, x1, y1

    def essayer(s, avant, apres):
        """Remplace les elements avant par apres si cela retire des cas sans en creer ni couper un chemin."""
        K = s.K; boites = [e.boite_vue for e in (*avant, *apres)]; x0, y0, x1, y1 = f = s._fenetre(boites); P = 16 // PAS
        zone = (min(b[0] for b in boites) - 48, min(b[1] for b in boites) - 48, max(b[2] for b in boites) + 48, max(b[3] for b in boites) + 48)
        dedans = lambda c: zone[0] <= c["x"] <= zone[2] and zone[1] <= c["y"] <= zone[3]
        vieux_els, vieux_bloque = K.els, K.bloque[y0 * P:y1 * P, x0 * P:x1 * P].copy(); vieux_libre = K.libre[y0 * P:y1 * P, x0 * P:x1 * P].copy()
        autour = [e for e in K.voisins(*zone)]
        avant_cas = [c for c in K.cas(autour) if dedans(c)]
        absents = {id(e) for e in avant}
        K.els = [e for e in K.els if id(e) not in absents] + list(apres)
        proches = K.voisins((x0 - 4) * 16, (y0 - 4) * 16, (x1 + 4) * 16, (y1 + 4) * 16)
        neuf = K._bloquer(x0, y0, x1, y1, proches)

        def annuler():
            K.els = vieux_els; K.bloque[y0 * P:y1 * P, x0 * P:x1 * P] = vieux_bloque; K.libre[y0 * P:y1 * P, x0 * P:x1 * P] = vieux_libre
            K._montrer(*f, K.voisins(x0 * 16, y0 * 16, x1 * 16, y1 * 16))
            return False

        # les chemins : ce qui communiquait par le bord du cadre communique encore, et aucune poche ne se referme
        a, b = _zones(vieux_bloque | ~vieux_libre), _zones(neuf)
        bord = np.zeros_like(neuf); bord[0] = bord[-1] = True; bord[:, 0] = bord[:, -1] = True
        sorties = np.unique(b[bord & (b > 0)])
        if ((a > 0) & (b > 0) & ~np.isin(b, sorties) & np.isin(a, np.unique(a[bord & (a > 0)]))).sum() > 40: return annuler()
        if _separe(a, b, bord): return annuler()
        # ni au rayon qu'admet audit.py (15 px) : les portes y sont controlees, un passage de 32 px s'ecarte au lieu de se fermer
        pres = [e for e in vieux_els if e in proches or id(e) in absents]
        v15, n15 = K._bloquer(x0, y0, x1, y1, pres, 4, 15.0), K._bloquer(x0, y0, x1, y1, proches, 4, 15.0)
        b15 = np.zeros_like(n15); b15[0] = b15[-1] = True; b15[:, 0] = b15[:, -1] = True
        if _separe(_zones(v15), _zones(n15), b15): return annuler()
        # chaque passage d'un troncon reste praticable a lui seul, mesure comme audit.charpente (grille de 4 px)
        ici = [m[y0:y1, x0:x1] for m in s.couloirs]; ici = [m for m in ici if m.any()]
        if ici:
            vieux4 = K._bloquer(x0, y0, x1, y1, [e for e in vieux_els if e in proches or id(e) in absents], 4); neuf4 = K._bloquer(x0, y0, x1, y1, proches, 4)
            bord4 = np.zeros_like(neuf4); bord4[0] = bord4[-1] = True; bord4[:, 0] = bord4[:, -1] = True
            for m in ici:
                m = np.kron(m, np.ones((4, 4), bool))
                if _separe(_zones(vieux4 | m), _zones(neuf4 | m), bord4): return annuler()
        # un infecte (24 px) passe ou le joueur ne passe pas : fermer une fente ne doit pas l'enfermer
        ici = [(x - x0 * 16, y - y0 * 16) for x, y in s.infectes if x0 * 16 <= x < x1 * 16 and y0 * 16 <= y < y1 * 16]
        if ici:
            pres = [e for e in vieux_els if e in proches or id(e) in absents]
            if s._enfermes(K._bloquer(x0, y0, x1, y1, proches, 4, 11.0), ici) - s._enfermes(K._bloquer(x0, y0, x1, y1, pres, 4, 11.0), ici): return annuler()
        K.bloque[y0 * P:y1 * P, x0 * P:x1 * P] = neuf
        graines = [(j - y0 * P, i - x0 * P) for j, i in K.graines if y0 * P <= j < y1 * P and x0 * P <= i < x1 * P]
        graines += [tuple(p) for p in np.argwhere(bord & vieux_libre & ~neuf)]
        K.libre[y0 * P:y1 * P, x0 * P:x1 * P] = inonder(neuf, graines)
        K._montrer(*f, K.voisins(x0 * 16, y0 * 16, x1 * 16, y1 * 16))
        apres_cas = [c for c in K.cas([e for e in autour if id(e) not in absents] + list(apres)) if dedans(c)]
        if not apres:                                          # un retrait en moins : le voisin qu'il decouvre se traite au tour suivant
            if len(apres_cas) > len(avant_cas): return annuler()
        elif len(apres_cas) >= len(avant_cas) or any(all(math.hypot(c["x"] - d["x"], c["y"] - d["y"]) > 24 for d in avant_cas) for c in apres_cas): return annuler()
        return True

    def _enfermes(s, g, points):
        """Ceux des points (px, dans la grille de 4 px) dont la zone libre ne sort pas du cadre."""
        z = _zones(g); sorties = set(np.unique(np.r_[z[0], z[-1], z[:, 0], z[:, -1]]).tolist()) - {0}; r = set()
        for x, y in points:
            j, i = int(y // 4), int(x // 4); autour = z[max(0, j - 2):j + 3, max(0, i - 2):i + 3]
            if not sorties & set(autour.ravel().tolist()): r.add((x, y))
        return r

    # --- ce qu'on peut faire d'un element ---
    def mobile(s, e):
        return e.objet is not None and e.objet[0] in MOBILES and not e.nom.startswith(("ds_wire", "garage"))

    def place_libre(s, e, ancien=None):
        """La nouvelle place de e ne recouvre ni objet a ramasser, ni infecte, ni porte, ni le vide."""
        cx, cy, w, h, a = e.boite; c, n = math.cos(a), math.sin(a)
        def dist(b, x, y):
            u = (x - b[0]) * math.cos(b[4]) + (y - b[1]) * math.sin(b[4]); v = -(x - b[0]) * math.sin(b[4]) + (y - b[1]) * math.cos(b[4])
            return math.hypot(max(abs(u) - b[2] / 2, 0), max(abs(v) - b[3] / 2, 0))
        for x, y, m in s.fixes:                                  # trop pres seulement s'il l'etait deja autant
            d = dist(e.boite, x, y)
            if d < m and not (ancien and d >= dist(ancien, x, y) - .5): return False
        vide = s.K.vide | s.eau
        for u in (-w / 2, 0, w / 2):
            for v in (-h / 2, 0, h / 2):
                x, y = int((cx + u * c - v * n) // 16), int((cy + u * n + v * c) // 16)
                if not (0 <= x < s.K.W and 0 <= y < s.K.H) or vide[y, x]: return False
        return True

    def deplace(s, e, dx, dy):
        cx, cy, w, h, a = e.boite
        return Element(e.nom, (cx + float(dx), cy + float(dy), w, h, a), e.objet, e.masque)

    def appliquer_deplacement(s, e, n):
        """Reporte le deplacement dans la carte : l'objet, son obstacle, ce qui est pose dessus, sa lumiere."""
        C = s.C; dx, dy = n.boite[0] - e.boite[0], n.boite[1] - e.boite[1]; d = e.objet[1]; cx, cy, w, h, a = e.boite
        for i, o in enumerate(C.obst):
            if abs(o[0] - cx) < 1.5 and abs(o[1] - cy) < 1.5: C.obst[i] = (o[0] + dx, o[1] + dy, *o[2:])
        for q in C.obj.get("map_decor", []):
            W, H = (q["w"], q["h"]) if "w" in q else textures().get(q["quad"]).size if textures().get(q["quad"]) else (0, 0)
            u, v = q["x"] + W / 2 - cx, q["y"] + H / 2 - cy
            if q.get("depth", 0) >= 40 and abs(u * math.cos(a) + v * math.sin(a)) < w / 2 and abs(-u * math.sin(a) + v * math.cos(a)) < h / 2: q["x"] += dx; q["y"] += dy
        lumiere = d.get("lightData")
        if isinstance(lumiere, dict):
            for i, l in enumerate(C.lampes):
                if l[0] is lumiere: l[0]["x"] += dx; l[0]["y"] += dy; C.lampes[i] = (l[0], l[1] + dx, l[2] + dy, *l[3:])
        d["x"] += dx; d["y"] += dy

    def retirable(s, e):
        return e.objet is not None and e.objet[0] == "map_obstacle" and e.nom.startswith(RETIRABLES)

    def appliquer_retrait(s, e):
        C = s.C; c, d = e.objet; C.obj[c] = [q for q in C.obj[c] if q is not d]
        C.obst[:] = [o for o in C.obst if not (abs(o[0] - e.boite[0]) < 1.5 and abs(o[1] - e.boite[1]) < 1.5 and o[5] == e.nom)]

    def bouchons(s, c):
        """Objets du decor a glisser dans l'intervalle : (element, image, x, y, quarts de tour), du plus petit au plus grand."""
        x, y = int(c["x"] // 16), int(c["y"] // 16); dedans = bool(s.C.toit[y, x]); u = (c["pb"] - c["pa"]); u = u / np.linalg.norm(u)
        angle = math.atan2(float(u[1]), float(u[0]))
        noms = [q for q in (BOUCHONS_PIECE if dedans else BOUCHONS_RUE) if q in s.C.cat["map_obstacle"]]
        noms.sort(key=lambda q: s.C.dim[q][0] * s.C.dim[q][1])
        for q in noms:
            d = json.loads(s.C.cat["map_obstacle"][q][0]); w, h = d.get("w") or s.C.dim[q][0], d.get("h") or s.C.dim[q][1]
            for t in (angle, angle + math.pi / 2, 0, math.pi / 2):
                for glisse in (0, 8, -8, 16, -16):
                    X, Y = float(c["x"] - u[1] * glisse), float(c["y"] + u[0] * glisse)
                    im = _image({"quad": q, "angle": t})
                    yield Element(q, (X, Y, w, h, t), None, im), q, X, Y, t / (math.pi / 2)

    # --- un cas ---
    def corriger(s, c):
        a, b = c["a"], c["b"]; u = c["pb"] - c["pa"]; u = u / np.linalg.norm(u)
        petits = sorted([(e, sens) for e, sens in ((a, 1), (b, -1)) if s.mobile(e)], key=lambda q: q[0].boite[2] * q[0].boite[3])
        # 1. coller
        for e, sens in petits:
            for k in (c["ecart"] + 1, c["ecart"] - 3, c["ecart"] + 4):
                n = s.deplace(e, *np.round(u * sens * k))
                if s.place_libre(n, e.boite) and s.essayer([e], [n]): s.appliquer_deplacement(e, n); return "colle"
        # 2. ecarter
        for e, sens in petits:
            for k in (PASSABLE + 3 - c["ecart"], PASSABLE + 12 - c["ecart"]):
                n = s.deplace(e, *np.round(-u * sens * k))
                if s.place_libre(n, e.boite) and s.essayer([e], [n]): s.appliquer_deplacement(e, n); return "ecarte"
        # 3. retirer
        for e, _ in petits:
            if s.retirable(e) and s.essayer([e], []): s.appliquer_retrait(e); return "retire"
        # 4. boucher
        for n, q, X, Y, rot in s.bouchons(c):
            if s.place_libre(n) and s.essayer([], [n]):
                d = s.C.pose(q, X / 16, Y / 16, rot, "map_obstacle"); n.objet = ("map_obstacle", d); return "bouche"
        return None


def corriger(C, bavard=False, couloirs=True, reserve=()):
    """Passe sur la carte du generateur (avant l'audit et l'ecriture) : plus aucun faux passage. Rend le compte par retouche."""
    bilan = {}
    for _ in range(5):                                        # chaque tour repart d'une carte mesuree a neuf : les mises a jour locales l'approchent
        R = Retouche(C, couloirs, reserve); cas = R.K.cas(); fait = 0
        if bavard: print("faux passages : %d" % len(cas), flush=True)
        for c in cas:
            presents = {id(e) for e in R.K.els}                    # une retouche voisine a pu regler ce cas
            if any(e.objet is not None and id(e) not in presents for e in (c["a"], c["b"])) or not R.K._cas(c["a"], c["b"]): continue
            if quoi := R.corriger(c): bilan[quoi] = bilan.get(quoi, 0) + 1; fait += 1
        if not fait: break
    bilan["restent"] = cas
    return bilan


def depuis_generateur(C):
    """La carte en cours de construction (moteur.Carte), vue comme le fichier qu'elle ecrira."""
    graines = [(d["x"], d["y"]) for d in C.npc.get("goon", [])] + [(d["x"], d["y"]) for c in ("player_spawn", "position_marker", *RAMASSE) for d in C.obj.get(c, [])]
    return Carte(C.mur > 0, C.sol == 0, C.obj, graines, [(x, y, sens) for x, y, sens, *_ in C.portes])


def depuis_gdsmap(m):
    """Carte lue dans un .gdsmap."""
    W, H = m["width"], m["height"]; S = W + 1; murs = np.zeros((H, W), bool); sol = np.zeros((H, W), int)
    for i, v in m["walls"]:
        if v: murs[i // S - 1, i % S - 1] = True
    for i, v in m["tiles"]: sol[i // S - 1, i % S - 1] = v
    obj = {g["class"]: g["data"] for g in m["objects"]}
    graines = [(d["x"], d["y"]) for g in m["npcs"] for d in g["data"] if g["class"] == "goon"] if m["npcs"] else []
    graines += [(d["x"], d["y"]) for c in ("player_spawn", "position_marker", *RAMASSE) for d in obj.get(c, [])]
    portes = [(int(d["x"] // 16), int(d["y"] // 16), "h" if d["closedRotation"] in (0, -180, 180) else "v") for c in ("door", "keycard_door") for d in obj.get(c, [])]
    return Carte(murs, sol == 0, obj, graines, portes)


def vignette(m, c, chemin, demi=6):
    """Image du cas, zoom 3 : l'intervalle en jaune, les collisions des deux obstacles en rouge."""
    from PIL import ImageDraw
    from render_map import render, registre
    x, y = int(c["x"] // 16) - demi, int(c["y"] // 16) - demi; im = render(m, registre(), (x, y, x + 2 * demi + 1, y + 2 * demi + 1), tex=textures())
    im = im.resize((im.width * 3, im.height * 3), Image.NEAREST).convert("RGB"); d = ImageDraw.Draw(im); P = lambda u, v: ((u - x * 16) * 3, (v - y * 16) * 3)
    for e in (c["a"], c["b"]):
        cx, cy, w, h, t = e.boite; C, S = math.cos(t), math.sin(t)
        d.polygon([P(cx + i * w / 2 * C - j * h / 2 * S, cy + i * w / 2 * S + j * h / 2 * C) for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))], outline=(255, 50, 50))
    d.line([P(*c["pa"]), P(*c["pb"])], fill=(255, 255, 0), width=4); im.save(chemin)


if __name__ == "__main__":
    sys.path.insert(0, os.path.join(RACINE, "_reference", "tools")); sys.path.insert(0, ICI); sys.dont_write_bytecode = True
    from bitser_py import load_gdsmap
    a = sys.argv[1:]; images = None
    if "--images" in a: k = a.index("--images"); images = a[k + 1]; del a[k:k + 2]
    reste = 0
    for chemin in a or [os.path.join(ICI, "..", "..", "files", "maps", "antidote.gdsmap")]:
        m = load_gdsmap(chemin); cas = depuis_gdsmap(m).cas(); sous = recouvrements({g["class"]: g["data"] for g in m["objects"]}); reste += len(cas) + len(sous)
        ras = bloquants_au_ras({g["class"]: g["data"] for g in m["objects"]}); reste += len(ras)
        print("%s : %d faux passages, %d images sous lesquelles on passe, %d obstacles au ras du sol" % (os.path.basename(chemin), len(cas), len(sous), len(ras)))
        for t in sous: print("   %s vers %.0f,%.0f" % t)
        for n, c in enumerate(cas):
            print("  ", decrire(c))
            if images: vignette(m, c, os.path.join(images, "%s_%03d.png" % (os.path.splitext(os.path.basename(chemin))[0], n)))
    sys.exit(bool(reste))
