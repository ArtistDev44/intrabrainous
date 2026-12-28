"""Petit moteur de construction de cartes .gdsmap : cases, murs, objets, ennemis, lumiere cuite, controles.
Coordonnees : cases de 16 px comptees depuis 0 ; les objets se placent en cases (decimales permises)."""
import contextlib, copy, json, math, os, random, re, sys
import numpy as np
ICI = os.path.dirname(os.path.abspath(__file__)); RACINE = os.path.abspath(os.path.join(ICI, "..", "..", ".."))
REF = os.path.join(RACINE, "_reference"); sys.path.insert(0, os.path.join(REF, "tools")); sys.dont_write_bytecode = True
from bitser_py import load_gdsmap, dump_gdsmap  # noqa: E402,F401
HAUTS = {1, 2, 3, 4, 12, 13, 7}                             # murs qui arretent la lumiere des lampes
VIDE = 0


class Carte:
    def __init__(s, w, h, sol, graine=7):
        s.W, s.H = w, h; s.sol = np.full((h, w), sol, int); s.mur = np.zeros((h, w), int); s.toit = np.zeros((h, w), bool); s.toits = []
        s.obj, s.npc, s.n, s.smi, s.smi_toits, s.lampes, s.obst, s.portes = {}, {}, {}, 0, None, [], [], []; s.rng = random.Random(graine); s.categories = {}; s.morts = []; s.retournees = set(); s.sauts, s.reserves, s.hordes = [], [], []; s.gue = np.zeros((h, w), bool); s.cos, s.sin, s.hypot, s.pi = math.cos, math.sin, math.hypot, math.pi
        s.cat = json.load(open(os.path.join(REF, "cat.json"))); off = lambda n: load_gdsmap(os.path.join(REF, "game_extracted", "maps", n + ".gdsmap"))
        s.base = off("iv2_map0"); s.goon = [g for g in s.base["npcs"] if g["class"] == "goon"][0]["data"][0]
        s.steve = [g for g in off("iv2_map7")["npcs"] if g["class"] == "steve_dummy"][0]["data"][0]
        s.t_lampe = [g for g in s.base["objects"] if g["class"] == "ceiling_lamp"][0]["data"][0]
        s.t_feu = [g for g in off("iv2_prologue_1")["objects"] if g["class"] == "burning_barrel"][0]["data"][0]
        s.dim = {}
        d = os.path.join(REF, "game_extracted", "textures", "spritesheets")
        for f in os.listdir(d):
            if f.endswith(".txt"):
                for m in re.finditer(r"^(\S+) = -?\d+ -?\d+ (\d+) (\d+)", open(os.path.join(d, f), errors="replace").read(), re.M): s.dim.setdefault(m[1], (int(m[2]), int(m[3])))

    @contextlib.contextmanager
    def decale(s, dx, dy):
        """Tout ce qui est pose dans ce bloc glisse de (dx, dy) cases : un lieu ecrit pour une place se reprend ailleurs, coordonnees inchangees."""
        s._glisser(-dx, -dy); yield; s._glisser(dx, dy)

    def _glisser(s, dx, dy):
        """Glisse la carte entiere. Les cases font le tour de la grille : l'aller-retour rend tout a sa place."""
        for g in (s.sol, s.mur, s.toit): g[:] = np.roll(g, (dy, dx), (0, 1))
        px, py = dx * 16, dy * 16
        for d in [d for groupe in (s.obj, s.npc) for l in groupe.values() for d in l] + [l[0] for l in s.lampes]:
            for k in ("x", "initX", "startX"): d.update({k: d[k] + px} if k in d else {})
            for k in ("y", "initY", "startY"): d.update({k: d[k] + py} if k in d else {})
            if "destPos" in d: d["destPos"] = {k: v + {"x": dx, "y": dy}.get(k[-1].lower(), 0) for k, v in d["destPos"].items()}
        s.lampes = [(o, x + px, y + py, *q) for o, x, y, *q in s.lampes]; s.obst = [(x + px, y + py, *q) for x, y, *q in s.obst]
        s.portes = [(x + dx, y + dy, *q) for x, y, *q in s.portes]; s.morts = [(x + dx, y + dy, *q) for x, y, *q in s.morts]
        s.toits = [(a + dx, b + dy, c + dx, d + dy) for a, b, c, d in s.toits]; s.retournees = {(x + dx, y + dy) for x, y in s.retournees}

    # --- cases ---
    def tapis(s, x0, y0, x1, y1, t):
        """Sol de (x0,y0) a (x1,y1) inclus ; t = numero ou liste tiree au sort."""
        for y in range(max(0, y0), min(s.H, y1 + 1)):
            for x in range(max(0, x0), min(s.W, x1 + 1)): s.sol[y, x] = t if isinstance(t, int) else s.rng.choice(t)

    def ligne(s, x0, y0, x1, y1, w): s.mur[min(y0, y1):max(y0, y1) + 1, min(x0, x1):max(x0, x1) + 1] = w

    def cadre(s, x0, y0, x1, y1, w):
        for a in ((x0, y0, x1, y0), (x0, y1, x1, y1), (x0, y0, x0, y1), (x1, y0, x1, y1)): s.ligne(*a, w)

    def piece(s, x0, y0, x1, y1, w, t, toit=True):
        s.tapis(x0, y0, x1, y1, t); s.cadre(x0, y0, x1, y1, w)
        if toit: s.toit[y0:y1 + 1, x0:x1 + 1] = True; s.toits.append((x0, y0, x1, y1))

    def trou(s, x0, y0, x1, y1): s.mur[y0:y1 + 1, x0:x1 + 1] = 0

    def bordures(s):
        """Raccords du jeu entre chaussee, trottoir et terre, releves sur iv2_map9. Le premier numero est celui du cote nord ; l'est, le sud et l'ouest suivent."""
        chaussee, trottoir, terre = (np.isin(s.sol, n) for n in ((13, 14, 15, 1067, 1393, 1394), (1306, 1319), (137,))); libre = s.mur == 0; autre = {}
        for nom, m, voisins in (("chaussee", chaussee, trottoir | terre), ("trottoir", trottoir, chaussee | terre | (s.sol == VIDE)), ("terre", terre, trottoir | chaussee | (s.sol == VIDE))): autre[nom] = (m, voisins & libre)
        n = s.sol.copy()
        for nom, (cote, coin, angle) in {"chaussee": (1098, 1102, 1094), "trottoir": (1311, 1315, 1307), "terre": (142, 146, 138)}.items():
            m, v = autre[nom]; p = np.pad(v, 1); o = lambda dy, dx: p[1 + dy:p.shape[0] - 1 + dy, 1 + dx:p.shape[1] - 1 + dx]
            c = [o(-1, 0), o(0, 1), o(1, 0), o(0, -1)]                                  # nord, est, sud, ouest
            for k, (dy, dx) in enumerate(((-1, -1), (-1, 1), (1, 1), (1, -1))): n[m & o(dy, dx)] = angle + k
            for k in range(4): n[m & c[k]] = cote + k
            for k in range(4): n[m & c[k] & c[(k + 3) % 4]] = coin + k                  # nord-ouest, nord-est, sud-est, sud-ouest
        s.sol = n

    # --- objets ---
    def _id(s, c): s.n[c] = s.n.get(c, 0) + 1; return "%s_u_%d" % (c, s.n[c])

    def brut(s, c, **k):
        s.smi += 1; d = {"id": s._id(c), "SMI": s.smi, "angle": 0, "z": 0}; d.update(k); s.obj.setdefault(c, []).append(d); return d

    def pose(s, quad, x, y, rot=0, cls=None, **k):
        """Objet dont le CENTRE est en (x, y) cases ; rot en quarts de tour (decimales = angle libre)."""
        cls = cls or next((c for c in ("map_obstacle", "map_decor", "map_decal", "map_decor_shadowless") if quad in s.cat[c]), None)
        assert cls and quad in s.cat[cls], (cls, quad)
        d = json.loads(s.cat[cls][quad][0]); d.pop("lightData", None); w, h = d.get("w") or s.dim[quad][0], d.get("h") or s.dim[quad][1]
        d.update(k); d.update(x=x * 16 - w / 2, y=y * 16 - h / 2, angle=rot * math.pi / 2)
        if cls.startswith("map_obstacle") or cls in ("closet", "burning_barrel", "weapons_locker", "vending_machine"): s.obst.append((x * 16, y * 16, w, h, d["angle"], quad))
        return s.brut(cls, **d)

    def coin(s, quad, x, y, rot=0, cls=None, **k):
        """Meme chose, mais (x, y) = coin haut gauche visible : pratique contre un mur."""
        c = cls or next(c for c in ("map_obstacle", "map_decor", "map_decal") if quad in s.cat[c]); d = json.loads(s.cat[c][quad][0])
        w, h = d.get("w") or s.dim[quad][0], d.get("h") or s.dim[quad][1]
        if rot % 2: w, h = h, w
        return s.pose(quad, x + w / 32, y + h / 32, rot, cls, **k)

    def porte(s, x, y, sens="h", quad="Door_wood_1", cle=None, verrou=False, ouvre=90):
        """Porte de 3 cases centree en (x, y). cle = carte d'acces ; verrou = a crocheter ou a enfoncer."""
        if sens == "h": s.trou(x - 1, y, x + 1, y)
        else: s.trou(x, y - 1, x, y + 1)
        c = "keycard_door" if cle else "door"; a = 0 if sens == "h" else -90; px, py = x * 16 + 8, y * 16 + 8
        d = s.brut(c, bashes=0, closedRotation=a, openRotation=a + ouvre, depth=30, doorHealth=250, initX=px, initY=py, x=px, y=py, key=cle or "", lastOpener="", lockBroken=False,
                   lockHealth=100, locked=bool(verrou or cle), moveSpeed=360, opened=False, quad=quad, targetRotation=0, unbreakableWhenLocked=bool(cle), virtualHeight=300, angle=math.radians(a), inUse=False)
        if cle: del d["locked"]                             # absent des portes a carte du jeu : seule la carte compte
        s.portes.append((x, y, sens, cle, verrou)); return d

    def retourner(s, x, y):
        """Passe la charniere de la porte centree en (x, y) de l'autre cote (a droite, ou en haut), comme sur les cartes du jeu.
        Le battant s'ouvre toujours a l'oppose de celui qui pousse : contre un meuble, il peut boucher le passage (audit.battants)."""
        d = next(d for c in ("door", "keycard_door") for d in s.obj.get(c, []) if (d["x"], d["y"]) == (x * 16 + 8, y * 16 + 8)); a, o = {0: (-180, -90), -90: (90, -180)}[d["closedRotation"]]
        d.update(closedRotation=a, openRotation=o, angle=math.radians(a)); s.retournees.add((x, y)); return d

    def zone(s, c, x0, y0, x1, y1, **k):
        k = {"triggered": 0, "oneTime": True, "triggerDay": True, "triggerNight": True, "virtualHeight": 100, **k}
        return s.brut(c, x=x0 * 16, y=y0 * 16, w=(x1 - x0) * 16, h=(y1 - y0) * 16, **k)

    def figer_toits(s):
        """Donne aux toits leurs numeros (SMI) des maintenant : ce qui est ajoute ensuite les suit, sans rien decaler."""
        s.smi_toits = s.smi; s.smi += len(s.toits)

    def son(s, sound, x0, y0, x1, y1, plein=0, portee=0, dedans=False, rythme=None):
        """Zone de son du jeu, muette pour les ennemis (noise = 0). Le son vient du CENTRE du rectangle et ne s'entend que si le joueur est dans le rectangle.
        plein = distance (px) a plein volume, portee = distance ou il s'efface ensuite ; 0 = egal partout. dedans : seulement sous un toit, sinon seulement dehors.
        rythme = (min, max) secondes entre deux lectures, pour un son bref. volume est le niveau de DEPART du fondu, pas la force du son : 0, comme sur les cartes du jeu."""
        d = s.brut("environment_sound_timed" if rythme else "environment_sound", x=x0 * 16, y=y0 * 16, w=(x1 - x0) * 16, h=(y1 - y0) * 16, sound=sound, volume=0, noise=0, enabled=True, roof=True, inverseStop=not dedans,
                   fadeInSpeed=1, fadeOutSpeed=.5, fadeRange=portee, fadeRangeBegin=plein, virtualHeight=100)
        if rythme: d.update(cooldown=list(rythme), delay=rythme[0])
        return d

    # --- lumiere ---
    def lampe(s, x, y, genre="lights_2_cold", R=150, coul=(180, 190, 206), rot=0, force=1.0, clignote=False):
        d = s.pose(quad=genre, x=x, y=y, rot=rot, cls="ceiling_lamp") if genre in s.cat["ceiling_lamp"] else None
        effet = "periodic_flicker" if clignote else ""; c = [int(v * force) for v in coul]
        d.update(enabled=True, health=20, aimable=True, powered=True, enabledDay=True, baseQuad=genre, virtualHeight=200, depth=70); d["z"] = 300; d.pop("effect", None)
        if clignote: d["effect"] = {"id": effet, "color": c + [255], "time": s.rng.uniform(1, 5), "flickers": 0, "flickerStrength": 0}
        d["lightData"] = s._omni(d["id"], x, y, R, 300, c, effet); return d

    def feu(s, x, y, R=110):
        d = s.pose("burning_barrel_%d" % s.rng.randint(1, 6), x, y, cls="burning_barrel"); t = copy.deepcopy(s.t_feu)
        for k in t:
            if k not in ("x", "y", "id", "SMI", "quad", "lightData", "angle", "w", "h"): d[k] = t[k]
        o = t["lightData"]; l = s._omni(d["id"], x, y, R, o.get("casterHeight", 50), o["castColor"], o.get("baseEffect", ""))
        for k, v in o.items(): l.setdefault(k, copy.deepcopy(v) if k != "lightData" else [])
        d["lightData"] = l; return d

    def _omni(s, oid, x, y, R, CH, c, effet):
        px, py = x * 16, y * 16; o = {"casterHeight": CH, "enabled": True, "NLM": True, "castColor": list(c), "origCastColor": list(c), "virtualHeight": 300, "angle": 0, "radius": R, "x": px - R, "y": py - R, "z": 0,
             "id": oid + "_omni_light", "lightIntensity": 1, "baseEffect": effet, "defaultState": True}
        s.lampes.append((o, px, py, R, CH)); return o

    def cuire(s):
        """Lumiere cuite : texel de 4 px, index (tx-1)*(H*4)+ty ; intensite = 32768*(1-d/R), coupee par les murs hauts (courbe relevee sur les cartes du jeu)."""
        haut = np.isin(s.mur, list(HAUTS)); TW, TH = s.W * 4, s.H * 4
        for o, px, py, R, CH in s.lampes:
            x0, x1, y0, y1 = max(0, int((px - R) // 4)), min(TW - 1, int((px + R) // 4)), max(0, int((py - R) // 4)), min(TH - 1, int((py + R) // 4))
            X, Y = np.meshgrid(np.arange(x0, x1 + 1), np.arange(y0, y1 + 1), indexing="ij"); cx, cy = X * 4 + 2, Y * 4 + 2; d = np.hypot(cx - px, cy - py); v = 32768 * (1 - d / R)
            for t in np.linspace(.04, .96, 40):
                gx, gy = np.clip(((px + (cx - px) * t) // 16).astype(int), 0, s.W - 1), np.clip(((py + (cy - py) * t) // 16).astype(int), 0, s.H - 1)
                v = np.where(haut[gy, gx] & ~((gx == cx // 16) & (gy == cy // 16)), 0, v)
            k = v >= 1; ix = (X[k]) * TH + Y[k] + 1; o["lightData"] = np.stack([ix, v[k].astype(int), 0 * ix], 1).ravel().tolist(); o["lightDataLength"] = int(k.sum())
        plein = np.kron((~s.toit & (s.sol != VIDE)).astype(float), np.ones((4, 4))); f = np.kron(1 - .8 * haut, np.ones((4, 4))) * plein; k = 13; c = np.pad(f, k // 2, mode="edge")
        c = np.cumsum(np.cumsum(np.pad(c, ((1, 0), (1, 0))), 0), 1); flou = (c[k:, k:] - c[:-k, k:] - c[k:, :-k] + c[:-k, :-k]) / k ** 2
        v = (np.clip(.35 + .7 * flou, 0, 1) * 52000 * plein).astype(int); X, Y = np.nonzero(v.T); s.env = np.stack([X * TH + Y + 1, v.T[X, Y], 0 * X], 1).ravel().tolist()

    # --- ennemis ---
    def ennemi(s, x, y, cat="normal"):
        d = copy.deepcopy(s.goon); d["weapon"]["uid"] = 100 + s.n.get("goon", 0); s.smi += 1; a = s.rng.randint(-180, 180)
        d.update(id=s._id("goon"), SMI=s.smi, x=x * 16, y=y * 16, startX=x * 16, startY=y * 16, viewAngle=a, startViewAngle=a, relaxedPatrolRoute="", patrolRouteIdx=1, health=75,
                 destPos={"curX": int(x) + 1, "curY": int(y) + 1, "x": int(x) + 1, "y": int(y) + 1, "idx": 0})
        s.categories[d["id"]] = cat; s.npc.setdefault("goon", []).append(d); return d

    def groupe(s, x, y, cats, r=2.2):
        x, y = s.proche(x, y)
        for i, c in enumerate(cats):
            for k in range(400):
                a, q = s.rng.uniform(0, 6.28), s.rng.uniform(.3, r + k / 70); X, Y = x + math.cos(a) * q, y + math.sin(a) * q
                if s.libre(X, Y) and all(math.hypot(X * 16 - n["x"], Y * 16 - n["y"]) > 20 for n in s.npc.get("goon", [])): s.ennemi(X, Y, c); break
            else: raise SystemExit("pas de place pour un groupe en %s,%s" % (x, y))

    def libre(s, x, y, r=9):
        px, py = x * 16, y * 16
        for dx in (-r, 0, r):
            for dy in (-r, 0, r):
                gx, gy = int((px + dx) // 16), int((py + dy) // 16)
                if not (0 <= gx < s.W and 0 <= gy < s.H) or s.mur[gy, gx] or (s.sol[gy, gx] in (VIDE, 1069) and not s.gue[gy, gx]): return False
        return not any(s._dans(o, px, py, r) for o in s.obst)

    def proche(s, x, y, r=9, portee=7):
        """Point libre le plus proche, sans traverser de mur (portee en cases)."""
        for q in np.arange(0, portee, .3):
            for a in np.linspace(0, 6.28, 17):
                X, Y = float(x + math.cos(a) * q), float(y + math.sin(a) * q)
                if s.libre(X, Y, r) and not any(s.mur[int(y + (Y - y) * t), int(x + (X - x) * t)] for t in (.25, .5, .75)): return X, Y
        raise SystemExit("aucune place libre vers %s,%s" % (x, y))

    @staticmethod
    def _dans(o, px, py, r):
        cx, cy, w, h, a, _ = o; dx, dy = px - cx, py - cy; return abs(dx * math.cos(a) + dy * math.sin(a)) < w / 2 + r and abs(-dx * math.sin(a) + dy * math.cos(a)) < h / 2 + r

    def _chevauche(s, x, y, w, h, marge=2):
        for cx, cy, a, b, ang, _ in s.obst:
            if round(ang / (math.pi / 2)) % 2: a, b = b, a
            if abs(cx - x) < (a + w) / 2 + marge and abs(cy - y) < (b + h) / 2 + marge: return True
        return False

    def meubler(s, x0, y0, x1, y1, quads, densite=.7, pas=1):
        """Pose des meubles dos aux murs de la piece (murs compris dans le rectangle), en laissant les portes et leurs abords libres."""
        portes = [((x * 16 + 8), (y * 16 + 8)) for x, y, *_ in s.portes]
        for cote in range(4):
            L = (x1 - x0 - 1) * 16 if cote % 2 == 0 else (y1 - y0 - 1) * 16; t = s.rng.uniform(2, 14)
            while t < L - 12:
                q = s.rng.choice(quads); d = json.loads(next(s.cat[c][q][0] for c in ("map_obstacle", "map_decor", "closet") if q in s.cat[c])); w, h = d.get("w") or s.dim[q][0], d.get("h") or s.dim[q][1]
                if t + w > L: break
                if s.rng.random() > densite: t += w * .7; continue
                u = t + w / 2; v = h / 2 + 3; X, Y, a, b = {0: ((x0 + 1) * 16 + u, (y0 + 1) * 16 + v, w, h), 2: ((x0 + 1) * 16 + u, y1 * 16 - v, w, h), 1: (x1 * 16 - v, (y0 + 1) * 16 + u, h, w), 3: ((x0 + 1) * 16 + v, (y0 + 1) * 16 + u, h, w)}[cote]
                if not any(abs(px - X) < a / 2 + 46 and abs(py - Y) < b / 2 + 46 for px, py in portes) and not s._chevauche(X, Y, a, b): s.pose(q, X / 16, Y / 16, cote, "closet" if q in s.cat["closet"] else None)
                t += w + s.rng.uniform(2, 16) * pas

    def semer(s, quads, x0, y0, x1, y1, n, marge=9, cls=None, eviter=None, tourne=True):
        """Dispersion aleatoire sur les cases libres."""
        fait = 0
        for _ in range(n * 25):
            if fait >= n: break
            x, y = s.rng.uniform(x0, x1), s.rng.uniform(y0, y1)
            if cls == "map_obstacle" and any(abs(px * 16 + 8 - x * 16) < 70 and abs(py * 16 + 8 - y * 16) < 70 for px, py, *_ in s.portes): continue   # jamais devant une porte
            if s.libre(x, y, marge) and not (eviter and eviter(x, y)): s.pose(s.rng.choice(quads), x, y, s.rng.uniform(0, 4) if tourne else 0, cls); fait += 1
        return fait

    # --- rondes et couverts (cartes de la campagne ; sans appel, rien ne change) ---
    def ronde(s, ennemi, arrets, attente=4):
        """Ronde du jeu entre des arrets (x, y, regard en degres), en cases : aller puis retour, avec un regard et une attente a chaque arret.
        Format releve sur iv2_map3 (idlePatrolController.routes) ; index = (y+1)*(W+1)+x+1. L'ennemi est pose sur le premier arret."""
        S = s.W + 1; idx = lambda c: (c[1] + 1) * S + c[0] + 1
        cases = [(int(x), int(y)) for x, y, _ in arrets]; chemins = [[idx(c) for c in s._cases(a, z)] for a, z in zip(cases, cases[1:])]
        nom = "ronde_%d" % (len(getattr(s, "rondes", [])) + 1)
        if not hasattr(s, "rondes"): s.rondes = []
        s.rondes.append({"id": nom, "indexes": [{"index": idx(c), "lookAngle": a, "waitLength": attente, "revLookAngle": a, "revWaitLength": attente} for c, (_, _, a) in zip(cases, arrets)], "paths": chemins})
        x, y = cases[0]; ennemi.update(x=x * 16 + 8, y=y * 16 + 8, startX=x * 16 + 8, startY=y * 16 + 8, viewAngle=arrets[0][2], startViewAngle=arrets[0][2], relaxedPatrolRoute=nom, patrolRouteIdx=1,
                                        destPos={"curX": x + 1, "curY": y + 1, "x": x + 1, "y": y + 1, "idx": 0})
        return nom

    def _cases(s, a, z):
        """Cases (sans la premiere) du plus court chemin a pied de a a z, pas droits ou diagonaux sans couper un angle."""
        libre = lambda x, y: 0 <= x < s.W and 0 <= y < s.H and s.libre(x + .5, y + .5, 7)
        av, file = {a: None}, [a]
        for c in file:
            if c == z: break
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
                n = (c[0] + dx, c[1] + dy)
                if n in av or not libre(*n) or (dx and dy and not (libre(c[0] + dx, c[1]) and libre(c[0], c[1] + dy))): continue
                av[n] = c; file.append(n)
        if z not in av: raise SystemExit("ronde impossible de %s a %s" % (a, z))
        r = [z]
        while av[r[-1]] != a: r.append(av[r[-1]])
        return r[::-1]

    def couvert(s, quad, x, y, rot=0, **k):
        """Obstacle derriere lequel le joueur se met : pose comme un meuble et note dans s.couverts, pour les controles d'espacement."""
        if not hasattr(s, "couverts"): s.couverts = []
        s.couverts.append((x, y)); return s.pose(quad, x, y, rot, "map_obstacle", **k)

    # --- ecriture ---
    def ecrire(s, chemin, **plus):
        # Carte retouchee dans l'editeur (tools/cartes_editeur.py) : la regenerer effacerait le travail du joueur.
        nom = os.path.splitext(os.path.basename(chemin))[0]
        livree = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "files", "maps", nom + ".gdsmap")
        if os.path.abspath(chemin) == os.path.abspath(livree) and os.path.exists(os.path.join(os.path.dirname(os.path.abspath(__file__)), "retouches", nom)):
            raise SystemExit(f"{nom} : retouchee dans l'editeur, non regeneree (temoin map_antidote/retouches/{nom})")
        s.cuire(); m = copy.deepcopy(s.base); S = s.W + 1; idx = lambda x, y: (y + 1) * S + x + 1
        m["tiles"] = [[idx(x, y), int(s.sol[y, x])] for y in range(s.H) for x in range(s.W) if s.sol[y, x] != VIDE]
        m["walls"] = [[idx(x, y), int(s.mur[y, x])] for y in range(s.H) for x in range(s.W) if s.mur[y, x]]
        m.update(width=s.W, height=s.H, objects=[{"class": c, "data": d} for c, d in s.obj.items()], npcs=[{"class": c, "data": d} for c, d in s.npc.items()], vents={"routes": {}, "routeCount": 0}, wires={"meshes": {}})   # sans "routes", le jeu plante au chargement
        m["idlePatrolController"] = {"routes": getattr(s, "rondes", None) or {}}; m["alertPatrolController"] = {"routes": {}}; m["scenes"] = {}
        o = []
        if s.smi_toits is None: s.figer_toits()
        for i, (x0, y0, x1, y1) in enumerate(s.toits):
            o.append({"SMI": s.smi_toits + i + 1, "x": x0 * 16, "y": y0 * 16, "w": (x1 - x0 + 1) * 16, "h": (y1 - y0 + 1) * 16, "virtualHeight": 100, "z": 0, "id": "roof_obstructor_runtime_%d" % (i + 1)})
        m["envLightObstructors"] = [{"class": s.base["envLightObstructors"][0].get("class", "roof_obstructor"), "data": o}]
        e = copy.deepcopy(s.base["envLight"]); e.update(castColor=[38, 40, 56], origCastColor=[38, 40, 56], lightData=s.env, lightDataLength=len(s.env) // 3); m["envLight"] = e
        g = [v for y in range(s.H) for x in range(s.W) for v in (3 if s.toit[y, x] else 9, 0)]; m["soundEffectGrid"] = g[:(s.W * s.H - 1) * 2]
        m["objectIDCounter"] = {"environment_sound_random": 1, "light_switch": 1, **{c: n + 1 for c, n in s.n.items() if c != "goon"}}; m["npcIDCounter"] = {"goon": s.n.get("goon", 0) + 1}; m["savedMapIndex"] = s.smi + 1; m["coverPointCounter"] = 1
        m.update(plus); os.makedirs(os.path.dirname(chemin), exist_ok=True); dump_gdsmap(m, chemin); return m
