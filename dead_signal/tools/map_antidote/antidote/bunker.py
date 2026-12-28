"""Le bunker ANTIDOTE : quatre etages carres de 5 x 5 modules, escalier rond au centre, antidote au -3.
Contrat : antidote/etages.py (positions, liaisons, cartes).
Chaque etage a son plan de pieces meublees (PLANS) autour de la cage d'escalier : un anneau interieur court,
un anneau exterieur long. Le retour se fait par la meme route ; l'armurerie est hors du bunker, au bord de la cour K9, atteinte par le monte-charge du -3.
L'ancien interieur horizontal et le tunnel d'evacuation sont supprimes (BUNKER.md)."""
import json, math
from antidote.outils import *
from antidote.etages import ARMURERIE, CAGE, CARTES, COTE, EGOUTS_BOITE, ETAGES, LIAISONS, MONTE_CHARGE, ARRIVEE_ARMURERIE, PAS, POSTE_DE_GARDE, SAS, axe, boite, etage_de, module

M1, M2 = "Door_metal_1", "Door_metal_2"
R.seed("bunker")

def entame(ident, cal, reste, *mods): return arme(ident, cal, reste, *mods)


def _saut(src, dst):
    """Declare un saut (escalier ou monte-charge) : (x, y) source -> (x, y) arrivee, en cases."""
    C.sauts.append((src[0], src[1], dst[0], dst[1]))


def _liaisons():
    for l in LIAISONS:
        rx0, ry0, rx1, ry1 = l.rect
        _saut(((rx0 + rx1) / 2, (ry0 + ry1) / 2), l.vers)


# ================= les pieces : un plan par etage, sur la grille de 5 x 5 modules =================
# piece : (i, j, l, h, genre). Passages : (i, j, "E" ou "S") = percee dans le mur est ou sud du module (i, j) ; "Ep" / "Sp" = avec une porte.
ANNEAUX = ["1,1E", "2,1E", "3,1S", "3,2S", "2,3E", "1,3E", "1,2S", "1,1S",                     # l'anneau interieur, court
           "0,0E", "1,0E", "2,0E", "3,0E", "4,0S", "4,1S", "4,2S", "4,3S", "3,4E", "2,4E", "1,4E", "0,4E", "0,3S", "0,2S", "0,1S", "0,0S"]  # l'exterieur, long
PLANS = [
    dict(pieces=[(0, 0, 1, 2, "vestiaires"), (1, 0, 1, 1, "douches"), (2, 0, 2, 1, "controle"), (4, 0, 1, 1, "stock"), (4, 1, 1, 1, "poste"), (4, 2, 1, 1, "sas"), (4, 3, 1, 2, "garage_stock"),
                 (0, 2, 1, 1, "vestiaires"), (0, 3, 2, 2, "garage"), (2, 4, 2, 1, "atelier"), (1, 1, 1, 1, "bureau"), (2, 1, 1, 1, "controle"), (3, 1, 1, 1, "poste"), (1, 2, 1, 1, "salon"), (3, 2, 1, 1, "poste"), (1, 3, 1, 1, "stock"), (2, 3, 1, 1, "stock"), (3, 3, 1, 1, "bureau")],
         portes=["3,2Ep", "1,0Ep", "3,0Ep"], liens=["0,2E", "2,0S", "3,2E", "2,3S", "3,2S"]),
    dict(pieces=[(0, 0, 2, 1, "dortoir"), (2, 0, 1, 1, "douches"), (3, 0, 2, 1, "bureau"), (4, 1, 1, 1, "bureau"), (4, 2, 1, 2, "infirmerie"), (2, 4, 3, 1, "cantine"), (0, 4, 2, 1, "cuisine"), (0, 1, 1, 2, "dortoir"), (0, 3, 1, 1, "douches"),
                 (1, 1, 1, 1, "salon"), (2, 1, 1, 1, "bureau"), (3, 1, 1, 1, "bureau"), (1, 2, 1, 1, "salon"), (3, 2, 1, 1, "poste"), (1, 3, 1, 1, "dortoir"), (2, 3, 1, 1, "cantine"), (3, 3, 1, 1, "infirmerie")],
         portes=["2,0Ep", "0,2S", "3,0Sp", "1,3Ep", "2,3Ep"], liens=["0,1E", "2,0S", "3,2E", "2,3S", "0,3E"]),
    dict(pieces=[(0, 0, 2, 2, "generateurs"), (2, 0, 2, 1, "serveurs"), (4, 0, 1, 2, "serveurs"), (4, 2, 1, 1, "stock"), (4, 3, 1, 2, "generateurs"), (2, 4, 2, 1, "cellules"), (0, 4, 2, 1, "cellules"), (0, 2, 1, 2, "cuves"),
                 (2, 1, 1, 1, "serveurs"), (3, 1, 1, 1, "atelier"), (1, 2, 1, 1, "poste"), (3, 2, 1, 1, "poste"), (1, 3, 1, 1, "cellules"), (2, 3, 1, 1, "cuves"), (3, 3, 1, 1, "atelier")],
         portes=["3,0Ep", "4,2Sp"], liens=["0,2E", "2,0S", "3,2E", "2,3S", "1,3S"]),
    dict(pieces=[(0, 0, 2, 2, "labo"), (2, 0, 1, 1, "labo_bureau"), (3, 0, 1, 1, "monte"), (4, 0, 1, 2, "chambres"), (4, 2, 1, 2, "morgue"), (2, 4, 3, 1, "charnier"), (0, 4, 2, 1, "sangles"), (0, 2, 1, 2, "chambres"),
                 (2, 1, 1, 1, "sangles"), (3, 1, 1, 1, "labo_bureau"), (1, 2, 1, 1, "seuil"), (3, 2, 1, 1, "charnier"), (1, 3, 1, 1, "chambres"), (2, 3, 1, 1, "sangles"), (3, 3, 1, 1, "morgue")],
         portes=["2,3E"], liens=["0,2E", "2,0S", "3,2E", "2,3S", "0,3E"]),
]
SOLS = dict(vestiaires=934, douches=CARRELAGE, controle=1333, stock=75, poste=932, sas=1140, garage=1140, garage_stock=75, atelier=75, bureau=1395, salon=932, dortoir=932, cantine=931, cuisine=CARRELAGE, infirmerie=929,
            generateurs=1140, serveurs=931, cellules=75, cuves=75, labo=929, labo_bureau=934, chambres=929, morgue=934, charnier=75, sangles=934, seuil=929, monte=929)


def _bords(e, i, j, l=1, h=1): return e.x0 + PAS * i, e.y0 + PAS * j, e.x0 + PAS * (i + l), e.y0 + PAS * (j + h)    # murs compris


