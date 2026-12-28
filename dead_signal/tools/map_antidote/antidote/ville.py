"""Les quatre ilots entre S1 et S3 : immeubles qu'on traverse, ruelles et cours, station-service.
Chaque batiment ouvert a une porte sur la rue et une autre derriere : c'est un raccourci sombre, jamais une impasse."""
from antidote.outils import *
RUELLE = 25                                                  # paves sombres des ruelles du jeu
AUTO, SERVICE = "door_office_1_1", "Door_metal_1"

# ================= ilot sud-ouest : pharmacie (S1), cour, commissariat (S2) =================
R.seed(31)
ferme(97, 187, 110, 212, BRIQUE); ferme(110, 187, 116, 195, BRIQUE2); ferme(139, 187, 148, 201, BRIQUE); ferme(132, 201, 148, 212, BETON)
C.tapis(111, 196, 138, 200, RUELLE); C.tapis(128, 201, 131, 214, RUELLE); C.ligne(110, 195, 110, 201, BRIQUE)
C.piece(110, 201, 127, 212, BRIQUE2, 931); C.ligne(110, 206, 127, 206, BRIQUE2); C.tapis(111, 202, 126, 205, 929)                                     # pharmacie : la boutique, l'arriere-boutique
C.porte(118, 212, "h", AUTO); C.porte(122, 206, "h"); C.retourner(122, 206); C.porte(115, 201, "h", SERVICE); C.ligne(112, 212, 115, 212, VITREC); C.ligne(121, 212, 125, 212, VITRE)
for x in (113.4, 118): C.pose("storeshelf_metal_6", x, 207.7)
C.pose("cash_desk_metal_1", 125.6, 209.4, 1); C.meubler(110, 201, 127, 206, ["big_locker_white_1", "shelves_1", "locker_1", "Fridge_2_top"], .55); debris(111, 207, 126, 211, 12)
C.piece(116, 187, 139, 195, BETON, 932); C.ligne(128, 187, 128, 195, BETON); C.porte(122, 187, "h", AUTO); C.porte(128, 191, "v", SERVICE); C.porte(133, 195, "h", SERVICE); C.ligne(125, 187, 127, 187, VITREC); C.ligne(131, 187, 135, 187, VITREC)      # commissariat
C.pose("table_office_9", 119.4, 192.6); C.meubler(128, 187, 139, 195, MILI, .6); C.meubler(116, 187, 128, 195, ["big_locker_grey_1", "Cabinet_2", "locker_1"], .4); debris(117, 188, 138, 194, 10)
for q, x, y, a in (("street_dumpster_1", 113.4, 196.6, 0), ("Trash_can_2", 137, 199.6, 0), ("street_slate_1", 131.2, 203.2, 1), ("Box_5", 131.2, 207.4, .3), ("wooden_box_10", 124.6, 196.8, .1)): C.pose(q, x, y, a)
debris(111, 196, 138, 200, 12); debris(128, 201, 131, 212, 5)

# ================= ilot nord-ouest : supermarche (S2), ruelle, appartements ; tout debouche sur S3 =================
R.seed(32)
C.piece(97, 153, 125, 169, BRIQUE2, 931); C.piece(97, 145, 125, 153, BRIQUE2, 75); C.porte(104, 169, "h", AUTO); C.porte(119, 169, "h", AUTO); C.porte(111, 153, "h", SERVICE); C.porte(104, 145, "h", SERVICE); C.ligne(107, 169, 116, 169, VITREC)
for x in (102, 108.4, 114.8): C.pose("storeshelf_metal_6", x, 158.4, 1); C.pose("storeshelf_metal_3", x + 1.4, 158.4, 3)                             # allees de 3 cases et plus
for x in (108, 112): C.pose("cash_desk_metal_1", x, 166, 1)
C.coin("freezer", 121.2, 154.2); C.coin("store_shelf_milk_1", 98.4, 154.1)
for x, q in ((98, 4), (113, 7), (118, 9)): C.coin("Warehouse_shelves_%d" % q, x, 146.2)
C.pose("Pallet_8", 123.6, 151.2, .1); C.pose("wooden_box_6", 100.4, 151, 0); debris(98, 154, 124, 168, 26); debris(98, 146, 124, 152, 8)
C.tapis(126, 143, 129, 171, RUELLE); C.pose("street_dumpster_1", 127, 150.4, 1); C.pose("Trash_can_2", 128.8, 163.4, 1); C.pose("Box_5", 126.6, 158, .4); debris(126, 146, 129, 168, 8)
C.piece(130, 145, 148, 169, BRIQUE, 893); C.ligne(130, 153, 148, 153, BRIQUE); C.ligne(130, 161, 148, 161, BRIQUE); C.ligne(140, 153, 140, 161, BRIQUE); C.tapis(141, 154, 147, 160, 922)
C.porte(136, 169, "h"); C.porte(136, 161, "h"); C.porte(135, 153, "h"); C.porte(140, 157, "v"); C.porte(142, 145, "h"); C.ligne(141, 169, 144, 169, VITREC)
C.meubler(130, 161, 148, 169, SALON, .5); C.meubler(130, 153, 140, 161, CUISINE, .4); C.meubler(140, 153, 148, 161, ["bed_8", "Cabinet_1", "nightstand2"], .55); C.meubler(130, 145, 148, 153, SALON, .4); debris(131, 146, 147, 168, 16)

