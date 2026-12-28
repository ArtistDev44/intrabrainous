#!/usr/bin/env python3
"""SOURDINE : la grille praticable (format de scripts/guide.lua), pour que la fleche suive un vrai chemin et que M montre
la carte. Les chapitres l'ecrivent dans leurs zones (zones_chapitreN.py)."""
import os, sys
sys.dont_write_bytecode = True
ICI = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, ICI)
import numpy as np


def grille(C, Terrain, routes, cles=()):
    b = Terrain(C).bloque(cles=cles); k = b.shape[0] // (C.H * 2)
    libre = ~b.reshape(C.H * 2, k, C.W * 2, k).any((1, 3)); h, w = libre.shape
    yy, xx = np.mgrid[0:h, 0:w]; X, Y = (xx + .5) / 2, (yy + .5) / 2; pres = np.zeros_like(libre)
    for p in routes:
        for a, z in zip(p, p[1:]):
            dx, dy = z[0] - a[0], z[1] - a[1]; n = dx * dx + dy * dy or 1
            t = np.clip(((X - a[0]) * dx + (Y - a[1]) * dy) / n, 0, 1)
            pres |= np.hypot(X - a[0] - t * dx, Y - a[1] - t * dy) <= 5
    hexa = lambda g: ",\n".join("\t\t'%s'" % "".join("%x" % int("".join("1" if v else "0" for v in l[i:i + 4]).ljust(4, "0"), 2) for i in range(0, w, 4)) for l in g)
    return "return { w = %d, h = %d, cell = 8, doors = {},\n\trows = {\n%s,\n\t},\n\toff = {\n%s,\n\t},\n}\n" % (w, h, hexa(libre), hexa(libre & ~pres))