def _passage(e, code):
    """Centre et sens de la percee « i,jE » : case du mur, "v" pour un mur vertical."""
    i, j, c = int(code[0]), int(code[2]), code[3]
    return (e.x0 + PAS * (i + 1), e.y0 + PAS * j + 7, "v") if c == "E" else (e.x0 + PAS * i + 7, e.y0 + PAS * (j + 1), "h")


def _batir(e, indice):
    """Coque, cloisons, percees, cage ; rend les percees (pour ne rien poser devant)."""
    x0, y0, x1, y1 = boite(e); plan = PLANS[indice]
    C.tapis(x0, y0, x1, y1, DALLE); C.cadre(x0, y0, x1, y1, BETON)
    C.toit[y0:y1 + 1, x0:x1 + 1] = True; C.toits.append((x0, y0, x1, y1))
    for i, j, l, h, genre in plan["pieces"]:
        a, b, c, d = _bords(e, i, j, l, h); C.tapis(a + 1, b + 1, c - 1, d - 1, SOLS[genre]); C.cadre(a, b, c, d, BETON)
    cx, cy = axe(e); a, b, c, d = _bords(e, 2, 2)
    C.cadre(a, b, c, d, BETON); C.tapis(a + 1, b + 1, c - 1, d - 1, 1333); C.ligne(cx, b, cx, d, BETON)   # la cage et sa cloison monte / descend
    # la moitie de cage qui ne mene nulle part (monter au rez-de-chaussee, descendre au -3) reste muree et sans escalier
    monte, descend = indice > 0, indice < len(ETAGES) - 1
    percees = []
    if monte: C.trou(a, cy - 2, a, cy + 2); percees.append((a, cy, "v"))           # ouest : on monte, libre
    if descend:                                                   # est : on descend, la porte a carte remplit exactement la percee
        C.trou(c, cy - 1, c, cy + 1); C.porte(c, cy, "v", M2, ETAGES[indice].carte); percees.append((c, cy, "v"))
    pieces = [_bords(e, *p[:4]) for p in plan["pieces"]] + [_bords(e, 2, 2)]
    for code in ANNEAUX + plan["liens"] + plan["portes"]:
        x, y, sens = _passage(e, code)
        # une cloison interieure a une grande piece n'existe pas
        if not C.mur[y, x]: continue
        if code.endswith("p"):
            C.porte(x, y, sens, M1)
        elif sens == "v": C.trou(x, y - 2, x, y + 2)
        else: C.trou(x - 2, y, x + 2, y)
        percees.append((x, y, sens))
    for i, sens_vol, ouverte in ((-2.6, 3, monte), (3.2, 1, descend)):   # les volees : decor seul, on marche dessus
        if not ouverte: continue
        w, h = C.dim["staircase_64_1"]
        C.brut("map_decor", quad="staircase_64_1", x=(cx + i + .5) * 16 - w / 2, y=(cy + .5) * 16 - h / 2, angle=sens_vol * 1.5708, depth=12, virtualHeight=0)
    return percees


# ================= meubles =================
def pose(q, x, y, rot=0, cls=None, colle=False):
    """Pose si la place est libre, avec de quoi passer tout autour (colle : contre son voisin, chaise ou seconde rangee) ; jamais dans un mur ni devant une percee."""
    c = cls or next(c for c in ("map_obstacle", "map_decor", "map_decal") if q in C.cat[c])
    d = json.loads(C.cat[c][q][0]); w, h = d.get("w") or C.dim[q][0], d.get("h") or C.dim[q][1]
    if round(rot) % 2: w, h = h, w
    if c == "map_obstacle":
        m = 0 if colle else 23
        if C._chevauche(x * 16, y * 16, w, h, m) or C.mur[int(y - (h / 2 + m) / 16):int(y + (h / 2 + m) / 16) + 1, int(x - (w / 2 + m) / 16):int(x + (w / 2 + m) / 16) + 1].any(): return
        if any(abs(px * 16 + 8 - x * 16) < w / 2 + 28 and abs(py * 16 + 8 - y * 16) < h / 2 + 28 for px, py in BATTANTS): return
    C.pose(q, x, y, rot, c); return True


def adosser(r, quads, densite=.7):
    """C.meubler, en laissant aussi libres les percees sans porte."""
    vraies = C.portes; C.portes = vraies + [(x, y, "h", None, False) for x, y in PERCEES]
    C.meubler(*r, quads, densite); C.portes = vraies


def semer(q, r, n): C.semer(q, r[0] + 1, r[1] + 1, r[2] - 1, r[3] - 1, n, 0)


def quarts(r):
    """Les quatre places libres d'un module (le milieu reste une croix degagee), module par module dans une grande piece."""
    for X in range(r[0], r[2], PAS):
        for Y in range(r[1], r[3], PAS):
            for dx, dy in ((4.5, 4.5), (9.5, 4.5), (4.5, 9.5), (9.5, 9.5)): yield X + dx, Y + dy


def cellules(r, lit="prison_bed_1", mur=BARREAUX):
    """Quatre enclos aux coins d'un module, chacun ouvert de force vers le milieu."""
    for X in range(r[0], r[2], PAS):
        for Y in range(r[1], r[3], PAS):
            for sx, sy in ((0, 0), (1, 0), (0, 1), (1, 1)):
                a, b = X + (9 if sx else 1), Y + (9 if sy else 1); mx, my = X + (9 if sx else 5), Y + (9 if sy else 5)
                if any(a - 2 <= px <= a + 6 and b - 2 <= py <= b + 6 for px, py in PERCEES): continue
                C.ligne(mx, b, mx, b + 4, mur); C.ligne(a, my, a + 4, my, mur)
                C.trou(a + 1, my, a + 3, my)                    # la grille arrachee
                pose(lit, a + (3.5 if sx else 1.5), b + (3 if sy else 2), colle=True)
                C.pose(R.choice(SANG), a + 2 + R.uniform(-1, 1), b + 2 + R.uniform(-1, 1), R.uniform(0, 4))
                C.pose(R.choice(VERRE), a + 2, my + .5, R.uniform(0, 4))
    for X in range(r[0], r[2], PAS):                            # salle de plusieurs modules : pas de fente d'une case entre deux cloisons
        for y in range(r[1] + PAS, r[3], PAS):
            for x in (X + 5, X + 9):
                if C.mur[y - 1, x] and C.mur[y + 1, x]: C.mur[y, x] = mur


