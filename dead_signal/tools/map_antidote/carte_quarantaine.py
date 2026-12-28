#!/usr/bin/env python3
"""DEAD SIGNAL - carte QUARANTAINE, arene des vagues, construite de zero (aucune carte d'un tiers).

Une place eclairee au croisement de deux rues. Quatre batiments d'angle, un par quartier, chacun
avec sa lumiere : blanc froid (pharmacie), jaune (garage), vert (supermarche), rouge (bar).
Une ruelle fait le tour. Toute piece a deux issues au moins : on revient toujours a la place.
Les zombies arrivent des quatre bouts de rue, signales en rouge, et des quatre coins de la ruelle.
A l'ouest et a l'est, la grand-rue continue dans deux ailes : relais, entrepot puis depot, ou le mod
pose armes et munitions (scripts/scavenge.lua), les meilleures au plus loin. Le joueur
demarre au centre de la place, qui est aussi celui de la carte : elle reste degagee pour sa base.

Autour de ce quartier, un boulevard et quatre zones ouvertes (quarantaine_dehors.py) : la carte fait trois fois sa surface.

Regles de la carte, a tenir partout :
1. Jour : on sort de l'avant-poste, au centre, on fouille, on revient. Nuit : on defend l'emetteur.
2. Quatre axes d'attaque, les quatre rues ; chacun a sa barricade et ses emplacements de tourelle (scripts/base.lua).
3. Plus c'est loin, mieux c'est paye, et plus c'est garde. La pharmacie donne des soins, le barrage militaire des munitions.
4. Ce qui arrete a l'air d'un mur, d'un meuble, d'un vehicule ou d'une barricade ; tout ce qui est plat se traverse ; ce qui
   se ramasse ou s'utilise est signale par le jeu et le mod de la meme facon.
5. Aucun decor ne contredit ces regles : pas de cloison sans raison, pas d'objet au milieu d'une rue.

Genere files/maps/quarantine.gdsmap. Lit _reference/ (jeu extrait, jamais redistribue).
Usage : python3 carte_quarantaine.py [--sans-cuisson] [sortie.gdsmap]"""
import math, os, re, sys
from moteur import Carte, RACINE
from audit import RI, Terrain, battants
import passages
import quarantaine_dehors as D
import militaire as M

W, H = 132, 108                                              # la place est au centre : cases 65-66, 53-54
CX, CY = W // 2, H // 2                                        # W et CX : l'arene seule, construite puis glissee de AILE cases
AILE = 48; LARG = W + 2 * AILE                                 # le quartier boucle : une aile de chaque cote
MX, MY = 56, 54; LG, HT = LARG + 2 * MX, H + 2 * MY            # la carte entiere : le quartier, et les dehors tout autour
BETON, BRIQUE, BRIQUE2, HAIE, MURET, GRILLE, VITRE, BARREAUX = 3, 12, 13, 7, 6, 22, 10, 29
ROUTE, TROTTOIR, TERRE, HERBE, DALLE = [1068] * 6 + [926] * 2, [1306] * 5 + [1319], 137, 1398, 1333
BLANC, JAUNE, VERT, ROUGE, NEUTRE = (176, 192, 214), (222, 184, 118), (134, 206, 150), (224, 74, 58), (186, 190, 196)
ARBRES = ["tree_1_%d" % i for i in (1, 2, 3, 4)] + ["tree_2_%d" % i for i in (1, 2, 3, 4)]
SACS = ["Trash_bag_%d" % i for i in (1, 2, 3, 5, 6, 7)]; CARTONS = ["Cardboard_%d" % i for i in (1, 2, 3, 4)]
PAPIERS = ["Paper_%d" % i for i in range(1, 7)]; SANG = ["death_1_blood_%d" % i for i in (1, 2, 3, 5, 8, 9, 10)]
TACHES = ["stain_petrol_%d" % i for i in (1, 2, 3, 4)]
STOCK = ["Warehouse_shelves_%d" % i for i in (1, 2, 4, 5, 6, 7, 8, 9)]

C = Carte(LG, HT, 0, 41); R = C.rng
C._glisser(-(MX + AILE), -MY)                                  # l'arene s'ecrit dans son repere (0 a W), voir sections 8 et 9


# ================= outils =================
def mort(x, y, qui, *butin, pose="1_15"):
    """Un corps (image du jeu) et, juste a cote, ce qu'il portait : une boite de 9 mm ou un bandage."""
    q = "%s_death_%s" % (qui, pose); w, h = C.dim[q]
    for _ in range(2): C.pose(R.choice(SANG), x + R.uniform(-.7, .7), y + R.uniform(-.7, .7), R.uniform(0, 4))
    C.brut("map_decor", quad=q, x=x * 16 - w / 2, y=y * 16 - h / 2, angle=R.uniform(0, 6.28), depth=20, virtualHeight=15); C.morts.append((x, y, qui))
    for i, quoi in enumerate(butin):
        for essai in range(200):
            t = i * 3.1 + essai * .37; X, Y = x + math.cos(t) * (1.25 + essai * .006), y + math.sin(t) * (1.25 + essai * .006)
            if C.libre(X, Y, 6): break
        else: raise SystemExit("pas de place pour l'equipement du corps en %s,%s" % (x, y))
        if quoi == "soin": C.pose("Bandages_2", X, Y, R.uniform(0, 4), "bandage")
        else: C.pose("9x19mm_box", X, Y, R.uniform(0, 4), "ammo_pickup", ammoID="9x19MM", ammoAmount=quoi)


