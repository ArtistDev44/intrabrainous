"""Sols et objets d'exterieur de la grande surface. Meme technique que pixel.py : tout est dessine sur grille."""
from pixel import *


# ==========================================================================
# SOLS
# ==========================================================================
def f_grass(base, blades, leaves=()):
    def g(r, v):
        c = sh(base, (.92, 1, 1.05, .97)[v % 4]); s = Spr(16, 16, c).noise(0, 0, 16, 16, .3, (.84, .92, 1.1), r)
        for _ in range(r.randrange(4, 10)):
            x, y = r.randrange(16), r.randrange(3, 16); b = r.choice(blades)
            s.px(x, y, b).px(x, y - 1, b).px(x + r.choice((-1, 0, 1)), y - 2, sh(b, 1.18))
        for _ in range(r.randrange(0, 4) if leaves else 0): s.rect(r.randrange(15), r.randrange(15), 2, 1, r.choice(leaves))
        return s
    return g


def f_water(r, v):
    s = Spr(16, 16, 0x24424F).noise(0, 0, 16, 16, .1, (.92, 1.08), r)
    for _ in range(r.randrange(1, 4)):
        x, y, w = r.randrange(0, 10), r.randrange(1, 15), r.randrange(3, 8); s.rect(x, y, w, 1, 0x3F6877).rect(x + 1, y + 1, w - 1, 1, 0x1A323D)
    return s


def f_gravel(base, big=False):
    def g(r, v):
        s = Spr(16, 16, sh(base, .8)).noise(0, 0, 16, 16, .5, (.8, .9, 1.12, 1.25), r)
        for _ in range(14 if big else 6):
            x, y = r.randrange(15), r.randrange(15); c = sh(base, r.uniform(.95, 1.3)); s.rect(x, y, 2, 2, c).px(x + 1, y + 1, sh(c, .65))
        return s
    return g


FLOORS.update({
    "herbe": (f_grass(0x47543A, (0x66774A, 0x566840, 0x7A8A55)), 14), "foret": (f_grass(0x333D2E, (0x4A5938, 0x3F4C33), (0x6A5234, 0x574430)), 14),
    "eau": (f_water, 10), "gravier": (f_gravel(0x827862), 10), "ballast": (f_gravel(0x6A655F, True), 10), "quai": (f_slab(0x8C8E88, (.86, .95, 1, 1.05), .35, .6), 12),
})


def s_tuft(v):
    """Lisiere irreguliere : l'herbe deborde sur le sol voisin (bande de 16 px, vers le bas)."""
    r = random.Random(700 + v); s = Spr(16, 6)
    for x in range(16):
        n = r.randrange(1, 6) if r.random() < .8 else 1
        for y in range(n): s.px(x, y, r.choice((0x47543A, 0x566840, 0x3D4932)))
    return s


# ==========================================================================
# VEGETATION : bloque la vue et les balles
# ==========================================================================
def s_tree(v):
    r = random.Random(500 + v); R = (30, 26, 34, 24)[v % 4]; n = R * 2 + 6; s = Spr(n, n); cx = cy = n / 2
    base = (0x3F5236, 0x4A5A34, 0x37493A, 0x52552F)[v % 4]; bl = []
    for i in range(11):
        a = i / 11 * 6.283 + r.uniform(-.2, .2); d = R * r.uniform(.5, .66); bl.append((cx + math.cos(a) * d, cy + math.sin(a) * d, R * r.uniform(.33, .44)))
    for x, y, q in bl: s.ell(x, y, q, q, sh(base, .62))
    for x, y, q in bl: s.ell(x - 1.5, y - 1.5, q * .84, q * .84, sh(base, .82))
    s.ell(cx, cy, R * .6, R * .6, sh(base, .9))
    for _ in range(9):
        a, d = r.random() * 6.28, R * r.uniform(.1, .55); s.ell(cx - 3 + math.cos(a) * d, cy - 3 + math.sin(a) * d, R * .2, R * .17, sh(base, r.uniform(1, 1.25)))
    s.noise(0, 0, n, n, .3, (.82, .9, 1.12, 1.22), r); return s.outline(INK)


