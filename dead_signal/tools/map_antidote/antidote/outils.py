"""Outils communs aux lieux de la carte ANTIDOTE : la carte C, le contrat des troncons, les materiaux, les corps et leur butin.
Coordonnees en cases, y vers le bas."""
import contextlib
from collections import namedtuple
import numpy as np
from moteur import Carte
import militaire as A                                        # decor de l'armee : A.char, A.blinde, A.camion, A.sacs, A.barbeles...

C = Carte(500, 500, 0, 137); R = C.rng                       # 500 x 500 : le maximum de l'editeur du jeu (map_editor.lua, mapEditor.MAX_MAPSIZE)

# --- contrat des troncons ---
# Entre deux lieux K, la route se separe en deux passages, et deux seulement : A, la route large et eclairee que suit la fleche ; B, plus etroit et plus sombre.
# Chaque troncon a son fichier et n'ecrit que dans ses zones (rectangles x0, y0, x1, y1 inclus, bords compris) : « with troncon("T1"): » le verifie.
# Le lieu K d'ou il part est a lui. terrain.py pose d'abord la charpente : couloirs ouverts, immeubles fermes, canal, foret, cloture.
DEMI_A, TROTTOIR_A = 5, 8                                    # demi-largeurs de A : chaussee, puis facade a 9 cases de l'axe
CENTRE, BUNKER = (38, 221), (20, 23)                         # decalage du centre commercial et du bunker, ecrits pour l'ancienne carte
K = {1: (150, 440), 2: (330, 440), 3: (330, 335), 4: (450, 335), 5: (450, 252), 6: (200, 252), 7: (200, 168), 8: (360, 146), 9: (118, 100)}
PLACES = {1: (133, 423, 167, 473), 2: (303, 423, 347, 473), 3: (303, 309, 347, 352), 4: (427, 309, 467, 352), 5: (427, 218, 467, 269), 6: (173, 218, 217, 269), 7: (173, 151, 217, 199), 8: (343, 129, 377, 192), 9: (107, 38, 136, 115)}
Troncon = namedtuple("Troncon", "zones de vers A B demi_b traverse")  # A, B : axes ; demi_b : demi-largeur ouverte de B ; traverse : x du passage de A a B, large de 7 cases
TRONCONS = {
    "T1": Troncon([(133, 390, 283, 499)], 1, 2, [K[1], K[2]], [(150, 468), (330, 468)], 4, 226),                              # boulevard ; rue des livraisons
    "T2": Troncon([(284, 353, 372, 499)], 2, 3, [K[2], K[3]], [(308, 440), (308, 335)], 4, None),                             # avenue ; cours et arriere-boutiques
    "T3": Troncon([(284, 285, 408, 352)], 3, 4, [K[3], K[4]], [(330, 313), (450, 313)], 4, None),                             # rue de l'hopital ; ecole et gymnase
    "T4": Troncon([(409, 270, 490, 372)], 4, 5, [K[4], K[5]], [(432, 335), (432, 252)], 4, None),                             # avenue des barricades ; immeubles traverses
    "T5": Troncon([(218, 217, 490, 269), (218, 270, 408, 284)], 5, 6, [K[5], K[6]], [(450, 228), (200, 228)], 4, 322),        # avenue des chars ; quai et entrepots
    "T6": Troncon([(150, 200, 217, 290)], 6, 7, [K[6], K[7]], [(180, 252), (180, 168)], 2, None),                             # pont ; ecluse
    "T7": Troncon([(150, 147, 342, 199)], 7, 8, [K[7], (360, 168), K[8]], [(200, 188), (360, 188), K[8]], 3, 280),            # route militaire ; tranchees et sentier
    "T8": Troncon([(137, 20, 400, 146), (343, 147, 400, 199)], 8, 9, [K[8], (360, 100), K[9]], [K[8], (360, 70), (118, 70)], 4, 245),  # allee centrale ; hangars
}