def arbre(x, y):
    """Feuillage qui s'efface sous la souris, sous lequel on passe : un tronc solide, cache par les feuilles, faisait un mur invisible.
    « tronc » ne sert qu'a la construction (rien n'est pose au pied d'un arbre) et disparait avant les controles."""
    C.pose(R.choice(ARBRES), x, y, R.uniform(0, 4), "map_decor_fade"); C.obst.append((x * 16, y * 16, 12, 12, 0, "tronc"))


class Quartier:
    """Repere commun aux quatre quartiers : (0,0) = coin de la carte, x et y grandissent vers la place."""
    def __init__(s, est, sud): s.est, s.sud = est, sud
    def x(s, v): return W - 1 - v if s.est else v
    def y(s, v): return H - 1 - v if s.sud else v
    def rect(s, x0, y0, x1, y1): a, b, c, d = s.x(x0), s.x(x1), s.y(y0), s.y(y1); return min(a, b), min(c, d), max(a, b), max(c, d)
    def point(s, x, y): return (W - x if s.est else x), (H - y if s.sud else y)      # positions decimales
    def tour(s, rot): return rot + (2 if s.est else 0) if rot % 2 else rot + (2 if s.sud else 0)
    def pose(s, q, x, y, rot=0, *a, **k): return C.pose(q, *s.point(x, y), s.tour(rot), *a, **k)
    def piece(s, x0, y0, x1, y1, mur, sol): C.piece(*s.rect(x0, y0, x1, y1), mur, sol)
    def ligne(s, x0, y0, x1, y1, mur): C.ligne(*s.rect(x0, y0, x1, y1), mur)
    def porte(s, x, y, sens, quad): C.porte(s.x(x), s.y(y), sens, quad)       # fermee au depart, comme toute porte du jeu ; jamais verrouillee
    def meubler(s, x0, y0, x1, y1, *a): C.meubler(*s.rect(x0, y0, x1, y1), *a)
    def lampe(s, x, y, *a, **k): C.lampe(*s.point(x, y), *a, **k)
    def mort(s, x, y, *a, **k): mort(*s.point(x, y), *a, **k)


NO, NE, SO, SE = Quartier(False, False), Quartier(True, False), Quartier(False, True), Quartier(True, True)

# ================= 1. SOL : deux rues, une place, une ruelle autour =================
C.tapis(3, 3, W - 4, H - 4, DALLE)                          # cours pavees : plus de grands vides de terre nue
for q in (NO, NE, SO, SE):
    for _ in range(30):                                      # touffes d'herbe aux bords irreguliers dans la ruelle
        x, y = (R.randint(9, 58), R.randint(6, 15)) if R.random() < .55 else (R.randint(9, 19), R.randint(6, 46)); a, b = R.uniform(1.4, 4), R.uniform(1.2, 2.8)
        for j in range(y - 4, y + 5):
            for i in range(x - 5, x + 6):
                if 3 <= i < 60 and 3 <= j < 48 and ((i - x) / a) ** 2 + ((j - y) / b) ** 2 < 1 + R.uniform(-.4, .3): C.sol[q.y(j), q.x(i)] = HERBE
C.tapis(60, 3, 71, H - 4, TROTTOIR); C.tapis(3, 48, W - 4, 59, TROTTOIR)
C.tapis(62, 3, 69, H - 4, ROUTE); C.tapis(3, 50, W - 4, 57, ROUTE)
# Au croisement, les rues continuent. Les quatre angles sont les abords des batiments, chacun son sol.
for x0, y0, x1, y1, sol in ((44, 36, 59, 47, TROTTOIR), (72, 36, 87, 47, 75), (44, 60, 59, 71, DALLE), (72, 60, 87, 71, 75)): C.tapis(x0, y0, x1, y1, sol)

# ================= 2. LIMITES : murs aveugles, grilles au bout des rues =================
for q in (NO, NE, SO, SE):
    C.tapis(*q.rect(2, 2, 8, 47), 0); C.tapis(*q.rect(2, 2, 59, 5), 0)
    q.ligne(8, 5, 8, 47, BRIQUE if q.est == q.sud else BRIQUE2); q.ligne(8, 5, 59, 5, BRIQUE if q.est == q.sud else BRIQUE2); q.ligne(59, 2, 59, 5, BETON)
for x0, y0, x1, y1 in ((59, 2, 72, 2), (59, H - 3, 72, H - 3)): C.ligne(x0, y0, x1, y1, GRILLE)