def cale(q, x, y, rot=0):
    """Meuble place a dessein dans un plan regle : contre ses voisins, mais ni dans un mur ni devant une percee."""
    d = json.loads(C.cat["map_obstacle"][q][0]); w, h = d.get("w") or C.dim[q][0], d.get("h") or C.dim[q][1]
    if round(rot) % 2: w, h = h, w
    if any(abs(px * 16 + 8 - x * 16) < w / 2 + 14 and abs(py * 16 + 8 - y * 16) < h / 2 + 14 for px, py in PERCEES): return
    if C._chevauche(x * 16, y * 16, w, h, 0) or C.mur[int(y - h / 32 + .05):int(y + h / 32 - .05) + 1, int(x - w / 32 + .05):int(x + w / 32 - .05) + 1].any(): return
    C.pose(q, x, y, rot, "map_obstacle"); return True


def chaise(x, y, rot=0, q="office_chair_1"): C.pose(q, x, y, rot, "map_decor")     # sans collision : la chaise n'etrangle pas l'allee


def coins(r):
    """Les quatre quartiers de chaque module d'une piece, hors de la croix des percees : place(u, v) donne le point, u et v comptes depuis le coin."""
    for X in range(r[0], r[2], PAS):
        for Y in range(r[1], r[3], PAS):
            for k, (sx, sy) in enumerate(((0, 0), (1, 0), (0, 1), (1, 1))):
                yield k, sx, sy, (lambda u, v, X=X, Y=Y, sx=sx, sy=sy: (X + (15 - u if sx else u), Y + (15 - v if sy else v)))


def bureaux(r):
    """Deux postes dos a dos par quartier : table, chaise, portable ou ecran. La chaise et l'ecran ne viennent qu'avec leur table."""
    for k, sx, sy, p in coins(r):
        for n, (u, cote) in enumerate(((2.7, -1), (4.45, 1))):
            x, y = p(u, 3.5); dx = -cote if sx else cote
            if R.random() < .2:                                                        # un poste parti : la chaise renversee, les dossiers par terre
                chaise(x, y + R.uniform(-1, 1), R.uniform(0, 4), "Chair_fell")
                for _ in range(3): C.pose(R.choice(PAPIERS), x + R.uniform(-1, 1), y + R.uniform(-1.5, 1.5), R.uniform(0, 4))
            elif cale("table_office_9", x, y, 1):
                chaise(x + dx * 1.25, y + R.uniform(-.8, .8), 1 if dx > 0 else 3)
                C.pose("monitor_4" if (k + n) % 3 == 0 else "Laptop_1", x, y + R.uniform(-.8, .8), 1 if dx > 0 else 3, "map_decor")
                C.pose(R.choice(PAPIERS), x, y + R.uniform(-1.4, 1.4), R.uniform(0, 4))


def lits(r, malades=False):
    """Deux lits par quartier, tete au mur, une table de nuit entre les deux."""
    for k, sx, sy, p in coins(r):
        for u in (2.1, 5.0):
            x, y = p(u, 3.3)
            if not cale("prison_bed_2" if malades else R.choice(("Bed_1", "Bed_2", "Bed_2", "Bed_3", "Bed_4")), x, y, 2 if sy else 0): continue
            if malades:
                if R.random() < .6: C.pose(R.choice(SANG), x, y + R.uniform(-1, 1), R.uniform(0, 4))
                C.pose("bucket_hospital", x + 1.3, y + 2.4, 0, "map_decor")
            else: C.pose(R.choice(BAGAGES), x + R.uniform(-.5, .5), y + (-2.5 if sy else 2.5), R.uniform(0, 4), "map_decor")
        cale("medical_trashcan" if malades else "locker_1", *p(3.55, 1.6), 2 if sy else 0)


def lits_sangles(r):
    """Deux rangs de quatre matelas par module, tete au mur et deux sangles chacun. Rien d'autre contre les murs :
    il reste une allee de 5 cases entre les rangs et une de plus de 3 en travers, pour esquiver les explosifs.
    Poses par cale (contre leurs voisins) : la marge de pose() et les meubles d'adosser() les refusaient presque tous."""
    n = 0
    for k, sx, sy, p in coins(r):
        for u in (2.25, 4.65):
            x, y = p(u, 3.1); n += 1
            if not cale(R.choice(("mattress_single_1", "mattress_single_1", "mattress_single_3", "mattress_single_5")), x, y, 2 if sy else 0): continue
            if n % 7 == 3:                                                             # reste sangle
                corps(x, y, "ped3", pose="1_15", rot=0); C.obj["map_decor"][-1]["depth"] = 27      # sur le matelas, sous les sangles
            elif n % 3 == 0: C.pose(R.choice(SANG), x, y + R.uniform(-1, 1), R.uniform(0, 4))
            for dy in (-.45, .85): C.pose("radiator_1", x, y + dy, 0, "map_decor", depth=28)      # la barre sombre du catalogue : une sangle en travers
    semer(SANG, r, 6)


def tables(r, q="Table_wood_4x2_3", siege="dining_chair"):
    """Deux tablees par quartier, chaises de part et d'autre."""
    for k, sx, sy, p in coins(r):
        for v in (2.4, 5.0):
            x, y = p(3.5, v)
            if siege and R.random() < .18:                                             # une table emportee dans la bagarre
                for _ in range(3): chaise(x + R.uniform(-1.5, 1.5), y + R.uniform(-.8, .8), R.uniform(0, 4), "Chair_fell"); C.pose(R.choice(SANG), x + R.uniform(-1.5, 1.5), y + R.uniform(-.8, .8), R.uniform(0, 4))
                continue
            if not cale(q, x, y): continue
            if siege:
                for dx in (-1, 1):
                    for dy in (-1.2, 1.2):
                        if R.random() < .75: chaise(x + dx + R.uniform(-.2, .2), y + dy + R.uniform(-.15, .15), 0 if dy < 0 else 2, siege)
            C.pose(R.choice(VERRE + PAPIERS), x + R.uniform(-1.5, 1.5), y + R.uniform(-.6, .6), R.uniform(0, 4))


def rangees(r, quads, us, vs, rot=0):
    """Rangees regulieres par quartier (baies, rayonnages)."""
    for k, sx, sy, p in coins(r):
        for v in vs:
            for n, u in enumerate(us): cale(quads[(k + n) % len(quads)], *p(u, v), rot)


def generatrices(r):
    """Groupes electrogenes en lignes, futs et bidons a leur pied."""
    x0, y0, x1, y1 = r; large = x1 - x0 > PAS
    demi = C.dim["Generator_1"][0] / 32                            # demi-largeur en cases : colle au mur ou a 3 cases au moins du voisin
    for u in ((1 + demi, (x1 - x0 + 1) / 2, x1 - x0 - demi) if large else (x1 - x0 - demi,)):
        for v in ((4.5, 10.5, 18.5, 24.5) if y1 - y0 > PAS else (4.5, 10.5)):
            if cale("Generator_1", x0 + u, y0 + v):
                for dx, q in ((-2.4, "warehouse_barrel_1"), (-1.5, "Barrel_top_1"), (2.3, "warehouse_barrel_2")): cale(q, x0 + u + dx, y0 + v + 2)
                C.pose(R.choice(TACHES), x0 + u + R.uniform(-2, 2), y0 + v + 2.4, R.uniform(0, 4))