@contextlib.contextmanager
def troncon(nom):
    """Ouvre un troncon : tirages au sort a lui (les autres ne bougent pas), et refus de tout ce qui depasse de ses zones."""
    R.seed(nom); avant = [g.copy() for g in (C.sol, C.mur, C.toit)]; vus = {id(d) for l in (*C.obj.values(), *C.npc.values()) for d in l}
    yield TRONCONS[nom]
    dedans = lambda x, y: any(a <= x < c + 1 and b <= y < d + 1 for a, b, c, d in TRONCONS[nom].zones)
    cases = [(int(x), int(y)) for g, v in zip((C.sol, C.mur, C.toit), avant) for y, x in np.argwhere(g != v) if not dedans(x, y)]
    objets = [(c, round(d["x"] / 16), round(d["y"] / 16)) for g in (C.obj, C.npc) for c, l in g.items() for d in l if id(d) not in vus and not dedans(d["x"] / 16, d["y"] / 16)]
    assert not cases and not objets, "%s ecrit hors de ses zones : cases %s, objets %s" % (nom, cases[:5], objets[:5])


BETON, BRIQUE, BRIQUE2, HAIE, MURET, GRILLE, VITRE, VITREC, BARREAUX, GARDE, FOURRE = 3, 12, 13, 7, 6, 22, 10, 11, 29, 27, 17
ROUTE, LIGNE_H, LIGNE_V, TROTTOIR, HERBE, TERRE, EAU, DALLE = [1067] * 11 + [13], 1393, 1394, 1306, 1398, 137, 1069, 1333
CARRELAGE = [934] * 5 + [929] * 2                            # dalles grises du centre commercial
FROID, CHAUD, ROUGE, VERT = (170, 185, 206), (214, 176, 120), (214, 44, 34), (120, 200, 130)
VOIT = ["Car_1", "Car_2", "Car_3", "Car_4", "Car_5_5", "Car_6_4", "Car_7_6", "Car_8_3", "Car_9_4", "Car_12_5"]
MORTS_BOIS = ["Tree_big_1", "Tree_medium_1", "tree_small_1"]  # les arbres sans feuilles de la planque du jeu
ARBRES = ["tree_1_1", "tree_1_2", "tree_1_3", "tree_1_4", "tree_2_1", "tree_2_2", "tree_2_3", "tree_2_4"]
BUISSONS = ["bush_1_1", "bush_1_2", "bush_1_3", "bush_1_4"]; SACS = ["Trash_bag_1", "Trash_bag_2", "Trash_bag_3", "Trash_bag_5", "Trash_bag_6", "Trash_bag_7"]
PAPIERS = ["Paper_1", "Paper_2", "Paper_3", "Paper_4", "Paper_5", "Paper_6"]; SANG = ["death_1_blood_%d" % i for i in (1, 2, 3, 5, 8, 9, 10)]
CARTONS = ["Cardboard_1", "Cardboard_2", "Cardboard_3", "Cardboard_4"]; TACHES = ["stain_petrol_1", "stain_petrol_2", "stain_petrol_3", "stain_petrol_4"]
VERRE = ["Broken_glass_1", "Broken_glass_2", "Broken_glass_3", "Broken_glass_4", "Broken_glass_5"]; BAGAGES = ["Case_1", "Case_2", "Backpack_1", "Backpack_3", "Backpack_5", "Backpack_10", "Clothes_1", "Clothes_10", "Clothes_17", "Clothes_20"]
SALON = ["sofa_3x1_24", "shelf_wooden_2", "Cabinet_2", "cabinet", "bookshelf_1", "nightstand2", "plant_3", "closet_hideable"]; CUISINE = ["Kitchen_stove_8", "Fridge_1_top", "Sink_3", "Cupboard_7", "Cupboard_3", "cabinet2"]
ATELIER = ["shelves_1", "shelves_2", "wooden_box_2", "Pallet_8", "cnc_machine_2", "big_locker_grey_1", "tire_6", "Barrel_top_1"]; STOCK = ["Warehouse_shelves_%d" % i for i in (1, 2, 4, 5, 6, 7, 8, 9)]
MILI = ["locker_1", "locker_1", "big_locker_grey_1", "big_locker_white_1", "shelves_1", "wooden_box_10", "box_wood_3"]; LABO = ["industrial_terminal_1", "industrial_terminal_2", "server_rack_1", "server_rack_3", "server_rack_4", "lab_gas_cylinder_2_5", "big_locker_white_1", "table_office_25"]
SUD, OUEST, NORD, EST = 0, 1, 2, 3                           # sens d'une voiture : l'avant de son image regarde vers le bas


