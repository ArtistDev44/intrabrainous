"""Pose les assets ds_h_* (tools/generate_horror_assets.py) sur une carte du moteur (map_antidote/moteur.py).

    import horreur as H
    H.poser(C, "ds_h_counter", x, y, rot)      # (x, y) = centre, en cases ; rot en quarts de tour

Ce qui a une boîte (files/scripts/world_art.lua, HORROR_BOXES) devient un obstacle, le reste un décor à plat.
Les tailles et les boîtes se lisent dans les fichiers livrés : une seule source."""
import math
import os
import re

MOD = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "files"))


def _lire(*chemin):
    with open(os.path.join(MOD, *chemin), encoding="utf-8") as f:
        return f.read()


IMAGES = {m[1]: (int(m[2]), int(m[3])) for m in re.finditer(r"^(\S+) = \d+ \d+ (\d+) (\d+)$", _lire("textures", "world", "ds_horror.txt"), re.M)}
BOITES = {m[1]: (int(m[2]), int(m[3])) for m in re.finditer(r"^\t\['(ds_h_\w+)'\] = \{ (\d+), (\d+) \},$", _lire("scripts", "world_art.lua"), re.M)}
# Arrêtent la vue (au-delà de 190) : on peut se cacher derrière.
HAUTS = {"ds_h_wardrobe", "ds_h_wardrobe_ajar", "ds_h_bathtub_curtain", "ds_h_screen", "ds_h_morgue", "ds_h_church_door"}


def poser(C, quad, x, y, rot=0, hauteur=None, depth=None):
    a = rot * math.pi / 2
    if quad not in BOITES:          # à plat : traces, messages, corps ; les enseignes se posent au-dessus
        w, h = IMAGES[quad]
        haut = quad == "ds_h_awning" or quad == "ds_h_plastic_curtain" or quad.startswith("ds_h_sign_")
        return C.brut("map_decor", quad=quad, x=x * 16 - w / 2, y=y * 16 - h / 2, angle=a,
                      depth=depth or (45 if haut else 10), virtualHeight=hauteur or (150 if haut else 3))
    w, h = BOITES[quad]
    C.obst.append((x * 16, y * 16, w, h, a, quad))
    return C.brut("map_obstacle", quad=quad, x=x * 16 - w / 2, y=y * 16 - h / 2, w=w, h=h, angle=a,
                  depth=depth or 40, virtualHeight=hauteur or (230 if quad in HAUTS else 90))
