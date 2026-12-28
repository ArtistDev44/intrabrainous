"""Corps, butin, armes et infectes, etape par etape. Tout est place a la main, rien n'apparait ensuite ; le butin est toujours a cote d'un corps.
Chaque etape ajoute du nombre et une classe : S1 des normaux isoles, S2 les sprinters, A3 et les detours les cracheurs et les hurleurs,
le barrage et le camp les explosifs et le premier tank, le bunker tout a la fois. Avant chaque marche, un endroit calme avec du soin (audit.RESPIRATIONS)."""
from antidote.outils import *
n, r, t, c, h, x_ = "normal", "sprinter", "tank", "spitter", "screamer", "exploder"
R.seed(61)

# ================= 1. parking et S1 : ils sont seuls =================
mort(78.6, 212.6, "truck", (soin,), (neuf, 5)); mort(100.4, 222.8, "ped2", (neuf, 6)); mort(122.4, 214.4, "ped4", (soin,)); mort(131.4, 223, "police", (neuf, 9)); mort(144.6, 222.8, "ped1", (soin,), (neuf, 5))
mort(160.6, 226.6, "police", (MP5,), (neuf, 19), (soin,))                                                    # au pied du fourgon : la premiere arme automatique
d = C.ennemi(*C.proche(82.6, 224), n); d["viewAngle"] = d["startViewAngle"] = 0                             # le premier, seul et de dos, apprend l'approche silencieuse
for x, y in ((92, 214.6), (99, 228), (107.6, 222.8), (115.6, 214.6), (121, 223), (130, 228), (139, 214.8)): C.ennemi(*C.proche(x, y), n)

# ================= 2. A2 et S2 : par deux ou trois, les premiers sprinters =================
mort(158, 210.6, "ped3", (neuf, 6)); mort(155.8, 196, "ped2", (soin,)); mort(150.6, 181.4, "police", (neuf, 12), (gilet,)); mort(158.6, 174.8, "police", (cal12, 5)); mort(166.6, 185.2, "ped4", (soin,), (neuf, 6)); mort(182, 183.4, "ped1", (neuf, 9)); mort(200.6, 178.6, "merc", (neuf, 12), (gilet,)); mort(126, 180, "ped2", (neuf, 7)); mort(109, 178.4, "ped4", (soin,))
for x, y, q in ((157, 208, [n, n]), (156.6, 198.6, [n, r]), (156.6, 189.4, [n]), (157, 179, [n, n, r]), (141, 178.8, [n, r]), (125.6, 177.4, [n, n]), (112, 178.4, [n]), (174.4, 180, [n, n]), (184, 182.6, [r, n, n]), (199, 181.6, [n, r])): C.groupe(x, y, q)
mort(115.6, 210, "ped2", (soin,)); mort(120.4, 203.4, "ped3", (soin,), (soin,), (neuf, 7)); mort(120.6, 189.6, "police", (neuf, 9)); mort(134.4, 191.6, "police", (POMPE,), (cal12, 6), (gilet,)); mort(104.4, 163, "ped1", (neuf, 7)); mort(119.6, 149, "ped4", (soin,), (cal12, 5)); mort(134, 157.6, "ped3", (neuf, 7)); mort(145.4, 156.6, "ped1", (cal12, 5), (soin,))
for x, y, q in ((124.6, 191.4, n), (136.4, 189.6, r), (119, 204.4, n), (111.6, 162, n), (117.6, 163, n), (108, 149.6, n), (138.4, 165, n), (144.4, 156, r)): C.ennemi(*C.proche(x, y), q)

# ================= 3. A3 et les detours : par trois, cracheurs et hurleurs =================
mort(217, 180.4, "merc", (AR15,), (cal556, 19), (soin,), rot=.4)                                              # le premier soldat, a l'entree de l'avenue du pont : la premiere bonne arme
mort(230.6, 172.6, "ped2", (soin,)); mort(227.6, 158.8, "merc", (cal556, 19), (neuf, 9)); mort(222.4, 147.4, "merc", (soin,), (soin,), (cal556, 19)); mort(235.6, 151, "ped4", (neuf, 7))
for x, y, q in ((229.4, 169, [n, n, c]), (229.6, 156.4, [n, r, h])): C.groupe(x, y, q)
mort(180.6, 222.6, "ped1", (neuf, 9)); mort(176.6, 203.4, "truck", (soin,), (neuf, 9)); mort(186.4, 192.8, "truck", (cal12, 5), (soin,)); mort(197.6, 193.4, "ped4", (neuf, 7)); mort(207, 205, "ped3", (soin,), (cal12, 5)); mort(213.6, 221.6, "police", (MP5_TAMBOUR,), (neuf, 19)); mort(229.2, 199, "ped2", (neuf, 9))      # detour par la station
for x, y, q in ((182, 218.8, [n, n, r]), (203.6, 206, [n, c]), (207, 221.4, [n, r, h]), (229, 206, [n, r])): C.groupe(x, y, q)
C.ennemi(*C.proche(185.6, 196), n)
mort(91, 176.4, "ped4", (soin,)); mort(91.4, 152, "ped1", (neuf, 9)); mort(130.6, 139.4, "police", (cal12, 5), (neuf, 7)); mort(182, 139.4, "ped2", (soin,)); mort(110.4, 124, "truck", (neuf, 9), (soin,)); mort(157, 80.4, "merc", (G36,), (cal556, 19), (soin,)); mort(135.6, 59.6, "merc", (cal556, 19), (soin,)); mort(178, 160.6, "ped3", (soin,), (soin,)); mort(188.6, 154, "ped4", (neuf, 7))                       # detour par l'ecluse, clinique
for x, y, q in ((91, 196, [r]), (91, 166, [n, r]), (92, 141, [h]), (127.6, 139.4, [r, r]), (180.6, 139.4, [n, c]), (132, 91, [r, r]), (152, 78, [n, r, h]), (133.4, 57.6, [r, c])): C.groupe(x, y, q)
for x, y, q in ((187.4, 163, c),): C.ennemi(*C.proche(x, y), q)