# ================= 3. LES QUATRE BATIMENTS =================
# Meme plan dans les quatre quartiers, pour apprendre l'arene en une partie : grande salle (rue + place), reserve
# (ruelle), boutique (place + autre rue). Trois portes par salle au moins.
STYLES = {NO: (BRIQUE2, 931, 932, 934, "Door_office"), NE: (BETON, 75, DALLE, 75, "Door_metal"), SO: (BRIQUE, 893, 922, 893, "Door_wood"), SE: (BRIQUE2, 929, 75, 929, "Door_metal")}
PORTES = {"Door_office": "door_office_1_1", "Door_metal": "Door_metal_1", "Door_wood": "Door_wood_1"}
for q, (mur, salle, reserve, boutique, porte) in STYLES.items():
    q.piece(40, 16, 59, 35, mur, salle); q.piece(20, 16, 40, 36, mur, reserve); q.piece(20, 36, 43, 47, mur, boutique)
    for x, y, sens in ((52, 35, "h"), (59, 25, "v"), (40, 26, "v"), (20, 24, "v"), (30, 16, "h"), (31, 36, "h"), (43, 42, "v"), (30, 47, "h")): q.porte(x, y, sens, PORTES[porte])
    for a in ((59, 18, 59, 21), (59, 29, 59, 32), (45, 35, 48, 35), (55, 35, 57, 35), (22, 47, 26, 47), (34, 47, 39, 47)): q.ligne(*a, VITRE)      # vitrines : on voit la rue depuis l'interieur

# --- pharmacie (nord-ouest) ---
NO.meubler(40, 16, 59, 35, ["big_locker_white_1", "Sink_3", "big_locker_white_1", "Cabinet_2"], .6)
for y in (21.5, 26, 30.5): NO.pose("bed_single_1", 46.85, y, 1); NO.pose("bed_single_1", 53.15, y, 1)   # 36 px entre les deux : on passe, meme porte ouverte
NO.meubler(20, 16, 40, 36, STOCK, .7); [NO.pose("Warehouse_shelves_%d" % k, x, y) for k, x, y in ((4, 26.5, 21.5), (2, 33.5, 21.5), (1, 26.5, 26), (5, 33.5, 26), (2, 26.5, 30.6), (4, 34, 30.6))]
NO.meubler(20, 36, 43, 47, ["shelves_1", "shelves_2", "big_locker_white_1", "Cabinet_2"], .75); NO.pose("table_office_9", 36.5, 42, 1)
# --- garage (nord-est) ---
NE.meubler(40, 16, 59, 35, ["shelves_1", "shelves_2", "big_locker_grey_1", "Barrel_top_1", "toolbox_4"], .65); NE.pose("Car_5_5", 46.5, 23, 1.1); NE.pose("Car_9_4", 53.05, 28.85, .15); NE.pose("tire_6", 50, 20.5); NE.pose("tire_6", 50.9, 21.3)
NE.meubler(20, 16, 40, 36, STOCK + ["cnc_machine_2", "wooden_box_2"], .7); NE.pose("cnc_machine_4", 30, 26); NE.pose("Pallet_8", 25.6, 21.4); NE.pose("wooden_box_10", 34.6, 21.2); NE.pose("wooden_box_2", 25.8, 30.8); NE.pose("tire_6", 34.4, 30.6); NE.pose("tire_6", 35.3, 31.2)
NE.meubler(20, 36, 43, 47, ["locker_1", "big_locker_grey_1", "Cabinet_2"], .6); NE.pose("sofa_3x1_24", 26, 42, 1); NE.pose("table_office_9", 36.5, 41.5)
# --- bar (sud-ouest) ---
SO.meubler(40, 16, 59, 35, ["sofa_3x1_24", "plant_3", "Cabinet_2", "sofa_3x1_24"], .55)
for x, y in ((46, 21.5), (52.5, 21.5), (46, 28.5)): SO.pose("Table_wood_2x3_1", x, y); SO.pose("Chair_2", x - 2.1, y + .2, 1); SO.pose("Chair_fell", x + 2.2, y - .3, .7, "map_decor")
SO.pose("pool_bed", 53, 28.5)
SO.meubler(20, 16, 40, 36, ["Kitchen_stove_8", "Fridge_1_top", "Sink_3", "Cupboard_7", "Cupboard_3"], .7); SO.pose("Table_wood_6x2_5", 30, 23.4); SO.pose("Table_wood_6x2_5", 30, 29)
SO.meubler(20, 36, 43, 47, ["bookshelf_1", "nightstand2", "cabinet", "sofa_3x1_24"], .6); SO.pose("bed_9", 36, 42, 1)
# --- supermarche (sud-est) : rayons en travers, on tourne autour ---
for x in (45.5, 50, 54.5):
    for y in (21.5, 29.5): SE.pose("Warehouse_shelves_%d" % R.choice((1, 2, 4, 5)), x, y, 1)
SE.meubler(40, 16, 59, 35, ["Fridge_1_top", "Fridge_2_top", "Fridge_1_top"], .5)
SE.meubler(20, 16, 40, 36, STOCK + ["Pallet_8", "wooden_box_2"], .75); SE.pose("Pallet_8", 27, 26); SE.pose("wooden_box_5", 33, 25.6); SE.pose("Pallet_8", 34.4, 20.8); SE.pose("wooden_box_10", 26, 21); SE.pose("Pallet_7", 26.6, 31); SE.pose("wooden_box_2", 34.6, 30.8)
SE.meubler(20, 36, 43, 47, ["shelves_1", "shelves_2", "Fridge_2_top"], .7); SE.pose("table_office_9", 36.5, 42, 1)