# --- butin ---
def munitions(x, y, ident, n, quad): C.pose(quad, x, y, R.uniform(0, 4), "ammo_pickup", ammoID=ident, ammoAmount=n)
def neuf(x, y, n=15): munitions(x, y, "9x19MM", n, "9x19mm_box")
def cal12(x, y, n=8): munitions(x, y, "12G", n, "12gauge_box")
def cal556(x, y, n=30): munitions(x, y, "5.56x45MM", n, "5.56x45mm_box")
def cal762(x, y, n=20): munitions(x, y, "7.62x51MM", n, "762x51mm_box")
def soin(x, y): C.pose("Bandages_2", x, y, R.uniform(0, 4), "bandage")
def gilet(x, y): C.pose("armor_kevlar", x, y, 0, "armor")
def carte_acces(x, y, cle, quad): C.pose(quad, x, y, R.uniform(0, 4), "keycard", keyID=cle)


def arme(ident, cal, plein, *mods, reserve=0):
    """Arme au sol, champs releves sur les dropped_weapon des cartes du jeu. mods : accessoires du jeu."""
    def poser(x, y):
        C.brut("dropped_weapon", x=x * 16, y=y * 16, depth=35, prefab="generic_weapon", reserve=reserve, virtualHeight=90, angle=R.uniform(0, 6.28),
               weapon={"ammoType": cal, "curVelSpread": 0, "firemode": 1, "hitSkillIncreaseAmount": 0, "id": ident, "lookSpread": 0, "lookSpreadRestore": 0, "mag": plein, "mods": [{"id": m} for m in mods] or {},
                       "pendingImpacts": {}, "shotsFired": 0, "spreadSine": 0, "uid": 900 + len(C.obj.get("dropped_weapon", [])), "weaponBlock": 0})
    return poser


def nid(x, y, angle=0):
    """Poste de tir face au sud (angle 0) : la mitrailleuse derriere trois murets de sacs ; ouvert dans le dos."""
    a = angle * C.pi / 2; p = lambda u, v: (x + u * C.cos(a) - v * C.sin(a), y + u * C.sin(a) + v * C.cos(a))
    A.rangee(C, A.sacs, *p(-1.5, 2.6), 2, angle)
    for u in (-3.6, 3.6): A.sacs(C, *p(u, .6), angle + 1)
    A.mitrailleuse(C, *p(0, .2), angle)


# accessoires vus sur ces armes dans les cartes du jeu (iv2_map13_side, 15, 16) ; ceux du MP5 dans game/weapons/mp5.lua
POMPE, MP5, MP5_TAMBOUR = arme("remington_870", "12G", 5, reserve=6), arme("mp5", "9x19MM", 30), arme("mp5", "9x19MM", 30, "drum_magazine")
AR15, FAMAS, G36 = arme("ar15", "5.56x45MM", 30, "reflex_sight", "foregrip"), arme("famas", "5.56x45MM", 30, "extended_magazine", "foregrip", "compensator"), arme("g36c", "5.56x45MM", 30)
HK417, SAIGA = arme("hk417", "7.62x51MM", 10, "extended_magazine"), arme("saiga12k", "12G", 5, "drum_magazine", "compensator")