def bloc_cellulaire(r):
    """Quatre cellules par module, autour d'une coursive en croix : barreaux, grille forcee, couchette, cuvette, sang."""
    for X in range(r[0], r[2], PAS):
        for Y in range(r[1], r[3], PAS):
            for sx, sy in ((0, 0), (1, 0), (0, 1), (1, 1)):
                c = lambda i, j: (X + (14 - i if sx else i), Y + (14 - j if sy else j))           # case
                p = lambda u, v: (X + (15 - u if sx else u), Y + (15 - v if sy else v))           # point
                if not C.mur[c(0, 2)[1], c(0, 2)[0]] and not C.mur[c(2, 0)[1], c(2, 0)[0]]: continue
                (ax, ay), (bx, by) = c(1, 1), c(4, 3); C.tapis(min(ax, bx), min(ay, by), max(ax, bx), max(ay, by), DALLE)
                C.ligne(*c(5, 1), *c(5, 4), BARREAUX); C.ligne(*c(1, 4), *c(5, 4), BARREAUX)
                (ax, ay), (bx, by) = c(2, 4), c(3, 4); C.trou(min(ax, bx), ay, max(ax, bx), by)      # la grille arrachee
                cale("prison_bed_1", *p(3.0, 2.05), 1); cale("prison_toilet_4", *p(1.5, 3.4))
                C.pose(R.choice(SANG), *p(3 + R.uniform(-1, 1), 3.4), R.uniform(0, 4))
                C.pose(R.choice(SANG), *p(3 + R.uniform(-.6, .6), 5.4), R.uniform(0, 4))
                C.pose(R.choice(VERRE), *p(3, 4.5), R.uniform(0, 4))


def meubler_piece(genre, r):
    X0, Y0, X1, Y1 = r; q = list(quarts(r))
    if genre == "vestiaires":
        adosser(r, ["locker_1", "locker_1", "big_locker_grey_1", "closet_hideable"], .85)
        for x, y in q: pose("park_bench_1", x, y); pose(R.choice(BAGAGES), x + 1, y + 1.4)
    elif genre == "douches":
        adosser(r, ["Sink_2", "Shower_1", "Toilet_2", "big_locker_white_1"], .75); semer(["Decals_puddle_1", "Decals_puddle_3"], r, 5); semer(PAPIERS, r, 4)
    elif genre == "controle":
        bureaux(r)
        adosser(r, ["industrial_terminal_1", "industrial_terminal_2", "server_rack_1", "big_locker_grey_1"], .55)
        semer(PAPIERS, r, 14)
    elif genre in ("stock", "garage_stock"):
        adosser(r, STOCK + ["wooden_box_2", "box_wood_3"], .8)
        for x, y in q: pose(R.choice(["wooden_box_6", "wooden_box_10", "Pallet_8", "warehouse_barrel_1"]), x, y, R.randint(0, 1))
    elif genre == "poste":
        for k, sx, sy, p in coins(r):
            if k in (0, 3):
                x, y = p(3.5, 3.4)
                if cale("table_office_9", x, y): chaise(x + .4, y + 1.6, R.randint(0, 3), "Chair_fell"); C.pose("Laptop_1", x - .8, y, 0, "map_decor")
                cale("big_locker_grey_1", *p(3.5, 1.5), 2 if sy else 0)
            elif not any(math.dist(p(3.5, 3.5), c) < 6 for c in PERCEES):
                A.sacs(C, *p(3.5, 4.6), 0); cale("box_wood_3", *p(2.2, 2.2)); cale("wooden_box_10", *p(4.6, 2.0))
        adosser(r, MILI, .55)
        semer(PAPIERS + SANG[:2], r, 12)
    elif genre == "sas":
        adosser(r, ["locker_1", "big_locker_grey_1", "box_wood_3"], .45)
        for x, y in q: A.caisse(C, x, y, R.randint(0, 1))
        semer(PAPIERS + SANG[:3] + VERRE[:2], r, 12)
    elif genre == "garage":
        adosser(r, ATELIER, .6)
        A.camion(C, X0 + 3.2, Y0 + 10, 0); A.blinde_epave(C, X0 + 19, Y0 + 19.5, 1.05); pose("Car_9_4", X0 + 18.8, Y0 + 7, .05); pose("Car_2", X0 + 7, Y0 + 20, 1.9)
        for x, y in ((X0 + 13, Y0 + 5), (X0 + 24, Y0 + 13), (X0 + 4.5, Y0 + 15), (X0 + 13, Y0 + 24)): pose("tire_6", x, y); pose("tire_1", x + 1.6, y + .8, colle=True); pose("warehouse_barrel_2", x - 1.6, y, colle=True)
        semer(TACHES, r, 18)
    elif genre == "atelier":
        for k, sx, sy, p in coins(r):
            cale(("cnc_machine_2", "steel_table", "cnc_machine_3", "steel_table")[k], *p(3.6, 2.4)); cale(("steel_table", "cnc_machine_2", "steel_table", "cnc_machine_3")[k], *p(3.6, 5.0))
        adosser(r, ATELIER, .7)
        semer(TACHES, r, 10)
    elif genre == "bureau":
        bureaux(r)
        adosser(r, ["bookshelf_1", "Cabinet_2", "big_locker_grey_1", "plant_3"], .6)
        semer(PAPIERS, r, 16)
    elif genre == "salon":
        for k, sx, sy, p in coins(r):
            cale("sofa_3x1_24", *p(3.5, 2.0), 2 if sy else 0); cale("Table_wood_2x3_1", *p(3.5, 4.4), 1); cale("sofa_3x1_24", *p(1.4, 4.5), 1)
            C.pose(R.choice(PAPIERS + VERRE), *p(3.5 + R.uniform(-1, 1), 4.4), R.uniform(0, 4))
        adosser(r, SALON, .55)
        semer(PAPIERS + CARTONS, r, 9)
    elif genre == "dortoir":
        lits(r)
        adosser(r, ["locker_1", "locker_1", "closet_hideable", "locker_1"], .65)
        semer(PAPIERS + ["Clothes_1", "Clothes_10", "Clothes_17", "Clothes_20"], r, 14)
    elif genre == "cantine":
        tables(r)
        adosser(r, ["Cupboard_3", "Fridge_1_top", "cabinet2", "Sink_3"], .5)
        semer(PAPIERS + SANG[:2], r, 16)
    elif genre == "cuisine":
        tables(r, "steel_table", None)
        adosser(r, CUISINE, .85)
        semer(VERRE, r, 10)
    elif genre == "infirmerie":
        lits(r, True)
        adosser(r, ["big_locker_white_1", "Sink_3", "Cabinet_2", "big_locker_white_1"], .6)
        semer(["surgical_gloves", "Needle_1"] + PAPIERS, r, 16)
    elif genre == "generateurs":
        generatrices(r)
        adosser(r, ["industrial_terminal_1", "industrial_terminal_2", "Barrel_top_1", "warehouse_barrel_1"], .65)
        semer(TACHES, r, 18)
    elif genre == "serveurs":
        rangees(r, ["server_rack_1", "server_rack_3", "server_rack_4"], (1.9, 3.3, 4.7), (2.2, 5.0))
        adosser(r, ["server_rack_1", "server_rack_3", "server_rack_4", "industrial_terminal_1"], .8)
        semer(["server_rack_parts_1", "server_rack_parts_2"], r, 10)
    elif genre == "cuves":
        rangees(r, ["street_water_container_1", "street_water_container_2"], (2.2, 4.7), (2.3, 5.0))
        adosser(r, ["warehouse_barrel_1", "warehouse_barrel_2", "Barrel_top_2"], .7)
        semer(TACHES + ["Decals_puddle_1", "Decals_puddle_4"], r, 16)
    elif genre == "cellules":
        bloc_cellulaire(r); semer(SANG, r, 10)
    elif genre == "labo":
        adosser(r, LABO, .7)
        for k, (x, y) in enumerate(q):
            if x - X0 < 8 and y - Y0 < 8: continue                                    # le coin de l'antidote
            pose("table_office_25", x, y); pose(("lab_box_2", "monitor_4", "Lab_bottle_top_1", "Laptop_1")[k % 4], x - .7, y, 0, "map_decor" if k % 4 != 1 else None, colle=True)
            pose("lab_gas_cylinder_%d_1" % (1 + k % 2), x + 1.8, y, colle=True)
        semer(VERRE, r, 18); semer(SANG, r, 22); semer(PAPIERS, r, 14)
    elif genre == "labo_bureau":
        adosser(r, LABO, .6)
        for x, y in q: pose("table_office_25", x, y); pose("Chair_fell", x + 1, y + 1.6, R.randint(0, 3), colle=True)
        semer(SANG + VERRE, r, 16)
    elif genre == "chambres":
        cellules(r, "bed_single_1", VITRE)
        semer(VERRE, r, 30); semer(SANG, r, 18)
    elif genre == "sangles":
        lits_sangles(r)
    elif genre in ("morgue", "charnier"):
        adosser(r, ["big_locker_white_1", "locker_1"], .35)
        if genre == "morgue":                                                           # ranges : en rangs, un drap de sang chacun
            for x, y in q:
                for dx in (-1.7, 1.7): corps(x + dx, y, R.choice(("ped1", "ped3", "ped4", "merc")), pose="1_15", rot=0)
        else:                                                                           # puis entasses
            for x, y in q:
                for _ in range(7): corps(x + R.uniform(-1.6, 1.6), y + R.uniform(-1.6, 1.6), R.choice(("ped1", "ped2", "ped3", "ped4", "merc", "truck")))
                semer(SACS, r, 1)
        semer(SANG, r, 26)
    elif genre == "seuil":                                                              # la premiere chose qu'on voit au -3
        for x, y in q: C.pose(R.choice(SANG), x, y, R.uniform(0, 4))
        corps(X0 + 9, Y0 + 5, "merc"); corps(X0 + 6, Y0 + 9.5, "ped3"); corps(X0 + 3, Y0 + 3, "bodyg")
        semer(SANG + PAPIERS, r, 14)


