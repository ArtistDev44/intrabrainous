#!/usr/bin/env python3
"""QUARANTAINE sur iv1_5 (DLC Repurposed Factory) — choix de l'implantation, hors jeu.

Lit la copie de travail diagnostics/quarantaine_refonte/iv1_5.gdsmap (lecture seule) et mesure,
avec le modele « corps » du projet (tools/map_antidote/audit.py, rayon 14 px, grille 4 px) :
  - la composante PRINCIPALE accessible a pied et l'appartenance des candidats de depart ;
  - les issues exterieures (bord de carte) vraiment praticables pour un corps, par cote,
    portes verrouillees fermees, puis toutes portes ouvertes (crochetage) ;
  - des candidats de marqueurs de spawn (issues + couronne autour du centre) dans la composante ;
  - la connexion de la bande nord si le door_garage (143,44) etait retire (ouvre/condamne) ;
  - la couverture « far_days.feasible » (marqueur a 500-1500 px de la base, a +-45 par direction)
    pour TOUTES les positions de base plausibles de la composante (la base reelle est calculee
    en jeu par base_site.choose, inconnue ici) ;
  - l'evaluation des candidats de depart (routes corps 16 vers les marqueurs, distances).

Usage : flock diagnostics/carte/python.lock python3 -B dead_signal/tools/map_quarantaine/choix_implantation.py
Sortie : diagnostics/quarantaine_refonte/implantation.txt
"""
import os, sys, math, copy
sys.dont_write_bytecode = True
RACINE = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
DIAG = os.path.join(RACINE, "diagnostics", "quarantaine_refonte")
for p in (os.path.join(RACINE, "_reference", "tools"),
          os.path.join(RACINE, "dead_signal", "tools", "map_antidote"),
          os.path.join(RACINE, "dead_signal", "tools", "map_sourdine")):
    if p not in sys.path:
        sys.path.append(p)
import numpy as np
import bitser_py
from recette import L, case, terrain

SORTIE = os.path.join(DIAG, "implantation.txt")
log = open(SORTIE, "w")


def dit(*a):
    s = " ".join(str(x) for x in a)
    print(s)
    log.write(s + "\n")
    log.flush()


m = bitser_py.load_gdsmap(os.path.join(DIAG, "iv1_5.gdsmap"))
W, H = m["width"], m["height"]
dit("iv1_5 : %dx%d cases" % (W, H))

T = terrain(m)
b14 = T.bloque(14.0)          # corps joueur (rayon 14 px) — conservateur pour les infectes (rayon 12)
b16 = T.bloque(16.0)          # corps large : routes de controle (recette.py routes)
b14c = T.bloque(14.0, crochetage=True)   # toutes portes ouvertes
libres14 = int((~b14).sum())
dit("cellules 4 px libres (corps 14) : %d (%.0f cases eq)" % (libres14, libres14 / 16.0))

vu = T.atteint(b14, (125.0, 125.0))
vuc = T.atteint(b14c, (125.0, 125.0))
dit("composante principale corps (graine 125,125) : %d cellules = %.0f cases eq ; portes ouvertes : %.0f cases eq" % (
    int(vu.sum()), vu.sum() / 16.0, vuc.sum() / 16.0))
ys, xs = np.nonzero(vu)
dit("boite englobante corps : cases x %.1f..%.1f, y %.1f..%.1f" % (xs.min() * 4 / 16, xs.max() * 4 / 16, ys.min() * 4 / 16, ys.max() * 4 / 16))
cx_m, cy_m = (xs.min() + xs.max()) / 2 * 4 / 16, (ys.min() + ys.max()) / 2 * 4 / 16
dit("centre de la boite : case (%.1f, %.1f) = px (%d, %d)" % (cx_m, cy_m, cx_m * 16, cy_m * 16))
CENTRE = (cx_m * 16, cy_m * 16)