# --- corps ---
def mort(x, y, qui, *butin, pose="", rot=None):
    """Un corps (image du jeu) et, juste a cote, ce qu'il portait. butin : (fonction, arguments...)."""
    q = "%s_death_%s" % (qui, pose or R.choice(["1_15", "3_8", "4_16", "2_13"])); w, h = C.dim[q]; a = R.uniform(0, 4) if rot is None else rot
    for _ in range(2): C.pose(R.choice(SANG), x + R.uniform(-.7, .7), y + R.uniform(-.7, .7), R.uniform(0, 4))
    C.brut("map_decor", quad=q, x=x * 16 - w / 2, y=y * 16 - h / 2, angle=a * 1.5708, depth=20, virtualHeight=15); C.morts.append((x, y, qui)); t0 = R.uniform(0, 6.28)
    for i, (f, *k) in enumerate(butin):
        for essai in range(200):
            t = t0 + i * 6.28 / max(3, len(butin)) + essai * .37; d = 1.25 + essai * .006; X, Y = x + C.cos(t) * d, y + C.sin(t) * d
            if C.libre(X, Y, 6) and not any(C.mur[int(y + (Y - y) * u), int(x + (X - x) * u)] for u in (.3, .6, .9)): f(X, Y, *k); break
        else: raise SystemExit("pas de place pour l'equipement du corps en %s,%s" % (x, y))


def corps(x, y, qui, pose="", rot=None):
    """Un corps sans rien a prendre, de l'autre cote d'une grille ou sous une epave : simple decor."""
    q = "%s_death_%s" % (qui, pose or R.choice(["1_15", "3_8", "4_16", "2_13"])); w, h = C.dim[q]
    C.pose(R.choice(SANG), x, y, R.uniform(0, 4)); C.brut("map_decor", quad=q, x=x * 16 - w / 2, y=y * 16 - h / 2, angle=(R.uniform(0, 4) if rot is None else rot) * 1.5708, depth=20, virtualHeight=15)


