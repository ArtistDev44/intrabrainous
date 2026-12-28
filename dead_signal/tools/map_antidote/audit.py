#!/usr/bin/env python3
"""Audit de jouabilite de la carte ANTIDOTE, mesure avec les vraies valeurs du jeu 1.4.12HF3.
Rayon du joueur 15 px, des infectes 12 px ; course 90 px/s ; tir entendu a 700 px ; vue des infectes 420 px sur 120 degres.
Usage : python3 audit.py [--json fichier]      Code de sortie 1 si une regle n'est pas respectee."""
import heapq, json, math, os, re, sys
import numpy as np
from antidote.etages import ARMURERIE, ARRIVEE_EGOUTS, SORTIE_EGOUTS, CAGE, CARTES, EGOUTS_BOITE, ETAGES, SAS, etage_de
from moteur import RACINE
from recit import PENSEES, RADIO, portee
RJ, RI, PAS = 14.0, 11.0, 4                                 # rayons reels 15 et 12 px, moins 1 px : la grille est au pas de 4 px
COURSE, OUIE, VUE = 90.0, 700.0, 420.0
ATTENTE = 60                                                 # px courus avant le premier mot : deux controles de radio.lua, un point de sauvegarde
ESCALADE = {4, 5, 8, 9, 16, 18, 20, 21}                     # murs que le jeu laisse franchir
OPAQUES = {1, 2, 3, 4, 7, 12, 13, 23, 24, 25, 26}
BALLES = {"normal": 3, "sprinter": 2, "tank": 11, "spitter": 3, "screamer": 2, "exploder": 2}   # impacts de P320 (31 degats) pour tuer
LACHE = {"normal": 1.5, "sprinter": .8, "tank": 9, "spitter": 1.75, "screamer": 2.5, "exploder": 2.5}  # munitions lachees en moyenne


