#!/usr/bin/env python3
"""Controle de jouabilite : trajets degages, ressources et interactions atteignables a pied, etages alignes. Code de sortie 1 si un defaut."""
import sys
from collections import deque
import plans, surface
from plans import SA, SB, SC, HATCH, EXIT

N, R = 4, .38                  # cases par tuile, rayon du joueur
bad = 0


def check(nom, p, start):
    global bad; W, H = p.gw * N, p.gh * N; pas = ("esc", "trappe", "planche", "peniche", "rail"); pont = [o for o in p.obs if o[0] in ("planche", "peniche")]
    def libre(x, y):
        if not (0 <= x < p.gw and 0 <= y < p.gh): return "bord"
        for a, b in ((0, 0), (R, 0), (-R, 0), (0, R), (0, -R)):
            i, j = int(x + a), int(y + b)
            if not (0 <= i < p.gw and 0 <= j < p.gh): continue
            t = p.fl[j][i]
            if t is None: return "mur"
            if t == "eau" and not any(abs((x - o[1]) * plans.math.cos(o[3]) + (y - o[2]) * plans.math.sin(o[3])) < o[4] + .4 and abs((y - o[2]) * plans.math.cos(o[3]) - (x - o[1]) * plans.math.sin(o[3])) < o[5] for o in pont): return "eau"
        return p.hits(x, y, R - .12, pas)
    for n, pts in p.paths:
        if n == "chevr": continue
        vus = {}
        for (a, b), (c, d) in zip(pts, pts[1:]):
            k = max(1, int(plans.math.hypot(c - a, d - b) * 4))
            for i in range(k + 1):
                x, y = a + (c - a) * i / k, b + (d - b) * i / k; q = libre(x, y)
                if q: vus.setdefault(q, (round(x, 1), round(y, 1)))
        for q, w in vus.items(): print(f"  {nom} : trajet bloque par « {q} » en {w}"); bad += 1
    vu, f = {(int(start[0] * N), int(start[1] * N))}, deque([(int(start[0] * N), int(start[1] * N))])
    while f:
        i, j = f.popleft()
        for q in ((i + 1, j), (i - 1, j), (i, j + 1), (i, j - 1)):
            if q not in vu and 0 <= q[0] < W and 0 <= q[1] < H and not libre((q[0] + .5) / N, (q[1] + .5) / N): vu.add(q); f.append(q)
    n = 0
    for k, m, x, y in p.marks:
        if k not in ("res", "int"): continue
        n += 1; r = int(2.6 * N); cx, cy = int(x * N), int(y * N)
        if not any((cx + a, cy + b) in vu for a in range(-r, r + 1) for b in range(-r, r + 1)): print(f"  {nom} : {m} en ({x:g}, {y:g}) inatteignable"); bad += 1
    fin = [p_ for n_, p_ in p.paths if n_ == "chev"][0][-1]; r = N * 2
    if not any((int(fin[0] * N) + a, int(fin[1] * N) + b) in vu for a in range(-r, r + 1) for b in range(-r, r + 1)): print(f"  {nom} : arrivee {fin} inatteignable"); bad += 1
    print(f"{nom} : {len(vu) // N ** 2} tuiles praticables, {n} points verifies")


S = surface.surface("depart"); OX, OY = surface.OX, surface.OY
check("surface", S, surface.ROUTE[0]); L = [plans.niveau1(), plans.niveau2(), plans.niveau3()]
for n, p, s in zip(("niveau 1", "niveau 2", "niveau 3"), L, ((67.4, 28.5), (29.5, 40.8), (77.5, 17.4))): check(n, p, s)
pos = lambda p, n: [(o[1], o[2]) for o in p.obs if o[0].startswith(n)]
for t, a, b in (("escalier A", [(x - OX, y - OY) for x, y in pos(S, "escA")], pos(L[0], "escA")), ("escalier B", pos(L[0], "escB"), pos(L[1], "escB")), ("escalier C", pos(L[1], "escC"), pos(L[2], "escC")),
                ("trappe", [(x - OX, y - OY) for x, y in pos(S, "trappe")], pos(L[0], "trappe") + pos(L[2], "trappe"))):
    a, b = (sorted((round(x, 2), round(y, 2)) for x, y in q) for q in (a, b)); ok = a == b and a; bad += not ok; print(f"{t} : {'aligne' if ok else f'DECALE {a} {b}'}")
long = sum(plans.math.hypot(c - a, d - b) for (a, b), (c, d) in zip(surface.ROUTE, surface.ROUTE[1:])); print(f"trajet exterieur : {long:.0f} tuiles ; surface {S.gw}x{S.gh} = {S.gw * S.gh / (96 * 54):.1f} fois l'ancienne")
print("DEFAUTS :", bad); sys.exit(bool(bad))