# --- decor ---
def ferme(x0, y0, x1, y1, mur=BRIQUE): C.piece(x0, y0, x1, y1, mur, 0, toit=False)      # immeuble ferme : quatre murs, rien dedans, comme sur les cartes du jeu
def debris(x0, y0, x1, y1, n): C.semer(PAPIERS + SANG[:3] + TACHES, x0, y0, x1, y1, n, 0); C.semer(SACS + CARTONS, x0, y0, x1, y1, max(1, n // 4), 4, "map_decor")
def voiture(q, x, y, sens, dev=0, portieres=False, bagages=0):
    """Voiture arretee ; sens = SUD, OUEST, NORD ou EST, dev = ecart en quarts de tour. Vitres et bagages autour, du cote libre."""
    C.pose(VOIT[q] if isinstance(q, int) else q, x, y, sens + dev)
    for _ in range(bagages):
        for _ in range(60):
            X, Y = x + R.uniform(-4, 4), y + R.uniform(-4, 4)
            if C.libre(X, Y, 6): C.pose(R.choice(BAGAGES), X, Y, R.uniform(0, 4), "map_decor"); break
def verre(x, y, n=3):
    for _ in range(n): C.pose(R.choice(VERRE), x + R.uniform(-1.6, 1.6), y + R.uniform(-1.6, 1.6), R.uniform(0, 4))
def reverbere(x, y, coul=CHAUD, rot=1, R_=190, force=1.0, clignote=False, genre="Streetlight_1"): C.lampe(x, y, genre, R_, coul, rot, force, clignote)


# --- hordes du retour ---
def reserve(apres, lieu, classes):
    """Horde qui n'arrive qu'une fois la scene `apres` passee : posee dans une salle close, puis deplacee autour de lieu = (x, y, rayon). Voir files/scripts/far_sleep.lua."""
    C.reserves.append((apres, lieu, classes))
def poser_reserves():
    """Appele par carte_antidote.py une fois toute la carte posee : une salle close par horde, loin de tout, et une place libre pour chacun. Remplit C.hordes : (scene, salle, {identifiant: (x, y)}).
    Chaque place est verifiee avec la regle de l'audit : un infecte (rayon 11 px, toutes cartes, crochetage) doit pouvoir s'en approcher a 10 px sans mur entre."""
    from audit import Terrain, cles_de, RI                      # importe ici : audit n'importe outils qu'en différé, pas de cycle
    T = Terrain(C); sp = C.obj["player_spawn"][0]
    vi = T.atteint(T.bloque(RI, cles_de(C), True), (sp["x"] / 16, sp["y"] / 16))
    for i, (apres, (x, y, rayon), classes) in enumerate(C.reserves):
        x0, y0 = 420 + 24 * (i % 3), 420 + 24 * (i // 3); C.piece(x0, y0, x0 + 20, y0 + 20, BETON, DALLE); places = {}; x, y = C.proche(x, y)
        for k, q in enumerate(classes):
            for _ in range(4000):
                X, Y = x + R.uniform(-rayon, rayon), y + R.uniform(-rayon, rayon); n = int(C.hypot(X - x, Y - y) * 2) + 1
                if (C.libre(X, Y) and all(C.hypot(X - a, Y - b) > 1.5 for a, b in places.values())
                        and not any(C.mur[int(y + (Y - y) * t / n), int(x + (X - x) * t / n)] for t in range(n))
                        and T.pres(vi, X, Y, 10)): break
            else: raise SystemExit("reserve %s : pas de place autour de %d,%d" % (apres, x, y))
            places[C.ennemi(x0 + 2.5 + k % 8 * 2.2, y0 + 2.5 + k // 8 * 2.2, q)["id"]] = (X, Y)
        C.hordes.append((apres, (x0, y0, x0 + 21, y0 + 21), places))


# --- foret ---
def tache(x, y, a, b, t):
    """Tache de sol aux bords irreguliers."""
    for j in range(int(y - b * 1.5), int(y + b * 1.5) + 1):
        for i in range(int(x - a * 1.5), int(x + a * 1.5) + 1):
            if 0 <= i < C.W and 0 <= j < C.H and ((i - x) / a) ** 2 + ((j - y) / b) ** 2 < 1 + R.uniform(-.35, .25): C.sol[j, i] = t
def sentier(points, large):
    """Clairieres et chemins : terre a moins de large cases de la ligne brisee, bords irreguliers. Rend les cases ouvertes."""
    o = set()
    for (a, b), (c, d) in zip(points, points[1:]):
        n = int(C.hypot(c - a, d - b) * 2) + 1
        for k in range(n + 1):
            x, y, r = a + (c - a) * k / n, b + (d - b) * k / n, large + R.uniform(-.5, .5)
            o |= {(i, j) for j in range(int(y - r), int(y + r) + 1) for i in range(int(x - r), int(x + r) + 1) if (i + .5 - x) ** 2 + (j + .5 - y) ** 2 < r * r}
    for i, j in o: C.sol[j, i] = TERRE; C.mur[j, i] = 0
    return o
def lisiere(ouvert, x0, y0, x1, y1, garder=lambda x, y: False):
    """Fourre bas autour des cases ouvertes, dans le rectangle : il arrete les corps, ni la vue ni les tirs."""
    for i, j in ouvert:
        for a in (-1, 0, 1):
            for b in (-1, 0, 1):
                x, y = i + a, j + b
                if (x, y) not in ouvert and x0 <= x <= x1 and y0 <= y <= y1 and not garder(x, y): C.mur[y, x] = FOURRE; C.sol[y, x] = TERRE
def bois(x0, y0, x1, y1, n, quads=MORTS_BOIS, eviter=None):
    """Arbres de decor derriere les haies : aucune collision."""
    for _ in range(n * 30):
        if n <= 0: return
        x, y = R.uniform(x0, x1), R.uniform(y0, y1)
        if not (eviter and eviter(x, y)): C.pose(R.choice(quads), x, y, R.uniform(0, 4), "map_decor"); n -= 1