# ================= 4. LE CARREFOUR (son avant-poste est pose en section 10) =================
# Abords, hors de l'avant-poste.
for x, y, rot in ((CX - 13, CY - 13, 0), (CX + 13, CY - 13, 1), (CX + 13, CY + 13, 2), (CX - 13, CY + 13, 3)): C.lampe(x, y, "Streetlight_1", 360, BLANC, rot, .85)
# Rien de solide autour de la place : on voit l'avant-poste de loin et on y court de partout. Le camp de soins est au sol.
for i in range(3):
    C.pose("mattress_single_6", 47 + i * 3, 40.25, 0, "map_decor"); C.pose("mattress_single_11", 47 + i * 3, 44.2, 0, "map_decor")
# La pharmacie (nord-ouest) donne des soins.
for x, y in ((43.5, 19), (56.5, 19), (43.5, 33)): C.pose("Bandages_2", x, y, 0, "bandage")
for x, y in ((45.8, 37.8), (86.2, 37.8), (86.2, 70.2), (45.8, 70.2)): arbre(x, y)

# ================= 5. LES RUES : epaves, barrages, rouge au bout =================
for q, x, y, a in (("Car_3", 62.6, 16.4, 0), ("Car_7_6", 69.4, 27, 2), ("Car_5_5", 62.6, 93.6, 2), ("Car_6_4", 69.4, 82, 0), ("Car_8_3", 18, 50.6, 1), ("Car_1", 32.5, 57.4, 3), ("Car_12_5", 113, 57.4, 1), ("Car_9_4", 99, 50.6, 3)): C.pose(q, x, y, a)
for x, y, a in ((63, 8.6, 0), (68.6, 9.4, .15), (63.2, 98.9, .1), (68.8, 98.4, 0)): C.pose("roadblock_3", x, y, a)
for x, y in ((66, 5.4), (66, H - 5.4), (5.4, 54), (W - 5.4, 54)): C.lampe(x, y, "lights_2_cold", 170, ROUGE, clignote=True)       # rouge = ils arrivent par la
for x, y, rot in ((60.6, 20, 0), (71.4, 31, 2), (71.4, 88, 2), (60.6, 77, 0), (24, 48.6, 1), (37, 59.4, 3), (108, 59.4, 3), (95, 48.6, 1)): C.lampe(x, y, "Streetlight_1", 170, NEUTRE, rot, .9)
C.feu(14, 10.5); C.feu(W - 14, 10.5); C.feu(14, H - 10.5); C.feu(W - 14, H - 10.5)                                               # un feu a chaque coin de la ruelle
for q in (NO, NE, SO, SE):
    for x, y in ((25, 7.6), (36, 12.8), (47, 8), (10.6, 20), (17, 30.5), (10.8, 40)): arbre(*q.point(x, y))
    q.pose("dumpster_opened" if "dumpster_opened" in C.cat.get("map_obstacle", {}) else "Barrel_top_1", 22, 14.4); q.pose("Pallet_8", 18.3, 38)
    q.lampe(41, 10, "lights_1_warm", 130, JAUNE, force=.6); q.lampe(14, 34, "lights_1_warm", 120, JAUNE, force=.55)

# ================= 6. LUMIERE DES QUARTIERS : une couleur = un endroit =================
for q, coul in ((NO, BLANC), (NE, JAUNE), (SO, ROUGE), (SE, VERT)):
    genre = "lights_2_warm" if q in (NE, SO) else "lights_2_cold"
    f = .5 if q is NO else .85                               # le carrelage blanc de la pharmacie eblouit
    q.lampe(45.5, 25.5, genre, 165, coul, force=f); q.lampe(54, 25.5, genre, 165, coul, force=f); q.lampe(30, 22, genre, 150, coul, force=.7, clignote=True); q.lampe(30, 31, genre, 140, coul, force=.7); q.lampe(26, 41.5, genre, 130, coul, force=.85); q.lampe(37, 41.5, genre, 130, coul, force=.85)

# ================= 7. DEPART, ARRIVEES, CORPS, SONS =================
C.brut("player_spawn", x=CX * 16, y=CY * 16, startAngle=-math.pi / 2, angle=-math.pi / 2, virtualHeight=100)
ARRIVEES = [(66, 6.5), (W - 6.5, 54), (66, H - 6.5), (6.5, 54), (12, 14), (W - 12, 14), (W - 12, H - 14), (12, H - 14)]
for x, y in ARRIVEES: C.brut("position_marker", x=x * 16, y=y * 16, virtualHeight=100)
NO.mort(50, 24, "ped3", "soin", pose="3_8"); NE.mort(43.2, 31.5, "truck", 10); SO.mort(49.4, 25, "ped1", 8, pose="4_16"); SE.mort(48, 32.4, "ped4", "soin", pose="2_13")
mort(61.2, 40.4, "merc", 12, "soin"); mort(70.6, 68.4, "merc", 12, pose="3_8"); mort(64.6, 13.2, "bodyg", 8, pose="4_16"); mort(107, 53.6, "truck", 8, pose="2_13")
SALE = PAPIERS[:3] + SANG[:4] + TACHES                       # peu de papiers : ils brillent dans les lunettes
C.semer(SALE, 10, 48, W - 10, 59, 46, 0); C.semer(SALE, 60, 8, 71, H - 8, 40, 0); C.semer(SALE, 45, 37, 87, 71, 34, 0)
for q in (NO, NE, SO, SE): a = q.rect(21, 17, 58, 46); C.semer(PAPIERS + SANG, *a, 20, 0); b = q.rect(10, 7, 58, 14); C.semer(SACS + CARTONS, *b, 9, 4, "map_decor")
C.son("generator_loop", 68, 31, 93, 56, plein=48, portee=200)
C.son("fridge_loop", *SE.rect(40, 16, 60, 36), plein=40, portee=150, dedans=True)

