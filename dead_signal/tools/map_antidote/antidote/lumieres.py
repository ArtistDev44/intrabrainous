"""Lumieres : une file continue de lampadaires le long de la route principale, presque rien dans les detours. Sirene, feux de baril et neons pour les reperes."""
from antidote.outils import *
R.seed(71)
# --- la route principale : S1, A2, S2, A3, le pont, la route du bunker ; un cote puis l'autre ---
for i, x in enumerate(range(96, 150, 13)): reverbere(x, 215.4 if i % 2 else 227.2, CHAUD, 1 if i % 2 else 3)
for i, y in enumerate(range(208, 186, -10)): reverbere(151.2 if i % 2 else 163.6, y, CHAUD, 0 if i % 2 else 2)
for i, x in enumerate(range(150, 222, 13)): reverbere(x, 172.4 if i % 2 else 184.2, CHAUD, 1 if i % 2 else 3)
for i, y in enumerate(range(184, 144, -12)): reverbere(223.2 if i % 2 else 235.6, y, CHAUD, 0 if i % 2 else 2)
reverbere(222.6, 116.6, FROID, 0); reverbere(236, 108, FROID, 2); reverbere(222.4, 100, FROID, 0); reverbere(236, 90, FROID, 2)
for i, x in enumerate(range(222, 113, -12)): reverbere(x, 26 if i % 2 else 38, FROID, 1 if i % 2 else 3, 195)
reverbere(150.6, 214.4, CHAUD, 1)
# --- parking ---
reverbere(62, 208.4, CHAUD, 1); reverbere(79, 208.4, CHAUD, 1, clignote=True); reverbere(66, 235.4, CHAUD, 3); reverbere(82.4, 235.4, CHAUD, 3)
# --- detours : quelques lampes mourantes ---
reverbere(182, 215.4, CHAUD, 1, 150, .8, True); reverbere(207, 227.2, CHAUD, 3, 160, .8); reverbere(223.2, 204, CHAUD, 0, 150, .7, True); reverbere(96, 178, CHAUD, 2, 150, .7, True); reverbere(96, 150, FROID, 2, 130, .6, True); reverbere(142, 134.4, FROID, 1, 140, .6, True); reverbere(186, 134.4, FROID, 1, 140, .6, True); C.lampe(112.6, 118.4, "lights_2_cold", 110, FROID, 0, .6, True)
# --- S2 a l'ouest : le centre-ville eteint, sauf les vitrines ---
reverbere(104, 184.2, CHAUD, 3, 160, .7); reverbere(126, 172.4, CHAUD, 1, 160, .7, True)
# --- barrage : projecteurs et feux ; camp ---
reverbere(205.6, 122, FROID, 0, 210, .9); reverbere(245.4, 128, FROID, 2, 200, .8, True); reverbere(222.4, 135.6, FROID, 0, 190, .9); reverbere(236, 142.6, CHAUD, 2, 180)
reverbere(222.6, 74, FROID, 0, 200); reverbere(235.8, 60, FROID, 2, 200); reverbere(222.6, 46, FROID, 0, 200); reverbere(245.2, 68, FROID, 2, 150, .7, True); reverbere(216.4, 61.6, FROID, 0, 130, .6)
for x, y in ((74, 228.4), (106, 228.2), (163.6, 211), (150.4, 171), (183.6, 171.2), (221.4, 188.6), (236, 166), (212.6, 121.6), (240.2, 121), (232.6, 141.4), (224.6, 93.6), (214.6, 60.8), (238.4, 78.6), (204, 38), (171.6, 36.6), (133.8, 29.4), (146.6, 82), (101, 25.2), (91, 38), (8, 184.4), (33, 191.6), (187.6, 154.4), (112.4, 199.2)): C.feu(x, y)
# --- cour du bunker, baraquement, cour arriere ---
reverbere(105.5, 27, FROID, 1, 200); reverbere(90, 36.8, FROID, 3, 180, .8, True); reverbere(22, 175.4, FROID, 1, 200, .8); reverbere(40, 186, CHAUD, 2, 150, .7, True); reverbere(8, 195, ROUGE, 3, 130, .9)
for x, y, q, coul, f, k in ((99, 45, 150, FROID, 1, 1), (96.5, 53.5, 105, FROID, .7, 0), (105.7, 53.5, 85, CHAUD, 1, 0),                                             # baraquement
                            (207.5, 47.5, 130, FROID, .8, 1), (207.5, 54, 110, CHAUD, .7, 0), (206.5, 69.5, 150, FROID, .8, 0),                                        # camp
                            (30, 214, 170, FROID, .55, 0), (30, 228, 160, FROID, .5, 1), (14, 217, 140, CHAUD, .8, 0), (46, 218, 160, CHAUD, .8, 0), (12.5, 203, 130, CHAUD, .9, 0), (11, 231, 110, CHAUD, .8, 0), (47.5, 232, 120, FROID, .7, 0), (44, 202, 130, FROID, .5, 1), (23.6, 200, 70, FROID, .5, 1), (30.6, 200, 70, FROID, .5, 0),       # centre commercial
                            (118, 209, 130, VERT, .8, 0), (118, 203.4, 100, FROID, .6, 1), (122, 191, 110, FROID, .8, 1), (133.6, 191, 105, ROUGE, .9, 0),               # pharmacie, commissariat
                            (104, 161, 150, FROID, .9, 1), (118, 161, 150, FROID, .9, 0), (111, 149, 120, ROUGE, .7, 0), (139, 165, 110, CHAUD, .7, 0), (135, 157, 85, CHAUD, .5, 1), (144.4, 157, 85, CHAUD, .6, 0), (139, 149, 110, FROID, .5, 1),        # supermarche, appartements
                            (176, 163, 130, VERT, .8, 0), (187, 163, 100, FROID, .7, 1), (175, 194, 120, FROID, .8, 1), (186, 194, 85, CHAUD, .7, 0)): C.lampe(x, y, "lights_2_cold", q, coul, 0, f, bool(k))      # clinique, station