# ================= 4. barrage, pont, camp, route du bunker, cour : par quatre a six, explosifs, premier tank =================
R.seed(64)
mort(220.6, 130.4, "merc", (FAMAS,), (cal556, 19), rot=.3); mort(216.6, 129.6, "merc", (cal556, 19), (gilet,), rot=1.8); mort(240.6, 130.6, "merc", (G36,), (cal556, 19), rot=2.2); mort(236.6, 128.6, "merc", (soin,), (cal12, 5), rot=.9)
mort(229.6, 134, "merc", (cal556, 19), rot=1.2); mort(213.2, 136, "merc", (neuf, 12), rot=2.7); mort(231.6, 120.4, "merc", (soin,), (soin,), (cal556, 19), rot=.2); mort(208, 131.4, "merc", (cal12, 5), rot=1); mort(245, 134.4, "merc", (soin,), rot=.4)
for x, y, q in ((229.6, 128.6, [n, n, x_, r]), (214, 131.6, [n, n, c]), (240.6, 135, [n, r, x_])): C.groupe(x, y, q)
mort(230.4, 113.6, "merc", (cal556, 12)); mort(230.4, 104.4, "ped1", (soin,)); C.groupe(230.4, 107.6, [n, r])
mort(230.6, 91.6, "merc", (soin,), (soin,), (cal556, 19), pose="3_8", rot=.8)                                 # le calme entre le pont et le camp
mort(220.6, 76.4, "merc", (cal556, 19), rot=.6); mort(238, 76.4, "merc", (FAMAS,), (soin,), rot=1.4); mort(228, 71, "merc", (cal556, 19), (cal12, 5)); mort(237.6, 56, "merc", (HK417,), (cal762, 12), (cal762, 12)); mort(217, 54, "merc", (gilet,), (neuf, 16))
mort(206.6, 47.6, "merc", (soin,), (cal556, 19)); mort(209, 73.8, "bodyg", (SAIGA,), (cal12, 6), (cal12, 6)); mort(203.6, 67.4, "bodyg", (gilet,), (soin,)); mort(227, 47.4, "merc", (soin,), (cal556, 19))
for x, y, q in ((229, 63, [t, n, n, r, x_]), (208, 48, [n]), (238, 50, [h, n])): C.groupe(x, y, q)
C.ennemi(*C.proche(205, 65.6), c)
mort(212, 34.6, "merc", (cal556, 19)); mort(200, 33.6, "merc", (soin,), (cal12, 5)); mort(176.6, 29.6, "merc", (cal556, 19)); mort(164, 31.6, "ped2", (neuf, 9)); mort(151.6, 32.8, "merc", (cal762, 12), (soin,)); mort(136.6, 33, "merc", (cal556, 19), (neuf, 9)); mort(121, 34.6, "merc", (soin,), (cal12, 5))
for x, y, q in ((190.6, 31, [n, r, r, c]), (152, 31.4, [n, n, x_, h]), (98, 37.6, [n, n])): C.groupe(x, y, q)
mort(104.6, 55.6, "merc", (soin,), (neuf, 6), pose="3_8"); mort(97.4, 53.4, "merc", (gilet,), (neuf, 7), (cal556, 19)); mort(102.2, 38.2, "merc", (neuf, 6), (cal12, 5)); mort(90.6, 27.2, "merc", (soin,), (cal556, 19))
C.ennemi(*C.proche(94, 47), r); C.ennemi(*C.proche(105.5, 56.5), n)

# ================= 5. bunker et tunnel : toutes les classes, second tank dans le laboratoire =================
R.seed(65)
for x, y, q in ((81, 17.5, r), (57, 16, n), (72.5, 44, c), (65.5, 42, n), (78, 60.5, n), (59, 78.5, r), (51.5, 86, c), (42, 61.5, h), (21, 46, r), (27, 71, n), (26.4, 49, h), (12.5, 63, n), (13.5, 79, r), (33.5, 38.5, c), (69, 25.6, r), (30, 87, x_)): C.ennemi(*C.proche(x, y), q)
for x, y, q in ((68, 31.6, [n, n]), (56, 60, [n, x_]), (78, 82.5, [n, n, x_]), (14.5, 44, [n, n, n]), (24, 21.8, [t, c, n, r]), (75, 90, [n, n]), (10.6, 112, [n, r])): C.groupe(x, y, q)

# ================= 6. cour arriere : ils ont trouve la porte de Steve =================
R.seed(66)
mort(33, 183.4, "ped4", (soin,), (neuf, 12)); mort(22.6, 190.6, "ped1", (cal556, 19))
for x, y, q in ((13.6, 192, [r, r, r]), (17.6, 185.4, [t]), (24.6, 184.6, [r, r]), (10, 186, [r, r])): C.groupe(x, y, q)