def degage(x0, y0, x1, y1, decor=()):
    """Retire les meubles dont le centre est dans le rectangle (cases), et le petit decor nomme dans decor : ils faisaient un faux passage."""
    def dedans(x, y): return x0 <= x / 16 < x1 and y0 <= y / 16 < y1
    for o in [o for o in C.obst if dedans(o[0], o[1])]:
        C.obst.remove(o); cx, cy, w, h, angle, q = o
        for l in C.obj.values():
            for d in [d for d in l if d.get("quad") == q and abs(d["x"] + w / 2 - cx) < .5 and abs(d["y"] + h / 2 - cy) < .5]: l.remove(d)
    for l in ("map_decor", "map_decal"):
        for d in [d for d in C.obj.get(l, []) if d.get("quad") in decor and dedans(d["x"] + C.dim[d["quad"]][0] / 2, d["y"] + C.dim[d["quad"]][1] / 2)]: C.obj[l].remove(d)


PERCEES, BATTANTS = [], []
for i, e in enumerate(ETAGES):
    R.seed("etage %s" % e.nom)
    percees = _batir(e, i)
    # devant et derriere chaque percee : un battant ouvert a besoin de cette place
    # devant et derriere chaque percee, rien contre les murs ; au milieu des pieces, seules les portes demandent cette place (battant)
    large = lambda x, y, sens: ((-2, 0), (2, 0)) if sens == "v" else ((0, -2), (0, 2))
    PERCEES[:] = [(x + dx, y + dy) for x, y, sens in percees for dx, dy in ((0, 0), *large(x, y, sens))]
    BATTANTS[:] = [(x + dx, y + dy) for x, y, sens in percees for dx, dy in ((0, 0), *(large(x, y, sens) if any(p[:2] == (x, y) for p in C.portes) else ()))]
    n0 = len(PERCEES); PERCEES += [axe(e)]
    if i == 3:                                                  # l'antidote et la cabine sont posees plus bas : leurs places restent libres
        PERCEES += [(e.x0 + 6, e.y0 + 6), (e.x0 + 8, e.y0 + 6), (MONTE_CHARGE[0] - 1, (MONTE_CHARGE[1] + MONTE_CHARGE[3]) // 2)]
    else:
        ci, cj = ((0, 1), (4, 0), (0, 4))[i]; PERCEES += [(e.x0 + PAS * ci + 7, e.y0 + PAS * cj + 7)]        # la table de la carte
    if i == 0: PERCEES += [(e.x0 + COTE - 1 - d, e.y0 + 35) for d in (0, 2)]        # la porte d'entree du bunker, posee plus bas
    BATTANTS += PERCEES[n0:]
    for pi, pj, l, h, genre in PLANS[i]["pieces"]:
        if genre != "monte": meubler_piece(genre, _bords(e, pi, pj, l, h))

_liaisons()

_BUREAU = ("Laptop_1", "monitor_4", "office_chair_1", "Chair_fell")
degage(90, 186.6, 99, 192, _BUREAU)                          # -1, bureaux : de la place autour de la table de la carte
degage(46.5, 196.5, 51.5, 201.5, CARTONS + ["Chair_fell"])   # -1 : la percee du dortoir, bouchee par des cartons
degage(456.5, 63.5, 462, 67, ("Chair_fell",))                # -3 : une chaise entre les terminaux et la table
degage(428, 97.5, 431.5, 102.5); degage(491.5, 69.5, 495, 74.5)     # -3, chambres : un lit laissait une fente d'une case
degage(92, 105, 96, 108)                                     # 0, sas : la caisse en travers
degage(42, 291, 47, 295)                                     # -2, generateurs : un terminal laissait une fente contre le groupe

# ================= entree du bunker (rez-de-chaussee, cote est, carte acces) =================
_e0 = ETAGES[0]
_ex = _e0.x0 + COTE - 1
_ey = _e0.y0 + 35
# couloir de liaison entre l'entree du bunker (x=104) et la cloture de la base (x=107, trou y 38-114)
# on ouvre tout : sol, murs résiduels des "bords" du terrain
C.tapis(_ex + 1, _ey - 3, 107, _ey + 3, DALLE)
C.trou(_ex + 1, _ey - 3, 107, _ey + 3)       # ouvrir les murs residuals dans le couloir
C.ligne(_ex + 1, _ey - 4, 107, _ey - 4, BETON)   # mur nord du couloir
C.ligne(_ex + 1, _ey + 4, 107, _ey + 4, BETON)   # mur sud du couloir
C.porte(_ex, _ey, "v", M2, "acces")

# ================= poste de garde (carte acces) au nord de la cour K9 =================
R.seed("poste de garde")
px0, py0, px1, py1 = POSTE_DE_GARDE
C.piece(px0, py0, px1, py1, BRIQUE2, 932)
C.trou((px0 + px1) // 2 - 1, py1, (px0 + px1) // 2 + 1, py1)
C.porte((px0 + px1) // 2, py1, "h", M1)
C.retourner((px0 + px1) // 2, py1)
C.meubler(px0 + 1, py0 + 1, px1 - 1, py1 - 1, MILI, .5)
C.pose("table_office_9", (px0 + px1) / 2, (py0 + py1) / 2, 0)
carte_acces((px0 + px1) / 2, (py0 + py1) / 2 + 1.5, "acces", "keycard_1_1")
C.lampe((px0 + px1) / 2, (py0 + py1) / 2, "lights_2_cold", 120, FROID, 0, .8)

# ================= cartes des etages : loin de la cage, on fait le tour de l'etage pour les trouver =================
def _carte(e, i, j, cle, quad, coul, clignote=False, dx=7, dy=7):
    x, y = e.x0 + PAS * i + dx, e.y0 + PAS * j + dy
    C.pose("table_office_9", x, y, 0); carte_acces(x, y, cle, quad)
    C.lampe(x, y, "lights_2_cold", 100, coul, 0, .7, clignote)

_carte(ETAGES[0], 0, 1, "quartiers", "keycard_1_2", FROID)          # les vestiaires, a l'oppose de l'entree
_carte(ETAGES[1], 4, 0, "technique", "keycard_1_3", FROID, True)    # les bureaux du nord-est
_carte(ETAGES[2], 0, 4, "labo", "keycard_1", ROUGE, True, dx=3.1)    # les cellules du sud-ouest, au bout de la coursive

# ================= etage -3 : laboratoire, antidote, carte evacuation, monte-charge =================
R.seed("etage -3")
_e3 = ETAGES[3]
_lx0, _ly0 = _e3.x0 + 2, _e3.y0 + 2
# l'antidote au fond du labo
anti_x, anti_y = _lx0 + 4, _ly0 + 4
C.brut("objective_pickup", x=anti_x * 16, y=anti_y * 16, nameKey="ds_antidote_item",
       interactTextKey="OBJECTIVE_INTERACT_TAKE", quad="lab_box_3", depth=35, virtualHeight=90)
C.pose("table_office_25", anti_x, anti_y + 1.5, 0)
C.pose("industrial_terminal_1", anti_x + 2, anti_y, 0)
C.pose("server_rack_1", anti_x + 4, anti_y, 0)
C.lampe(anti_x, anti_y, "lights_2_cold", 170, VERT, 0, 1.0)
# carte evacuation a cote de l'antidote
carte_acces(anti_x + 2, anti_y + 2, "evacuation", "keycard_1")
# monte-charge : cabine au fond du module (3,0), derriere une porte a carte evacuation
mc_x0, mc_y0, mc_x1, mc_y1 = MONTE_CHARGE
C.piece(mc_x0 - 1, mc_y0 - 1, mc_x1 + 1, mc_y1 + 1, BETON, 75)
C.porte(mc_x0 - 1, (mc_y0 + mc_y1) // 2, "v", M2, "evacuation")
C.retourner(mc_x0 - 1, (mc_y0 + mc_y1) // 2)
C.tapis(mc_x0, mc_y0, mc_x1, mc_y1, 1140)

# ================= armurerie (hors bunker, au bord de la cour K9) =================
R.seed("armurerie")
ax0, ay0, ax1, ay1 = ARMURERIE
C.piece(ax0, ay0, ax1, ay1, BETON, 932)
# entree etroite (3 cases) avec la porte sur le cote ouest, battant contre le mur
C.trou(ax0 + 1, ay0, ax0 + 3, ay0)
# verrouillage du centre de securite : la carte "blindage" n'existe pas, on repart par les egouts (antidote/egouts.py)
PORTE_ARMURERIE = C.porte(ax0 + 2, ay0, "h", M2, "blindage")
# pas de retourner : le battant s'ouvre contre le mur ouest
# degager l'interieur devant la porte
C.trou(ax0 + 1, ay0 + 1, ax0 + 4, ay0 + 4)
# rateliers regles, rien au hasard : trois lignes de rayonnages, les armes et leurs munitions au pied ; l'ouest reste libre, le monte-charge y depose le joueur
def _ligne(q, x0, x1, y, rot=0):
    w = C.dim[q][0] / 16
    while x0 + w <= x1: C.pose(q, x0 + w / 2, y, rot, "map_obstacle"); x0 += w
_ligne("shelves_1", ax0 + 6, ax1 - 1, ay0 + 1.6)                      # mur nord
for k in range(5): C.pose("big_locker_grey_1", ax1 - .7, ay0 + 3.75 + k * 2.5, 1, "map_obstacle")   # mur est : casiers
for x in (ax0 + 5.5, ax0 + 12.0):                                      # deux rateliers au milieu, une allee entre eux
    _ligne("shelves_1", x, x + 3, ay0 + 5.5); _ligne("shelves_1", x, x + 3, ay0 + 10)
_ligne("Warehouse_shelves_1", ax0 + 5.5, ax0 + 14, ay1 - 1.1)          # mur sud : le stock
# le coin ouest (ay0+5 a ay0+8) est a l'escalier des egouts
AR15(ax0 + 6.0, ay0 + 6.9); cal556(ax0 + 7.3, ay0 + 6.9, 60); cal556(ax0 + 8.3, ay0 + 6.9, 60)
FAMAS(ax0 + 12.5, ay0 + 6.9); cal556(ax0 + 13.8, ay0 + 6.9, 60)
HK417(ax0 + 6.0, ay0 + 11.4); cal762(ax0 + 7.3, ay0 + 11.4, 40); cal762(ax0 + 8.3, ay0 + 11.4, 40)
POMPE(ax0 + 12.5, ay0 + 11.4); cal12(ax0 + 13.8, ay0 + 11.4, 24)
SAIGA(ax0 + 12.5, ay0 + 2.9); cal12(ax0 + 13.8, ay0 + 2.9, 24)
gilet(ax0 + 6.5, ay0 + 2.9); gilet(ax0 + 8.0, ay0 + 2.9)
# les grenades, au coin sud-est : a plus de 9 cases de la fleche, audit.py ne sait pas compter leur calibre
for gx, gy in ((16.6, 15.6), (17.2, 15.6), (17.2, 14.9)): C.pose("world_frag", ax0 + gx, ay0 + gy, 0, "ammo_pickup", ammoID="frag", ammoAmount=1)
soin(ax0 + 6.5, ay1 - 2.8); soin(ax0 + 7.5, ay1 - 2.8); soin(ax0 + 10.5, ay1 - 2.8); soin(ax0 + 11.5, ay1 - 2.8)
C.lampe((ax0 + ax1) / 2, (ay0 + ay1) / 2, "lights_2_cold", 200, CHAUD, 0, 1.0)
C.lampe(ax0 + 3, ay0 + 5, "lights_2_cold", 120, FROID, 0, .8)
C.lampe(ax1 - 3, ay1 - 3, "lights_2_cold", 120, FROID, 0, .8)

# ================= les corps : ce qui vaut le detour =================
R.seed("corps bunker")
mort(ax0 + 15.4, ay0 + 3.4, "merc", (soin,), pose="1_15", rot=0)          # armurerie : ceux qui sont morts avant de s'equiper
mort(ax0 + 14.6, ay1 - 2.9, "truck", (soin,), pose="3_8", rot=1.3)
for x, y, qui, butin in (
        (57.3, 119.6, "merc", ((soin,), (neuf, 12))),             # 0, garage : derriere la voiture
        (84.5, 119.3, "ped3", ((soin,),)),                        # 0, controle
        (88.6, 85.8, "bodyg", ((neuf, 15), (soin,))),             # 0, bureau
        (37.0, 184.3, "ped4", ((soin,), (neuf, 9))),              # -1, dortoir
        (93.6, 183.4, "bodyg", ((soin,),)),                       # -1 : a cote de la table de la carte
        (39.9, 354.4, "merc", ((soin,), (soin,), (cal12, 6))),    # -2 : au bout de la coursive, a cote de la carte
        (84.6, 345.6, "truck", ((soin,), (cal556, 30))),          # -2, atelier
        (84.8, 307.0, "ped2", ((soin,), (neuf, 9))),              # -2, atelier du nord
        (101.0, 347.3, "merc", ((soin,), (cal12, 6))),            # -2, entre deux groupes electrogenes
        (494.0, 63.0, "merc", ((soin,), (soin,), (cal762, 20))),  # -3, chambres du fond
        (494.0, 76.6, "ped3", ((soin,), (cal556, 30)))):
    X, Y = C.proche(x, y, 9)
    mort(X, Y, qui, *butin)
C.pose("big_locker_white_1", 494.6, 128.6, 0, "map_obstacle")      # -3, morgue : le recoin d'une case, bouche

# ================= infectes par etage : des groupes qu'on devine, piece par piece =================
R.seed("infectes bunker")
n, r, s, h, x_, t = "normal", "sprinter", "spitter", "screamer", "exploder", "tank"

# (colonne, ligne, classes) ; (.5, .5) = milieu du module. Rien dans les pieces d'arrivee ((1,2) sous le -0).
FOULE = [
    # rez-de-chaussee : 16, epars
    [(3, 1, [n]), (2, 0, [n, r]), (3, 0, [n]), (1, 1, [n]), (0, 0, [n, r]), (0, 2, [n]), (1, 0, [r]), (2, 3, [n, n]), (0, 3, [n]), (1, 4, [r, n]), (3, 4, [n]), (4, 4, [n])],
    # -1 : 26, par quatre ou cinq
    [(1, 0, [n, n, n, s]), (3, 0, [n, r, r, h]), (4, 3, [n, n, s, n, r]), (3, 4, [n, n, r, h]), (0, 4, [n, n, r, s]), (0, 1, [n, n, r, n, n])],
    # -2 : 36 dont le tank, jusqu'a sept
    [(1, 0, [n, n, r, r, x_, n, s]), (2, 0, [n, x_, h]), (4, 1, [n, r, s, x_, n]), (4, 4, [n, r, x_]), (2, 4, [n, n, n, x_, r, h]), (0, 3, [n, s, r, x_, n]), (1, 4, [n, x_, r, s]), (3, 1, [n, r])],
    # -3 : 44 dont 4 tanks et 12 explosifs, groupes meles
    [(1, 1, [t, x_, n, n]), (2, 0, [r, x_, n]), (4, 0, [n, r, x_, s]), (4, 3, [t, x_, x_, n, n]), (3, 4, [n, n, r, r, x_, h]), (1, 4, [t, x_, r, n, s]), (0, 2, [n, r, x_, x_, n]), (2, 3, [t, n, r, x_]), (3, 2, [n, h, x_, r]), (3, 0, [n, s, x_, r])],
]
for i, e in enumerate(ETAGES):
    for ci, cj, classes in FOULE[i]:
        x, y = e.x0 + PAS * ci + 7, e.y0 + PAS * cj + 7
        if (i, ci, cj) == (3, 3, 0): y += 3                  # devant la cabine, pas dedans
        C.groupe(x, y, classes, 2.6)
C.ennemi(*C.proche(ETAGES[2].x0 + 8, ETAGES[2].y0 + 21), t)     # le tank de l'etage -2, parmi les generateurs

# ================= lumieres par etage =================
R.seed("lumieres bunker")
def _lampe(e, i, j, coul, force, R_=170, clignote=False, dx=7, dy=7): C.lampe(e.x0 + PAS * i + dx, e.y0 + PAS * j + dy, "lights_2_cold", R_, coul, 0, force, clignote)

_e = ETAGES[0]                                              # froide, presque normale : une lampe par module
for i in range(5):
    for j in range(5):
        if (i, j) not in ((2, 2), (0, 1)): _lampe(_e, i, j, FROID, .95 if (i + j) % 2 else .75, 150, (i, j) == (1, 4))
_e = ETAGES[1]                                              # la moitie des neons sont morts
for k, (i, j) in enumerate(((0, 0), (2, 0), (3, 0), (4, 2), (4, 4), (2, 4), (0, 3), (0, 1), (2, 1), (1, 2), (3, 3), (2, 3))): _lampe(_e, i, j, FROID, .65, 150, k % 3 == 0)
_e = ETAGES[2]                                              # rouge de secours, qui bat
for k, (i, j) in enumerate(((0, 0), (1, 1), (2, 0), (4, 0), (4, 2), (4, 4), (2, 4), (0, 4), (0, 2), (1, 2), (3, 2), (2, 1), (2, 3))): _lampe(_e, i, j, ROUGE, .75, 150, k % 2 == 0)
_e = ETAGES[3]                                              # presque noire : la seule lumiere vivante est celle de l'antidote
for i, j in ((4, 2), (2, 4), (0, 3)): _lampe(_e, i, j, (80, 60, 70), .35, 80)
for e in ETAGES:
    cx, cy = axe(e); i = ETAGES.index(e)
    C.lampe(cx - 3, cy, "lights_2_cold", 110, (FROID, FROID, ROUGE, (80, 60, 70))[i], 0, (1.0, .7, .7, .45)[i])

# ================= corps et butin : plus genereux juste avant chaque descente =================
R.seed("corps bunker")
def _mort(e, i, j, qui, *butin, dx=7, dy=7):
    x, y = C.proche(e.x0 + PAS * i + dx, e.y0 + PAS * j + dy); mort(x, y, qui, *butin)

_e = ETAGES[0]
_mort(_e, 4, 1, "police", (neuf, 12), (soin,)); _mort(_e, 2, 0, "merc", (cal12, 8), (neuf, 9)); _mort(_e, 0, 0, "truck", (neuf, 12)); _mort(_e, 1, 4, "bodyg", (POMPE,), (cal12, 9))
_mort(_e, 3, 2, "merc", (soin,), (neuf, 15), (cal12, 6), dx=5, dy=4)                  # devant la grille
_e = ETAGES[1]
_mort(_e, 1, 0, "ped3", (neuf, 12), (soin,)); _mort(_e, 4, 3, "bodyg", (soin,), (soin,)); _mort(_e, 0, 4, "merc", (cal556, 20), (neuf, 12)); _mort(_e, 0, 1, "ped1", (neuf, 10)); _mort(_e, 3, 0, "merc", (MP5,), (neuf, 30), dx=4)
_mort(_e, 3, 2, "merc", (soin,), (cal556, 20), (gilet,), dx=5, dy=4)
_e = ETAGES[2]
_mort(_e, 0, 0, "truck", (cal12, 9), (soin,)); _mort(_e, 4, 1, "merc", (entame("hk417", "7.62x51MM", 8),), (cal762, 15), (soin,)); _mort(_e, 2, 4, "merc", (cal556, 20), (neuf, 18)); _mort(_e, 0, 3, "bodyg", (cal762, 12), (soin,)); _mort(_e, 4, 4, "truck", (cal12, 8))
_mort(_e, 3, 2, "merc", (soin,), (soin,), (cal762, 20), (cal556, 30), dx=5, dy=4)
_e = ETAGES[3]
_mort(_e, 2, 0, "merc", (entame("ar15", "5.56x45MM", 14, "reflex_sight"),), (cal556, 30), (soin,)); _mort(_e, 4, 1, "bodyg", (cal556, 20), (soin,)); _mort(_e, 4, 3, "merc", (cal762, 20), (soin,)); _mort(_e, 3, 4, "merc", (cal556, 30), (cal12, 9), (soin,))
_mort(_e, 0, 4, "bodyg", (cal556, 20), (cal762, 10)); _mort(_e, 0, 2, "merc", (cal556, 20), (soin,)); _mort(_e, 2, 1, "merc", (neuf, 18), (gilet,)); _mort(_e, 1, 1, "merc", (cal556, 30), (soin,), dx=4, dy=9)

# ================= hordes du retour =================
# Soin au calme dans la cour K9 (loin des infectes)
soin(120, 50); soin(122, 50)
C.lampe(121, 50, "lights_2_cold", 100, CHAUD, 0, .7)

# lampadaires de la cour K9 : le chemin vers le bunker ne tombe jamais dans le noir (sans clignote : pas de tirage)
for x, y, rot in ((110.5, 69.5, 1), (115.5, 88.5, 3), (127.5, 95.5, 3), (105.5, 97.5, 1)): reverbere(x, y, CHAUD, rot)

# Horde 1 : entre le portail de la base et le pont (K8-K6), ~24 avec 2 tanks
reserve("ds_antidote", (280, 185, 25), [n] * 8 + [r] * 6 + [x_] * 4 + [s] * 3 + [h] * 1 + [t] * 2)
# Horde 2 : sur le boulevard des embouteillages (K2-K1), ~32 toutes classes
reserve("ds_antidote", (240, 455, 30), [n] * 10 + [r] * 8 + [x_] * 6 + [s] * 4 + [h] * 3 + [t] * 1)
# Vagues dans la cour K9, devant le centre de securite : ce que Sean voit sur les ecrans (scene ds_securite)
reserve("ds_antidote", (118, 95, 14), [n] * 10 + [r] * 4 + [x_] * 2 + [s] * 2)


def etages_lua():
    """Etages du bunker et passages de l'un a l'autre, en px (voir files/scripts/floors.lua)."""
    px = lambda r: "x0 = %d, y0 = %d, x1 = %d, y1 = %d" % tuple(round(v * 16) for v in r)
    l = ["\t\t\t{ " + px((e.x0, e.y0, e.x0 + COTE, e.y0 + COTE)) + " },\n" for e in ETAGES]
    l.append("\t\t\t{ " + px(EGOUTS_BOITE) + " },\n")
    p = ["\t\t\t{ name = '%s', %s, x = %d, y = %d, %skey = '%s', sound = '%s'%s },\n" % (q.nom, px(q.rect), q.vers[0] * 16, q.vers[1] * 16,
         *(("to = %d, " % (q.a + 1), "ds_etage_%d" % q.a) if q.a >= 0 else ("", {-1: "ds_armurerie", -2: "ds_egouts", -3: "ds_surface"}[q.a])), q.son,
         ", scene = 'ds_securite'" if q.a == -2 else "") for q in LIAISONS]
    return "{\n\t\tlevels = {\n%s\t\t},\n\t\tlinks = {\n%s\t\t},\n\t}" % ("".join(l), "".join(p))