def dedans(b, v, x, y, q=8):
    p = T.poser(b, float(x), float(y), q=q)
    if p is None:
        return None, False, None
    j, i = p
    return p, bool(v[j, i]), ((i + 0.5) * 4 / 16.0, (j + 0.5) * 4 / 16.0)


dit("\n== Candidats de DEPART (composante principale corps ?) ==")
cands = [(111, 63), (114, 63), (111, 69), (159, 105), (159, 108), (135, 177), (135, 180),
         (45, 156), (86, 125), (59, 80), (96, 157), (13, 58), (125, 125)]
for x, y in cands:
    p, ok, c = dedans(b14, vu, x, y)
    p16, ok16, c16 = dedans(b16, vu, x, y)
    d = math.hypot(c[0] * 16 - CENTRE[0], c[1] * 16 - CENTRE[1]) if c else -1
    dit("  (%3d,%3d) -> principale=%s corps16=%s (%.2f,%.2f) dist centre boite %4.0f px" % (x, y, ok, ok16, c[0], c[1], d))

# --- issues exterieures praticables pour un corps, par cote ---
sol = np.zeros((H, W), int)
mur = np.zeros((H, W), int)
for i, v in L(m["tiles"]):
    x, y = case(i, W)
    if 0 <= x < W and 0 <= y < H:
        sol[y, x] = v
for i, v in L(m["walls"]):
    x, y = case(i, W)
    if 0 <= x < W and 0 <= y < H:
        mur[y, x] = v
libre_case = (sol > 0) & (sol != 1069) & (mur == 0)