for x, y in ((88, 42), (79, 72), (72, 82)): C.retourner(x, y)                            # charniere de l'autre cote : ouvert, le battant bouchait le passage (audit.battants)

# ================= 8. LES AILES : relais, entrepot, depot =================
# L'arene glisse a sa place ; la suite s'ecrit en cases de la carte. v = distance au bord exterieur
# de l'aile, la meme des deux cotes. Trois portes au moins par batiment : aucune impasse.
C._glisser(AILE, 0)
ARRIVEES = [(x + AILE, y) for x, y in ARRIVEES]


class Aile(Quartier):
    def x(s, v): return LARG - 1 - v if s.est else v
    def point(s, x, y): return (LARG - x if s.est else x), (H - y if s.sud else y)


BORD = AILE + 8                                              # v du mur ouest de l'arene, desormais perce
CACHES = []                                                   # (palier, x, y) : lus par scripts/scavenge.lua
for est in (False, True):
    rue = Aile(est, False)
    C.tapis(*rue.rect(3, 6, BORD - 1, H - 7), DALLE); C.tapis(*rue.rect(3, 48, BORD - 1, 59), TROTTOIR); C.tapis(*rue.rect(3, 50, BORD - 1, 57), ROUTE)
    rue.ligne(2, 5, 2, H - 6, BETON); rue.ligne(2, 5, BORD, 5, BRIQUE); rue.ligne(2, H - 6, BORD, H - 6, BRIQUE); rue.ligne(2, 48, 2, 59, GRILLE)
    for y in (8, H - 14): C.trou(rue.x(BORD), y, rue.x(BORD), y + 5); C.tapis(rue.x(BORD), y, rue.x(BORD), y + 5, DALLE)   # la ruelle continue dans l'aile : deux chemins en plus de la rue
    for sud in (False, True):
        q = Aile(est, sud); teinte = ((BLANC, JAUNE), (ROUGE, VERT))[sud][est]      # la couleur du commerce du quart (section 6)
        # relais (palier 1), entrepot (palier 2), depot (palier 3)
        q.piece(42, 30, 51, 45, BETON, DALLE); q.piece(24, 18, 37, 42, BRIQUE2, 929); q.piece(2, 14, 19, 42, BETON, 75)
        for x, y, sens, quad in ((46, 45, "h", "Door_office"), (46, 30, "h", "Door_office"), (42, 37, "v", "Door_office"),
                                 (31, 42, "h", "Door_metal"), (31, 18, "h", "Door_metal"), (37, 30, "v", "Door_metal"), (24, 30, "v", "Door_metal"),
                                 (10, 42, "h", "Door_metal"), (10, 14, "h", "Door_metal"), (19, 28, "v", "Door_metal")): q.porte(x, y, sens, PORTES[quad])
        for a in ((43, 45, 44, 45), (49, 45, 50, 45), (26, 42, 28, 42), (34, 42, 36, 42)): q.ligne(*a, VITRE)
        q.meubler(42, 30, 51, 45, ["locker_1", "big_locker_grey_1", "Cabinet_2"], .5)
        q.meubler(24, 18, 37, 42, STOCK, .6)
        q.meubler(2, 14, 19, 42, STOCK + ["big_locker_grey_1", "wooden_box_2"], .7)
        q.pose("Pallet_8", 28, 35.5); q.pose("wooden_box_5", 33.5, 35); q.pose("Pallet_8", 14.5, 34); q.pose("wooden_box_10", 7, 34.5)
        q.pose("Container_small_1_g" if sud else "Container_small_1_r", 24, 10.5); q.pose("Pallet_7", 40, 24); q.pose("Barrel_top_1", 22.5, 45)
        q.lampe(46.5, 37.5, "lights_2_warm", 130, JAUNE, force=.75)
        q.lampe(31, 24, "lights_2_cold", 150, BLANC, force=.7); q.lampe(31, 36, "lights_2_cold", 140, BLANC, force=.6, clignote=True)
        q.lampe(10, 21, "lights_2_cold", 160, teinte, force=.85); q.lampe(10, 35, "lights_2_cold", 150, teinte, force=.7)
        q.lampe(34, 10, "lights_1_warm", 120, JAUNE, force=.55); q.lampe(8, 10, "lights_1_warm", 110, ROUGE, force=.6)
        # caches, et a cote des plus lointaines, ceux qui ne sont pas revenus
        for palier, x, y in ((1, 46.5, 37.5), (2, 30.5, 26), (3, 9.5, 23)): CACHES.append((palier,) + q.point(x, y))
        q.mort(33.5, 28.5, "truck" if sud else "ped3", "soin", pose="1_15" if sud else "3_8"); q.mort(13.5, 27, "merc", "soin", pose="2_13" if sud else "1_15")
        C.semer(PAPIERS + SANG, *q.rect(4, 16, 36, 40), 14, 0); C.semer(SACS + CARTONS, *q.rect(5, 7, 50, 12), 7, 4, "map_decor")
    for quad, v, y, a in (("Car_8_3", 41, 50.6, 1), ("Car_6_4", 22, 57.4, 1), ("Car_1", 13, 50.6, 1)): C.pose(quad, *rue.point(v, y), a)
    for v, y, a in ((8.4, 51.6, 1), (9, 56.4, 1.1)): C.pose("roadblock_3", *rue.point(v, y), a)
    rue.lampe(5.4, 54, "lights_2_cold", 170, ROUGE, clignote=True)
    for v, y, rot in ((51, 48.6, 1), (35, 59.4, 3), (20, 48.6, 1)): rue.lampe(v, y, "Streetlight_1", 170, NEUTRE, rot, .9)
    C.semer(SALE, *rue.rect(4, 48, BORD - 2, 59), 18, 0)
    x, y = rue.point(6.5, 54); C.brut("position_marker", x=x * 16, y=y * 16, virtualHeight=100); ARRIVEES.append((x, y))

