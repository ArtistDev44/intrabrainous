"""L'embouteillage : toute la ville fuyait vers le pont, donc vers l'est sur S1 et S2, vers le nord sur A2 et A3.
Trois accidents ont tout arrete : le fourgon de police en travers de S1, le choc du milieu de S2, l'entree du pont (armee.py).
Une file libre serpente entre les epaves : c'est la route principale (audit.PRINCIPALE)."""
from antidote.outils import *

def file(sens, voie, *autos):
    """Voitures d'une meme voie ; autos = (modele, position le long de la voie, ecart en quarts de tour, bagages). Modele « b1 » a « b3 » : brulee."""
    for q, k, *r in autos:
        dev, sacs = (*r, 0, 0)[:2]; x, y = (k, voie) if sens in (EST, OUEST) else (voie, k)
        if isinstance(q, str) and q[0] == "b": A.voiture_brulee(C, x, y, sens + dev, int(q[1]))
        else: voiture(q, x, y, sens, dev, bagages=sacs)

# ================= S1, du parking au carambolage =================
R.seed(51)
file(EST, 217.4, (0, 103, .04), (3, 110.4, -.03, 1), (7, 124, .05), (5, 131.4, -.05, 2), (1, 141.6, .02))
file(EST, 220, (8, 113, .06), (4, 137.2, .07, 1))
file(EST, 225.7, (6, 97.4, .05, 1), (0, 119.6, -.06), (9, 127, .04, 2), (5, 149, -.04, 1)); voiture(3, 108.6, 227.2, EST, .12); voiture(2, 142.4, 227.4, EST, -.1, bagages=1)      # deux conducteurs ont tente le trottoir
# accident 1 : le fourgon de police s'est mis en travers, trois voitures l'ont percute ; il reste un passage sur le trottoir sud
C.pose("police_car_5", 169.2, 219.4, SUD + .07); voiture(3, 165.2, 215.8, EST, .12); voiture(6, 165, 219.8, EST, -.1); A.voiture_brulee(C, 164.4, 223.4, EST + .16, 1); voiture(2, 172.6, 214.8, NORD, .3); C.pose("roadblock_3", 172.8, 226.8, .4); C.pose("police_car_3", 175.4, 221.6, NORD + .35)
verre(166.4, 218, 7); debris(160, 213, 176, 228, 22); C.semer(BAGAGES, 156, 213, 176, 229, 8, 6, "map_decor")

# ================= A2, le seul axe encore ouvert =================
R.seed(52)
file(NORD, 153.6, (0, 209, .05), (8, 201.4, -.04, 1), (5, 193, .06), ("b2", 150.6, .2))
file(NORD, 161.2, (4, 206.6, -.05, 1), (7, 198.8, .05), (1, 190.8, -.03, 1), (9, 166.6, -.06, 1), (6, 156, .1), ("b3", 147.6, -.3))
file(NORD, 157.6, (3, 203.6, .3), (0, 161.6, -.25, 1))

# ================= S2, le centre-ville =================
R.seed(53)
file(EST, 174.6, (1, 97.4, .03, 1), (4, 111.6, -.05), ("b1", 127.6, .1), (0, 143.6, -.04, 1), (3, 168.8, .06), (5, 205, .04), (0, 213, -.05, 1))
file(EST, 177.4, (6, 121, .2, 1), (2, 135, .08), (8, 170.6, -.05, 1), (9, 208.8, .06))
file(EST, 182, (9, 105.6, -.04), (5, 116.2, .05, 1), (0, 135.6, .04, 1), (3, 143.4, -.07), (6, 171, .04, 1), (1, 179, -.05), (4, 203.4, .05, 1), (7, 216, -.06))
# accident 2 : un camion de l'armee a coupe la file ; deux voitures ont brule
A.camion(C, 192.4, 176.2, 2.62); A.voiture_brulee(C, 186.2, 174.8, EST + .3, 2); A.voiture_brulee(C, 197.6, 174.4, EST - .35, 3); voiture(4, 187.4, 179.6, EST, -.4, bagages=2); voiture(7, 197.4, 185, EST, .22); verre(189, 177, 6); debris(182, 172, 202, 184, 20)
C.pose("police_car_1", 153.6, 175.2, EST + .4); C.pose("police_car_4", 160.4, 181.6, NORD + .3); C.pose("roadblock_6", 157, 171.4, .1); C.pose("roadblock_6", 154, 171.2, -.05)      # la police deviait tout le monde vers l'est

# ================= A3, la file du barrage =================
R.seed(54)
file(NORD, 225.6, (2, 210, .04), ("b1", 201.6, .2), (0, 192, -.05, 1), (5, 167.8, .05), (8, 160.2, -.04, 1), (3, 152.6, .06, 1))
file(NORD, 233, (9, 206, -.05, 1), (6, 197.6, .04), (4, 188.8, -.1), (1, 170.8, .05, 1), (7, 163, -.05), (0, 155.4, .03, 1), (2, 147.8, -.04))
file(NORD, 229.2, (5, 214.8, .5), (3, 187.4, .15))

# ================= rues sombres : S1 est, A1, S3 =================
R.seed(55)
file(EST, 217.6, (8, 192, .06), (0, 210.4, -.05)); file(EST, 224.8, (3, 184, .04, 1), ("b3", 201, -.2), (7, 216, .05)); voiture(5, 178.6, 208.4, EST, .1); voiture(1, 201.4, 200.2, SUD, .05); voiture(9, 209.4, 200.6, NORD, .04); voiture(4, 206, 208.4, OUEST, .3)
file(NORD, 89.8, (6, 206, .06), ("b2", 186.4, .3), (0, 160, -.05)); file(NORD, 93, (2, 196.6, -.08), (4, 150, .1, 1))
file(EST, 137.4, ("b1", 104, .1), (3, 135.4, -.05), (9, 176, .08), ("b2", 199, -.15)); file(EST, 141, (7, 122, .06, 1), (1, 168.4, .3), (8, 187.6, -.05))

# ================= trottoirs : ce que les gens ont lache en courant =================
R.seed(56)
for a, n in (((88, 213, 150, 229), 46), ((150, 185, 164, 213), 22), ((98, 170, 150, 187), 34), ((166, 170, 222, 187), 40), ((221, 146, 237, 214), 46), ((172, 213, 222, 229), 26), ((86, 134, 96, 214), 26), ((97, 134, 203, 144), 34)): debris(*a, n); C.semer(BAGAGES, *a, n // 5, 6, "map_decor")
for q, x, y in (("street_dumpster_1", 99.6, 213.7), ("Trash_can_2", 136, 213.6), ("street_dumpster_1", 133, 228.7), ("Trash_can_2", 108.4, 170.7), ("street_dumpster_1", 145.6, 185.4), ("Trash_can_2", 212, 170.6), ("street_dumpster_1", 184, 228.7), ("street_rusty_booth_1", 220.2, 214.6)): C.pose(q, x, y, 0)
