"""L'ancien centre commercial, la planque : depart de Sean, chevet de Steve, parking a l'est. On part et on revient par la meme porte.
On doit le reconnaitre au premier coup d'oeil (dalles grises, trois rangees de rayonnages, bancs en cercle, garage, arbres sans feuilles autour) ; plan et meubles sont les notres.
Le batiment est ecrit aux coordonnees de l'ancienne carte et glisse de CENTRE ; le parking est en coordonnees de la carte."""
from antidote.outils import *
R.seed(2)
C.tapis(43, 458, 132, 470, TERRE); C.tapis(93, 400, 132, 420, TERRE)

with C.decale(*CENTRE):
    # --- batiment : grande salle, puis au nord la chambre, les sanitaires et la reserve ; au sud-ouest le bureau, au sud-est le garage ---
    C.piece(5, 196, 54, 236, BETON, CARRELAGE); C.tapis(6, 197, 19, 209, [891, 892, 893, 893]); C.ligne(20, 196, 20, 210, BRIQUE); C.ligne(5, 210, 20, 210, BRIQUE)       # chambre
    C.tapis(21, 197, 33, 203, 927); C.ligne(21, 204, 34, 204, BRIQUE); C.ligne(27, 197, 27, 204, BRIQUE); C.ligne(34, 197, 34, 207, BRIQUE)                                 # sanitaires
    C.tapis(35, 197, 53, 206, 75); C.ligne(34, 207, 54, 207, BRIQUE)                                                                                                       # reserve
    C.tapis(6, 227, 16, 235, 1140); C.ligne(5, 226, 17, 226, BRIQUE); C.ligne(17, 226, 17, 236, BRIQUE)                                                                    # bureau
    C.tapis(42, 229, 53, 235, 1396); C.ligne(41, 228, 54, 228, BRIQUE); C.ligne(41, 228, 41, 236, BRIQUE)                                                                  # garage
    C.trou(20, 205, 20, 209); C.porte(24, 204, "h"); C.porte(40, 207, "h", "Door_metal_1"); C.porte(17, 230, "v", "door_office_1_1"); C.porte(41, 232, "v", "Door_metal_1")
    C.porte(54, 219, "v", "Door_metal_1"); C.ligne(54, 209, 54, 214, BARREAUX); C.ligne(54, 222, 54, 226, BARREAUX)                                                         # sortie ; vitrines grillagees
    C.trou(54, 229, 54, 235); C.pose("garage door_large_frame", 54.5, 232.5, 1, "door_garage"); C.obst.append((54.5 * 16, 232.5 * 16, 112, 12, C.pi / 2, "garage"))
    # --- grande salle : trois rangees de rayonnages, les caisses devant la sortie, le cercle de bancs ---
    for i, x in enumerate((23, 29, 35)):
        for y in (214, 218.2, 222.4, 226.6, 230.8)[i == 0:]: C.pose("Warehouse_shelves_%d" % R.choice((9, 9, 10)), x, y, 1)
    for a in range(3): C.pose(("Sofa_3x1_14", "park_bench_4", "park_bench_1")[a], 11.5 + C.cos(a * 2.09 + .6) * 3.1, 217.6 + C.sin(a * 2.09 + .6) * 3.1, a * 1.333 + 1.4)
    C.pose("Cardboard_2", 11.8, 217.4, .3, "map_decor"); C.pose("Barrel_top_1", 11.2, 218.2)
    for y in (215.5, 223.5): C.pose("cash_desk_metal_1", 46.4, y, 1)
    C.pose("vending_machine_nice1", 43, 199.5, 0, "vending_machine"); C.pose("billiard", 15.2, 223, 0); C.pose("Table_wood_6x2_5", 10, 215, 0); C.coin("shelves_1", 21.2, 209); C.pose("bench_1", 7.4, 212.8, .6); C.pose("target_big_1", 9.2, 211.4, 0, "map_obstacle_aim")
    for q, x, y, a in (("wooden_box_1", 52.2, 210, .1), ("Box_1x2_6", 51.6, 212.4, .8), ("wooden_box_1", 44.5, 199.5, .2), ("Barrel_top_2", 39.4, 226.4, 0), ("box_wood_3", 19.4, 212.6, .1)): C.pose(q, x, y, a)
    C.pose("Cardboard_4", 25.6, 233.8, .2, "map_decor"); C.pose("Box_5", 32, 232.8, .4, "map_decor")
    C.semer(["Paper_1", "Paper_3", "Paper_5", "Paper_6"], 6, 205, 53, 235, 46, 0)
    # --- bureau : l'ordinateur et les plans de la ville ---
    C.pose("table_office_9", 9.6, 233.2); C.pose("Laptop_1", 9.2, 233.1, 0, "map_decor"); C.pose("whiteboard_3", 8.6, 227.3); C.pose("whiteboard_1", 13.4, 227.3); C.pose("table_office_25", 7, 230.2, 1); C.semer(PAPIERS, 7, 229, 15, 235, 9, 0)
    # --- chambre : deux lits, le coin de Steve au fond ---
    C.coin("Bed_4", 6.3, 197.4); C.coin("nightstand2", 8.8, 197.3); C.coin("Bed_2", 16.6, 197.4); C.pose("Table_wood_2x3_1", 8, 206.6, 1); C.coin("Kitchen_stove_8", 6.3, 208.2, 0); C.coin("Fridge_1_top", 9.4, 208.2); C.pose("bucket_hospital", 9.8, 200.6); C.pose("medical_trashcan", 6.9, 203.2); C.coin("shelf_wooden_1", 14.2, 208.6); soin(44.6, 222.3)   # le soin est dans la grande salle, a gauche des caisses (pas dedans)
    C.semer(["Needle_1"] + PAPIERS, 7, 199, 18, 207, 7, 0)
    # --- sanitaires, reserve, garage ---
    for x in (22.6, 28.8): C.coin("Toilet_2", x, 197.2); C.coin("Sink_2", x + 2.4, 197.2)
    for x, q in ((36, 4), (41, 7), (46, 1)): C.coin("Warehouse_shelves_%d" % q, x, 197.2)
    C.coin("Warehouse_shelves_9", 49.6, 203.4); C.pose("wooden_box_6", 51.4, 199.6, 1); C.pose("wooden_box_2", 36.6, 205, .1); C.pose("Pallet_8", 45, 204.6, .3); neuf(48.4, 216.8, 15)
    C.pose("Car_9_4", 47.6, 231.2, EST + .04); C.coin("shelves_2", 42.4, 229.2); C.pose("tire_6", 43, 234.6); C.pose("tire_1", 44.6, 234.8)