def s_deadtree(v):
    r = random.Random(540 + v); s = Spr(60, 60); c = 0x5F5142
    def br(x, y, a, L, w):
        x2, y2 = x + math.cos(a) * L, y + math.sin(a) * L; s.line(x, y, x2, y2, c if w > 1 else sh(c, 1.2), w)
        if L > 6:
            for q in (-.55, .5): br(x2, y2, a + q + r.uniform(-.2, .2), L * .62, max(1, w - 1))
    for i in range(5): br(30, 30, i * 1.2566 + r.uniform(-.2, .2), 12, 4)
    s.ell(30, 30, 5, 5, sh(c, .7)).ell(29, 29, 3, 3, sh(c, 1.15)); return s.outline(INK)


def s_bush(v):
    r = random.Random(560 + v); s = Spr(30, 26); b = (0x4A5C38, 0x55613A)[v % 2]
    for x, y, q in ((9, 14, 8), (20, 14, 8), (15, 9, 7), (15, 17, 8)): s.ell(x, y, q, q * .85, sh(b, .7))
    for x, y, q in ((9, 12, 6), (20, 12, 6), (14, 8, 5)): s.ell(x, y, q, q * .8, b)
    return s.noise(0, 0, 30, 26, .3, (.8, 1.18), r).outline(INK)


def s_hedge(n):
    r = random.Random(n); w = n * T; s = Spr(w, 16); b = 0x3E5033; s.rect(0, 1, w, 14, sh(b, .62)).rect(1, 2, w - 2, 9, b)
    for x in range(0, w, 7): s.ell(x + r.randrange(4), 6 + r.randrange(3), 4, 3, sh(b, r.uniform(1.05, 1.3)))
    return s.noise(0, 0, w, 16, .3, (.82, 1.14), r)


# ==========================================================================
# VILLE
# ==========================================================================
def s_lamppost():
    s = Spr(34, 10); s.rect(0, 1, 9, 8, INK).rect(1, 2, 7, 6, 0x6B757B).rect(7, 3, 18, 4, INK).rect(8, 4, 17, 2, 0x9AA4AB).rect(24, 1, 10, 8, INK).rect(25, 2, 8, 6, 0xFFF1C8).rect(26, 3, 6, 4, 0xFFFFFF); return s


def s_fire(v=0):
    r = random.Random(580 + v); s = Spr(34, 34)
    for R_, c in ((14, 0xB8401C), (10, 0xF07A22), (6.5, 0xFFC04A), (3.4, 0xFFF3BE)):
        for i in range(7):
            a = i * .8976 + r.uniform(-.3, .3); s.ell(17 + math.cos(a) * R_ * .45, 17 + math.sin(a) * R_ * .45, R_ * r.uniform(.45, .62), R_ * r.uniform(.45, .62), c)
    return s


def s_firebarrel():
    s = Spr(24, 24); s.ell(12, 12, 11, 11, INK).ell(12, 12, 10, 10, 0x6B4B36).ell(12, 12, 8, 8, 0x2A1A12).ell(12, 12, 6.5, 6.5, 0xF07A22).ell(12, 11, 4, 4.4, 0xFFC04A).ell(12, 11, 2, 2.2, 0xFFF3BE); return s


def s_parkbench():
    s = Spr(42, 15); s.box(0, 0, 42, 15, 0x7E5C3C)
    for y in (4, 8): s.rect(2, y, 38, 1, 0x46321F)
    s.rect(4, 0, 3, 15, 0x3B434A).rect(35, 0, 3, 15, 0x3B434A); return s


def s_pump():
    s = Spr(20, 34); s.box(0, 0, 20, 34, 0xC8CCC6).rect(3, 4, 14, 9, INK).rect(4, 5, 12, 7, 0x3E5A50).rect(5, 6, 6, 2, 0x8FE0B8).rect(3, 17, 14, 12, 0xB5452F).rect(3, 17, 14, 2, 0xD8664C).rect(8, 20, 4, 6, 0xF1EAD6); return s


