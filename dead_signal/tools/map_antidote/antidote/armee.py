"""Ce qu'il reste de l'armee : le barrage au bout d'A3, le pont, le camp, la route du bunker et la cour.
Les canons et les postes de tir regardent la ville : c'est de la que les infectes sont venus."""
from antidote.outils import *

# ================= barrage : esplanade x 204-246, y 117-144 =================
R.seed(41)
for x in (206.2, 209.4, 212.6, 215.8): A.herisson(C, x, 141.4, R.uniform(0, 1))                       # premiere ligne : croix antichars, puis barbeles ; la foule a tout ecrase sur la chaussee
for x in (239.6, 243, 245.4): A.herisson(C, x, 141, R.uniform(0, 1))
A.rangee(C, A.barbeles, 206.4, 137.6, 5); A.rangee(C, A.barbeles, 239.4, 137.6, 3)
for x, a in ((221.4, .1), (224.4, -.15), (227.6, .05), (230.6, .2), (233.6, -.1), (236.4, .1)): A.barbeles_tombes(C, x, 137.8 + a, a)
nid(218.4, 131.6); nid(238.8, 131.6)
A.char(C, 210, 126, -.35); A.char_epave(C, 243.2, 126.2, .12); A.blinde_epave(C, 226.6, 126.6, 1.28); A.blinde(C, 217.6, 121, 3.04); A.camion(C, 236.4, 121.6, 1.9)
for q, x, y, a in ((1, 223.4, 142.6, 2.2), (3, 231.8, 139.4, 1.8)): A.voiture_brulee(C, x, y, a, q)       # deux voitures ont tente de forcer le passage
for x, y, a, n in ((206.4, 133.8, 0, 1), (214, 134.4, .1, 2), (241.8, 118.6, 1, 1), (207, 118.8, 0, 2), (210.6, 118.7, .05, 1)): A.caisse(C, x, y, a, n)
C.semer(SANG, 206, 119, 245, 143, 34, 0); C.semer(["casing_556_3_1"] + PAPIERS[:3], 212, 126, 242, 136, 26, 0)

# ================= pont : le dernier accident, puis la file abandonnee =================
C.pose("roadblock_3", 225.4, 116.6, .1); C.pose("roadblock_6", 234.6, 116.6, -.1); C.pose("roadblock_3", 222.6, 118.4, .3)
voiture("Car_9_4", 225.4, 113, OUEST + .15); voiture("Car_2", 226, 108.6, NORD + .24); C.pose("police_car_1", 234.2, 110.6, NORD - .08); verre(227.4, 111, 5)
A.voiture_brulee(C, 225.8, 101.6, 2.1, 2); voiture("Car_7_6", 233.4, 97.6, NORD + .04)
C.semer(SANG, 223, 104, 236, 117, 12, 0); debris(222, 96, 236, 117, 14)

# ================= route du nord : le convoi de ravitaillement s'est arrete la =================
A.camion(C, 226, 88.4, 2.05); A.caisse(C, 229.4, 83.6, .3, 1); A.caisse(C, 224.6, 81.6, 0, 2)

# ================= camp militaire : x 197-246, y 41-80, la route le traverse =================
R.seed(42)
C.trou(197, 41, 246, 80); C.tapis(197, 41, 246, 80, DALLE); C.tapis(224, 41, 234, 80, ROUTE); C.cadre(197, 41, 246, 80, GRILLE)
for y in range(41, 81):
    if y % 9 < 5: C.sol[y, 229] = LIGNE_V
for y in (41, 80): C.trou(222, y, 236, y)
nid(219, 77.4); nid(239.4, 77.4); A.barbeles_tombes(C, 224.4, 80.4, .1); A.barbeles_tombes(C, 233.6, 80.2, -.2); A.barbeles(C, 222.6, 81.8, 0); A.barbeles(C, 236, 81.8, 0)
C.piece(200, 44, 215, 57, BRIQUE2, 932); C.ligne(200, 51, 215, 51, BRIQUE2); C.porte(215, 47, "v", "Door_metal_1"); C.porte(207, 51, "h"); C.porte(215, 54, "v", "Door_metal_1"); C.ligne(204, 57, 210, 57, BARREAUX)      # chambree
C.meubler(200, 44, 215, 51, ["bed_single_1", "locker_1", "bed_single_1", "locker_1"], .8); C.meubler(200, 51, 215, 57, MILI, .6); debris(201, 45, 214, 56, 10)
C.piece(200, 63, 213, 76, BETON, 932); C.porte(213, 69, "v", "Door_metal_1"); C.porte(206, 63, "h", "Door_metal_1"); C.ligne(202, 76, 208, 76, BARREAUX)                                                                       # poste de commandement
C.pose("table_office_9", 206.4, 70, 0); C.pose("table_office_9", 206.4, 72.2, 0); C.pose("Laptop_1", 206, 70, 0, "map_decor"); C.meubler(200, 63, 213, 76, ["server_rack_1", "table_office_9", "big_locker_grey_1", "Cabinet_2"], .5); debris(201, 64, 212, 75, 10)
A.camion(C, 219.8, 60.4, 0); A.blinde(C, 242, 48.4, 1.95); A.char(C, 241.6, 62.6, .1); C.pose("Container_small_1_g", 211.4, 60, 0); C.pose("Container_small_1_g", 241, 72, 0); C.pose("Generator_1", 202, 60.2, 0)
for x, y, a, n in ((217.6, 43.6, 0, 1), (221, 43.6, 0, 2), (238.6, 43.4, 0, 1), (244.4, 75, 1, 2), (244.4, 70.4, 1, 1), (216.4, 74.4, .1, 1)): A.caisse(C, x, y, a, n)
A.blinde_epave(C, 231.6, 56.4, 1.7)
C.semer(SANG, 199, 43, 245, 79, 34, 0); debris(214, 43, 245, 79, 24); C.semer(["casing_556_3_1"], 222, 70, 238, 79, 16, 0)