# --- parking, de la sortie au premier lieu de regroupement : le boulevard le traverse ---
C.tapis(93, 420, 132, 460, TROTTOIR); C.tapis(97, 424, 132, 456, ROUTE); C.tapis(93, 450, 96, 455, ROUTE)
for x in range(100, 131, 4):
    for y in (425, 426, 427, 428, 452, 453, 454, 455): C.sol[y, x] = LIGNE_V
for x in range(97, 133):
    if x % 9 < 5: C.sol[440, x] = LIGNE_H
C.trou(93, 420, 133, 460); C.ligne(93, 419, 133, 419, GRILLE); C.ligne(93, 461, 133, 461, GRILLE); C.ligne(92, 457, 92, 461, GRILLE); C.ligne(133, 419, 133, 422, GRILLE)
C.ligne(43, 458, 43, 470, BETON); C.ligne(93, 400, 132, 400, BRIQUE)
# les bois autour : arbres sans feuilles, buissons, terre remuee
bois(95, 463, 130, 469, 12); bois(95, 402, 130, 416, 16); bois(46, 461, 88, 468, 14)
for a in ((95, 402, 131, 417), (45, 460, 90, 469), (95, 463, 131, 469)): bois(*a, 16, BUISSONS); bois(*a, 5, ["Pile_wood_small_1", "Pile_wood_big_1"])

