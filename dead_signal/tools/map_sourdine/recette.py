#!/usr/bin/env python3
"""Hors jeu : la MEME recette que files/scripts/sourdine_carte.lua, pour controler les routes et rendre des images.

    python3 recette.py <nom> [--image sortie.png [--lumiere]] [--equivalence] [--gdsmap sortie.gdsmap]

<nom> : une recette files/scripts/sourdine_recette_<nom>.lua. La recette est lue par LuaJIT (recette.lua) : elle n'est
ecrite qu'une fois. La transformation, elle, est refaite ici : toute modification de sourdine_carte.lua se reporte ici
(--equivalence et tools/tests/ds_test_sourdine_recette.py comparent les deux). Coordonnees : voir l'en-tete du module.
L'image contient les textures du jeu : elle ne se redistribue pas (diagnostics/ ou hors du depot)."""
import copy, json, math, os, re, shutil, subprocess, sys, tempfile, zlib
sys.dont_write_bytecode = True
ICI = os.path.dirname(os.path.abspath(__file__))
DS = os.path.abspath(os.path.join(ICI, "..", ".."))
RACINE = os.path.dirname(DS)
CARTES = os.path.join(RACINE, "_reference", "game_extracted", "maps")
# Dossiers ou chercher une source dont le nom contient un slash (chemin complet, ex. une carte de
# DLC) : le fichier y est cherche par son nom de fichier (<derniere composante>.gdsmap). La copie de
# travail de iv1_5 (DLC iv1_campaign_remaster) vit dans diagnostics/quarantaine_refonte/ — _reference/
# reste en lecture seule, rien n'y est copie.
SOURCES = [CARTES, os.path.join(RACINE, "diagnostics", "quarantaine_refonte")]
for _p in (os.path.join(RACINE, "_reference", "tools"), os.path.join(DS, "tools", "map_antidote")):
    if _p not in sys.path: sys.path.append(_p)
import bitser_py  # noqa: E402

COUCHES = ("tiles", "walls", "roofs")
OBJECTIFS = {"extraction_area", "extraction_area_npc", "cutscene_activator", "objective", "cutscene_trigger", "scene_trigger", "dialogue_trigger"}
EXCLUS = {"player_spawn", "npc_spawn", "objective", "keycard", "keycard_pickup", "cutscene_activator", "position_marker",
          "extraction_area", "extraction_area_npc", "house_polygon_area"}


def luajit():
    for c in (os.environ.get("LUAJIT"), os.path.join(RACINE, "_reference", "luajit-src", "src", "luajit"), shutil.which("luajit")):
        if c and os.access(c, os.X_OK): return c
    raise SystemExit("LuaJIT introuvable (variable LUAJIT)")


def _pont(*args):
    return subprocess.run([luajit(), os.path.join(ICI, "recette.lua"), *args], check=True, capture_output=True, text=True).stdout


def module_de(nom):
    """Nom court, nom du module, ou chemin d'un fichier .lua."""
    if "/" in nom: return nom
    if os.path.isfile(os.path.join(DS, "files", "scripts", nom + ".lua")): return nom
    return "sourdine_recette_" + nom


def charger_recette(nom):
    return json.loads(_pont("json", module_de(nom)))


def chemin_source(nom):
    """Le .gdsmap d'une source, comme lireJeu (sourdine_carte.lua) : un nom simple dans maps/,
    ou un chemin complet avec slash cherche par nom de fichier dans les dossiers SOURCES."""
    if "/" in nom:
        fichier = nom.rsplit("/", 1)[-1] + ".gdsmap"
        for racine in SOURCES:
            candidate = os.path.join(racine, fichier)
            if os.path.isfile(candidate): return candidate
        raise AssertionError("carte source introuvable : " + nom + ".gdsmap")
    assert re.fullmatch(r"\w+", nom), nom
    return os.path.join(CARTES, nom + ".gdsmap")


def lire_jeu(nom):
    return bitser_py.load_gdsmap(chemin_source(nom))


# ---------------------------------------------------------------- petits outils (memes noms qu'en Lua)
def L(v):
    """Une table Lua vide se lit {} : en faire une liste."""
    return v if v else []


