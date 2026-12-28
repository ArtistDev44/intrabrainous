"""Contrat des etages du bunker : ou est chaque etage, ce qui les relie, ce que chaque lieu clot. Coordonnees en cases, aucune dependance.
Un etage est un carre de 5 x 5 modules : 13 cases libres, murs d'une case, donc 71 cases de cote. Le module du centre est la cage de l'escalier rond,
au meme endroit partout : on MONTE par l'ouest (libre), on DESCEND par l'est (grille a carte, une porte a carte ordinaire).
Le moteur n'a pas d'etages superposes : une LIAISON deplace le joueur (files/scripts/floors.lua) des qu'il entre dans son rectangle.
bunker.py et les modules bk_*.py batissent d'apres ce fichier ; audit.py, la fleche et carte_antidote.py le lisent."""
from collections import namedtuple

COTE, PAS = 71, 14                                           # cote d'un etage ; d'un mur au suivant
Etage = namedtuple("Etage", "nom x0 y0 carte")                # carte = celle qui ouvre la grille de sa volee descendante
ETAGES = [Etage("0", 34, 65, "quartiers"), Etage("-1", 34, 178, "technique"), Etage("-2", 34, 291, "labo"), Etage("-3", 426, 60, None)]
ARMURERIE = (108, 116, 126, 133)                              # murs compris ; sa porte blindee (carte evacuation) donne au nord, sur la cour K9
CARTES = ("acces", "quartiers", "technique", "labo", "evacuation")   # dans l'ordre ou on les trouve


def boite(e): return e.x0, e.y0, e.x0 + COTE - 1, e.y0 + COTE - 1     # murs compris
def module(e, i, j, l=1, h=1):
    """Interieur du module (i, j), colonne et ligne de 0 a 4 ; l x h modules fusionnes."""
    return e.x0 + PAS * i + 1, e.y0 + PAS * j + 1, e.x0 + PAS * (i + l) - 1, e.y0 + PAS * (j + h) - 1
def axe(e): return e.x0 + 35, e.y0 + 35                       # case du centre : le pilier de l'escalier


# rect : la ou l'on marche (x0, y0, x1, y1, fin exclue) ; vers : point d'arrivee, hors de tout rectangle ; a : indice de l'etage d'arrivee, -1 = armurerie
Liaison = namedtuple("Liaison", "nom rect vers a son")
def _escaliers():
    r = []
    for k in range(3):
        (hx, hy), (bx, by) = axe(ETAGES[k]), axe(ETAGES[k + 1])
        r.append(Liaison("descend_%d" % (k + 1), (hx + 1, hy - 2, hx + 2.7, hy + 3), (bx - 4.5, by + .5), k + 1, "escalier"))
        r.append(Liaison("monte_%d" % k, (bx - 1.7, by - 2, bx, by + 3), (hx + 5.5, hy + .5), k, "escalier"))
    return r
_x, _y = ETAGES[3].x0, ETAGES[3].y0
MONTE_CHARGE = (_x + 47, _y + 2, _x + 52, _y + 6)             # cabine, au fond du module (3, 0) du -3, derriere une porte a carte (evacuation) ; sans retour
ARRIVEE_ARMURERIE = (111.5, 130.5)
# egouts : du centre de securite (armurerie) a un batiment tout pres de la planque. Un seul chemin, et des lieux qui ne se ressemblent pas, au
# sud-ouest des etages, la ou la grille est vide. Rectangles interieurs (cases, bornes comprises). Voir antidote/egouts.py.
EGOUTS = {
    "vestibule": (110, 296, 122, 308),                                  # l'arrivee
    "collecteur": (125, 292, 174, 310),                                 # un grand canal, une passerelle de chaque cote
    "local": (205, 292, 225, 298),                                      # le local technique, au sec (LOCAL : ses deux murs)
    "pompes": (229, 292, 268, 324),                                     # la salle des pompes, ronde autour de son bassin
    "eboulement": (236, 327, 268, 351),                                 # la voute effondree
    "station": (174, 326, 226, 354),                                    # la station de depollution et ses trois bassins
    "citerne": (138, 326, 168, 356),                                    # la foret de piliers
    "quartiers": (110, 320, 132, 356),                                  # quatre pieces d'egoutiers, en boucle
    "deversoir": ((118, 360, 134, 369), (132, 364, 148, 373), (146, 368, 162, 377), (160, 372, 176, 381)),   # en marches d'escalier
    "exutoire": (180, 362, 232, 386),                                   # la grande salle du bout
}
EGOUTS_BOITE = (108, 289, 272, 390)
DESCENTE_EGOUTS = (109, 121, 111.6, 124)                      # a = -2 : dans l'armurerie, ouverte apres la scene ds_securite
ARRIVEE_EGOUTS = (115.5, 302.5)
# la marche jouee par la scene ds_securite (recit.cinematiques, files/scripts/sewer_march.lua) : la mitrailleuse posee dans l'armurerie, puis les
# points ou Sean passe, en cases. Le dernier des egouts est l'entree de la zone de combat (le collecteur), ou le joueur reprend la main
MITRAILLEUSE = (112.6, 125.5)
MARCHE_ARMURERIE = ((111.5, 129), (112.6, 126.4), (112.6, 122.5), (110.3, 122.5))     # d'ou la scene part, l'arme, le haut de l'escalier
MARCHE_EGOUTS = (ARRIVEE_EGOUTS, (121.5, 302.5), (124.5, 302), (128.5, 295.5))
SORTIE_EGOUTS = (247.4, 372, 250, 377)     # a = -3 : remonte dans le batiment pres de la planque
BATIMENT_SORTIE = (96, 403, 116, 419)                         # murs compris, contre le parking ; porte au sud
ARRIVEE_SURFACE = (103.5, 410.5)
LIAISONS = _escaliers() + [Liaison("monte_charge", MONTE_CHARGE, ARRIVEE_ARMURERIE, -1, "monte_charge"),
                           Liaison("descente_egouts", DESCENTE_EGOUTS, ARRIVEE_EGOUTS, -2, "escalier"),
                           Liaison("sortie_egouts", SORTIE_EGOUTS, ARRIVEE_SURFACE, -3, "escalier")]

# le local technique, a part, entre la conduite et la salle des pompes : toute la largeur, une porte a chaque bout (on y passe forcement), aucun
# infecte dedans ni a portee. La scene ds_hallucinations et l'injection d'adrenaline s'y jouent. Cases de ses deux murs (x0, y0, x1, y1, bornes comprises).
LOCAL = (207, 292, 223, 298)
CALME = 14                                                   # cases sans infecte de part et d'autre
# lieux des scenes et objectifs (x0, y0, x1, y1, fin exclue). On ne peut pas les eviter
def _exclue(r): return r[0], r[1], r[2] + 1, r[3] + 1
ENTREE = (ETAGES[0].x0 + COTE - 1, ETAGES[0].y0 + 35)         # porte du bunker (carte acces), centre ; mur est du rez-de-chaussee
SAS = _exclue(module(ETAGES[0], 4, 2))                        # ds_bunker, ds_zone_bunker
CAGE = [_exclue(module(e, 2, 2)) for e in ETAGES]             # CAGE[3] : ds_niveau3, ds_zone_niveau3 ; on y arrive toujours
POSTE_DE_GARDE = (109, 42, 121, 54)                           # murs compris, au nord de la cour K9 : la carte acces


def etage_de(x, y):
    """Indice de l'etage qui contient (x, y), ou None dehors."""
    return next((i for i, e in enumerate(ETAGES) if e.x0 <= x < e.x0 + COTE and e.y0 <= y < e.y0 + COTE), None)