# ================= parking : le dernier matin avant la fuite =================
# Sean et Steve ont barre l'entree avec ce qu'ils avaient : des rayonnages, une voiture, des palettes. On sort au milieu, dans l'axe du boulevard.
R.seed("parking")
C.pose("Warehouse_shelves_9", 97.8, 434.6, 1.08); C.pose("Warehouse_shelves_10", 97.6, 430, .94); C.pose("Car_1_var_2", 98.6, 447.6, SUD + .12); C.pose("wooden_box_1", 99.6, 433, .3); C.pose("street_dumpster_1", 94.6, 424.2, 1)
C.feu(99.8, 437.4); C.feu(100.6, 444.2)
# les places : ce qui n'a pas pu partir. Une famille chargeait son coffre ; un conducteur presse a recule dans son voisin
for q, x, y, sens, dev, sacs in ((2, 102, 426.8, NORD, .02, 0), (0, 110, 427, NORD, -.03, 4), (6, 113.6, 428.6, NORD, .16, 0), (9, 126, 426.6, NORD, .03, 0), (4, 106, 453.2, SUD, -.02, 3), (8, 118, 453, SUD, .04, 0), (1, 121.4, 451.4, SUD, -.24, 1), (5, 130, 453.2, SUD, .02, 0)): voiture(q, x, y, sens, dev, bagages=sacs)
A.voiture_brulee(C, 116.6, 427.2, NORD + .05, 2); verre(113, 432.4, 4); verre(121, 447.4, 4)
# la file qui commence deja : trois voitures dans la voie de l'est, la derniere a voulu doubler et a fini dans le lampadaire
voiture(3, 121.6, 442.8, EST, .03); voiture(7, 129.6, 442.6, EST, -.04, bagages=1); voiture("Car_10_2", 124.4, 436.2, EST, -.34, bagages=2); verre(128, 434.4, 4)
for q, x, y, a in (("Road_sign_1", 131.2, 432.4, 0), ("street_dumpster_1", 131, 421.8, 0), ("Trash_can_2", 104.6, 420.7, 0), ("Trash_can_2", 111, 459, 0), ("park_bench_1", 115, 420.7, 0), ("park_bench_4", 124, 459, 2)): C.pose(q, x, y, a)
debris(94, 421, 132, 459, 40); C.semer(BAGAGES, 100, 429, 132, 451, 9, 6, "map_decor")
# ceux qui n'ont pas quitte le parking ; le butin est juste a cote d'eux
mort(108.6, 432, "ped2", (soin,), (neuf, 5)); mort(116.6, 445.4, "truck", (neuf, 6)); mort(128.4, 449, "police", (neuf, 9), (soin,))
d = C.ennemi(*C.proche(115.6, 438.4), "normal"); d["viewAngle"] = d["startViewAngle"] = 0                    # le premier, seul et de dos, apprend l'approche silencieuse
for x, y in ((122.6, 431), (125.6, 454.6), (130.6, 439)): C.ennemi(*C.proche(x, y), "normal")

# ================= les reserves de la planque : ouvrir une piece doit rapporter (angle fixe : aucun tirage) =================
for q, x, y, ident, n in (("9x19mm_box", 82.6, 424.6, "9x19MM", 15), ("9x19mm_box", 49.4, 452.6, "9x19MM", 9)): C.pose(q, x, y, .3, "ammo_pickup", ammoID=ident, ammoAmount=n)
C.pose("Bandages_2", 79.4, 424.8, .9, "bandage"); C.pose("Bandages_2", 50.4, 454.4, 2.1, "bandage")

# ================= lumieres =================
with C.decale(*CENTRE):
    # --- lumieres de la planque : assez pour voir, pas plus que ce que deux hommes oseraient allumer ---
    for x, y, q, coul, f, k in ((30, 214, 170, FROID, .55, 0), (30, 228, 160, FROID, .5, 1), (14, 217, 140, CHAUD, .8, 0), (49.6, 218.4, 160, CHAUD, .8, 0), (12.5, 203, 130, CHAUD, .9, 0), (11, 231, 110, CHAUD, .8, 0), (47.5, 232, 120, FROID, .7, 0), (44, 202, 130, FROID, .5, 1), (23.6, 200, 70, FROID, .5, 1), (30.6, 200, 70, FROID, .5, 0)): C.lampe(x, y, "lights_2_cold", q, coul, 0, f, bool(k))
# lampadaires du parking : ils menent au boulevard
for x, y, k in ((103, 433.2, 0), (113, 447.8, 1), (123, 433.2, 0)): reverbere(x, y, CHAUD, 1 if y < 440 else 3, clignote=bool(k))
reverbere(100, 458.8, CHAUD, 3, 170, .8); reverbere(120, 421.4, CHAUD, 1, 170, .8, True)
