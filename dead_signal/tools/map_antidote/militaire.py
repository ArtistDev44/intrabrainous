"""Decor militaire : une fonction par objet, (C, x, y, angle) comme C.pose : CENTRE en cases, angle en quarts de tour
(decimales permises, 0 = avant du vehicule vers le bas). Chaque fonction pose l'image ds_* ET sa collision.

Images et tailles : tools/generate_world_art.py. Collisions : table BOXES de files/scripts/world_art.lua, que le jeu
applique a l'execution ; elle est lue ici, pas recopiee.

Barbeles debout. invisible_wall_seethrough est la classe du jeu « Blocks movement, but not sight »
(_reference/api_dump/game/objects/invisible_wall_seethrough.lua) : categorie INVISIBLEWALL, masque BITMASK_ACTORS.
- passage : le corps touche joueur et ennemis, et addWorldObstacle le met dans la grille des chemins ;
- vue : les lignes de vue ne touchent que BITMASK_SOLID (world.lua, runGenericRaycast), sans INVISIBLEWALL ;
- tirs : une balle ne touche que IMPACTS_WITH = BULLET_HITABLE (bullet.lua, pc 19-22 et rayCastCallback).
Son corps ne tourne pas (invisible_wall.lua, createHitbox : setAngle(0)). Hors quart de tour, il est donc decoupe en
petits carres le long du fil."""
import math, os, re

ICI = os.path.dirname(os.path.abspath(__file__)); FICHIERS = os.path.join(ICI, "..", "..", "files")
PAS = 3                                                     # longueur en cases d'un module droit (barbeles, sacs) : 48 px
EPAISSEUR_FIL = 18                                          # px bloques en travers des barbeles debout


def _lire(*chemin):
    with open(os.path.join(FICHIERS, *chemin), encoding="utf-8") as f: return f.read()


IMAGES = {m[1]: (int(m[2]), int(m[3])) for m in re.finditer(r"^(\S+) = \d+ \d+ (\d+) (\d+)$", _lire("textures", "world", "ds_world.txt"), re.M)}
BOITES = {m[1]: (int(m[2]), int(m[3])) for m in re.finditer(r"^\t(ds_\w+) = \{ (\d+), (\d+) \},$", _lire("scripts", "world_art.lua"), re.M)}


def _obstacle(C, quad, x, y, angle, hauteur, depth):
    """Bloque le passage et les balles ; la vue aussi si hauteur depasse un homme debout (190)."""
    w, h = BOITES[quad]; a = angle * math.pi / 2
    C.obst.append((x * 16, y * 16, w, h, a, quad))
    return C.brut("map_obstacle", quad=quad, x=x * 16 - w / 2, y=y * 16 - h / 2, w=w, h=h, angle=a, depth=depth, virtualHeight=hauteur)


def _image(C, quad, x, y, angle, hauteur, depth):
    w, h = IMAGES[quad]
    return C.brut("map_decor", quad=quad, x=x * 16 - w / 2, y=y * 16 - h / 2, angle=angle * math.pi / 2, depth=depth, virtualHeight=hauteur)


def _mur_transparent(C, cx, cy, w, h):
    C.obst.append((cx, cy, w, h, 0, "barbeles"))
    C.brut("invisible_wall_seethrough", x=cx - w / 2, y=cy - h / 2, w=w, h=h, virtualHeight=1)


# Vehicules. Hauteurs et profondeurs du jeu : fourgon de police 250/50, voiture 140/30.
def char(C, x, y, angle=0): return _obstacle(C, "ds_tank", x, y, angle, 230, 50)
def char_epave(C, x, y, angle=0): return _obstacle(C, "ds_tank_wreck", x, y, angle, 230, 50)
def blinde(C, x, y, angle=0): return _obstacle(C, "ds_apc", x, y, angle, 230, 50)
def blinde_epave(C, x, y, angle=0): return _obstacle(C, "ds_apc_wreck", x, y, angle, 230, 50)
def camion(C, x, y, angle=0): return _obstacle(C, "ds_truck", x, y, angle, 280, 50)
def voiture_brulee(C, x, y, angle=0, n=None): return _obstacle(C, "ds_car_burnt_%d" % (n or C.rng.randint(1, 3)), x, y, angle, 140, 30)


# Barrage. n = variante ; sans elle, tiree au sort avec C.rng.
def herisson(C, x, y, angle=0): return _obstacle(C, "ds_hedgehog", x, y, angle, 90, 30)
def sacs(C, x, y, angle=0): return _obstacle(C, "ds_sandbags_1", x, y, angle, 90, 30)
def sacs_angle(C, x, y, angle=0):
    """Coin de mur : a l'angle 0, ses deux branches partent vers la droite et vers le bas."""
    return _obstacle(C, "ds_sandbags_2", x, y, angle, 90, 30)
def caisse(C, x, y, angle=0, n=None): return _obstacle(C, "ds_crate_army_%d" % (n or C.rng.randint(1, 2)), x, y, angle, 90, 30)
def mitrailleuse(C, x, y, angle=0): return _image(C, "ds_mg_nest", x, y, angle, 90, 35)


def barbeles(C, x, y, angle=0, n=None):
    """Module debout, couche a l'horizontale a l'angle 0 : on ne passe pas, on voit et on tire a travers."""
    long, a = PAS * 16, angle * math.pi / 2; d = _image(C, "ds_wire_%d" % (n or C.rng.randint(1, 3)), x, y, angle, 90, 35)
    if abs(angle - round(angle)) < 1e-6:
        w, h = (EPAISSEUR_FIL, long) if round(angle) % 2 else (long, EPAISSEUR_FIL); _mur_transparent(C, x * 16, y * 16, w, h)
    else:
        for k in range(4):
            r = (k - 1.5) * long / 4; _mur_transparent(C, x * 16 + r * math.cos(a), y * 16 + r * math.sin(a), 14, 14)
    return d


def barbeles_tombes(C, x, y, angle=0, n=None):
    """Module ecrase : simple image au sol, on marche dessus."""
    return _image(C, "ds_wire_down_%d" % (n or C.rng.randint(1, 2)), x, y, angle, 5, 20)


def rangee(C, objet, x, y, nombre, angle=0):
    """nombre modules droits (sacs, barbeles, barbeles_tombes) bout a bout ; (x, y) = centre du premier."""
    a = angle * math.pi / 2
    return [objet(C, x + k * PAS * math.cos(a), y + k * PAS * math.sin(a), angle) for k in range(nombre)]