# ================= 9. LES DEHORS (quarantaine_dehors.py) =================
C._glisser(MX, MY)
ARRIVEES = [(x + MX, y + MY) for x, y in ARRIVEES] + D.ARRIVEES                  # memes rangs que les position_marker
CACHES = [(x + MX, y + MY) for _, x, y in CACHES]
C.son("wind_soft_loop_5", 0, 0, LG, HT)
CACHES += D.construire(C, R, lambda _, *a, **k: mort(*a, **k), arbre,
                       dict(terre=TERRE, herbe=HERBE, dalle=DALLE, route=ROUTE, trottoir=TROTTOIR, beton=BETON, brique=BRIQUE, brique2=BRIQUE2, vitre=VITRE, sale=SALE, sacs=SACS + CARTONS, stock=STOCK))
# ================= 10. L'AVANT-POSTE DU CARREFOUR =================
# Pose apres tout le reste : rien de ce qui precede ne change.
# Meme emprise que la base de « Ravitaillement eloigne » (scripts/base.lua), positions en px depuis le centre.
# Les angles sont fermes par ce qu'on a trouve sur place ; les quatre rues restent ouvertes, le mod les barricade.
MX0, MY0 = (MX + AILE + CX) * 16, (MY + CY) * 16


def px(x, y): return (MX0 + x) / 16, (MY0 + y) / 16


def peint(quad, x, y, quart=0, depth=4):
    """Image du mod (tools/generate_turret_art.py) posee au sol : on marche dessus."""
    w, h = M_POSTE[quad]
    C.brut("map_decor", quad=quad, x=MX0 + x - w / 2, y=MY0 + y - h / 2, angle=quart * math.pi / 2, depth=depth, virtualHeight=2)


