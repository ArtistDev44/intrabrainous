"""Nord du canal : la foret, la route qui la traverse et le detour de l'ecluse.
La foret est celle des cartes du jeu : terre sombre, fondrieres noires, arbres sans feuilles. On ne quitte ni la route ni le sentier : un fourre bas les borde."""
from antidote.outils import *
R.seed(20)
C.tapis(113, 2, 247, 102, TERRE)
for _ in range(150): tache(R.uniform(114, 246), R.uniform(3, 95), R.uniform(2, 7), R.uniform(1.6, 4.5), 0)

# --- la route : A3 monte du pont au camp, puis la route du bunker file vers l'ouest ---
def bas_cote(x0, y0, x1, y1):
    """Terre au bord de la route, de 2 a 4 cases ; rend les cases ouvertes."""
    o = set(); a = b = 3
    for k in range(x0, x1 + 1) if x1 - x0 > y1 - y0 else range(y0, y1 + 1):
        a, b = (max(2, min(4, v + R.choice((-1, 0, 0, 0, 1)))) for v in (a, b))
        o |= {(k, j) for j in range(y0 - a, y1 + b + 1)} if x1 - x0 > y1 - y0 else {(i, k) for i in range(x0 - a, x1 + b + 1)}
    for i, j in o: C.sol[j, i] = TERRE
    return o
ouvert = bas_cote(224, 27, 234, 102) | bas_cote(113, 27, 234, 37)
C.tapis(224, 27, 234, 103, ROUTE); C.tapis(112, 27, 234, 37, ROUTE)
for k in range(114, 222):
    if k % 9 < 5: C.sol[32, k] = LIGNE_H
for k in range(40, 103):
    if k % 9 < 5: C.sol[k, 229] = LIGNE_V
lisiere(ouvert, 113, 2, 246, 102)

# --- detour 1 : la passerelle de l'ecluse, le sentier, une clairiere, la breche de la cour ---
C.tapis(108, 118, 117, 133, 25); C.tapis(107, 118, 107, 133, 25); C.tapis(107, 103, 118, 117, DALLE); C.trou(107, 105, 118, 114)
for x0, x1 in ((107, 109), (115, 117)): C.tapis(x0, 107, x1, 112, EAU)                                        # le sas : deux bassins, la passerelle entre les deux
for x in (110, 114): C.ligne(x, 106, x, 113, GARDE)
for y in (106, 113): C.ligne(107, y, 109, y, GARDE); C.ligne(115, y, 118, y, GARDE)
C.ligne(107, 105, 109, 105, GARDE); C.ligne(115, 105, 118, 105, GARDE)
C.ligne(106, 105, 106, 114, MURET); C.ligne(118, 105, 118, 114, MURET)
SENTIER = [(115.8, 101.4), (116.4, 99), (122, 93.4), (130, 91), (140, 86), (149, 80), (156, 75), (154, 66), (146, 60), (136, 58), (127, 54), (120, 48), (116, 41.5)]
chemin = sentier(SENTIER, 2.6) | sentier([(150, 79), (157, 78)], 6.5) | sentier([(134, 58), (137, 58)], 4.4)
lisiere(chemin, 113, 38, 200, 102, garder=lambda x, y: y > 102)
C.ligne(107, 102, 112, 102, FOURRE)

# --- arbres : sans feuilles partout, quelques-uns encore verts ; jamais au-dessus de la chaussee ni du sentier ---
dedans = ouvert | chemin; loin = lambda q: lambda x, y: any((int(x) + a, int(y) + b) in dedans for a in range(-q, q + 1, q) for b in range(-q, q + 1, q)) or (195 < x < 247 and 40 < y < 81)
bois(114, 3, 246, 101, 150, eviter=loin(3)); bois(114, 3, 246, 101, 90, ["tree_small_1"] + ARBRES[:4], eviter=loin(2))
