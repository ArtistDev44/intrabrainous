"""La horde qui converge vers le centre de securite (scene ds_securite) : ce que Sean voit par la camera de secours, puis qui presse la porte.
Ici les places, en cases, et les points de la camera. La mise en scene est dans files/scripts/armory_siege.lua ; la camera dans recit.cinematiques.
Les infectes sont ceux de la horde de la cour K9 (bunker.py) : rien n'est ajoute."""
from antidote.etages import ARMURERIE
from antidote.outils import C

PORTE = (ARMURERIE[0] + 2.5, ARMURERIE[1] + .5)               # milieu du panneau de la porte blindee, au nord de l'armurerie
COUR = (96, 60, 137, ARMURERIE[1])                            # d'ou viennent les assiegeants
CAMERA = [(PORTE[0] + 6, PORTE[1] - 12), (PORTE[0] + 2, PORTE[1] - 5), (PORTE[0], PORTE[1] - 1)]     # la cour, l'approche, la porte


def _choisir(candidats, nombre, ecart):
    pris = []
    for x, y in candidats:
        if len(pris) < nombre and C.libre(x, y, 12) and all(C.hypot(x - a, y - b) >= ecart for a, b in pris): pris.append((x, y))
    assert len(pris) == nombre, "siege : %d places sur %d" % (len(pris), nombre)
    return pris


AU_CONTACT, EN_APPROCHE, AU_FOND = 5, 4, 5      # departs : deja a la porte, a mi-chemin, au fond de la cour


def places():
    """(presse, depart) : contre la porte, du plus pres au plus loin ; au depart, les premiers y sont deja (la porte est dans les
    trois vues de la camera et il en faut a l'image des la premiere seconde), les suivants arrivent de mi-chemin puis de la cour."""
    px, py = PORTE
    contre = sorted(((px + i * .5, py - .9 - j * .5) for i in range(-10, 11) for j in range(12)),
                    key=lambda p: (C.hypot((p[0] - px) * .7, p[1] - py), p[0]))
    approche = sorted(((px + i, py - 4.5 - j * .5) for i in range(-5, 9) for j in range(0, 7)),
                      key=lambda p: (C.hypot(p[0] - px - 2, p[1] - py + 6), p[0]))
    cour = sorted(((px + i, py - 10 - j) for i in range(0, 13) for j in range(0, 6)),
                  key=lambda p: (C.hypot(p[0] - px - 6, p[1] - py + 12), p[0]))
    presse = _choisir(contre, 14, 1.6)
    return presse, presse[:AU_CONTACT] + _choisir(approche, EN_APPROCHE, 2.2) + _choisir(cour, AU_FOND, 2.2)


def lua():
    presse, depart = places()
    px = lambda p: "{ %d, %d }" % (p[0] * 16, p[1] * 16)
    rect = lambda r: "x0 = %d, y0 = %d, x1 = %d, y1 = %d" % tuple(v * 16 for v in r)
    ax0, ay0, ax1, ay1 = ARMURERIE
    return ("{\n\t\tcamera = { %s },\n\t\tdoor = %s,\n\t\tarmory = { %s },\n\t\tcourt = { %s },\n\t\tpress = { %s },\n\t\tstart = { %s },\n\t}"
            % (", ".join(map(px, CAMERA)), px(PORTE), rect((ax0, ay0, ax1 + 1, ay1 + 1)), rect(COUR), ", ".join(map(px, presse)), ", ".join(map(px, depart))))
