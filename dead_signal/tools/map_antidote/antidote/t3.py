"""La rue de l'hopital, barrieres de ville ; au nord, l'ecole et le gymnase. Environ 25 infectes, les premiers cracheurs.
K3 : l'hopital, tentes de tri, sacs mortuaires, PREMIERS soldats morts. Zones, axes de A et de B : outils.TRONCONS["T3"].

REPERE de K3 : la grande croix blanche peinte sur la chaussee, sous deux projecteurs, ou l'helicoptere devait se poser. On la voit de l'avenue du sud comme de la rue de l'est.
Le recit, du sud au nord : les fourgons de secours font la queue, le tri deborde des urgences sur la place, les morts s'alignent par terre ; l'armee arrive trop tard, par l'est.
A : le filtrage de la police, la file des blesses venus en voiture, le choc du fourgon, le camion de l'armee. B : la cour de l'ecole, les classes (couloir barre, mur perce), le gymnase devenu dortoir."""
import contextlib
from antidote.outils import *
from antidote.terrain import abriter, degager
from antidote.terrain import rang

SOIN, BACHE, CROIX, GYM, TOUR, COULOIR, RUELLE = 929, 26, 1397, 972, 893, 931, 25
CLASSE = [891, 891, 893]
CHAISES, GRAVATS = ["Chair_2", "Chair_3"], ["Dirt_dump_1", "Dirt_dump_2", "Dirt_dump_3"]


# ================= briques : images du catalogue du jeu que les vieilles cartes n'employaient pas =================
def image(quad, x, y, rot=0, depth=20, haut=15):
    """Image posee au sol, sans collision ; (x, y) = centre."""
    w, h = C.dim[quad]; return C.brut("map_decor", quad=quad, x=x * 16 - w / 2, y=y * 16 - h / 2, angle=rot * C.pi / 2, depth=depth, virtualHeight=haut)
def plein(quad, x, y, rot=0, haut=60, depth=30):
    """Meuble qui arrete le corps : meme pose que militaire._obstacle, avec la taille de l'image."""
    w, h = C.dim[quad]; C.obst.append((x * 16, y * 16, w, h, rot * C.pi / 2, quad)); return C.brut("map_obstacle", quad=quad, x=x * 16 - w / 2, y=y * 16 - h / 2, w=w, h=h, angle=rot * C.pi / 2, depth=depth, virtualHeight=haut)
def lit(x, y, rot=0, n=None): return plein("hospital_bed%d" % (n or R.choice((1, 2, 3, 3))), x, y, rot)
def linceul(x, y, rot=0):
    """Un mort sous un drap ; les pieds depassent. rot = 0 : couche nord-sud, tete au sud."""
    a = rot * C.pi / 2; image("%s_death_%s" % (R.choice(("ped1", "ped2", "ped3", "ped4", "truck")), R.choice(("1_15", "3_8"))), x, y, rot, 20)
    image("prison_mattress_%d" % R.choice((3, 4, 4, 3, 6)), x - C.sin(a) * .9, y + C.cos(a) * .9, rot + 1, 22)
    if R.random() < .5: C.pose(R.choice(("death_1_blood_8", "death_1_blood_2")), x + R.uniform(-.5, .5), y + R.uniform(-.5, 1), R.uniform(0, 4))
def gravats(x, y, n=5, r=1.6):
    """Ce qui reste d'un pan de mur."""
    for _ in range(n): C.pose(R.choice(GRAVATS), x + R.uniform(-r, r), y + R.uniform(-r, r), R.uniform(0, 4))
    image(R.choice(("street_slate_2", "street_slate_3")), x + R.uniform(-r, r), y + R.uniform(-r, r), R.uniform(0, 4))
@contextlib.contextmanager
def breches(*pts):
    """Pendant ce bloc, C.meubler et C.semer respectent ces trous de mur comme des portes."""
    C.portes += [(x, y, "h", None, False) for x, y in pts]; yield; del C.portes[-len(pts):]
def percer(x0, y0, x1, y1, sol=None):
    """Mur perce : trou, sol, gravats des deux cotes."""
    C.trou(x0, y0, x1, y1)
    if sol: C.tapis(x0, y0, x1, y1, sol)
    gravats((x0 + x1 + 1) / 2, (y0 + y1 + 1) / 2, 6, 1.9)