# ================= ilot nord-est : clinique (S2), cour, ruelle vers S3 =================
R.seed(33)
ferme(166, 145, 170, 169, BRIQUE); ferme(170, 145, 192, 151, BRIQUE2); ferme(198, 145, 220, 169, BRIQUE2)
C.tapis(171, 152, 197, 156, RUELLE); C.tapis(193, 143, 197, 171, RUELLE); C.ligne(170, 151, 170, 157, BRIQUE)
C.piece(170, 157, 192, 169, BRIQUE2, 929); C.ligne(182, 157, 182, 169, BRIQUE2); C.porte(176, 169, "h", AUTO); C.porte(182, 165, "v"); C.porte(187, 157, "h", SERVICE); C.porte(192, 162, "v", SERVICE); C.ligne(171, 169, 174, 169, VITREC); C.ligne(178, 169, 181, 169, VITREC)
C.meubler(170, 157, 182, 169, ["big_locker_white_1", "table_office_25"], .3); C.meubler(182, 157, 192, 169, ["big_locker_white_1", "Sink_3", "shelves_1"], .45); C.pose("bed_7", 173.6, 160.4); C.pose("bed_7", 179, 160.4)
debris(171, 158, 191, 168, 12); C.pose("street_dumpster_1", 173, 152.6); C.pose("Trash_can_2", 196.6, 149, 1); C.pose("dumpster_occupied_ped2", 194, 165.2, .1); debris(171, 152, 197, 156, 10); debris(193, 146, 197, 168, 8)

# ================= ilot sud-est : station-service et parking, ouverts sur S1 ; une ruelle remonte vers S2 =================
R.seed(34)
ferme(166, 187, 200, 189, BRIQUE); ferme(205, 187, 220, 196, BRIQUE); ferme(213, 196, 220, 212, BETON); C.ligne(166, 189, 166, 212, BRIQUE); C.trou(201, 187, 204, 189)
C.tapis(167, 190, 204, 212, ROUTE); C.tapis(201, 185, 204, 197, RUELLE); C.tapis(197, 197, 212, 212, ROUTE); C.ligne(200, 189, 200, 196, BRIQUE); C.tapis(167, 211, 212, 212, TROTTOIR); C.tapis(172, 211, 180, 215, ROUTE); C.tapis(188, 211, 206, 215, ROUTE)
C.piece(168, 189, 190, 199, BRIQUE, 932); C.ligne(182, 189, 182, 199, BRIQUE); C.porte(174, 199, "h", AUTO); C.porte(182, 194, "v"); C.porte(190, 194, "v", SERVICE); C.ligne(169, 199, 171, 199, VITREC); C.ligne(177, 199, 181, 199, VITREC)
C.tapis(191, 190, 199, 196, RUELLE); C.trou(200, 194, 200, 196); C.tapis(200, 194, 200, 196, RUELLE)
C.pose("storeshelf_metal_6", 176, 194.4); C.pose("cash_desk_metal_1", 170, 195.4, 1); C.coin("freezer", 169.2, 190); C.meubler(182, 189, 190, 199, ATELIER, .5); debris(169, 190, 189, 198, 10)
for x in (174, 181): C.pose("street_water_container_1", x, 205.4); C.pose("Barrel_top_1", x + 1.6, 205.6)                                                  # les deux pompes
C.semer(TACHES, 168, 201, 195, 210, 9, 0); C.pose("tire_6", 193.6, 191, 0); C.pose("Pallet_8", 197.6, 191.6, .2)
for x in range(199, 212, 4):
    for y in (198, 199, 200, 201): C.sol[y, x] = LIGNE_V