# ================= route du bunker : plein ouest, entre deux haies d'epaves =================
R.seed(43)
for x, a in ((221.4, .4), (219.6, .1)): A.herisson(C, x, 28.6 + a * 6, a)
A.camion(C, 206, 29.6, 1.06); A.voiture_brulee(C, 196.6, 34.8, 1.1, 1); A.blinde_epave(C, 182, 34, 1.12); voiture("Car_4", 170.4, 29, OUEST + .08); A.camion(C, 158.4, 35, .94); A.voiture_brulee(C, 146.6, 29.2, .9, 3)
A.sacs(C, 139, 28.4, 1); A.sacs(C, 139, 31.4, 1); A.barbeles(C, 139.2, 34.6, 1); A.barbeles_tombes(C, 138.6, 37, 1.2); A.caisse(C, 135.6, 28.6, .1, 1); A.blinde(C, 124.4, 29.6, 2.96)
C.semer(SANG, 116, 27, 222, 37, 22, 0); debris(116, 27, 222, 37, 40)

# ================= cour du bunker : x 87-111, y 2-62 ; le baraquement est au sud =================
R.seed(10)
C.tapis(87, 2, 111, 61, DALLE); C.tapis(87, 28, 114, 35, ROUTE); C.tapis(87, 63, 111, 102, TERRE); C.ligne(112, 2, 112, 101, GRILLE); C.trou(112, 28, 112, 35); C.ligne(87, 19, 111, 19, GRILLE); C.ligne(87, 62, 112, 62, GRILLE); C.ligne(87, 1, 112, 1, BETON)
for _ in range(9): tache(R.uniform(89, 108), R.uniform(66, 100), R.uniform(2, 5), R.uniform(1.5, 3), 0)
bois(89, 65, 109, 101, 16); C.sol[36:38, 112] = TERRE
C.pose("Container_small_1_g", 109, 24.4, 1)
for x, y in ((104, 28.4), (98.5, 30.4), (98.5, 32.8)): C.pose("wooden_box_6", x, y, 1); C.pose("box_wood_3", x + .2, y + 2.2)
A.rangee(C, A.sacs, 109.6, 28.8, 1, 1); A.sacs(C, 109.4, 35.2, 1); A.mitrailleuse(C, 107.8, 34.8, 3); A.barbeles_tombes(C, 113.4, 31.6, 1.1); A.herisson(C, 115.6, 28.6, .3); A.herisson(C, 115.4, 35.6, .1)
for q, x, y, a in (("Car_6_4", 95, 24, .9), ("container_big_1_g", 98, 6.6, 0), ("Container_small_1_y", 106, 14, 1), ("Generator_1", 92.5, 12, 0), ("wooden_box_5", 100.5, 20.4, 0), ("Pallet_8", 103, 21, 0), ("Warehouse_shelves_9", 90, 18, 1)): C.pose(q, x, y, a)
C.semer(SANG, 88, 5, 110, 58, 24, 0); debris(88, 5, 110, 40, 26)
C.piece(91, 41, 109, 58, BRIQUE2, 932); C.ligne(91, 49, 109, 49, BRIQUE2); C.ligne(102, 49, 102, 58, BRIQUE2); C.porte(97, 41, "h", "Door_metal_1"); C.porte(98, 49, "h"); C.porte(102, 55, "v"); C.retourner(102, 55); C.porte(91, 45, "v"); C.ligne(103, 41, 106, 41, VITREC)   # baraquement
C.meubler(91, 41, 109, 49, ["bed_single_1", "locker_1", "bed_single_1", "locker_1", "big_locker_grey_1"], .75); C.meubler(91, 49, 102, 58, MILI, .7); C.meubler(102, 49, 109, 58, ["table_office_9", "locker_1", "server_rack_1", "Cabinet_2"], .6); C.pose("table_office_9", 106, 53.5); debris(92, 42, 108, 57, 14)
carte_acces(106, 53.4, "acces", "keycard_1_1")
C.trou(112, 38, 114, 41); C.tapis(112, 38, 114, 41, TERRE); C.ligne(113, 37, 119, 37, FOURRE); A.barbeles_tombes(C, 112.6, 38.6, 1.1); A.barbeles_tombes(C, 113.2, 40.4, .9)                        # la breche du detour de l'ecluse