def cellule_dans(v, x, y):
    j0, i0 = int(y * 16 // 4), int(x * 16 // 4)
    for j in range(max(0, j0 - 2), min(b14.shape[0], j0 + 6)):
        for i in range(max(0, i0 - 2), min(b14.shape[1], i0 + 6)):
            if not b14[j, i] and v[j, i]:
                return (i, j)
    return None


dit("\n== Issues exterieures (bord de carte) dans la composante principale CORPS ==")
issues = {}
for cote, cellules in (("nord", [(x, 0) for x in range(W)]), ("sud", [(x, H - 1) for x in range(W)]),
                       ("ouest", [(0, y) for y in range(H)]), ("est", [(W - 1, y) for y in range(H)])):
    for nom, v in (("fermees", vu), ("ouvertes", vuc)):
        runs, courant = [], None
        for x, y in cellules:
            ok = libre_case[y, x] and cellule_dans(v, x, y) is not None
            k = x if cote in ("nord", "sud") else y
            if ok:
                if courant is None:
                    courant = [k, k]
                else:
                    courant[1] = k
            else:
                if courant and courant[1] - courant[0] >= 2:
                    runs.append(tuple(courant))
                courant = None
        if courant and courant[1] - courant[0] >= 2:
            runs.append(tuple(courant))
        if nom == "fermees":
            issues[cote] = runs
        dit("  %-5s portes %s : %s" % (cote, nom, ", ".join("%d..%d (larg %d)" % (a, b, b - a + 1) for a, b in runs) or "aucune"))

# --- lien poignees <-> garages ---
dit("\n== Poignees (interaction_handle) et garages ==")
garages = {}
for g in L(m["objects"]):
    if g["class"] == "door_garage":
        for d in g["data"]:
            garages[d["id"]] = (d["x"] / 16, d["y"] / 16)
for g in L(m["objects"]):
    if g["class"] == "interaction_handle":
        for d in g["data"]:
            cible = d.get("interactObjectID")
            dit("  %s case (%.1f,%.1f) -> %s %s" % (d["id"], d["x"] / 16, d["y"] / 16, cible,
                ("garage " + str(garages.get(cible))) if cible in garages else ""))

# --- test du door_garage (143,44) : la bande nord rejoint-elle le reste si on le retire ? ---
dit("\n== Bande nord : effet du retrait du door_garage (143.9,44.9) ==")


def sans_objets(m0, ids):
    m1 = copy.deepcopy(m0)
    m1["objects"] = [dict(g, data=[d for d in g["data"] if d.get("id") not in ids]) for g in m1["objects"]]
    m1["objects"] = [g for g in m1["objects"] if g["data"]]
    return m1


for nom, ids in (("garage u_4 seul", {"door_garage_u_4"}),
                 ("tous les garages", set(garages))):
    m1 = sans_objets(m, ids)
    T1 = terrain(m1)
    b1 = T1.bloque(14.0)
    vu1 = T1.atteint(b1, (125.0, 125.0))
    p, ok, c = dedans(b1, vu1, 210, 26)
    dit("  sans %s : bande nord (spawn 210,26) dans la composante du centre = %s ; composante %.0f cases eq" % (
        nom, ok, vu1.sum() / 16.0))

# --- candidats marqueurs ---
dit("\n== Candidats marqueurs ==")
DEPART = (111.125, 69.125)      # case -> px (1778, 1106) : composante principale, nord-central
p, ok, c = dedans(b14, vu, *DEPART)
assert ok, "depart hors composante principale"
DEPART_PX = (DEPART[0] * 16, DEPART[1] * 16)
dit("  depart retenu : case (%.3f, %.3f) px (%d, %d), dans la composante principale" % (DEPART[0], DEPART[1], DEPART_PX[0], DEPART_PX[1]))
marqueurs = []                    # (tag, x cases, y cases)


def ajoute(tag, x, y):
    p, ok, c = dedans(b14, vu, x, y)
    if not ok:
        return False
    p16, ok16, c16 = dedans(b16, vu, x, y)
    if not ok16:
        return False
    px, py = c16[0] * 16, c16[1] * 16
    if math.hypot(px - CENTRE[0], py - CENTRE[1]) < 420:      # emprise de l'avant-poste (enceinte 264 px + marge)
        return False
    if math.hypot(px - DEPART_PX[0], py - DEPART_PX[1]) < 500:  # config.spawn.minDistanceFromPlayer
        return False
    for _, mx, my in marqueurs:
        if math.hypot(mx * 16 - px, my * 16 - py) < 280:
            return False
    marqueurs.append((tag, c16[0], c16[1]))
    return True


# 1) issues : un marqueur tous les ~30 cases le long des ouvertures larges
for cote, runs in issues.items():
    for a, b in runs:
        if b - a + 1 < 4:
            continue
        k = a + 2
        while k <= b - 2:
            milieu = float(k)
            if cote == "nord":
                ajoute("issue-nord", milieu, 1.5)
            elif cote == "sud":
                ajoute("issue-sud", milieu, H - 2.5)
            elif cote == "ouest":
                ajoute("issue-ouest", 1.5, milieu)
            else:
                ajoute("issue-est", W - 2.5, milieu)
            k += 30

# 2) couronne autour du centre de la boite, rayons 550..1300 px, tous les 30 degres
for r in range(550, 1301, 150):
    for k in range(12):
        a = k * math.pi / 6
        x = (CENTRE[0] + r * math.cos(a)) / 16.0
        y = (CENTRE[1] + r * math.sin(a)) / 16.0
        if 2 <= x <= W - 3 and 2 <= y <= H - 3:
            ajoute("couronne-%dpx-%ddeg" % (r, k * 30), x, y)

# 3) remplissage : grille grossiere (40 cases) sur toute la composante, pour les bases excentrees
for gy in range(4, H - 4, 40):
    for gx in range(4, W - 4, 40):
        if len(marqueurs) >= 32:
            break
        ajoute("remplissage-%d-%d" % (gx, gy), float(gx), float(gy))
    if len(marqueurs) >= 32:
        break

dit("  %d marqueurs retenus (max 32 lus par collectSpawnPoints) :" % len(marqueurs))
for n, (tag, x, y) in enumerate(marqueurs, 1):
    d = math.hypot(x * 16 - CENTRE[0], y * 16 - CENTRE[1])
    dit("    u_%-2d %-22s case (%8.3f,%8.3f) px (%5d,%5d) dist centre %4.0f px" % (n, tag, x, y, round(x * 16), round(y * 16), d))

# --- couverture far_days.feasible, par distance de la base au centre de la boite ---
dit("\n== Couverture far_days (marqueur a 500-1500 px de la base, +-45 deg par direction) ==")
DIRECTIONS = (("n", -math.pi / 2), ("e", 0.0), ("s", math.pi / 2), ("w", math.pi))


def gap(a, b):
    return abs(math.atan2(math.sin(a - b), math.cos(a - b)))


def directions_faisables(bx, by, ensemble):
    r = []
    for nom, ang in DIRECTIONS:
        for _, mx, my in ensemble:
            d = math.hypot(mx * 16 - bx, my * 16 - by)
            if 500 <= d <= 1500 and gap(math.atan2(my * 16 - by, mx * 16 - bx), ang) <= math.pi / 4:
                r.append(nom)
                break
    return r


bases = []
for j in range(0, b14.shape[0], 16):       # tous les 16 cellules = 4 cases = 64 px
    for i in range(0, b14.shape[1], 16):
        if b14[j, i] or not vu[j, i]:
            continue
        bases.append(((i + 0.5) * 4, (j + 0.5) * 4))
dit("  %d positions de base plausibles (cellules corps libres de la composante, pas de 64 px)" % len(bases))


def bilan(ensemble, nom):
    tranches = {}
    for bx, by in bases:
        d = math.hypot(bx - CENTRE[0], by - CENTRE[1])
        t = int(d // 350) * 350
        f = len(directions_faisables(bx, by, ensemble))
        a, b = tranches.get(t, (0, 0))
        tranches[t] = (a + 1, b + (1 if f == 4 else 0))
    dit("  %s : part de bases avec 4 directions, par distance au centre de boite" % nom)
    for t in sorted(tranches):
        a, b = tranches[t]
        dit("    %4d-%4d px : %3d/%3d = %5.1f%%" % (t, t + 349, b, a, 100.0 * b / a))


bilan(marqueurs, "ensemble complet (%d marqueurs)" % len(marqueurs))
b16ok = [mq for mq in marqueurs if T.chemin(b16, DEPART, (mq[1], mq[2])) is not None]
bouche = [mq[0] for mq in marqueurs if T.chemin(b16, DEPART, (mq[1], mq[2])) is None]
dit("  marqueurs inatteignables a corps 16 depuis le depart (accessibles a corps 14, donc aux infectes de 12 px) : %s" % (bouche or "aucun"))
bilan(b16ok, "sans les marqueurs inatteignables a corps 16 (%d marqueurs)" % len(b16ok))
b0 = min(bases, key=lambda b: math.hypot(b[0] - CENTRE[0], b[1] - CENTRE[1]))
dit("  base la plus centrale : px (%d,%d) case (%.1f,%.1f) -> directions %s" % (
    b0[0], b0[1], b0[0] / 16, b0[1] / 16, directions_faisables(b0[0], b0[1], marqueurs)))

# --- routes depart -> marqueurs (corps 16, comme recette.py routes) ---
dit("\n== Routes (corps 16 px) depuis le depart ==")
for tag, x, y in marqueurs:
    ch = T.chemin(b16, DEPART, (x, y))
    dit("    %-22s case (%8.3f,%8.3f) -> %s" % (tag, x, y, ("chemin %d cases" % len(ch)) if ch else "BOUCHE (corps 16)"))

# --- snippet Lua ---
dit("\n== Snippet Lua (etapes objet, ids explicites) ==")
for n, (tag, x, y) in enumerate(marqueurs, 1):
    dit("\t\t{ 'objet', classe = 'position_marker', id = 'position_marker_u_%d', x = %.3f, y = %.3f, w = 0, h = 0 }, -- %s" % (n, x, y, tag))
dit("\t\t{ 'depart', %.3f, %.3f, angle = 2.0 }," % (DEPART[0], DEPART[1]))

log.close()
print("\nSortie ecrite : " + SORTIE)