def entame(ident, cal, reste, *mods): return arme(ident, cal, reste, *mods)               # l'arme d'un mort : un chargeur deja entame
def barriere(q, x, y, a=0): C.pose("roadblock_%s" % q, x, y, a)
def bureau(x, y, a=0, chaise=True):
    """Table d'ecolier, tournee vers le tableau (l'ouest a l'angle 0)."""
    C.pose("table_wood2", x, y, a)
    if chaise: C.pose(R.choice(CHAISES), x + 1.5 + R.uniform(-.1, .3), y + R.uniform(-.3, .3), R.uniform(-.3, .3), "map_decor")
def vitrine(x0, x1, y, vers, fond, prof=5, sol=932):
    """Boutique fermee mais visible : un sol, quelques meubles et une lumiere derriere la vitre cassee. vers = -1 : la piece est au nord de la vitre."""
    ya, yb = sorted((y + vers, y + vers * prof)); C.tapis(x0, ya, x1, yb, sol); C.cadre(x0 - 1, min(y, y + vers * (prof + 1)), x1 + 1, max(y, y + vers * (prof + 1)), BRIQUE); C.ligne(x0 + 1, y, x1 - 1, y, VITREC); X = x0 + .4
    while X < x1 - 1:
        q = R.choice(fond); w, h = (v / 16 for v in C.dim[q])
        if X + w < x1 + .8: C.pose(q, X + w / 2, ya + .2 + h / 2 if vers < 0 else yb + .8 - h / 2, 0 if vers < 0 else 2)
        X += w + R.uniform(.3, 1.6)
    verre((x0 + x1) / 2, y - vers * 1.4, 4); debris(x0 + 1, ya, x1, yb, 4)


AR15_E, FAMAS_E, MP5_E = entame("ar15", "5.56x45MM", 14, "reflex_sight", "foregrip"), entame("famas", "5.56x45MM", 11, "foregrip"), entame("mp5", "9x19MM", 14)
n, r, c = "normal", "sprinter", "spitter"