M_POSTE = {m[1]: (int(m[2]), int(m[3])) for m in re.finditer(r"^(\S+) = \d+ \d+ (\d+) (\d+)$", M._lire("textures", "world", "ds_turrets.txt"), re.M)}
# Le parvis : un carre de trottoir clair au croisement, l'avant-poste se lit d'un coup d'oeil.
for i, j in ((i, j) for i in range(-13, 13) for j in range(-13, 13) if abs(i + .5) > 6 and abs(j + .5) > 6): C.sol[MY0 // 16 + j, MX0 // 16 + i] = TROTTOIR[0]
for x, y in ((-190, -190), (190, -190), (190, 190), (-190, 190)): C.lampe(*px(x, y), "lights_2_warm", 160, BLANC, force=.7)
# Chaussee : axe en pointilles sur les quatre rues, passages pietons et lignes d'arret aux bouches.
for d in range(256, 660, 80):
    peint("ds_post_dash", 0, -d, 1); peint("ds_post_dash", 0, d, 1)
for d in range(256, 660, 80):
    peint("ds_post_dash", -d, 0); peint("ds_post_dash", d, 0)
for cote in (-1, 1):
    peint("ds_post_zebra", 0, cote * 210); peint("ds_post_zebra", cote * 210, 0, 1)
peint("ds_post_stop", 0, -234); peint("ds_post_stop", 0, 234); peint("ds_post_stop", -234, 0, 1); peint("ds_post_stop", 234, 0, 1)
# Angles : epave au nord-ouest, blinde au nord-est, epave de blinde au sud-est, barricade de fortune au sud-ouest.
M.voiture_brulee(C, *px(-140, -140), angle=.5, n=2)
M.blinde(C, *px(142, -142), angle=-.5)
M.blinde_epave(C, *px(154, 154), angle=.5)
M.voiture_brulee(C, *px(-126, 154), angle=-.72, n=1); M.sacs_angle(C, *px(-158, 116), angle=3)
# Sacs au pied des barricades : ils ferment le jour entre le vehicule et la chaussee.
for x, y, a in ((-110, -178, 0), (-178, -110, 1), (110, -180, 0), (180, -110, 1), (110, 180, 0), (180, 110, 1), (-110, 180, 0), (-180, 108, 1)): M.sacs(C, *px(x, y), angle=a)
# Postes : une bache par poste, son materiel autour. L'etabli, le ratelier et les caisses du mod se posent dessus.
peint("ds_post_tent", -96, -96, depth=8); peint("ds_post_tarp", 94, -94, depth=8); peint("ds_post_tarp", -94, 94, 1, depth=8); peint("ds_post_medical", 96, 98, depth=8)
peint("ds_post_cable", -150, 128, depth=9); peint("ds_post_cable", -34, -84, 2, depth=9)
C.pose("Generator_1", *px(-222, 132), 1)
for quad, x, y, a in (("toolbox_1", -122, -74, .4), ("radio_1", -68, -118, 0), ("toolbox_3", -66, -70, 2.6), ("box_of_paperwork", 116, -72, 1.2), ("Box_2", 70, -112, .2),
                      ("Box_4", -116, 74, 1.1), ("Box_1x2_2", -66, 112, .3), ("mattress_single_3", 66, 122, 1), ("bucket_hospital", 122, 74, 0), ("Chair_fell", -36, -118, 1.7), ("tire_2", 62, -150, 0)):
    C.pose(quad, *px(x, y), a, "map_decor")
for x, y, a in ((60, -200, 0), (-70, 208, .3), (-208, 66, 1.2), (206, 52, .8)): M.barbeles_tombes(C, *px(x, y), angle=a)
C.feu(*px(36, -82), R=90)
C.lampe(*px(-58, -58), "lights_1_warm", 150, JAUNE, force=.7); C.lampe(*px(60, 60), "lights_1_warm", 140, JAUNE, force=.6)
C.semer(CARTONS + PAPIERS[:3] + SANG[:4], MX0 / 16 - 9, MY0 / 16 - 9, MX0 / 16 + 9, MY0 / 16 + 9, 22, 4, None, eviter=lambda x, y: abs(x - MX0 / 16) < 5 and abs(y - MY0 / 16) < 5)

C.obst[:] = [o for o in C.obst if o[5] != "tronc"]
DEPART = (MX + AILE + CX, MY + CY)
PALIERS = (6, 6, 8)                                           # nombre de caches par palier, du plus proche au plus lointain


def a_pied(points):
    """Distance de marche (px) du depart a chaque point : parcours en largeur sur la grille de l'audit, au pas de 8 px."""
    T = Terrain(C); b = T.bloque(); b = b[::2, ::2] | b[1::2, 1::2]; d = {(int(DEPART[1] * 2), int(DEPART[0] * 2)): 0}; file = list(d)
    for j, i in file:
        for p in ((j + 1, i), (j - 1, i), (j, i + 1), (j, i - 1)):
            if p not in d and 0 <= p[0] < b.shape[0] and 0 <= p[1] < b.shape[1] and not b[p]: d[p] = d[j, i] + 1; file.append(p)
    return [8 * min(v for (j, i), v in d.items() if abs(j - y * 2) <= 3 and abs(i - x * 2) <= 3) for x, y in points]


CACHES = [c for _, c in sorted(zip(a_pied(CACHES), CACHES))]
CACHES = [(palier, *CACHES.pop(0)) for palier, n in enumerate(PALIERS, 1) for _ in range(n)]     # (palier, x, y) : lus par scripts/scavenge.lua
for palier in (1, 2, 3):
    for i, (_, x, y) in enumerate([c for c in CACHES if c[0] == palier]): C.brut("position_marker", id="ds_cache_%d_%d" % (palier, i + 1), x=x * 16, y=y * 16, virtualHeight=100)

# Plus aucun intervalle qui a l'air de passer (passages.py). Restent degages : les caches et les postes de scripts/base.lua.
POSTES = ((-92, -92), (92, -92), (-92, 92), (92, 92), (48, -126), (-48, 126), (-126, -16), (126, -48))
FRANCHIS = passages.franchissables(C)   # ce qui a l'air d'etre du sol n'arrete plus
RETOUCHES = passages.corriger(C, couloirs=False, reserve=[(MX0 + x, MY0 + y, 30) for x, y in POSTES] )
passages.au_sol(C)   # apres les retouches, qui deplacent les toits avec leur vehicule

# ================= 11. QUARTIERS SPECIALISES (scripts/places.lua) =================
# Pose apres tout le reste, sans obstacle : une cache dans la reserve de chaque commerce, et devant ses portes et son depot
# ce qui le fait reconnaitre (decor plat, on marche dessus).
for i, (x, y) in enumerate(((134, 78), (206, 78), (134, 138), (206, 138))):
    X, Y = next((X, Y) for r in range(60) for a in range(16) for X, Y in [(x + r * .25 * math.cos(a * math.pi / 8), y + r * .25 * math.sin(a * math.pi / 8))]
                if all(C.libre(X + dx / 16, Y + dy / 16, 7) for dx, dy in ((0, 0), (-14, 14), (0, 14), (14, 14))))
    CACHES.append((1, X, Y)); C.brut("position_marker", id="ds_cache_1_%d" % (PALIERS[0] + i + 1), x=X * 16, y=Y * 16, virtualHeight=100)
ENSEIGNES = {NO: ("bottle_of_pills", "bucket_hospital", "mattress_single_6"), NE: ("toolbox_1", "tire_2", "toolbox_3"),
             SO: ("bottle_4", "Chair_fell", "bottle_7"), SE: ("Box_2", "Box_4", "Box_1x2_2")}
for q, quads in ENSEIGNES.items():
    for x, y in ((51, 38.5), (61 - 1.5, 27.5)):                     # devant la porte de la place et celle de la rue
        for k, quad in enumerate(quads):
            X, Y = q.point(x + (k - 1) * 1.6 * (y > 30), y + (k - 1) * 1.6 * (y < 30))
            C.pose(quad, X + MX + AILE, Y + MY, k * .7, "map_decor")

# ================= controles =================
def controler():
    """Leve AssertionError si l'arene n'est pas jouable. Meme grille et memes rayons que pour ANTIDOTE."""
    T, dep = Terrain(C), DEPART; vu, zombies = T.atteint(T.bloque(), dep), T.atteint(T.bloque(RI), dep); pb = []
    ok = lambda c, m: c or pb.append(m)
    for x, y in ARRIVEES:
        ok(T.pres(zombies, x, y, 10), "arrivee bouchee en %s,%s" % (x, y)); d = math.hypot(x - dep[0], y - dep[1]) * 16; ok(d >= 640, "arrivee trop proche (%d px)" % d)
    for p in [(x, y) for x in range(8, LG - 8, 17) for y in range(8, HT - 8, 13)]:      # ou que soit le joueur, trois arrivees au moins sont entre 500 et 1500 px (config.spawn)
        n = sum(500 <= math.hypot(x - p[0], y - p[1]) * 16 <= 1500 for x, y in ARRIVEES); ok(n >= 3, "seulement %d arrivees depuis %s" % (n, p))
    for x, y, sens, *_ in C.portes:                          # aucune impasse : chaque porte peut etre barricadee, l'arene reste d'un seul tenant
        bouche = (x - 1, y - .5, x + 2, y + 1.5) if sens == "h" else (x - .5, y - 1, x + 1.5, y + 2); reste = T.atteint(T.bloque(sans=(bouche,)), dep)
        ok(reste.sum() > vu.sum() * .995, "la porte %s,%s est la seule issue d'un endroit" % (x, y))
    for x, y, vers, part in battants(T): pb.append("porte %d,%d : battant ouvert vers le %s, %d %% du passage" % (x, y, vers, 100 * part))
    dehors = T.atteint(T.bloque(vide=False), dep); q = 16 // 4; import numpy as np
    f = dehors.reshape(C.H, q, C.W, q).any((1, 3)) & (C.sol == 0) & (C.mur == 0); ok(not f.any(), "on sort du decor en %s" % [(int(x), int(y)) for y, x in np.argwhere(f)[:3]])
    cx, cy = DEPART; base = [o for o in C.obst if abs(o[0] / 16 - cx) < 4 and abs(o[1] / 16 - cy) < 4]
    ok(not base and not C.mur[cy - 11:cy + 11, cx - 11:cx + 11].any(), "l'avant-poste est encombre : %s" % base[:3])
    for bouche in ((0, -22), (0, 22), (-22, 0), (22, 0)): ok(T.pres(zombies, cx + bouche[0], cy + bouche[1], 10), "rue bouchee vers %s" % (bouche,))
    for x, y in ARRIVEES + [(x, y) for _, x, y in CACHES]: ok(math.hypot(x - cx, y - cy) >= 40, "trop pres de la base : %s,%s" % (x, y))
    butin = [d for g in ("bandage", "ammo_pickup") for d in C.obj[g]]
    for d in butin: ok(T.pres(vu, d["x"] / 16 + .4, d["y"] / 16 + .4), "%s hors de portee" % d["id"])
    loin = []                                                # chaque palier de cache est plus loin a pied que le precedent
    for palier, x, y in CACHES:
        ok(all(C.libre(x + dx / 16, y + dy / 16, 6) for dx, dy in ((0, 0), (-14, 14), (0, 14), (14, 14))), "cache encombree en %s,%s" % (x, y))
        ok(T.pres(vu, x, y), "cache hors de portee en %s,%s" % (x, y)); loin.append((palier, a_pied([(x, y)])[0]))
    for p in (1, 2): ok(max(d for q, d in loin if q == p) <= min(d for q, d in loin if q == p + 1), "palier %d pas plus loin que le %d" % (p + 1, p))
    for x, y, _ in C.morts: ok(any(math.hypot(d["x"] / 16 + .4 - x, d["y"] / 16 + .4 - y) < 2.4 for d in butin), "corps sans materiel en %s,%s" % (x, y))
    pb += ["faux passage, " + passages.decrire(c) for c in passages.depuis_generateur(C).cas()]
    pb += ["%s vers %.0f,%.0f" % r for r in passages.recouvrements(C.obj)]
    if pb: raise AssertionError("\n".join(pb))
    return {"cases": int(vu.sum() // 16), "portes": len(C.portes), "lampes": len(C.lampes), "objets": sum(map(len, C.obj.values()))}


def ecrire(sortie):
    C.ecrire(sortie, cutscenes=[], dialogueData=[], objectiveData=[], keycardNames=[], npcs=[], npcIDCounter={"goon": 1}, playerCapabilities=[], startingWeapons=[],
             showScoreboard=False, loadoutOnLevelStart=False, camera={"mX": .5, "mY": .5, "x": DEPART[0] * 16 - 960, "y": (MY + CY) * 16 - 540})


if __name__ == "__main__":
    print("rendus franchissables :", FRANCHIS)
    print("faux passages retouches :", {k: v for k, v in RETOUCHES.items() if k != "restent"}, [passages.decrire(c) for c in RETOUCHES["restent"]])
    print(controler())
    if "--sans-cuisson" in sys.argv: C.cuire = lambda: setattr(C, "env", [])
    ecrire(next((a for a in sys.argv[1:] if not a.startswith("--")), os.path.join(RACINE, "dead_signal", "files", "maps", "quarantine.gdsmap")))