def case(i, W):
    x = i % (W + 1)
    return x - 1, (i - x) // (W + 1) - 1


def indice(x, y, W):
    return (y + 1) * (W + 1) + x + 1


def dans(r, x, y):
    return r[0] <= x < r[2] and r[1] <= y < r[3]


def est_porte(classe):
    return "door" in classe and "garage" not in classe


def centre(classe, d):
    if est_porte(classe): return d["x"], d["y"]
    if d.get("radius") and d.get("castColor"): return d["x"] + d["radius"], d["y"] + d["radius"]
    return d["x"] + d.get("w", 0) / 2, d["y"] + d.get("h", 0) / 2


def objet_dans(r, classe, d):
    x, y = centre(classe, d)
    return dans(r, x / 16, y / 16)


def lumiere_de(d):
    l = d.get("lightData")
    if isinstance(l, dict) and l.get("castColor"): return l
    if l is not None and d.get("castColor"): return d
    return None


def texels(t, H, out, nW, nH, dx, dy, garde=None):
    th, nth, ntw = H * 4, nH * 4, nW * 4
    for k in range(0, len(t), 3):
        tx, ty = divmod(t[k] - 1, th)
        if garde is None or garde(tx // 4, ty // 4):
            a, b = tx + dx * 4, ty + dy * 4
            if 0 <= a < ntw and 0 <= b < nth: out += (a * nth + b + 1, t[k + 1], t[k + 2])
    return out


def poser_lumiere(l, t):
    l["lightData"] = t
    if "lightDataLength" in l: l["lightDataLength"] = len(t) // 3


def glisser(t, champs, d):
    for k in champs:
        if isinstance(t.get(k), (int, float)) and not isinstance(t.get(k), bool): t[k] += d


def deplacer(d, dx, dy, H, nW, nH):
    glisser(d, ("x", "initX", "startX"), dx * 16); glisser(d, ("y", "initY", "startY"), dy * 16)
    for p in L(d.get("polyPoints")): p[0] += dx * 16; p[1] += dy * 16
    if d.get("destPos"): glisser(d["destPos"], ("x", "curX"), dx); glisser(d["destPos"], ("y", "curY"), dy)
    l = lumiere_de(d)
    if l is not None:
        if l is not d: glisser(l, ("x", "initX", "startX"), dx * 16); glisser(l, ("y", "initY", "startY"), dy * 16)
        poser_lumiere(l, texels(L(l["lightData"]), H, [], nW, nH, dx, dy))


def groupe(liste, classe):
    for g in liste:
        if g["class"] == classe: return g
    g = {"class": classe, "data": []}; liste.append(g); return g


def filtrer(liste, jeter):
    r = []
    for g in L(liste):
        data = [d for d in g["data"] if not jeter(g["class"], d)]
        if data: r.append({"class": g["class"], "data": data})
    return r


def chaque_objet(m):
    for nom in ("objects", "npcs", "envLightObstructors"):
        for g in L(m.get(nom)):
            for d in g["data"]: yield g["class"], d


class Etat:
    def __init__(s, m, lire):
        s.m, s.lire, s.suivant, s.smi = m, lire, {}, 0
        for nom in COUCHES: setattr(s, nom, {i: v for i, v in L(m.get(nom))})

    def numeroter(s, classe):
        m = s.m
        if classe not in s.suivant:
            n = m["objectIDCounter"].get(classe, 0)
            for c, d in chaque_objet(m):
                if c == classe and d.get("id"):
                    f = re.search(r"_(\d+)$", d["id"]); n = max(n, int(f[1]) if f else 0)
            s.suivant[classe] = n
        n = s.suivant[classe] = s.suivant[classe] + 1
        s.smi += 1
        obstructeur = classe == "roof_obstructor"
        if not obstructeur: m["objectIDCounter"][classe] = n
        return classe + ("_runtime_" if obstructeur else "_u_") + str(n), s.smi


def cadrer(e, nW, nH, dx, dy, fond):
    m = e.m; W, H = m["width"], m["height"]
    assert dx >= 0 and dy >= 0 and nW >= W + dx and nH >= H + dy, "on ne sait qu'agrandir"
    if (nW, nH, dx, dy) == (W, H, 0, 0): return

    def reindexer(i):
        x, y = case(i, W); return indice(x + dx, y + dy, nW)

    for nom in COUCHES: setattr(e, nom, {reindexer(i): v for i, v in getattr(e, nom).items()})
    ancien, n = m["soundEffectGrid"], nW * nH - 1
    son = ancien[2 * (W + 2) - 2:2 * (W + 2)] * n
    for i in range(1, len(ancien) // 2 + 1):
        x, y = case(i, W)
        if x >= 0 and y >= 0:
            j = indice(x + dx, y + dy, nW)
            if j <= n: son[2 * j - 2:2 * j] = ancien[2 * i - 2:2 * i]
    m["soundEffectGrid"] = son
    ciel = texels(m["envLight"]["lightData"], H, [], nW, nH, dx, dy)
    if fond:
        for tx in range(nW * 4):
            for ty in range(nH * 4):
                x, y = tx / 4 - dx, ty / 4 - dy
                if x < 0 or x >= W or y < 0 or y >= H: ciel += (tx * nH * 4 + ty + 1, fond, 0)
    poser_lumiere(m["envLight"], ciel)
    for _, d in chaque_objet(m):
        deplacer(d, dx, dy, H, nW, nH)
        if d.get("waterable"): d["waterable"] = [reindexer(i) for i in d["waterable"]]
    for nom in ("idlePatrolController", "alertPatrolController"):
        for route in L((m.get(nom) or {}).get("routes")):
            for p in L(route.get("indexes")): p["index"] = reindexer(p["index"])
            if route.get("paths"): route["paths"] = [[reindexer(i) for i in L(c)] for c in route["paths"]]
    for route in L((m.get("vents") or {}).get("routes")): route["indexes"] = [reindexer(i) for i in route["indexes"]]
    for maille in L((m.get("wires") or {}).get("meshes")):
        for fil in maille["wires"]:
            for p in fil["points"]: p[0] += dx * 16; p[1] += dy * 16
    if (m.get("camera") or {}).get("x") is not None: m["camera"]["x"] += dx * 16; m["camera"]["y"] += dy * 16
    vus = set()

    def positions(t):
        if not isinstance(t, (dict, list)) or id(t) in vus: return
        vus.add(id(t))
        for k, v in (t.items() if isinstance(t, dict) else enumerate(t)):
            if k == "pos" and isinstance(v, list) and v and isinstance(v[0], (int, float)): v[0] += dx * 16; v[1] += dy * 16
            else: positions(v)
    positions(m.get("cutscenes"))
    m["width"], m["height"] = nW, nH


def referencer(t, neufs, connus):
    retirer = []
    for k, v in (list(t.items()) if isinstance(t, dict) else list(enumerate(t))):
        if isinstance(v, (dict, list)): referencer(v, neufs, connus)
        elif isinstance(v, str) and k != "id":
            if v in neufs: t[k] = neufs[v]
            elif v in connus:
                if isinstance(t, list): retirer.append(k)
                elif k == "lastOpener": t[k] = ""
                else: del t[k]
        elif isinstance(v, str) and v.endswith("_omni_light") and v[:-11] in neufs:
            t[k] = neufs[v[:-11]] + "_omni_light"
    for i in reversed(retirer): del t[i]


def enlever(m, jeter):
    jetes = set()

    def noter(c, d):
        if not jeter(c, d): return False
        if d.get("id"): jetes.add(d["id"])
        return True
    m["objects"] = filtrer(m["objects"], noter); m["npcs"] = filtrer(m["npcs"], noter)
    m["objects"] = filtrer(m["objects"], lambda c, d: d.get("interactObjectID") in jetes)
    for _, d in chaque_objet(m): referencer(d, {}, jetes)


# ---------------------------------------------------------------- les etapes
def vider(e, a):
    m = e.m
    if a.get("ennemis"): m["npcs"] = []
    if a.get("objectifs"):
        for k in ("cutscenes", "scenes", "objectiveData", "dialogueData", "talkTextData"): m[k] = {}
    m["objects"] = filtrer(m["objects"], lambda c, d: bool(
        (a.get("ennemis") and c == "npc_spawn") or (a.get("objectifs") and c in OBJECTIFS)
        or (a.get("declencheurs") and ("trigger" in c or c == "house_polygon_area"))))


def retirer(e, a):
    r, seulement = a[1], a.get("classes")

    def jeter(c, d):
        if seulement is not None:
            if c not in seulement: return False
        elif c == "player_spawn": return False
        return objet_dans(r, c, d)
    enlever(e.m, jeter)


def peindre(couche):
    def f(e, a):
        r, v, t, m = a[1], a[2], getattr(e, couche), e.m
        for y in range(max(0, r[1]), min(m["height"], r[3])):
            for x in range(max(0, r[0]), min(m["width"], r[2])):
                if v: t[indice(x, y, m["width"])] = v
                else: t.pop(indice(x, y, m["width"]), None)
    return f


def ceindre(e, a):
    r, v, m = a[1], a[2], e.m
    W, H = m["width"], m["height"]
    for y in range(max(0, r[1]), min(H, r[3])):
        for x in range(max(0, r[0]), min(W, r[2])):
            i = indice(x, y, W)
            if e.tiles.get(i) or e.walls.get(i): continue
            if any(0 <= x + dx < W and 0 <= y + dy < H and e.tiles.get(indice(x + dx, y + dy, W), 0) for dy in (-1, 0, 1) for dx in (-1, 0, 1)):
                e.walls[i] = v


def lumiere(e, a):
    r, v, m = a[1], a[2], e.m
    th = m["height"] * 4
    rect = (max(0, r[0]), max(0, r[1]), min(m["width"], r[2]), min(m["height"], r[3]))
    ciel = texels(m["envLight"]["lightData"], m["height"], [], m["width"], m["height"], 0, 0, lambda x, y: not dans(rect, x, y))
    if v:
        for tx in range(rect[0] * 4, rect[2] * 4):
            for ty in range(rect[1] * 4, rect[3] * 4): ciel += (tx * th + ty + 1, v, 0)
    poser_lumiere(m["envLight"], ciel)


def porte(e, a):
    m, x, y = e.m, a[1], a[2]
    h = a.get("sens", "h") == "h"
    for k in (-1, 0, 1): e.walls.pop(indice(x + k if h else x, y if h else y + k, m["width"]), None)
    cle = a.get("cle")
    classe = "keycard_door" if cle else "door"
    ang = 0 if h else -90
    px, py = x * 16 + 8, y * 16 + 8
    ident, smi = e.numeroter(classe)
    d = dict(id=ident, SMI=smi, z=0, angle=ang * math.pi / 180, bashes=0, closedRotation=ang, openRotation=ang + a.get("ouvre", 90),
             depth=30, doorHealth=250, initX=px, initY=py, x=px, y=py, key=cle or "", lastOpener="", lockBroken=False, lockHealth=100,
             moveSpeed=360, opened=False, quad=a.get("quad", "Door_wood_1"), targetRotation=0, unbreakableWhenLocked=bool(cle),
             virtualHeight=300, inUse=False)
    if not cle: d["locked"] = bool(a.get("verrou"))
    groupe(m["objects"], classe)["data"].append(d)


def verrou(e, a):
    for c, d in chaque_objet(e.m):
        if c == "door" and objet_dans(a[1], c, d):
            d["locked"] = bool(a[2])
            if a[2]: d["unbreakableWhenLocked"] = d["noLockpicking"] = True


def depart(e, a):
    for g in e.m["objects"]:
        if g["class"] == "player_spawn":
            d = g["data"][0]; d["x"], d["y"] = a[1] * 16, a[2] * 16
            if a.get("angle") is not None: d["startAngle"] = a["angle"]
            return
    raise AssertionError("la carte n'a pas de point de depart")


def objet(e, a):
    m, classe = e.m, a["classe"]
    source = e.lire(a["de"]) if a.get("de") else m
    modele = voisin = None
    for g in source["objects"]:
        if g["class"] == classe:
            for d in g["data"]:
                voisin = voisin or d
                if d.get("quad") == a.get("quad"): modele = d; break
        if modele: break
    modele = modele or voisin
    assert modele, "aucun modele de classe %s" % classe
    d = copy.deepcopy(modele)
    # comme en Lua (e.w or d.w) : 0 est vrai en Lua, il faut donc tester None et non la verite
    w = a["w"] if a.get("w") is not None else d.get("w")
    h = a["h"] if a.get("h") is not None else d.get("h")
    assert w is not None and h is not None, "w et h obligatoires pour %s" % a.get("quad")
    if "w" in d: d["w"], d["h"] = w, h
    x = a["x"] if a.get("x") is not None else a.get(1)
    y = a["y"] if a.get("y") is not None else a.get(2)
    px, py = x * 16 - w / 2, y * 16 - h / 2
    deplacer(d, math.floor((px - d["x"]) / 16), math.floor((py - d["y"]) / 16), source["height"], m["width"], m["height"])
    d["x"], d["y"] = px, py
    if a.get("quad"): d["quad"] = a["quad"]
    d["angle"] = (a.get("angle") or 0) * math.pi / 180
    if a.get("depth") is not None: d["depth"] = a["depth"]
    d.pop("interactionObject", None); d.pop("lamps", None)
    if a.get("id") is not None:
        # identifiant impose (comme en Lua) : collision refusee, compteurs alignes
        ident = a["id"]
        for _, o in chaque_objet(m):
            assert o.get("id") != ident, "identifiant deja pris : %s" % ident
        if classe not in e.suivant:
            n = m["objectIDCounter"].get(classe, 0)
            for c, o in chaque_objet(m):
                if c == classe and o.get("id"):
                    f = re.search(r"_(\d+)$", o["id"]); n = max(n, int(f[1]) if f else 0)
            e.suivant[classe] = n
        f = re.search(r"_(\d+)$", ident)
        n = int(f[1]) if f else 0
        e.suivant[classe] = max(e.suivant[classe], n)
        if classe != "roof_obstructor":
            m["objectIDCounter"][classe] = max(m["objectIDCounter"].get(classe, 0), n)
        e.smi += 1
        ident, smi = ident, e.smi
    else:
        ident, smi = e.numeroter(classe)
    d["id"], d["SMI"] = ident, smi
    l = lumiere_de(d)
    if l is not None and l is not d: l["id"] = d["id"] + "_omni_light"; l.pop("interactionObject", None)
    groupe(m["objects"], classe)["data"].append(d)


def greffer(e, a):
    m = e.m
    src = e.lire(a[1])
    b, (ox, oy) = a[2], a[3]
    dx, dy = ox - b[0], oy - b[1]
    r = (ox, oy, ox + b[2] - b[0], oy + b[3] - b[1])
    W, H, sW = m["width"], m["height"], src["width"]
    assert b[0] >= 0 and b[1] >= 0 and b[2] <= sW and b[3] <= src["height"], "boite hors de " + a[1]
    assert r[0] >= 0 and r[1] >= 0 and r[2] <= W and r[3] <= H, "greffe hors de la carte"
    for nom in COUCHES:
        t = getattr(e, nom)
        for y in range(r[1], r[3]):
            for x in range(r[0], r[2]): t.pop(indice(x, y, W), None)
        for i, v in L(src.get(nom)):
            x, y = case(i, sW)
            if dans(b, x, y): t[indice(x + dx, y + dy, W)] = v
    son, autre = m["soundEffectGrid"], src["soundEffectGrid"]
    for y in range(b[1], b[3]):
        for x in range(b[0], b[2]):
            i, j = indice(x, y, sW), indice(x + dx, y + dy, W)
            if 2 * i <= len(autre) and 2 * j <= len(son): son[2 * j - 2:2 * j] = autre[2 * i - 2:2 * i]
    ciel = texels(m["envLight"]["lightData"], H, [], W, H, 0, 0, lambda x, y: not dans(r, x, y))
    texels(src["envLight"]["lightData"], src["height"], ciel, W, H, dx, dy, lambda x, y: dans(b, x, y))
    poser_lumiere(m["envLight"], ciel)

    def dedans(c, d): return c != "player_spawn" and objet_dans(r, c, d)
    enlever(m, dedans)
    m["envLightObstructors"] = filtrer(m.get("envLightObstructors"), lambda c, d: d["x"] >= r[0] * 16 and d["y"] >= r[1] * 16
                                       and d["x"] + d["w"] <= r[2] * 16 and d["y"] + d["h"] <= r[3] * 16)
    sauf = set(L(a.get("sauf")))
    connus = {d["id"] for _, d in chaque_objet(src) if d.get("id")}
    neufs, copies = {}, []
    for g in src["objects"]:
        classe = g["class"]
        if (classe in EXCLUS or classe in sauf or "trigger" in classe
                or (not a.get("sons") and "sound" in classe and classe != "invisible_wall_sightblock")): continue
        nouvelle = "door" if classe == "hideout_door" else classe
        for d in g["data"]:
            if objet_dans(b, classe, d):
                c = copy.deepcopy(d)
                ident, smi = e.numeroter(nouvelle)
                neufs[d["id"]] = ident; c["id"], c["SMI"] = ident, smi
                if est_porte(classe): c["locked"] = False
                copies.append((nouvelle, c))
    for g in L(src.get("envLightObstructors")):
        for d in g["data"]:
            x0, y0 = max(d["x"], b[0] * 16), max(d["y"], b[1] * 16)
            x1, y1 = min(d["x"] + d["w"], b[2] * 16), min(d["y"] + d["h"], b[3] * 16)
            if x1 > x0 and y1 > y0:
                c = copy.deepcopy(d)
                c["id"], c["SMI"] = e.numeroter(g["class"])
                c["x"], c["y"], c["w"], c["h"] = x0 + dx * 16, y0 + dy * 16, x1 - x0, y1 - y0
                groupe(m["envLightObstructors"], g["class"])["data"].append(c)
    conduits = {}
    for n, route in enumerate(L((src.get("vents") or {}).get("routes")), 1):
        indexes, entier = [], True
        for i in route["indexes"]:
            x, y = case(i, sW); entier = entier and dans(b, x, y); indexes.append(indice(x + dx, y + dy, W))
        if entier:
            vents = m.get("vents") or {}; m["vents"] = vents
            routes = L(vents.get("routes")); vents["routes"] = routes
            c = copy.deepcopy(route); c["indexes"] = indexes
            numero = len(routes) + 1
            if c.get("index"): c["index"] = numero
            routes.append(c); vents["routeCount"] = numero; conduits[n] = numero
    for classe, c in copies:
        deplacer(c, dx, dy, src["height"], W, H)
        if c.get("waterable"):
            c["waterable"] = [indice(x + dx, y + dy, W) for x, y in (case(i, sW) for i in c["waterable"]) if dans(b, x, y)]
        if c.get("ventShaft"):
            if c["ventShaft"] in conduits: c["ventShaft"] = conduits[c["ventShaft"]]
            else: del c["ventShaft"]
        referencer(c, neufs, connus)
        if not (classe == "vent_entry" and not c.get("ventShaft")): groupe(m["objects"], classe)["data"].append(c)
    for maille in L((src.get("wires") or {}).get("meshes")):
        fils = []
        for fil in maille["wires"]:
            if all(dans(b, p[0] / 16, p[1] / 16) for p in fil["points"]):
                c = copy.deepcopy(fil)
                for p in c["points"]: p[0] += dx * 16; p[1] += dy * 16
                fils.append(c)
        if fils:
            wires = m.get("wires") or {}; m["wires"] = wires
            meshes = L(wires.get("meshes")); wires["meshes"] = meshes
            meshes.append(dict(maille, wires=fils))


ETAPES = dict(ceindre=ceindre, vider=vider, retirer=retirer, sol=peindre("tiles"), mur=peindre("walls"), toit=peindre("roofs"),
              lumiere=lumiere, porte=porte, verrou=verrou, depart=depart, objet=objet, greffer=greffer)


def arguments(etape):
    """Une etape Lua { 'nom', a, b, cle = v } lue en JSON (liste, ou objet a cles '1', '2'...) -> dict a cles 0.., noms."""
    if isinstance(etape, list): return dict(enumerate(etape))
    return {int(k) - 1 if k.isdigit() else k: v for k, v in etape.items()}


def transformer(recette, lire=lire_jeu):
    jeu = lire

    def lire(nom):  # comme sourdine_carte.lua : une autre recette, ou une brique du mod en donnees
        if nom.startswith("sourdine_recette_"): return transformer(charger_recette(nom), jeu)
        if nom.startswith("sourdine_brique_"): return json.loads(_pont("json", nom))
        return jeu(nom)

    m = lire(recette["source"])
    e = Etat(m, lire)
    m.setdefault("objectIDCounter", {})
    e.smi = max([m.get("savedMapIndex", 0)] + [d.get("SMI", 0) for _, d in chaque_objet(m)])
    nW, nH = recette.get("taille") or (m["width"], m["height"])
    dx, dy = recette.get("decalage") or (0, 0)
    cadrer(e, nW, nH, dx, dy, recette.get("fond_lumiere", 0))
    for n, etape in enumerate(L(recette.get("etapes")), 1):
        a = arguments(etape)
        assert a[0] in ETAPES, "etape %d inconnue : %s" % (n, a[0])
        ETAPES[a[0]](e, a)
    for nom in COUCHES:
        t = getattr(e, nom); fin = indice(m["width"] - 1, m["height"] - 1, m["width"])
        m[nom] = [[i, t[i]] for i in sorted(t) if i <= fin]
    m["savedMapIndex"] = e.smi + 1
    return m


# ---------------------------------------------------------------- equivalence avec le module Lua
def differences(a, b, chemin="carte", limite=10):
    """Ecarts entre deux cartes ({} et [] se valent)."""
    out = []

    def va(a, b, c):
        if len(out) >= limite: return
        if isinstance(a, (dict, list)) or isinstance(b, (dict, list)):
            if not a and not b: return
            if isinstance(a, dict) and isinstance(b, dict):
                for k in sorted(set(a) | set(b), key=str):
                    if k not in a or k not in b: out.append("%s.%s : %s seulement" % (c, k, "python" if k in a else "lua"))
                    else: va(a[k], b[k], "%s.%s" % (c, k))
            elif isinstance(a, list) and isinstance(b, list):
                if len(a) != len(b): out.append("%s : %d / %d elements" % (c, len(a), len(b)))
                for i, (x, y) in enumerate(zip(a, b)): va(x, y, "%s[%d]" % (c, i))
            else: out.append("%s : %s / %s" % (c, type(a).__name__, type(b).__name__))
        elif isinstance(a, (int, float)) and not isinstance(a, bool) and isinstance(b, (int, float)) and not isinstance(b, bool):
            if abs(a - b) > 1e-6: out.append("%s : %r / %r" % (c, a, b))
        elif a != b or type(a) is not type(b): out.append("%s : %r / %r" % (c, a, b))
    va(a, b, chemin)
    return out


def appliquer_lua(nom):
    """La carte telle que le module Lua du mod la produit, et les temps mesures."""
    recette = charger_recette(nom)
    def sources(r):
        etapes = list(map(arguments, L(r.get("etapes"))))
        for n in {r["source"]} | {a[1] for a in etapes if a[0] == "greffer"} | {a["de"] for a in etapes if a.get("de")}:
            if n.startswith("sourdine_brique_"): continue
            if n.startswith("sourdine_recette_"): yield from sources(charger_recette(n))
            else: yield n

    noms = set(sources(recette))
    with tempfile.TemporaryDirectory() as d:
        for n in noms:
            # le pont Lua lit <dossier>/<nom>.bin : un nom a slash y est remplace par des '_'
            with open(chemin_source(n), "rb") as f, open(os.path.join(d, n.replace("/", "_") + ".bin"), "wb") as g:
                g.write(zlib.decompress(f.read()))
        temps = _pont("appliquer", module_de(nom), d, os.path.join(d, "sortie")).strip()
        with open(os.path.join(d, "sortie"), "rb") as f: return bitser_py.loads(f.read()), temps


# ---------------------------------------------------------------- routes et image
def terrain(m):
    """La carte vue par l'audit de jouabilite (tools/map_antidote/audit.py)."""
    import types
    import numpy as np
    from audit import Terrain
    from render_map import Textures
    W, H = m["width"], m["height"]
    C = types.SimpleNamespace(W=W, H=H, sol=np.zeros((H, W), int), mur=np.zeros((H, W), int), gue=np.zeros((H, W), bool),
                              obst=[], portes=[], sauts=[])
    for cle, dst in (("tiles", C.sol), ("walls", C.mur)):
        for i, v in L(m[cle]):
            x, y = case(i, W)
            if 0 <= x < W and 0 <= y < H: dst[y, x] = v
    dims = Textures().q
    for g in m["objects"]:
        c = g["class"]
        for d in g["data"]:
            if est_porte(c):
                sens = "h" if int(d.get("closedRotation", 0)) % 180 == 0 else "v"
                C.portes.append((int(d["x"] // 16), int(d["y"] // 16), sens, d.get("key") or None, d.get("locked", False)))
            elif (c.startswith(("map_obstacle", "invisible_wall")) and c != "invisible_wall_sightblock") \
                    or c in ("closet", "burning_barrel", "weapons_locker", "vending_machine", "dumpster") \
                    or (c == "door_garage" and not d.get("opened")):
                q = dims.get(d.get("quad"), (0, 0, 0, 0, 0))
                w, h = d.get("w") or q[3], d.get("h") or q[4]
                C.obst.append((d["x"] + w / 2, d["y"] + h / 2, w, h, d.get("angle", 0), d.get("quad", c)))
    return Terrain(C)


def routes(m, recette):
    """[(nom, chemin en cases ou None, etape bouchee)] : corps de 16 px de rayon, portes a cle ou verrouillees fermees."""
    T = terrain(m); libre = T.bloque(16.0); r = []
    for route in L(recette.get("routes")):
        nom, pts, chemin = route[0], route[1:], []
        rate = None
        for k, (a, z) in enumerate(zip(pts, pts[1:]), 1):
            c = T.chemin(libre, tuple(a), tuple(z))
            if c is None: rate = k; break
            chemin += c
        r.append((nom, None if rate else chemin, rate))
    return r


def image(m, chemins, sortie, avec_lumiere=False):
    from PIL import ImageDraw
    import render_map
    im = render_map.render(m, render_map.registre())
    if avec_lumiere: im = render_map.eclairer(im, m)
    im = im.convert("RGB"); d = ImageDraw.Draw(im)
    for nom, c, _ in chemins:
        if c: d.line([(x * 16, y * 16) for x, y in c], fill=(255, 60, 40), width=5)
    im.save(sortie)


def main(argv):
    nom = argv[0]
    recette = charger_recette(nom)
    m = transformer(recette)
    print("%s : %s -> %dx%d, %d objets, %d PNJ" % (module_de(nom), recette["source"], m["width"], m["height"],
          sum(len(g["data"]) for g in m["objects"]), sum(len(g["data"]) for g in L(m["npcs"]))))
    code = 0
    chemins = routes(m, recette)
    for r, c, rate in chemins:
        if c: print("route %s : %.0f px" % (r, 16 * sum(math.dist(a, b) for a, b in zip(c, c[1:]))))
        else: print("route %s : BOUCHEE au troncon %d" % (r, rate)); code = 1
    if "--equivalence" in argv:
        lua, temps = appliquer_lua(nom)
        ecarts = differences(transformer(recette), lua)
        print("LuaJIT : " + temps)
        print("equivalence Lua/Python : " + ("OK" if not ecarts else "\n  " + "\n  ".join(ecarts)))
        code = code or bool(ecarts)
    if "--image" in argv:
        sortie = argv[argv.index("--image") + 1]; image(m, chemins, sortie, "--lumiere" in argv); print("image : " + sortie)
    if "--gdsmap" in argv:
        bitser_py.dump_gdsmap(m, argv[argv.index("--gdsmap") + 1])
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