def s_stall(c):
    s = Spr(86, 40); s.box(0, 0, 86, 40, c)
    for x in range(2, 84, 12): s.rect(x, 1, 6, 38, 0xC9C2AE)
    s.rect(1, 19, 84, 2, sh(c, .5)).rect(1, 1, 84, 1, 0xF1EAD6).rect(1, 37, 84, 2, sh(c, .5)); return s.noise(0, 0, 86, 40, .1, (.84, 1.08), random.Random(c))


def s_cross(n=5, L=40):
    s = Spr(n * 16, L)
    for i in range(n): s.rect(i * 16 + 3, 0, 9, L, 0x9A9C98).noise(i * 16 + 3, 0, 9, L, .25, (.6, .75, 1.1), random.Random(i))
    return s


def s_dash():
    s = Spr(30, 3, 0x8F9088); return s.noise(0, 0, 30, 3, .2, (.6, .8), random.Random(2))


def s_bay(n):
    """Marquage de n places de parking (3,4 tuiles de large)."""
    w = 54; s = Spr(n * w + 2, 104)
    for i in range(n + 1): s.rect(i * w, 0, 2, 104, 0x8F9088)
    return s.noise(0, 0, s.w, 104, .15, (.6, .8), random.Random(n))


# ==========================================================================
# CANAL, FRET, MILITAIRE
# ==========================================================================
def s_parapet(L):
    s = Spr(L, 9); s.box(0, 0, L, 9, 0x8A8D86)
    for x in range(10, L - 8, 24): s.rect(x, 1, 5, 7, 0xA9ACA3)
    return s


def s_barge():
    s = Spr(230, 66); c = 0x5A6468
    for x in range(230): k = min(1, .35 + x / 44, .5 + (229 - x) / 30); hh = int(32 * k); s.rect(x, 33 - hh, 1, 2 * hh, INK).rect(x, 34 - hh, 1, 2 * hh - 2, c)
    s.rect(46, 10, 128, 46, INK).rect(47, 11, 126, 44, 0x39352E).box(180, 14, 34, 38, 0x8A5B3A).rect(186, 20, 22, 26, 0x1A242C)
    for x in range(52, 172, 13): s.rect(x, 12, 9, 42, sh(0x6A5136, 1 - (x % 3) * .08))
    return s.noise(0, 0, 230, 66, .08, (.86, 1.12), random.Random(4))


def s_container(c, v=0):
    r = random.Random(600 + v); s = Spr(98, 40); s.box(0, 0, 98, 40, c)
    for x in range(5, 94, 5): s.rect(x, 3, 1, 34, sh(c, .68)).rect(x + 1, 3, 1, 34, sh(c, 1.16))
    for x in (0, 93):
        for y in (0, 35): s.rect(x, y, 5, 5, INK).rect(x + 1, y + 1, 3, 3, sh(c, 1.3))
    for _ in range(12): s.ell(r.randrange(8, 90), r.randrange(5, 35), r.uniform(1.5, 5), r.uniform(1, 2), r.choice((0x6B3F2A, 0x54351F)))
    return s.noise(0, 0, 98, 40, .08, (.88, 1.1), r)


def s_wagon(c, v=0):
    r = random.Random(640 + v); s = Spr(206, 48); s.rect(0, 21, 206, 6, INK).rect(1, 22, 204, 4, 0x4A5156); s.box(6, 0, 194, 48, c)
    for x in range(20, 196, 14): s.rect(x, 2, 2, 44, sh(c, .7)).rect(x + 2, 2, 1, 44, sh(c, 1.2))
    s.rect(8, 22, 190, 4, sh(c, .8)); s.rect(84, 1, 38, 46, sh(c, .78)).rect(84, 1, 1, 46, INK).rect(121, 1, 1, 46, INK)
    for _ in range(26): s.ell(r.randrange(12, 194), r.randrange(5, 43), r.uniform(2, 7), r.uniform(1, 2.6), r.choice((0x6B3F2A, 0x54351F)))
    return s.noise(0, 0, 206, 48, .08, (.88, 1.1), r)