with troncon("T3") as T:
    # =====================================================================================
    # K3, LA PLACE DE L'HOPITAL : x 303-347, y 309-352. Le batiment tient l'ouest et le nord.
    # =====================================================================================
    C.trou(284, 288, 302, 352); C.tapis(284, 288, 302, 352, 0)
    ferme(284, 288, 302, 314, BRIQUE2); ferme(284, 341, 302, 352, BRIQUE2); C.trou(302, 288, 348, 308); C.tapis(302, 288, 347, 307, 0); C.tapis(303, 308, 347, 308, 0); ferme(302, 288, 348, 308, BRIQUE2)
    # --- les urgences : la salle d'attente au sud, les soins au nord ; le coin calme de la place ---
    C.piece(284, 314, 302, 341, BRIQUE2, SOIN); C.ligne(284, 328, 302, 328, BRIQUE2); C.porte(302, 336, "v", "door_office_1_1"); C.porte(293, 328, "h", "door_office_1_2"); C.porte(302, 320, "v", "Door_metal_1")
    C.ligne(302, 331, 302, 333, VITREC); C.ligne(302, 316, 302, 317, VITRE)
    C.pose("cash_desk_metal_1", 290.2, 331.6, 0); C.pose("Table_office_3", 286.6, 331.6, 0); image("medical_pc", 287, 331.5, 0, 45, 90); C.pose("office_chair_1", 288, 330, .3)
    for y in (333.4, 335.2, 337, 338.8): image("waiting_chair_hospital", 285.8, y, 1)
    for x in (288.6, 290.8, 295.4): C.pose("chair_waiting_room", x, 340.2, 2)
    C.pose("chair_waiting_room", 296.4, 334.2, .7); C.pose("vending_machine_nice1", 299, 329.6, 0, "vending_machine"); C.pose("plant_3", 300.9, 340, 0); plein("wheelchair", 298.6, 332.8, 2.4)
    linceul(292.4, 337.4, .9); C.semer(PAPIERS + SANG[:4], 286, 330, 301, 340, 16, 0)
    for x in (287.4, 291.2, 298.8): lit(x, 317.4, 0)
    lit(287.4, 324.6, 2, 1); lit(298.4, 325, 2.2, 1); C.pose("wall_cubicle_3", 289.4, 317.6); C.pose("wall_cubicle_3", 293.2, 317.6); C.pose("wall_cubicle_3", 289.4, 325)
    for x, y in ((288.8, 316), (292.6, 316), (300.2, 316.6), (289, 323.2)): image("intravenous_therapy", x, y, R.uniform(0, 4), 45, 100)
    plein("medical_cupboard", 295.6, 315.6, 0, 110); plein("medical_cupboard", 285.9, 321, 3, 110); C.pose("medical_trashcan", 301, 323.4); C.pose("bucket_hospital", 292.6, 326.6)
    C.semer(["Needle_1", "Needle_2"] + SANG, 286, 316, 301, 326, 14, 0)
    mort(296.2, 321.4, "ped3", (soin,), (soin,), pose="3_8", rot=1.2); mort(290.6, 335.4, "ped2", (soin,), (neuf, 8), pose="4_16", rot=2.4)
    C.lampe(293, 334.6, "lights_2_cold", 175, FROID, 0, .9); C.lampe(293, 321, "lights_2_cold", 165, (190, 214, 220), 0, .9, True); C.lampe(299.6, 336, "lights_2_cold", 90, (150, 200, 210), 0, .6)

    # deux chambres du rez-de-chaussee, au nord de la place, derriere leurs vitres
    for x0, coul, g in ((305, (170, 200, 205), True), (337, ROUGE, False)):
        C.tapis(x0, 303, x0 + 9, 307, SOIN); C.cadre(x0 - 1, 302, x0 + 10, 308, BRIQUE2); C.ligne(x0 + 1, 308, x0 + 8, 308, VITREC)
        lit(x0 + 1.8, 305.2, .05); lit(x0 + 5, 305, 0); lit(x0 + 8.4, 304.8, -.3, 1); C.pose("wall_cubicle_1", x0 + 3.4, 304.4); C.semer(SANG[:4] + PAPIERS, x0, 303, x0 + 9, 307, 5, 0); C.lampe(x0 + 4.6, 305.6, "lights_2_cold", 110, coul, 0, .8, g); verre(x0 + 4, 309.6, 4)

    # --- l'auvent des urgences : deux fourgons a quai, hayon ouvert ; l'enseigne rouge ---
    C.tapis(303, 328, 306, 340, SOIN); C.pose("police_car_6", 312.4, 332.2, EST + .03); C.pose("police_car_5", 312.8, 338.4 + .6, EST - .07)
    lit(304.6, 334.6, 1.12, 1); image("intravenous_therapy", 305.9, 336, .4, 45, 100); plein("wheelchair", 304.4, 326.6, .7); C.lampe(303.4, 330.2, "lights_2_cold", 150, ROUGE, 0, 1.0)
    # --- les fourgons qui n'ont jamais atteint le quai : la queue remonte de l'avenue du sud, une voiture a embouti le dernier ---
    C.pose("police_car_5", 342.4, 344.6, NORD + .08); voiture("Car_6_5", 338.2, 341.4, EST, -.32); verre(340, 342.6, 6); C.semer(TACHES, 337, 340, 345, 349, 5, 0)
    lit(338.8, 347.9, .8, 1); corps(336.9, 346.8, "ped4", "2_13", 1.4); C.pose("police_car_6", 339.8, 334.2, EST + .07)
    # --- le tri : trois tentes ouvertes, lits et paravents ; plus on va vers le nord, moins on soignait ---
    def tente(x0, y0, x1, y1, trous=()):
        C.tapis(x0, y0, x1, y1, BACHE)
        for x in range(x0, x1 + 1):
            for y in (y0, y1):
                if not any(a <= x <= b and y == k for a, b, k in trous): C.mur[y, x] = GARDE
    tente(308, 320, 321, 327, ((313, 316, 327), (317, 319, 320))); tente(308, 311, 319, 317, ((311, 313, 317),))
    for x, k in ((309.6, 3), (312.2, 1), (315.6, 3), (319.8, 2)): lit(x, 323 + R.uniform(-.2, .2), R.uniform(-.06, .06), k)
    C.pose("wall_cubicle_1", 310.9, 322.4); C.pose("wall_cubicle_1", 313.9, 322.4); C.pose("table_office_25", 310.2, 326); image("surgical_utensils", 310.2, 326, 0, 45, 90); image("surgical_gloves", 311.2, 325.8, 1, 45, 90); C.pose("bucket_hospital", 318.4, 326)
    for x, a, k in ((309.8, .04, 1), (313.2, -.1, 1), (316.6, 1.2, 2)): lit(x, 314.2, a, k)
    corps(311.6, 315.2, "ped1", "2_13", .3); corps(317.6, 312.6, "ped3", "4_16", 2.2)
    for x, y in ((311.2, 321.4), (317.2, 322), (311.6, 312.6)): image("intravenous_therapy", x, y, R.uniform(0, 4), 45, 100)
    C.semer(["Needle_1", "Needle_2", *PAPIERS, *SANG], 308, 311, 322, 327, 34, 0)
    # --- les morts, alignes contre le trottoir sud : deux rangs sous des draps, le troisieme n'en a plus eu ---
    for i in range(6): linceul(308.6 + i * 2.15, 343.4 + R.uniform(-.2, .2), R.uniform(-.09, .09))
    for i in range(5): linceul(309.4 + i * 2.2, 347.6 + R.uniform(-.25, .25), R.uniform(-.1, .1))
    for i, q in enumerate(("ped1", "ped4", "truck", "ped2")): corps(314.6 + i * 2 + R.uniform(-.2, .2), 351 - (i == 3) * .6, q, "3_8", R.uniform(-.12, .12))
    # --- la croix peinte de l'helicoptere ; la foule a renverse les barrieres qui la gardaient ---
    C.tapis(330, 313, 334, 327, CROIX); C.tapis(325, 318, 339, 322, CROIX)
    for q, x, y, a in ((6, 325.4, 313.2, .02), (6, 322.6, 314.8, 1.06), (6, 327.4, 326.6, .35), (6, 337.6, 312.2, -.04), (3, 341.4, 314.4, .8), (6, 341.8, 318.6, 1.02), (3, 338, 328.2, -.3), (1, 324.2, 325.4, .9)): barriere(q, x, y, a)
    for x, y, q, p, a in ((332.8, 315.2, "ped2", "2_13", .4), (329, 321, "ped4", "3_8", 1.3), (335.6, 319.4, "truck", "1_15", 2.7), (333.4, 323.4, "ped1", "4_16", 3.4)): corps(x, y, q, p, a)
    lit(330.8, 338, 1.1, 2); plein("wheelchair", 326.8, 337.2, .7)                        # un brancard lache avant la croix : il coupe la vue d'un bout a l'autre de la place
    C.semer(BAGAGES, 323, 312, 344, 330, 9, 6, "map_decor"); C.semer(SANG, 322, 311, 345, 331, 14, 0)
    # --- les premiers soldats : quatre sacs de sable poses a la hate a l'angle de la rue ; ils tiraient vers la place ---
    A.sacs(C, 342.4, 328.7, .9); A.sacs(C, 342.8, 325.6, 1.1); A.caisse(C, 346.9, 325, 1, 1)
    mort(344.8, 327.4, "merc", (AR15_E,), (cal556, 12), pose="2_13", rot=1.1); mort(344.6, 321.6, "merc", (cal556, 14), (soin,), pose="1_15", rot=2.7); C.semer(["casing_556_3_1", "casing_556_3_2"], 339, 324, 345, 330, 12, 0)
    mort(326.6, 337, "police", (neuf, 10), pose="3_8", rot=.5); mort(316.2, 331.8 + 3.2, "ped3", (soin,), pose="4_16", rot=1.6)
    C.groupe(332, 317, [n, n, c]); C.groupe(322.6, 318.4, [n, n]); debris(303, 309, 347, 350, 26)
    C.pose("street_dumpster_1", 305, 309.9); C.pose("Trash_can_2", 303.8, 350.6, 2); C.pose("roadblock_6", 345.1, 343.5, 0); C.pose("roadblock_6", 346.9, 343.55, .02); C.pose("roadblock_6", 349, 343.55, .01)
    # --- lumieres de la place : deux projecteurs sur la croix, les lampadaires de la route ---
    reverbere(328.4, 311, FROID, 1, 235); reverbere(340.6, 311, FROID, 1, 235); C.lampe(314.6, 323.6, "lights_2_cold", 140, (196, 206, 210), 0, .9); C.lampe(313.6, 314.2, "lights_2_cold", 120, (196, 206, 210), 0, .7, True)
    reverbere(348.4, 342.8, CHAUD, 3, 190); reverbere(324.6, 349.4, CHAUD, 0, 190); reverbere(336.4, 338.8, CHAUD, 2, 190); reverbere(345.8, 328.4, CHAUD, 1, 190); C.feu(305.2, 342.8); C.feu(321.4, 330.6)

    # =====================================================================================
    # A, LA RUE DE L'HOPITAL : x 348-408, chaussee y 330-340, facades y 326 et 344.
    # =====================================================================================
    # --- facades : l'ecole au nord (construite plus bas), une terrasse en retrait au sud, des vitrines ---
    C.trou(348, 344, 408, 352); C.tapis(348, 344, 408, 352, 0); ferme(348, 344, 360, 352, BETON); ferme(383, 344, 408, 352, BRIQUE2)
    vitrine(385, 393, 344, 1, ["storeshelf_metal_6", "big_locker_white_1", "Fridge_2_top", "shelves_1"]); vitrine(398, 406, 344, 1, SALON, sol=893); C.lampe(389, 346.6, "lights_2_cold", 95, VERT, 0, .8); C.lampe(402, 346.6, "lights_2_warm", 90, CHAUD, 0, .6, True)
    C.tapis(361, 344, 382, 351, 936); C.ligne(360, 352, 383, 352, BRIQUE); C.ligne(360, 344, 360, 352, BRIQUE); C.ligne(383, 344, 383, 352, BRIQUE)
    # --- 1. la police filtrait : seules les urgences passaient. Le barrage a ete enfonce par le milieu ---
    for q, x, y, a in ((6, 350.3, 331.6, 1.02), (6, 352.3, 334, .3), (6, 350.8, 341.4, 1.05), (3, 360.2, 335, .3)): barriere(q, x, y, a)
    C.pose("police_car_4", 355.4, 332.4, EST + .2); C.pose("police_car_1", 356.4, 341.8, EST - .08); mort(351.8, 338.4, "police", (MP5_E,), (neuf, 12), (gilet,), pose="2_13", rot=3.1)
    # --- 2. ils amenaient leurs blesses en voiture, vers l'ouest ; la file a gele, l'un d'eux a tente la terrasse ---
    for q, x, y, d, b in (("Car_1", 361.2, 332.4, .04, 1), ("Car_8_3", 369.8, 332.2, -.05, 0), ("Car_7_7", 376.8, 331.6, .06, 1), ("Car_12_5", 367, 337, -.24, 2)): voiture(q, x, y, OUEST, d, bagages=b)
    voiture("Car_7_5", 373.4, 346.7, SUD, -.3); verre(375, 349.4, 5); corps(377, 344.8, "ped4", "2_13", 2.2)
    for x, y, a in ((363.6, 347, 0), (367, 349.4, .2), (379.6, 347.4, .1), (377.4, 350.2, 1.3), (366.6, 345.9, .1)): C.pose("table_outdoor", x, y, a); [C.pose("Chair_2", x + 1.7 * C.cos(t), y + 1.7 * C.sin(t), t / 1.57 + .5, "map_decor") for t in (R.uniform(0, 2), R.uniform(2.6, 5))]
    C.pose("tree_2_2", 362.6, 350.4); C.pose("tree_2_3", 381, 350.4); C.pose("Chair_fell", 370, 344.8, 1.2, "map_decor"); C.pose("street_slate_1", 372.8, 350.9, .1); C.lampe(371.5, 350.4, "lights_2_warm", 120, CHAUD, 0, .8, True)
    mort(368.6, 342, "ped1", (soin,), (neuf, 7), pose="3_8", rot=2.1); corps(361.4, 335.2, "ped2", "1_15", 1.8); lit(371.6, 334.9, 1.12, 1)
    # --- 3. le fourgon arrivait trop vite de l'est : il a fauche un lampadaire et mis le feu a deux voitures ---
    C.pose("police_car_6", 388, 338.6, OUEST + .2); A.voiture_brulee(C, 380.2, 341.6, 1.24, 2); A.voiture_brulee(C, 392.4, 329.8, 1.12, 1); image("decals_explosion_2", 382.6, 337.4, .4, 12, 0); image("decals_explosion_1", 389.6, 331.4, 1.7, 12, 0)
    C.pose("Streetlight_2", 383.8, 343.2, 1.2, "map_obstacle"); verre(382.4, 338, 7); lit(395, 341.6, 2.4, 1); corps(393.4, 335.4, "ped3", "2_13", .8); mort(391.6, 342.2, "ped4", (soin,), (neuf, 8), pose="4_16", rot=1.2); C.semer(TACHES, 379, 331, 392, 342, 8, 0)
    # --- 4. le premier camion de l'armee : arrete en travers, on dechargeait de quoi fermer la rue. Rien n'a eu le temps de servir ---
    A.camion(C, 402.4, 331.4, 1.24); A.caisse(C, 396, 328, .1, 1); A.caisse(C, 396.8, 334.4, 1.1, 2); A.herisson(C, 400, 336.7, .3); A.sacs(C, 403.4, 336.9, .08); C.pose("Pallet_8", 406.9, 335.8, .3)
    mort(400.9, 339.4, "merc", (FAMAS_E,), (cal556, 12), pose="1_15", rot=1.5); mort(405.6, 341, "merc", (soin,), (cal556, 9), pose="3_8", rot=.4); corps(404.6, 334.6, "merc", "2_13", 2.6); C.semer(["casing_556_3_1", "casing_556_3_2"], 397, 333, 407, 342, 14, 0)
    # --- ce que les gens ont lache ---
    debris(349, 328, 407, 342, 46); C.semer(BAGAGES, 350, 328, 407, 342, 12, 6, "map_decor"); C.semer(SANG, 350, 328, 407, 342, 18, 0)
    for q, x, y in (("street_dumpster_1", 360.4, 327.6), ("Trash_can_2", 362.4, 327.6), ("street_rusty_booth_1", 393.4, 343.3)): C.pose(q, x, y)
    for x, y in ((358.4, 328.6), (371, 341.4), (384.4, 328.6), (396.6, 341.4), (407.4, 328.6)): reverbere(x, y, CHAUD, 1 if y < 335 else 3)
    C.feu(387.2, 329); C.feu(369.6, 349.8)
    C.groupe(364.4, 340.4, [n, n]); C.groupe(376.6, 336.4, [n, r]); C.ennemi(*C.proche(369.4, 347), n); C.groupe(396.4, 338.6, [n, n, c])

    # =====================================================================================
    # B, L'ECOLE ET LE GYMNASE : cour x 348-358, classes x 359-383, gymnase x 383-408.
    # =====================================================================================
    C.trou(348, 288, 408, 326); C.tapis(348, 288, 408, 326, 0); C.ligne(348, 288, 348, 308, BRIQUE2); C.ligne(348, 318, 348, 326, BETON)
    # --- la cour : la grille du portail est restee ouverte, les listes de disparus tapissent le panneau ---
    C.tapis(348, 309, 348, 317, RUELLE); C.tapis(349, 293, 358, 317, RUELLE); C.ligne(348, 292, 359, 292, BRIQUE); C.ligne(348, 288, 359, 288, BRIQUE); C.ligne(359, 288, 359, 326, BRIQUE); ferme(348, 318, 359, 326, BETON)
    C.ligne(349, 309, 349, 310, GRILLE); C.ligne(349, 316, 349, 317, GRILLE); C.tapis(350, 294, 357, 299, TERRE); C.pose("Tree_medium_1", 353.4, 296.6, .6, "map_decor"); C.pose("tree_2_3", 353.4, 296.6)
    C.pose("park_bench_2", 350.6, 302.4, 1.05); C.pose("park_bench_1", 356.8, 303.6, 1); C.pose("whiteboard_3", 354.4, 307.4, .06); C.semer(PAPIERS, 351, 306, 358, 311, 22, 0); C.pose("Trash_can_2", 351.6, 317.1, 2)
    C.semer(BAGAGES, 350, 300, 358, 316, 8, 5, "map_decor"); corps(352.4, 304.6, "ped2", "3_8", .9); C.lampe(357.6, 309.4, "lights_2_warm", 120, CHAUD, 0, .75, True)
    # --- le batiment des classes : couloir y 311-315, deux classes au nord, deux salles au sud ---
    C.piece(359, 291, 383, 326, BRIQUE, CLASSE); C.tapis(360, 311, 382, 315, COULOIR); C.ligne(359, 310, 383, 310, BRIQUE); C.ligne(359, 316, 383, 316, BRIQUE); C.ligne(371, 291, 371, 310, BRIQUE); C.ligne(371, 316, 371, 326, BRIQUE); C.tapis(372, 317, 382, 325, COULOIR)
    C.porte(359, 313, "v", "door_office_1_1"); C.porte(365, 310, "h"); C.porte(377, 310, "h"); C.porte(366, 316, "h"); C.porte(377, 316, "h"); C.trou(383, 312, 383, 314); C.tapis(383, 312, 383, 314, COULOIR)
    C.ligne(361, 326, 368, 326, VITREC); C.ligne(374, 326, 379, 326, VITRE); C.ligne(361, 291, 364, 291, BRIQUE)
    # le couloir est barre par des casiers et des tables : on s'est enferme du cote du gymnase
    for q, x, y, a in (("locker_series", 370.6, 312.2, 1.04), ("table_office_9", 372.6, 314, 1.1), ("Vending_machine_3_fell", 369.6, 314.6, .5), ("table_wood2", 372.6, 311.7, .2), ("wooden_box_12", 374.2, 313.4, .9)): C.pose(q, x, y, a)
    for x in (361, 362.2, 367.8, 368.9): C.pose("locker_1", x, 311.7)
    C.pose("fire_extinguisher_7", 382.3, 311.5, 0, "map_decor"); corps(375.8, 313, "police", "4_16", .9); C.semer(PAPIERS + SANG[:3], 360, 311, 382, 315, 16, 0)
    # classe 1 : les tables encore en rang, le cours s'est arrete au milieu d'une phrase
    percer(371, 304, 371, 306, 891); C.pose("whiteboard_1", 361.4, 298, 1, "map_obstacle"); C.pose("Table_office_1", 363.6, 295.4, 1)
    for x in (364.8, 368.2):
        for y in (299.2, 302.4, 305.6): x + y < 670 and bureau(x, y, R.uniform(-.08, .08))
    bureau(367.4, 295.6, .5, False); C.pose("bookshelf_1", 366.6, 292.7); C.pose("cabinet_wooden_1", 361.2, 304.4, 3); debris(361, 293, 370, 309, 10)
    # classe 2 : l'infirmerie de fortune ; ils sont passes par le mur
    for x, y, a, k in ((374.2, 294.8, 0, 3), (377.4, 294.8, .03, 1), (380.6, 295, 0, 2), (381.2, 303.6, 1, 1)): lit(x, y, a, k)
    C.pose("table_wood2", 374.6, 298.8, .3); C.pose("Chair_fell", 376, 300.4, .4, "map_decor"); C.pose("whiteboard_4", 382, 299.4, 1); image("intravenous_therapy", 379, 293.6, 1, 45, 100); C.semer(SANG, 372, 293, 382, 308, 12, 0)
    # salle des maitres et refectoire, au sud : on les voit de la rue par les vitres cassees
    C.pose("Table_wood_6x2_5", 365.2, 323.2, .05); C.meubler(359, 316, 371, 326, ["bookshelf_light_1", "Cabinet_1", "bookshelf_5"], .45); [C.pose(R.choice(CHAISES), x, y, R.uniform(0, 4), "map_decor") for x, y in ((363, 320.4), (366, 320.6), (368, 324.4), (364, 324.4))]
    C.pose("Table_wood_4x2_1", 374.6, 322, 1); C.pose("Table_wood_4x2_1", 379.4, 323, 1.03); C.pose("shelves_restaurant_5", 381.6, 318.4 + 1.6, 1); C.pose("freezer_empty", 374, 317.9 + .3, 0); debris(360, 317, 382, 325, 14)
    # --- le gymnase : cent lits de camp sur le parquet, les gradins au nord. La fievre s'est declaree dedans ---
    C.piece(383, 291, 408, 326, BRIQUE2, GYM); C.trou(383, 312, 383, 314); C.tapis(383, 312, 383, 314, COULOIR); C.porte(408, 313, "v", "Door_metal_1")
    for a in ((384, 292, 407, 295), (384, 323, 407, 325), (384, 296, 386, 322), (405, 296, 407, 322), (387, 309, 404, 309)): C.tapis(*a, TOUR)
    for y in range(304, 315):
        for x in range(390, 402): C.sol[y, x] = TOUR if 3.6 < C.hypot(x - 395.5, y - 309) < 4.9 else C.sol[y, x]
    for x in (386.4, 390, 393.6, 397.2, 400.8, 404.4): C.pose(R.choice(("park_bench_5", "park_bench_6", "park_bench_8")), x, 292.8); C.pose("park_bench_7", x, 294)
    COUCHES = ["Bed_1", "Bed_2", "Bed_3", "bed_single_2", "mattress_single_1", "mattress_single_3", "mattress_single_7", "mattress_single_10"]
    def couche(q, x, y, a=0): C.pose(q, x, y, a)                        # par paires jointives : des allees franches, aucun jour entre deux lits
    for x in (385.1, 387.1, 392.4, 394.4, 399.7, 401.7):
        for y in (296.6, 300.6): (x, y) not in ((394.4, 300.6), (401.7, 300.6)) and couche(R.choice(COUCHES), x + R.uniform(-.2, .2), y + R.uniform(-.2, .2), R.uniform(-.08, .08))
    for x in (385.1, 387.1, 392.4, 399.7, 401.7):
        for y in (320, 323.9): (x, y) not in ((399.7, 320),) and couche(R.choice(COUCHES), x + R.uniform(-.2, .2), y + R.uniform(-.2, .2), 2 + R.uniform(-.08, .08))
    C.pose("Bed_1", 404.4, 323.9, .02); C.pose("Bed_2", 406.6, 323.9, -.03)
    # les derniers debout avaient tire des lits en travers, face a la porte des classes
    for q, x, y, a in (("Bed_3", 390.6, 313.6, .12), ("bed_single_2", 387.2, 316.6, 1), ("table_office_9", 395, 320.4, 1.05), ("Bed_1", 400.4, 314, 1.1), ("Pile_wood_big_3", 406.7, 319.6, 0)): C.pose(q, x, y, a)
    C.pose("nc_speaker1", 406.8, 296.4, 1, "map_decor"); C.pose("Cooler_1", 406.6, 300); C.semer(BAGAGES + SANG + PAPIERS, 385, 296, 407, 325, 40, 3, None); debris(385, 296, 407, 325, 14)
    corps(399, 307.4, "ped2", "2_13", 1.7); corps(389, 315.6, "ped3", "1_15", .6)
    # --- butin et infectes : on se bat au contact, dans le noir ---
    mort(356, 300.4, "ped1", (soin,), pose="4_16", rot=.7); mort(362.8, 306.8, "ped4", (neuf, 9), (soin,), pose="1_15", rot=2.2); mort(378.4, 301.6, "ped3", (soin,), (soin,), pose="3_8", rot=1.3); mort(362, 319.2, "truck", (cal12, 6), (neuf, 8), pose="3_8", rot=1); mort(380, 325 - 2.4 - 3, "ped2", (neuf, 9), (soin,), pose="2_13", rot=.2)
    mort(394.8, 312.6, "police", (POMPE,), (cal12, 4), pose="2_13", rot=1.2); mort(406, 295.2, "merc", (cal556, 12), (soin,), pose="1_15", rot=.4); mort(385.8, 306.6 + 2, "ped4", (neuf, 7), pose="3_8", rot=2.9)
    # culs-de-sac gardes : au fond du gymnase, sous la tente de tri et sur la terrasse
    mort(389.8, 296.6, "merc", (soin,), (soin,), (cal556, 12), pose="1_15", rot=0); mort(313.2, 325.6, "ped1", (soin,), (soin,), pose="3_8", rot=1.6); mort(379.6, 348.6, "ped4", (soin,), (neuf, 9), pose="4_16", rot=.8)
    mort(396.4, 296.4, "ped2", (soin,), (neuf, 9), pose="1_15", rot=.1); mort(395.6, 324.4, "ped3", (soin,), (cal12, 4), pose="1_15", rot=3.1)
    mort(345.8, 345.4, "police", (soin,), (cal12, 6), pose="3_8", rot=.2)                                   # derriere le dernier fourgon
    C.ennemi(*C.proche(368, 307.6), n); C.groupe(379.6, 298.8, [n, r]); C.ennemi(*C.proche(376.4, 320.4), c); C.groupe(398, 302.4, [n, r]); C.groupe(394, 320.6, [n, n]); C.ennemi(*C.proche(404.6, 309.6), c)
    C.lampe(362.6, 313.4, "lights_2_cold", 105, FROID, 0, .55, True); C.lampe(379.6, 313.4, "lights_2_cold", 110, ROUGE, 0, .8); C.lampe(366, 301, "lights_2_cold", 95, FROID, 0, .4, True); C.lampe(378, 298, "lights_2_cold", 115, (150, 200, 190), 0, .6)
    C.lampe(366, 321, "lights_2_warm", 90, CHAUD, 0, .5); C.lampe(395.5, 309, "lights_4_cold", 190, FROID, 0, .6, True); C.lampe(404.6, 322, "lights_2_cold", 110, FROID, 0, .4); C.lampe(405.6, 313, "lights_2_cold", 85, VERT, 0, .7); C.feu(390, 323.6)

    # ================= la voie libre : A puis B, on avance droit (terrain.degager ; rien n'est tire au sort) =================
    voie_B = [(332.5, 335.5, 332.5, 313.5), (332.5, 313.5, 408.5, 313.5)]
    degager("T3", [(332.5, 352, 332.5, 335.5), (332.5, 335.5, 408.5, 335.5)], part=.75)
    degager("T3", voie_B, part=.8, tout=True)
    abriter("T3", .6)          # moins de paquets dans la rue : des infectes attendent dans les pieces (terrain.abriter)