def _peindre(b, cx, cy, w, h, a, r):
    """Interdit les centres a moins de r d'un rectangle oriente."""
    H, W = b.shape; c, s = abs(math.cos(a)), abs(math.sin(a)); ex, ey = (c * w + s * h) / 2 + r, (s * w + c * h) / 2 + r
    x0, x1, y0, y1 = max(0, int((cx - ex) // PAS)), min(W, int((cx + ex) // PAS) + 1), max(0, int((cy - ey) // PAS)), min(H, int((cy + ey) // PAS) + 1)
    if x0 >= x1 or y0 >= y1: return
    X, Y = np.meshgrid(np.arange(x0, x1) * PAS + PAS / 2 - cx, np.arange(y0, y1) * PAS + PAS / 2 - cy); c, s = math.cos(a), math.sin(a)
    b[y0:y1, x0:x1] |= np.hypot(np.maximum(abs(X * c + Y * s) - w / 2, 0), np.maximum(abs(Y * c - X * s) - h / 2, 0)) < r


def bandes(m):
    """Regroupe les cases True en bandes horizontales (x0, y, longueur)."""
    for y in range(m.shape[0]):
        x = 0
        while x < m.shape[1]:
            if m[y, x]:
                d = x
                while x < m.shape[1] and m[y, x]: x += 1
                yield d, y, x - d
            else: x += 1


class Terrain:
    def __init__(s, C): s.C = C; s.memo = {}
    def bloque(s, r=RJ, cles=(), crochetage=False, escalade=False, sans=(), vide=True):
        """Grille des centres interdits pour un corps de rayon r. Le moteur n'arrete personne au bord du vide ou de l'eau : vide=False le montre."""
        k = (r, tuple(sorted(cles)), crochetage, escalade, tuple(sans), vide)
        if k in s.memo: return s.memo[k]
        C = s.C; b = np.zeros((C.H * 16 // PAS, C.W * 16 // PAS), bool); m = (C.mur > 0) | (vide & np.isin(C.sol, (0, 1069)) & ~C.gue)
        if escalade: m &= ~np.isin(C.mur, list(ESCALADE))
        for x, y, sens, cle, verrou in C.portes:
            ferme = (cle and cle not in cles) or (verrou and not crochetage); x0, x1, y0, y1 = (x - 1, x + 2, y, y + 1) if sens == "h" else (x, x + 1, y - 1, y + 2); m[y0:y1, x0:x1] = bool(ferme)
        for x, y, l in bandes(m): _peindre(b, (x + l / 2) * 16, y * 16 + 8, l * 16, 16, 0, r)
        for cx, cy, w, h, a, _ in C.obst: _peindre(b, cx, cy, w, h, a, r)
        for x0, y0, x1, y1 in sans: b[int(y0 * 16 / PAS):int(y1 * 16 / PAS), int(x0 * 16 / PAS):int(x1 * 16 / PAS)] = True
        s.memo[k] = b; return b
    def cell(s, x, y): return int(y * 16 // PAS), int(x * 16 // PAS)
    def poser(s, b, x, y, q=8):
        """Centre libre le plus proche de (x, y) cases, a moins de q cellules."""
        j, i = s.cell(x, y); best = None
        for a in range(max(0, j - q), min(b.shape[0], j + q + 1)):
            for c in range(max(0, i - q), min(b.shape[1], i + q + 1)):
                if not b[a, c] and (best is None or math.hypot(a - j, c - i) < best[0]): best = (math.hypot(a - j, c - i), (a, c))
        return best and best[1]
    def atteint(s, b, dep):
        """Tout ce qui est accessible depuis dep, escaliers compris."""
        vu = np.zeros_like(b); d = s.poser(b, *dep); assert d, "depart bouche en %d,%d" % dep; s._inonde(b, vu, d); reste = list(s.C.sauts)
        while True:
            pris = [q for q in reste if (p := s.poser(b, *q[:2], 4)) and vu[p]]; reste = [q for q in reste if q not in pris]
            if not pris: return vu
            for _, _, x, y in pris:
                d = s.poser(b, x, y, 4)
                if d and not vu[d]: s._inonde(b, vu, d)
    def _inonde(s, b, vu, d):
        vu[d] = True; pile = [d]
        while pile:
            j, i = pile.pop(); k = i
            while k > 0 and not b[j, k - 1] and not vu[j, k - 1]: k -= 1; vu[j, k] = True
            l = i
            while l < b.shape[1] - 1 and not b[j, l + 1] and not vu[j, l + 1]: l += 1; vu[j, l] = True
            for a in (j - 1, j + 1):
                if 0 <= a < b.shape[0]:
                    z = np.nonzero(~b[a, k:l + 1] & ~vu[a, k:l + 1])[0]
                    if len(z):
                        for t in np.split(z, np.nonzero(np.diff(z) > 1)[0] + 1): vu[a, k + t[0]] = True; pile.append((a, k + int(t[0])))
    def pres(s, vu, x, y, px=44):
        """Le joueur peut-il toucher (x, y) ? Portee d'interaction du jeu : 50 px, jamais a travers un mur."""
        j, i = s.cell(x, y); q = int(px / PAS); y0, x0 = max(0, j - q), max(0, i - q)
        for a, c in np.argwhere(vu[y0:j + q + 1, x0:i + q + 1]):
            X, Y = (c + x0 + .5) * PAS / 16, (a + y0 + .5) * PAS / 16
            if math.hypot(X - x, Y - y) * 16 <= px:
                t = np.linspace(0, 1, 12); m = s.C.mur[(Y + (y - Y) * t).astype(int), (X + (x - X) * t).astype(int)]
                if not (m[:-1] > 0).any(): return True
        return False
    def chemin(s, b, a, z, marge=True):
        """Plus court chemin (cases) de a a z, qui evite de raser les murs."""
        d, f = s.poser(b, *a, q=14), s.poser(b, *z, q=14)
        if not (d and f): return None
        k = 3; p = np.pad(b, k, constant_values=True); W = p.shape[1]; pres = np.zeros_like(p)       # pres : un obstacle a moins de 2 cellules
        for dy in range(-2, 3):
            for dx in range(-2, 3): pres |= np.roll(p, (dy, dx), (0, 1))
        mur, pres = p.tobytes(), pres.tobytes(); d, (fy, fx) = (d[0] + k) * W + d[1] + k, (f[0] + k, f[1] + k); f = fy * W + fx; h = lambda n: math.hypot(n // W - fy, n % W - fx)
        cout, av, tas, fini = {d: 0.0}, {}, [(h(d), d)], set(); pas = ((W, 0, 0, 1), (-W, 0, 0, 1), (1, 0, 0, 1), (-1, 0, 0, 1), *((y + x, y, x, 1.414) for y in (W, -W) for x in (1, -1)))
        while tas:
            _, n = heapq.heappop(tas)
            if n == f: break
            if n in fini: continue
            fini.add(n); g = cout[n]
            for m, y, x, c in pas:
                m += n
                if mur[m] or (y and (mur[n + y] or mur[n + x])): continue
                t = g + c + (.35 if marge and pres[m] else 0)
                if t < cout.get(m, 1e18): cout[m] = t; av[m] = n; heapq.heappush(tas, (t + h(m), m))
        else: return None
        r = [f]
        while r[-1] != d: r.append(av[r[-1]])
        return [((n % W - k + .5) * PAS / 16, (n // W - k + .5) * PAS / 16) for n in r[::-1]]
    def voit(s, x0, y0, x1, y1):
        """Vue degagee entre deux points (cases) : murs hauts, portes fermees."""
        if not hasattr(s, "op"):
            s.op = np.isin(s.C.mur, list(OPAQUES))
            for x, y, sens, *_ in s.C.portes: s.op[(slice(y, y + 1), slice(x - 1, x + 2)) if sens == "h" else (slice(y - 1, y + 2), slice(x, x + 1))] = True
        n = max(2, int(math.hypot(x1 - x0, y1 - y0) * 3)); t = np.linspace(0, 1, n); return not s.op[(y0 + (y1 - y0) * t).astype(int), (x0 + (x1 - x0) * t).astype(int)].any()


def cles_de(C): return tuple(sorted({p[3] for p in C.portes if p[3]} - {"blindage"}))   # toutes les cartes d'acces ; "blindage" n'est jamais donnee


def battants(T, seuil=.55, q=26):
    """Portes dont le battant ouvert bouche le passage : [(x, y, vers, part du lieu encore accessible)].
    La porte (48 px) s'ouvre a l'oppose de celui qui pousse. On compte ce que le joueur (15 px, rayon reel) atteint derriere elle, a moins de q cases,
    battant ouvert puis sans battant. Au-dessous du seuil, il faudrait refermer la porte derriere soi pour continuer, ou il n'y a meme pas la place de le faire."""
    C = T.C; libre = T.bloque(15.0, cles=cles_de(C), crochetage=True); r = []; H, W = libre.shape; k = 16 // PAS
    for x, y, sens, *_ in C.portes:
        cx, cy = x * 16 + 8, y * 16 + 8; bord = 24 if (x, y) in C.retournees else -24; h = sens == "h"
        for s, vers in ((1, "sud" if h else "est"), (-1, "nord" if h else "ouest")):
            y0, x0 = max(0, (y - q) * k), max(0, (x - q) * k); zone = (slice(y0, min(H, (y + q + 1) * k)), slice(x0, min(W, (x + q + 1) * k))); n = []
            for ouvert in (False, True):
                b = libre.copy()
                if ouvert: _peindre(b, *((cx + bord, cy + 24 * s, 6, 48) if h else (cx + 24 * s, cy - bord, 48, 6)), 0, 15.0)
                b = b[zone]; j, i = cy // PAS - y0, cx // PAS - x0
                if h: b[j - s * 2, max(0, i - 9):i + 10] = True                      # on ne revient pas sur ses pas
                else: b[max(0, j - 9):j + 10, i - s * 2] = True
                pile = sorted((abs(a - j) + abs(c - i), a, c) for a in range(max(0, j - 7), min(b.shape[0], j + 8)) for c in range(max(0, i - 7), min(b.shape[1], i + 8)) if not b[a, c] and ((a - j) if h else (c - i)) * s >= -1)[:1]
                vu = {p[1:] for p in pile}; pile = list(vu)
                while pile:
                    a, c = pile.pop()
                    for p in ((a + 1, c), (a - 1, c), (a, c + 1), (a, c - 1)):
                        if 0 <= p[0] < b.shape[0] and 0 <= p[1] < b.shape[1] and not b[p] and p not in vu: vu.add(p); pile.append(p)
                n.append(len(vu))
            if n[1] < seuil * n[0]: r.append((x, y, vers, round(n[1] / n[0], 2)))
    return r


def longueur(p): return sum(math.hypot(a[0] - b[0], a[1] - b[1]) for a, b in zip(p, p[1:])) * 16


# --- ce que la carte doit etre : PLAN_500.md, contrat des troncons dans antidote/outils.py, des etages dans antidote/etages.py ---
CLASSES = ["normal", "sprinter", "spitter", "screamer", "exploder", "tank"]
# lieu : (infectes prevus, nombre de classes permises dans l'ordre ci-dessus ; la derniere y est nouvelle ou obligatoire)
PLAN = {"depart": (4, 1), "T1": (20, 1), "T2": (20, 2), "T3": (25, 3), "T4": (30, 4), "T5": (40, 5), "T6": (20, 6), "T7": (30, 6), "T8": (40, 6), "etage 0": (16, 2), "etage -1": (26, 4), "etage -2": (36, 6), "etage -3": (44, 6)}
POIDS = {"normal": 1, "sprinter": 1.5, "spitter": 2, "screamer": 2, "exploder": 2.5, "tank": 8}      # danger d'une classe
CALIBRES = {"9x19MM": 1, "12G": 2.5, "5.56x45MM": 1.45, "7.62x51MM": 1.9}                               # degats d'une cartouche, en balles de P320 (31 degats)  ; grenades : comptees 0
def reglage(nom): return float(re.search(r"^\t+%s = ([\d.]+)" % nom, open(os.path.join(RACINE, "dead_signal", "files", "scripts", "config.lua"), encoding="utf-8").read(), re.M)[1])
REVEIL, EVEILLES = reglage("wake"), reglage("awakeMax")      # px, infectes : scripts/far_sleep.lua
RETOUR = reglage("minutes") * 60                              # s : le compte a rebours ne court que sur le retour ; l'aller est libre
PART = .45                                                   # part du temps en course pure, au plus : le reste sert a se battre et a fouiller
dans = lambda r, x, y: r[0] <= x < r[2] + 1 and r[1] <= y < r[3] + 1


def lieu(x, y):
    """A qui appartient ce point (cases) : un troncon, un etage, les egouts, le depart, ou la base (cour K9, armurerie)."""
    from antidote.outils import TRONCONS
    if dans(EGOUTS_BOITE, x, y): return "egouts"
    e = etage_de(x, y)
    return "etage " + ETAGES[e].nom if e is not None else next((n for n, t in TRONCONS.items() if any(dans(z, x, y) for z in t.zones)), "depart" if y > 380 and x < 140 else "base" if x < 137 and y < 180 else "hors des lieux")


def porte_px(x, y, sens): return ((x - 2) * 2, (y - 1) * 2, (x + 3) * 2 - 1, (y + 2) * 2 - 1) if sens == "h" else ((x - 1) * 2, (y - 2) * 2, (x + 2) * 2 - 1, (y + 3) * 2 - 1)


def etapes(C):
    """Buts de la fleche, dans l'ordre : (nom, ce qui le clot dans guide.lua, x, y). Apres l'antidote : le centre de securite de l'armurerie, puis les egouts."""
    pos = lambda d: (d["x"] / 16, d["y"] / 16); cartes = {d["keyID"]: pos(d) for d in C.obj["keycard"]}; st = C.npc["steve_dummy"][0]; r = [("carte " + c, "key = '%s'" % c , *cartes[c]) for c in CARTES if c in cartes]   # de retour au portail sans elle : le monte-charge n'est plus sur le chemin
    r.insert(len(CARTES) - 1, ("antidote", "scene = 'ds_antidote'", *pos(C.obj["objective_pickup"][0])))
    return r + [("securite", "scene = 'ds_securite'", (ARMURERIE[0] + ARMURERIE[2] + 1) / 2, (ARMURERIE[1] + ARMURERIE[3] + 1) / 2), ("Steve", "scene = 'ds_soin'", st["x"] / 16 + 1.5, st["y"] / 16 + .75)]


def grille(C, T=None):
    """Grille de la fleche, au pas de 8 px : ce que le joueur atteint a pied avec toutes les cartes, par tous les etages."""
    T = T or Terrain(C); q = 8 // PAS; b = T.bloque(cles=cles_de(C)); sp = C.obj["player_spawn"][0]; H, W = b.shape[0] // q, b.shape[1] // q; petit = lambda a: a.reshape(H, q, W, q).any((1, 3))
    return petit(~b) & petit(T.atteint(b, (sp["x"] / 16, sp["y"] / 16)))


def cellule(g, x, y): js, is_ = np.nonzero(g); k = int(np.argmin(np.hypot(is_ * 8 + 4 - x, js * 8 + 4 - y))); return int(js[k]), int(is_[k])
def sauts(C, g): return [(cellule(g, a * 16, b * 16), cellule(g, x * 16, y * 16)) for a, b, x, y in C.sauts]

HORS_A = 4                                # cout ajoute par cellule hors de la route A (meme valeur dans files/scripts/guide.lua, guide.OFFA)


def bandes_A():
    """La route A est continue d'un troncon a l'autre : toutes ses bandes et toutes les places K.
    Demi-largeur 10 : chaussee (5) + trottoirs (8) + la marge pour depasser les epaves garees sur la chaussee
    (la ligne libre de conception LIBRE_A passe a 9,7 cases de l.axe) ;
    place d'armes monte a 11,2). Les raccourcis par B restent detectes : B est a 18 cases de A au plus pres
    (T4), sa chaussee a 14 — au-dela du couloir. Une case frontiere entre deux zones est sur A des qu'elle
    est dans la bande de L'UN des troncons."""
    from antidote.outils import TRONCONS, PLACES
    from antidote.terrain import bande
    return [r for t in TRONCONS.values() for r in bande(t.A, 10)] + list(PLACES.values())


def masque_hors_a(g):
    """Cellules de la grille (pas de 8 px) hors de la route A : dans une zone de troncon, mais hors des bandes de A et des places K.
    Meme definition que le controle « la fleche quitte la route A » de la section 10."""
    from antidote.outils import TRONCONS
    H, W = g.shape
    def cellules(rects):
        m = np.zeros((H, W), bool)
        for x0, y0, x1, y1 in rects:                      # case (i+.5)/2 dans [x0, x1+1)  <=>  i dans [ceil(2x0-.5), ceil(2x1+1.5))
            i0, i1 = max(0, math.ceil(2 * x0 - .5)), min(W, math.ceil(2 * x1 + 1.5))
            j0, j1 = max(0, math.ceil(2 * y0 - .5)), min(H, math.ceil(2 * y1 + 1.5))
            if i0 < i1 and j0 < j1: m[j0:j1, i0:i1] = True
        return m
    zones = np.zeros((H, W), bool)
    for t in TRONCONS.values(): zones |= cellules(t.zones)
    return zones & ~cellules(bandes_A())


def fleche(g, depart, but, liens=(), off=b""):
    """Meme calcul que guide.lua (5 tout droit, 7 en diagonale, 4 de plus contre un obstacle, HORS_A de plus hors de la route A, 20 par escalier) : cellules de depart a but."""
    H, W = g.shape; p = np.pad(g, 1); pres = g & ~(p[1:-1, :-2] & p[1:-1, 2:] & p[:-2, 1:-1] & p[2:, 1:-1]); libre, pres = g.tobytes(), pres.tobytes(); vers = {}
    for a, b in liens: vers.setdefault(b[0] * W + b[1], []).append(a[0] * W + a[1])
    d0, fin = but[0] * W + but[1], depart[0] * W + depart[1]; d = {d0: 0}; tas = [(0, d0)]; av = {}; pas = ((1, 5, 0, 0), (-1, 5, 0, 0), (W, 5, 0, 0), (-W, 5, 0, 0), *((y + x, 7, y, x) for y in (W, -W) for x in (1, -1)))
    while tas:
        c, n = heapq.heappop(tas)
        if n == fin: break
        if c > d[n]: continue
        for m in vers.get(n, ()):
            if c + 20 < d.get(m, 1 << 30): d[m] = c + 20; av[m] = n; heapq.heappush(tas, (c + 20, m))
        for v, cout, y, x in pas:
            m = n + v
            if not libre[m] or (y and not (libre[n + y] and libre[n + x])): continue
            t = c + cout + 4 * pres[m] + (HORS_A if off and off[m] else 0)
            if t < d.get(m, 1 << 30): d[m] = t; av[m] = n; heapq.heappush(tas, (t, m))
    else: return []
    r = [fin]
    while r[-1] != d0: r.append(av[r[-1]])
    return [divmod(n, W) for n in r]


def trajet(C, T=None):
    """Ce que montre la fleche, but par but : [(nom, points en cases)] ; aucun point si le but est hors d'atteinte."""
    T = T or Terrain(C); g = grille(C, T); off = masque_hors_a(g).tobytes(); liens = sauts(C, g); sp = C.obj["player_spawn"][0]; p = cellule(g, sp["x"], sp["y"]); cles, r = set(), []
    for nom, _, x, y in etapes(C):
        h = g.copy()
        for px, py, sens, cle, _ in C.portes:
            if cle and cle not in cles: a, b, c, d = porte_px(px, py, sens); h[b:d + 1, a:c + 1] = False
        but = cellule(g, x * 16, y * 16); r.append((nom, [((i + .5) / 2, (j + .5) / 2) for j, i in fleche(h, p, but, liens, off)])); p = but; cles.add(nom[6:] if nom[:6] == "carte " else "")
    return r


def guide_lua(C):
    """Donnees de la fleche : grille praticable au pas de 8 px, portes a carte, escaliers, etapes, cellules hors de la route A (voir files/scripts/guide.lua)."""
    g = grille(C); H, W = g.shape; buts = []
    lignes = ["".join("%x" % int("".join("1" if v else "0" for v in l[i:i + 4]).ljust(4, "0"), 2) for i in range(0, W, 4)) for l in g]
    hors = ["".join("%x" % int("".join("1" if v else "0" for v in l[i:i + 4]).ljust(4, "0"), 2) for i in range(0, W, 4)) for l in masque_hors_a(g)]
    portes = ["{ '%s', %d, %d, %d, %d }" % (cle, *porte_px(x, y, sens)) for x, y, sens, cle, _ in C.portes if cle]; liens = ["{ %d, %d, %d, %d }" % (a[1], a[0], b[1], b[0]) for a, b in sauts(C, g)]
    for _, fin, x, y in etapes(C): cy, cx = cellule(g, x * 16, y * 16); buts.append("{ %s, x = %d, y = %d, cx = %d, cy = %d }" % (fin, x * 16, y * 16, cx, cy))
    return "{\n\t\tw = %d, h = %d, cell = 8,\n\t\tdoors = { %s },\n\t\tlinks = { %s },\n\t\tstages = {\n\t\t\t%s,\n\t\t},\n\t\trows = {\n\t\t\t'%s',\n\t\t},\n\t\toff = {\n\t\t\t'%s',\n\t\t},\n\t}" % (W, H, ", ".join(portes), ", ".join(liens), ",\n\t\t\t".join(buts), "',\n\t\t\t'".join(lignes), "',\n\t\t\t'".join(hors))


def reserves_lua(C):
    """Hordes du retour : salle close et places d'arrivee, en px (voir files/scripts/far_sleep.lua)."""
    return "{\n" + "".join("\t\t{ after = '%s', room = { %d, %d, %d, %d }, spots = {\n%s\t\t} },\n" % (apres, *(v * 16 for v in salle), "".join("\t\t\t%s = { %d, %d },\n" % (i, x * 16, y * 16) for i, (x, y) in places.items())) for apres, salle, places in C.hordes) + "\t}"


def bilan(pb, dire):
    """Problemes ranges par lieu : on voit d'un coup d'oeil quel troncon ou quel etage reprendre."""
    lieux = sorted({l for l, _ in pb})
    for l in lieux: dire("PROBLEME %s :" % l, *("\n   - " + m for k, m in pb if k == l))
    assert not pb, "a reprendre : " + ", ".join("%s (%d)" % (l, sum(k == l for k, _ in pb)) for l in lieux)


def charpente(C, bavard=True):
    """Les deux passages de chaque troncon : chacun praticable seul, de longueur voisine ; du depart a K9 ; aucun trou, aucune porte qui bouche. Rend {troncon: (cases par A, cases par B)}."""
    from antidote.outils import K, PLACES, TRONCONS
    from antidote.terrain import bande
    T = Terrain(C); libre = T.bloque(16.0); pb = []; dire = print if bavard else (lambda *a: None); k = 16 // PAS; r = {}
    def zone(rects):
        m = np.zeros((C.H, C.W), bool)
        for x0, y0, x1, y1 in rects: m[y0:y1 + 1, x0:x1 + 1] = True
        return m
    places = zone(PLACES.values())
    for nom, t in TRONCONS.items():
        a, b = zone(bande(t.A, 8)), zone(bande(t.B, t.demi_b)); tr = zone([(t.traverse - 3, min(p[1] for p in t.A + t.B), t.traverse + 3, max(p[1] for p in t.A + t.B))]) if t.traverse else zone([])
        pts = [*t.A, *t.B]; x0, x1, y0, y1 = (f(p[i] for p in pts) + d for i, f, d in ((0, min, -40), (0, max, 40), (1, min, -40), (1, max, 40))); x0, y0 = max(0, x0), max(0, y0); L = []
        for ferme in (b & ~a | tr & ~a, a & ~b | tr & ~b):                              # par A seul, puis par B seul
            g = (libre | np.kron(ferme & ~places, np.ones((k, k), bool)))[y0 * k:y1 * k, x0 * k:x1 * k]; f = Terrain(C); c = f.chemin(g, *((p[0] - x0, p[1] - y0) for p in (K[t.de], K[t.vers]))); L.append(longueur(c) / 16 if c else None)
        r[nom] = tuple(L); dire("%s K%d > K%d : A %s cases, B %s" % (nom, t.de, t.vers, *("%4d" % v if v else "FERME" for v in L)), "" if None in L else "(%+d %%)" % (100 * L[1] / L[0] - 100))
        if None in L: pb.append((nom, "passage %s ferme" % "AB"[L.index(None)])); continue
        if abs(L[1] / L[0] - 1) > .2: pb.append((nom, "B s'ecarte de A de %d %%, 20 au plus" % (100 * L[1] / L[0] - 100)))
    sp = C.obj["player_spawn"][0]; dep = (sp["x"] / 16, sp["y"] / 16); q = 16 // PAS; vu = T.atteint(T.bloque(cles=cles_de(C), crochetage=True, escalade=True, vide=False), dep).reshape(C.H, q, C.W, q).any((1, 3))
    for n, (x, y) in K.items():
        if not vu[y - 3:y + 4, x - 3:x + 4].any(): pb.append((lieu(x, y), "K%d hors d'atteinte depuis le depart" % n))
    trou = vu & np.isin(C.sol, (0, 1069)) & (C.mur == 0) & ~C.gue; dire("%d cases accessibles" % vu.sum()); vus = set()
    for y, x in np.argwhere(trou):
        if lieu(x, y) not in vus: vus.add(lieu(x, y)); pb.append((lieu(x, y), "trou vers l'exterieur en %d,%d" % (x, y)))
    for x, y, vers, part in battants(T): pb.append((lieu(x, y), "porte %d,%d : ouverte vers %s, il ne reste que %d %% du passage" % (x, y, vers, 100 * part)))
    bilan(pb, dire); return r


# La traversee des egouts doit prendre six a neuf minutes de jeu reel (refonte : plus du double d'infectes qu'avant). Hypotheses : on court (COURSE) ; chaque infecte est abattu,
# ENGAGEMENT s pour le voir et viser puis PAR_BALLE s par balle qu'il encaisse (BALLES) ; on s'arrete BUTIN_S s a chaque corps pour ramasser.
ENGAGEMENT, PAR_BALLE, BUTIN_S, CIBLE_EGOUTS = .8, .35, 3.0, (360, 540)


def temps_egouts(C, T=None):
    """(course, combat, ramassage) en secondes entre l'arrivee dans les egouts et l'escalier de sortie, par le plus court chemin a pied."""
    T = T or Terrain(C); x0, y0, x1, y1 = EGOUTS_BOITE; k = 16 // PAS; b = T.bloque()[y0 * k:(y1 + 1) * k, x0 * k:(x1 + 1) * k]
    sortie = ((SORTIE_EGOUTS[0] + SORTIE_EGOUTS[2]) / 2 - x0, (SORTIE_EGOUTS[1] + SORTIE_EGOUTS[3]) / 2 - y0)
    p = Terrain(C).chemin(b, (ARRIVEE_EGOUTS[0] - x0, ARRIVEE_EGOUTS[1] - y0), sortie)
    assert p, "egouts : la sortie est hors d'atteinte"
    ici = lambda d: lieu(d["x"] / 16, d["y"] / 16) == "egouts"
    combat = sum(ENGAGEMENT + PAR_BALLE * BALLES[C.categories[d["id"]]] for d in C.npc["goon"] if ici(d))
    corps = sum(lieu(x, y) == "egouts" for x, y, _ in C.morts)
    return longueur(p) / COURSE, combat, corps * BUTIN_S


def auditer(C, bavard=True, rythme=True):
    """Leve AssertionError, lieu par lieu, si la carte n'est pas finissable ou s'ecarte du plan ; renvoie les mesures. rythme=False : seulement les acces, plus rapide."""
    from antidote.outils import PLACES, TRONCONS
    from antidote.terrain import bande
    T = Terrain(C); sp = C.obj["player_spawn"][0]; dep = (sp["x"] / 16, sp["y"] / 16); pb = []; dire = print if bavard else (lambda *a: None); mesures = {}
    def ok(c, ou, m): c or pb.append((ou, m))
    pos = lambda d: (d["x"] / 16, d["y"] / 16); ici = lambda d: lieu(*pos(d)); genre = lambda d: C.categories[d["id"]]; TOUT = cles_de(C)
    attente = {i: p for _, _, places in C.hordes for i, p in places.items()}; G = [d for d in C.npc["goon"] if d["id"] not in attente]; en_reserve = [d for d in C.npc["goon"] if d["id"] in attente]
    # 1. les cartes : une par grille, dans l'ordre, chacune a son etage ; sans elle, la suite reste fermee meme en crochetant et en escaladant
    ouvre = lambda cles, x, y: T.pres(T.atteint(T.bloque(cles=cles), dep), x, y); cartes = [d["keyID"] for d in C.obj["keycard"]]; anti = pos(C.obj["objective_pickup"][0])
    ok(sorted(cartes) == sorted(CARTES), "base", "cartes posees : %s ; prevues : %s" % (", ".join(sorted(cartes)), ", ".join(CARTES))); ok(len(C.sauts) >= 2 * len(ETAGES) - 1, "etage 0", "%d liaisons entre etages dans C.sauts" % len(C.sauts))
    if pb: bilan(pb, dire)
    for i, d in enumerate(sorted(C.obj["keycard"], key=lambda d: CARTES.index(d["keyID"]))):
        ou = "base" if i == 0 else "etage " + ETAGES[i - 1].nom; ok(ici(d) == ou, ici(d), "carte %s posee ici, attendue : %s" % (d["keyID"], ou)); ok(ouvre(CARTES[:i], *pos(d)), ou, "carte %s hors d'atteinte avec les cartes deja trouvees" % d["keyID"])
    for cle, r, ou in zip(CARTES, (SAS, *CAGE[1:], ARMURERIE), ("etage 0", "etage -1", "etage -2", "etage -3", "base")):
        q = 16 // PAS; ok(not T.atteint(T.bloque(cles=[c for c in TOUT if c != cle], crochetage=True, escalade=True), dep)[int(r[1] * q):int(r[3] * q), int(r[0] * q):int(r[2] * q)].any(), ou, "ouvert sans la carte " + cle)
    ok(lieu(*anti) == "etage " + ETAGES[-1].nom, lieu(*anti), "l'antidote n'est pas au dernier etage"); ok(ouvre(CARTES[:-1], *anti), "etage " + ETAGES[-1].nom, "antidote hors d'atteinte")
    # 2. chaque corps a du materiel juste a cote (moins de 2 cases)
    butin = [pos(d) for g in ("bandage", "ammo_pickup", "armor", "dropped_weapon", "keycard") for d in C.obj.get(g, [])]
    for x, y, qui in C.morts: ok(any(math.hypot(a + .4 - x, b + .4 - y) < 2.2 for a, b in butin), lieu(x, y), "corps sans materiel en %.0f,%.0f" % (x, y))
    # 3. tout ce qui est pose sert : objets ramassables, infectes joignables ; une horde en reserve est enfermee, et ses places sont a decouvert
    vu = T.atteint(T.bloque(cles=TOUT, crochetage=True, escalade=True), dep); vi = T.atteint(T.bloque(RI, TOUT, True), dep)
    for g in ("bandage", "ammo_pickup", "armor", "keycard", "dropped_weapon"):
        for d in C.obj.get(g, []): ok(T.pres(vu, d["x"] / 16 + .4, d["y"] / 16 + .4), ici(d), "%s hors de portee en %.0f,%.0f" % (g, *pos(d)))
    for d in G: ok(T.pres(vi, *pos(d), 10), ici(d), "infecte bloque en %.0f,%.0f" % pos(d))
    for d in en_reserve: p = attente[d["id"]]; ok(not T.pres(vi, *pos(d), 60), lieu(*p), "horde en reserve joignable avant l'heure"); ok(T.pres(vi, *p, 10), lieu(*p), "place de horde fermee en %.0f,%.0f" % p)
    # 4. impossible de sauter un objectif : sinon la partie ne se termine jamais
    for z in C.obj["generic_trigger"]:
        r = (z["x"] / 16 - .9, z["y"] / 16 - .9, (z["x"] + z["w"]) / 16 + .9, (z["y"] + z["h"]) / 16 + .9); ok(not T.pres(T.atteint(T.bloque(cles=TOUT, crochetage=True, escalade=True, sans=(r,)), dep), *anti), lieu(*pos(z)), "objectif %s evitable" % z["id"])
    # 5. on ne sort pas du decor : ni vide ni eau, meme en escaladant ; et tout ce qu'on atteint en escaladant se quitte a pied
    q = 16 // PAS; case = lambda a: a.reshape(C.H, q, C.W, q).any((1, 3)); marche = case(T.atteint(T.bloque(cles=TOUT, crochetage=True), dep))
    for esc in (False, True):
        f = case(T.atteint(T.bloque(cles=TOUT, crochetage=True, escalade=esc, vide=False), dep)); hors = {lieu(x, y): (int(x), int(y)) for y, x in np.argwhere(f & np.isin(C.sol, (0, 1069)) & (C.mur == 0) & ~C.gue)}
        for l, p in hors.items(): pb.append((l, "le joueur sort du decor%s en %d,%d" % (" en escaladant" if esc else "", *p)))
    coins = {}
    for y, x in np.argwhere(case(vu) & ~marche & (C.mur == 0)):
        if not marche[max(0, y - 1):y + 2, max(0, x - 1):x + 2].any(): coins.setdefault(lieu(x, y), []).append((int(x), int(y)))
    for l, c in coins.items(): ok(len(c) < 12, l, "recoin ou l'on reste coince vers %s" % c[:2])
    # 6. aucune porte n'enferme le joueur une fois ouverte
    for x, y, vers, part in battants(T): pb.append((lieu(x, y), "porte %d,%d : battant ouvert vers le %s, %d %% du passage" % (x, y, vers, 100 * part)))
    # 7. la planque est sure ; l'armurerie est un moment calme
    pr = min(math.hypot(d["x"] - sp["x"], d["y"] - sp["y"]) for d in G); ok(pr >= 400, "depart", "infecte a %d px du depart" % pr); dire("depart : infecte le plus proche a %d px" % pr); ok(not any(dans(ARMURERIE, *pos(d)) for d in G), "base", "infecte dans l'armurerie")
    # 8. difficulte : le nombre et les classes du plan ; une classe n'arrive jamais avant son heure, et le danger moyen ne retombe ni dehors, ni d'un etage au suivant. A chaque lieu K, un soin au calme
    dur = 0; compte = {}; soins = [pos(d) for d in C.obj["bandage"]]
    for nom, (n, classes) in PLAN.items():
        cl = [genre(d) for d in G if ici(d) == nom]; compte[nom] = len(cl); danger = sum(POIDS[v] for v in cl) / max(1, len(cl)); objets = sum(ici(d) == nom for l in C.obj.values() for d in l); dur = 0 if nom == "etage 0" else dur
        dire("%-8s %3d infectes (plan %d), danger moyen %.2f, %4d objets : %s" % (nom, len(cl), n, danger, objets, " ".join("%d %s" % (cl.count(v), v) for v in CLASSES if v in cl)))
        ok(abs(len(cl) - n) <= max(3, .3 * n), nom, "%d infectes au lieu de %d" % (len(cl), n)); ok(not set(cl) - set(CLASSES[:classes]), nom, "classe trop tot : %s" % ", ".join(set(cl) - set(CLASSES[:classes])))
        ok(CLASSES[classes - 1] in cl, nom, "il manque la classe : " + CLASSES[classes - 1]); ok(danger >= .85 * dur, nom, "danger moyen %.2f, moins que le lieu d'avant (%.2f)" % (danger, dur)); ok(objets <= 1100, nom, "%d objets, 1 000 environ au plus" % objets); dur = max(dur, danger)
    for l in sorted({ici(d) for d in G} - set(PLAN)): compte[l] = sum(ici(d) == l for d in G); dire("%-8s %3d infectes" % (l, compte[l])); ok(l in ("base", "egouts"), l, "infectes hors de la carte prevue")
    for k, r in PLACES.items(): calme = [s for s in soins if dans(r, *s) and all(math.dist(s, pos(d)) > 8 for d in G)]; ok(calme, lieu((r[0] + r[2]) / 2, (r[1] + r[3]) / 2), "K%d : pas de soin au calme (8 cases sans infecte)" % k)
    objets = [ici(d)[:5] == "etage" for l in C.obj.values() for d in l]; dehors = objets.count(False); dire("%d objets, dont %d hors des etages" % (len(objets), dehors)); ok(dehors <= 8000, "carte", "%d objets hors des etages, 8 000 au plus" % dehors); mesures.update(lieux=compte, objets=len(objets))
    # 9. dehors, aucune impasse a plus de 30 cases d'un passage ; jamais bien plus d'infectes a portee du joueur que le plafond d'eveilles (d'un etage a l'autre, ils dorment)
    P = np.array([(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t) for n in TRONCONS.values() for axe in (n.A, n.B) for (x0, y0), (x1, y1) in zip(axe, axe[1:]) for t in np.linspace(0, 1, 60)]); vb = T.atteint(T.bloque(), dep); loin = {}
    for j, i in np.argwhere(vb[::8, ::8]):
        l = lieu(i * 2, j * 2)
        if l[0] == "T": loin[l] = max(loin.get(l, (0,)), (float(np.hypot(P[:, 0] - i * 2, P[:, 1] - j * 2).min()), int(i * 2), int(j * 2)))
    for l, (v, x, y) in loin.items(): ok(v <= 30, l, "impasse a %d cases du passage le plus proche, vers %d,%d" % (v, x, y))
    Q = np.array([pos(d) for d in G if etage_de(*pos(d)) is None]); foule, x, y = max((int((np.hypot(Q[:, 0] - x, Q[:, 1] - y) * 16 < REVEIL).sum()), int(x), int(y)) for x, y in P); mesures["foule"] = foule; dire("au plus %d infectes a moins de %d px, vers %d,%d ; %d eveilles au plus" % (foule, REVEIL, x, y, EVEILLES)); ok(foule <= EVEILLES * 1.2, lieu(x, y), "%d infectes a portee : une partie resterait endormie sous les yeux du joueur" % foule)
    course, combat, ramasse = temps_egouts(C, T); total = course + combat + ramasse; mesures["egouts"] = total
    dire("egouts : %d s (course %d, combat %d, ramassage %d), %d cases" % (total, course, combat, ramasse, course * COURSE / 16))
    ok(CIBLE_EGOUTS[0] <= total <= CIBLE_EGOUTS[1], "egouts", "traversee estimee a %d s, visee entre %d et %d" % (total, *CIBLE_EGOUTS))
    # 10. rythme, sur le chemin que montre la fleche : temps, rencontres, munitions, lumiere, paroles
    if rythme and not pb:
        pts, fini = [], False
        for nom, c in trajet(C, T): ok(c, "carte", "la fleche ne trouve pas : " + nom); pts += [(x, y, fini) for x, y in c]; fini = fini or nom == "antidote"
        if pb: bilan(pb, dire)
        km = [0]
        for a, b in zip(pts, pts[1:]): d = math.dist(a[:2], b[:2]); km.append(km[-1] + (d * 16 if d < 2 else COURSE))        # un escalier : une seconde de fondu
        prise = km[next(k for k, p in enumerate(pts) if p[2])]
        t = km[-1] - prise; mesures["aller"], mesures["retour"] = prise / COURSE, t / COURSE
        dire("aller : %d s de course pure, sans limite" % (prise / COURSE)); dire("retour : %d s de course pure sur %d s, %d %%" % (t / COURSE, RETOUR, 100 * t / COURSE / RETOUR)); ok(t / COURSE <= PART * RETOUR, "carte", "%d s de course pour les %d s du retour : %d au plus" % (t / COURSE, RETOUR, PART * RETOUR))
        # la fleche garde la route A, a l'aller comme au retour
        BA = bandes_A(); quitte = {}
        for x, y, ret in pts:
            l = lieu(x, y)
            if l in TRONCONS and not any(dans(r, x, y) for r in BA): quitte.setdefault((l, ret), (x, y))
        for (l, ret), p in quitte.items(): pb.append((l, "la fleche %s quitte la route A vers %d,%d : A est devenue plus longue que B" % ("du retour" if ret else "de l'aller", *p)))
        # rencontres et munitions, lieu par lieu ; au retour, les hordes a leurs places
        vus, balles, stock, pris, lignes = set(), 0.0, 68.0, set(), []; monde = [(d["id"], pos(d), genre(d), False) for d in G] + [(d["id"], attente[d["id"]], genre(d), True) for d in en_reserve]
        for k in range(0, len(pts), 4):
            x, y, ret = pts[k]; l = (lieu(x, y), ret)
            if not lignes or lignes[-1][0] != l: lignes.append([l, km[k], [], balles, stock])
            for i, p, g, horde in monde:
                if i not in vus and (ret or not horde) and math.dist(p, (x, y)) * 16 < VUE and T.voit(x, y, *p): vus.add(i); lignes[-1][2].append(g); balles += BALLES[g]; stock += LACHE[g]
            for d in C.obj["ammo_pickup"] + C.obj["dropped_weapon"]:          # visible a moins de 9 cases du trajet
                if d["id"] not in pris and math.hypot(d["x"] - x * 16, d["y"] - y * 16) < 144 and T.voit(x, y, *pos(d)): pris.add(d["id"]); w = d.get("weapon"); stock += (w["mag"] + d["reserve"]) * CALIBRES.get(w["ammoType"], 0) if w else d["ammoAmount"] * CALIBRES.get(d["ammoID"], 0)
            lignes[-1][3:] = balles, stock
        dire("\n%-15s %6s %-58s %7s %8s" % ("LIEU", "s", "infectes en vue du chemin", "balles", "trouvees"))
        for (l, ret), d, q, b, s in lignes: dire("%-15s %6d %-58s %7d %8d" % (l + (" retour" if ret else ""), d / COURSE, " ".join("%d %s" % (q.count(v), v) for v in CLASSES if v in q), b, s)); ok(s * .7 >= b, l, "munitions trop justes : %d balles utiles pour %d trouvees" % (b, s))
        # Steve a la radio et les scenes : sur le chemin, dans l'ordre ; un appel n'arrive jamais avec un infecte a moins de 180 px
        passe = lambda z, retour, k0: next((k for k in range(k0 + 1, len(pts)) if pts[k][2] == retour and z[0] <= pts[k][0] * 16 <= z[2] and z[1] <= pts[k][1] * 16 <= z[3]), None); k0, k1, dits, zones = -1, -1, [], {}; apres = False
        for appel, (z, retour, repliques) in RADIO.items():
            k = passe([v * 16 for v in z], retour, k0); ok(k is not None, lieu(*z[:2]), "appel %s hors du chemin, ou dans le desordre" % appel)
            if k is None: continue
            k0 = k; x, y, _ = pts[k]; vue = min((math.dist(p, (x, y)) * 16 for _, p, _, horde in monde if (retour or not horde) and T.voit(x, y, *p)), default=9999); ok(vue >= 180, lieu(x, y), "appel %s : infecte en vue a %d px" % (appel, vue)); dits += [(km[k], portee(appel, repliques))] if retour else []
        for z in C.obj["cutscene_trigger"]: zones[z["cutsceneID"]] = (z["x"], z["y"], z["x"] + z["w"], z["y"] + z["h"])
        for cle in PENSEES:                                                # celles d'apres ds_antidote se jouent au retour
            if cle == "ds_antidote": apres = True; dits.append((prise, portee(cle, PENSEES[cle]))); continue
            k = passe(zones[cle], apres, k1) if cle in zones else None; ok(k is not None, lieu(zones[cle][0] / 16, zones[cle][1] / 16) if cle in zones else "carte", "scene %s sans zone, hors du chemin ou dans le desordre" % cle)
            if k is not None: k1 = k; dits += [(km[k], portee(cle, PENSEES[cle]))] if apres else []
        # au retour, tout est dit avant ds_soin : seule cette scene ferme le petit cadre
        k = passe(zones["ds_soin"], True, 0); fin = 0
        for debut, dure in sorted(dits): fin = max(fin, debut) + ATTENTE + dure
        ok(k is not None and fin <= km[k], "depart", "ds_soin hors du chemin, ou coupe les paroles du retour")
        # lumiere : dehors, jamais plus de 12 cases sans lampe sur A. Lisibilite de la route : REMPLIR.md demande
        # « facades en retrait, squares, terrasses, chantiers pour casser l'effet couloir » et des places K
        # « assez d'espace pour se battre » : des facades des deux cotes partout contrediraient ce document.
        # La regle devient : un mur a moins de 18 cases d'AU MOINS un cote sur 70 % des points de rue (hors
        # places K, arenes ouvertes voulues) ; le taux « deux cotes » reste imprime a titre indicatif.
        L = np.array([pos(d) for g in ("ceiling_lamp", "burning_barrel") for d in C.obj[g]]); ombre = {}; plein = C.mur > 0; borde, borde2 = [], []
        for px, py, sens, *_ in C.portes: plein[(slice(py, py + 1), slice(px - 1, px + 2)) if sens == "h" else (slice(py - 1, py + 2), slice(px, px + 1))] = True
        mur_vers = lambda x, y, dx, dy: any(plein[min(C.H - 1, max(0, int(y + dy * k))), min(C.W - 1, max(0, int(x + dx * k)))] for k in range(1, 19))
        for x, y, ret in pts[::6]:
            l = lieu(x, y)
            if ret or l[:5] == "etage": continue
            ombre[l] = max(ombre.get(l, (0,)), (float(np.hypot(L[:, 0] - x, L[:, 1] - y).min()), int(x), int(y)))
            if l in ("T1", "T2", "T3", "T4", "T5") and not any(dans(r, x, y) for r in PLACES.values()):
                cotes = (mur_vers(x, y, 0, 1), mur_vers(x, y, 0, -1), mur_vers(x, y, 1, 0), mur_vers(x, y, -1, 0))
                borde.append(any(cotes)); borde2.append((cotes[0] and cotes[1]) or (cotes[2] and cotes[3]))
        for l, (v, x, y) in ombre.items(): ok(v <= 12, l, "chemin sombre : %d cases sans lumiere vers %d,%d" % (v, x, y))
        ok(sum(borde) >= .7 * len(borde), "carte", "rue sans aucun mur proche sur %d %% de la ville" % (100 - 100 * sum(borde) / len(borde)))
        dire("facades des deux cotes sur %d %% des points de rue (informatif, hors places K)" % (100 * sum(borde2) // max(1, len(borde2)))); mesures.update(rencontres=len(vus), balles=balles, stock=stock, ombre_max=max(v[0] for v in ombre.values()))
    # 12. aucun faux passage : un intervalle visible entre deux obstacles que le joueur ne peut pas franchir (passages.py)
    if rythme:
        from passages import decrire, depuis_generateur, recouvrements
        for t, x, y in recouvrements(C.obj): pb.append((lieu(x, y), t))
        for c in depuis_generateur(C).cas(): pb.append((lieu(c["x"] / 16, c["y"] / 16), "faux passage, " + decrire(c)))
    # 11. ce qu'un tir attire
    app = sorted((sum(math.hypot(a["x"] - b["x"], a["y"] - b["y"]) < OUIE and etage_de(*pos(a)) == etage_de(*pos(b)) for b in G), ici(a)) for a in G); mesures["appel_max"] = app[-1][0]; dire("\nun tir attire au plus %d infectes (%s), %d en general" % (*app[-1], app[len(app) // 2][0]))
    dire("%d corps, %d objets a prendre ; %d infectes et %d en reserve" % (len(C.morts), len(butin), len(G), len(en_reserve)), {v: list(C.categories.values()).count(v) for v in CLASSES})
    bilan(pb, dire); return mesures


if __name__ == "__main__":
    sys.dont_write_bytecode = True; from carte_antidote import C as CARTE
    try: m = auditer(CARTE)
    except AssertionError as e: print(e, file=sys.stderr); sys.exit(1)
    if "--json" in sys.argv: json.dump(m, open(sys.argv[sys.argv.index("--json") + 1], "w"), indent=1)