def s_rail():
    s = Spr(64, 30)
    for x in range(4, 64, 11): s.rect(x, 1, 6, 28, 0x4B3B2C).rect(x, 1, 6, 1, 0x6A553E)
    for y in (6, 21): s.rect(0, y, 64, 3, 0x2C3033).rect(0, y, 64, 1, 0xA4AEB6)
    return s


def s_tent(cross=False):
    c = 0x66714A; s = Spr(80, 58); s.box(0, 0, 80, 58, c)
    for i in range(28): s.rect(2, 1 + i, 76, 1, sh(c, .78 + i * .015))
    s.rect(2, 28, 76, 2, sh(c, 1.5)); [s.rect(x, 2, 1, 54, sh(c, .62)) for x in (20, 40, 60)]
    if cross: s.rect(31, 20, 18, 18, 0xDDE3DF).rect(38, 22, 4, 14, 0xC2453B).rect(33, 27, 14, 4, 0xC2453B)
    return s.noise(0, 0, 80, 58, .1, (.88, 1.1), random.Random(9))


def s_truck():
    c = 0x5E6A46; s = Spr(128, 52)
    for x in (14, 34, 98): s.rect(x, 0, 15, 5, 0x15171A).rect(x, 47, 15, 5, 0x15171A)
    s.box(2, 3, 84, 46, c)
    for x in range(12, 84, 14): s.rect(x, 5, 2, 42, sh(c, .7)).rect(x + 2, 5, 1, 42, sh(c, 1.2))
    s.box(88, 5, 38, 42, sh(c, .92)).rect(106, 8, 7, 36, 0x1A242C).line(108, 12, 110, 22, 0x5B7380).rect(123, 9, 3, 6, 0xB9B490).rect(123, 37, 3, 6, 0x57523F)
    return s.noise(0, 0, 128, 52, .09, (.86, 1.1), random.Random(5)).outline(INK)


def s_mast():
    s = Spr(64, 64); c = 0x8A9298
    s.line(3, 3, 60, 60, c, 3).line(60, 3, 3, 60, c, 3); [s.rect(q, q, 64 - 2 * q, 2, c).rect(q, 62 - q, 64 - 2 * q, 2, c).rect(q, q, 2, 64 - 2 * q, c).rect(62 - q, q, 2, 64 - 2 * q, c) for q in (2, 14, 23)]
    s.outline(INK); return s.ell(32, 32, 6, 6, INK).ell(32, 32, 4.6, 4.6, 0xFF4034).ell(31, 31, 1.8, 1.8, 0xFFD9D0)


def s_gate(L=128):
    """Portail coulissant de l'enceinte, entrouvert."""
    s = Spr(L, 10); s.rect(0, 3, L, 4, INK).rect(1, 4, L - 2, 2, 0x8E979E)
    for x in range(0, L, 9): s.rect(x, 1, 3, 8, INK).rect(x + 1, 2, 1, 6, 0xB9C0C4)
    return s


def s_crater():
    r = random.Random(77); s = Spr(76, 70)
    for k, c in ((1, 0x3A3630), (.84, 0x292622), (.66, 0x181614), (.46, 0x0C0B0B)):
        for i in range(12):
            a = i * .5236; s.ell(38 + math.cos(a) * 20 * k, 35 + math.sin(a) * 18 * k, 15 * k * r.uniform(.85, 1.1), 14 * k * r.uniform(.85, 1.1), c)
    return s.noise(0, 0, 76, 70, .18, (.75, 1.3), r)


def s_plank():
    s = Spr(58, 18)
    for y in (0, 6, 12): s.box(0, y, 58, 6, sh(0x8C6A45, 1 - y * .012))
    return s
