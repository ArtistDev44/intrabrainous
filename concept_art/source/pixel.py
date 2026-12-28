"""Pixel art vectoriel : chaque sprite est dessine sur une grille puis exporte en traces SVG reutilisables."""
import math, random
import numpy as np

T = 16                     # taille d'une tuile du jeu, en px monde
INK = 0x0A0B0D


def h(c):
    return "#%06x" % c


def sh(c, k):
    return sum(max(0, min(255, int(((c >> s) & 255) * k))) << s for s in (16, 8, 0))


def mix(a, b, t):
    return sum(int(((a >> s) & 255) * (1 - t) + ((b >> s) & 255) * t) << s for s in (16, 8, 0))


class Spr:
    """Petite toile indexee ; -1 = transparent."""
    def __init__(s, w, hh, fill=-1):
        s.w, s.h = w, hh
        s.a = np.full((hh, w), fill, dtype=np.int64)

    def rect(s, x, y, w, hh, c):
        s.a[max(0, y):max(0, y + hh), max(0, x):max(0, x + w)] = c; return s

    def px(s, x, y, c):
        x, y = int(round(x)), int(round(y))
        if 0 <= x < s.w and 0 <= y < s.h: s.a[y, x] = c
        return s

    def line(s, x0, y0, x1, y1, c, w=1):
        n = int(max(abs(x1 - x0), abs(y1 - y0)) * 2) + 1
        for i in range(n + 1):
            x, y = x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n
            for a in range(w):
                for b in range(w): s.px(x - (w - 1) / 2 + a, y - (w - 1) / 2 + b, c)
        return s

    def ell(s, cx, cy, rx, ry, c):
        yy, xx = np.mgrid[0:s.h, 0:s.w]
        s.a[((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2 <= 1] = c; return s

    def box(s, x, y, w, hh, c, hi=1.25, lo=.62, edge=INK):
        """Bloc : contour, arete eclairee en haut, ombre en bas."""
        s.rect(x, y, w, hh, edge).rect(x + 1, y + 1, w - 2, hh - 2, c)
        s.rect(x + 1, y + 1, w - 2, 1, sh(c, hi)).rect(x + 1, y + 1, 1, hh - 2, sh(c, (hi + 1) / 2))
        s.rect(x + 1, y + hh - 2, w - 2, 1, sh(c, lo)).rect(x + w - 2, y + 1, 1, hh - 2, sh(c, (lo + 1) / 2)); return s

    def noise(s, x, y, w, hh, d, ks, r):
        for j in range(max(0, y), min(s.h, y + hh)):
            for i in range(max(0, x), min(s.w, x + w)):
                if s.a[j, i] >= 0 and r.random() < d: s.a[j, i] = sh(int(s.a[j, i]), r.choice(ks))
        return s

    def outline(s, c):
        m = s.a >= 0
        g = np.zeros_like(m)
        g[1:] |= m[:-1]; g[:-1] |= m[1:]; g[:, 1:] |= m[:, :-1]; g[:, :-1] |= m[:, 1:]
        s.a[g & ~m] = c; return s

    def blit(s, o, x, y):
        for j in range(o.h):
            for i in range(o.w):
                if o.a[j, i] >= 0: s.px(x + i, y + j, int(o.a[j, i]))
        return s

    def ascii(s, rows, x, y, pal, k=1):
        for j, r in enumerate(rows):
            for i, ch in enumerate(r):
                if ch in pal: s.rect(x + i * k, y + j * k, k, k, pal[ch])
        return s

    def paths(s):
        out = []
        for c in np.unique(s.a):
            if c >= 0: out.append(f'<path fill="{h(int(c))}" d="{mask_path(s.a == c)}"/>')
        return "".join(out)


def mask_path(m):
    """Masque booleen -> trace, par fusion gloutonne en rectangles."""
    m = m.copy(); d = []
    H, W = m.shape
    for y in range(H):
        xs = np.flatnonzero(m[y])
        while xs.size:
            x = int(xs[0]); e = x
            while e + 1 < W and m[y, e + 1]: e += 1
            y2 = y + 1
            while y2 < H and m[y2, x:e + 1].all(): m[y2, x:e + 1] = False; y2 += 1
            m[y, x:e + 1] = False
            d.append(f"M{x} {y}h{e - x + 1}v{y2 - y}h-{e - x + 1}z")
            xs = xs[xs > e]
    return "".join(d)


def erode(m, n):
    m = m.copy()
    for _ in range(n):
        p = np.pad(m, 1, constant_values=True)
        m = p[1:-1, 1:-1] & p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:] & p[:-2, :-2] & p[2:, 2:] & p[:-2, 2:] & p[2:, :-2]
    return m


# ==========================================================================
# SOLS (16 x 16) : fonction(variante) -> Spr
# ==========================================================================
def cracks(s, r, n, dark, light=None):
    for _ in range(n):
        x, y, a = r.randrange(2, 14), r.randrange(2, 14), r.random() * 6.28
        for _ in range(r.randrange(3, 9)):
            s.px(x, y, dark)
            if light is not None: s.px(x, y + 1, light)
            a += r.uniform(-.9, .9); x += math.cos(a) * 1.2; y += math.sin(a) * 1.2
    return s


def f_slab(base, var, crack=.5, edge=.55, chips=True):
    def g(r, v):
        c = sh(base, var[v % len(var)])
        s = Spr(16, 16, c).noise(0, 0, 16, 16, .10, (.93, 1.07), r)
        s.rect(0, 0, 16, 1, sh(c, edge)).rect(0, 0, 1, 16, sh(c, edge)).rect(1, 1, 15, 1, sh(c, 1.12))
        if r.random() < crack: cracks(s, r, r.randrange(1, 4), sh(c, .62), sh(c, 1.13))
        if chips and r.random() < crack * .5:
            x, y = r.choice([(1, 1), (11, 1), (1, 11), (11, 11)]); s.ell(x + 2, y + 2, 2.6, 2.2, sh(c, .72)); s.noise(x, y, 6, 6, .4, (.8, 1.2), r)
        return s
    return g


def f_asphalt(r, v):
    c = sh(0x474C55, (.96, 1, 1.04, .98)[v % 4])
    s = Spr(16, 16, c).noise(0, 0, 16, 16, .22, (.86, .93, 1.08, 1.16), r)
    if v % 5 == 0: cracks(s, r, 2, sh(c, .6))
    if v % 7 == 0: s.ell(8, 8, 6, 5, sh(c, .85)); s.noise(0, 0, 16, 16, .12, (.9, 1.1), r)
    return s


def f_dirt(r, v):
    s = Spr(16, 16, 0x37372E).noise(0, 0, 16, 16, .35, (.8, .9, 1.15), r)
    for _ in range(r.randrange(2, 8)):
        x, y = r.randrange(16), r.randrange(3, 16); g = r.choice((0x5E6B40, 0x4C5A36, 0x74804C))
        s.px(x, y, g).px(x, y - 1, g).px(x + r.choice((-1, 1)), y - 2, sh(g, 1.15))
    return s


def f_small(base, dk=.42):
    def g(r, v):
        s = Spr(16, 16, sh(base, dk))
        for j in range(4):
            for i in range(4):
                c = sh(base, r.choice((.92, 1, 1.06, 1.0, .8 if r.random() < .3 else 1)))
                s.rect(i * 4, j * 4, 3, 3, c).px(i * 4, j * 4, sh(c, 1.18))
        return s
    return g


def f_steel(base):
    def g(r, v):
        c = sh(base, (.94, 1, 1.05, .98, 1.02)[v % 5])
        s = Spr(16, 16, c).noise(0, 0, 16, 16, .06, (.92, 1.08), r)
        s.rect(0, 0, 16, 1, sh(c, .4)).rect(0, 0, 1, 16, sh(c, .4)).rect(1, 1, 15, 1, sh(c, 1.15)).rect(1, 1, 1, 15, sh(c, 1.08))
        for x, y in ((3, 3), (13, 3), (3, 13), (13, 13)): s.px(x, y, sh(c, .55))
        if v % 6 == 0:
            for i in range(r.randrange(3, 7)): s.px(4 + i, 11 - i, sh(c, 1.35))
        return s
    return g


def f_grate(base):
    def g(r, v):
        s = Spr(16, 16, base).noise(0, 0, 16, 16, .1, (.9, 1.1), r)
        for y in range(2, 16, 4):
            for x in range(2 + (y // 4 % 2) * 2, 16, 4): s.rect(x, y, 2, 2, sh(base, .42)).px(x, y - 1, sh(base, 1.2))
        s.rect(0, 0, 16, 1, sh(base, .45)).rect(0, 0, 1, 16, sh(base, .45)); return s
    return g


def f_brick(base):
    def g(r, v):
        s = Spr(16, 16, sh(base, .45))
        for j in range(4):
            for i in range(-1, 3):
                x = i * 8 + (4 if j % 2 else 0); c = sh(base, r.choice((.85, .95, 1, 1.1)))
                s.rect(x, j * 4, 7, 3, c); s.rect(max(0, x), j * 4, 6 if x >= 0 else 0, 1, sh(c, 1.14))
        return s
    return g


def f_wood(base, tall=16):
    """Planches de 32 px en quinconce : variante = moitie + 2 * teinte."""
    def g(r, v):
        c = sh(base, (.88, 1, 1.08, .95)[v // 2 % 4]); half = v % 2
        s = Spr(16, 16, c)
        n = 16 // tall
        for k in range(n):
            y = k * tall; ck = sh(c, r.choice((.93, 1, 1.05))) if n > 1 else c
            s.rect(0, y, 16, tall, ck)
            for _ in range(2 if n > 1 else 4):
                yy, xx, w = y + r.randrange(2, tall - 1), r.randrange(0, 10), r.randrange(4, 14); s.rect(xx, yy, w, 1, sh(ck, r.choice((.86, .9, 1.08))))
            s.rect(0, y, 16, 1, sh(c, .42)).rect(0, y + 1, 16, 1, sh(ck, 1.2))
            if n == 1 and half == 0: s.rect(0, y, 1, tall, sh(c, .42)); s.rect(1, y + 1, 1, tall - 1, sh(ck, 1.14)); s.px(3, y + 3, sh(c, .5)).px(3, y + tall - 3, sh(c, .5))
            if n == 1 and half == 1: s.px(13, y + 3, sh(c, .5)).px(13, y + tall - 3, sh(c, .5))
            if n > 1 and r.random() < .22: s.rect(r.randrange(2, 14), y, 1, tall, sh(c, .45))
        return s
    return g


FLOORS = {
    "asphalte": (f_asphalt, 14), "trottoir": (f_slab(0x7C838E, (.78, .9, 1, 1.1, .84)), 20), "terre": (f_dirt, 10),
    "cour": (f_slab(0x7E817C, (.92, 1, 1.05, .96), .35, .7), 16), "carrelage": (f_small(0x9AA0A8), 6), "carrelage_vert": (f_small(0x8FA397), 6),
    "dalles": (f_slab(0xA98A60, (.72, .9, 1.05, 1.18, .82), .5, .5), 20), "acier": (f_steel(0x6C7C86), 12), "acier_sombre": (f_steel(0x56626B), 12),
    "beton": (f_slab(0x858078, (.86, .95, 1, 1.05), .4, .55), 16), "grille": (f_grate(0x7E6E58), 6), "brique": (f_brick(0x7A625A), 6),
    "brique_froide": (f_brick(0x66706E), 6), "parquet": (f_wood(0x8A6A4C), 8), "lattes": (f_wood(0x755A46, 8), 8),
}


# ==========================================================================
# PERSONNAGES (regard vers la droite, centre 16,16)
# ==========================================================================
def s_zombie(v):
    r = random.Random(100 + v)
    s = Spr(36, 32)
    cloth = (0x4C5868, 0x685448, 0x4E6256, 0x625A6A, 0x70664A, 0x465868)[v % 6]
    skin = (0xB4DA92, 0xA2C99A, 0xC9D6A8, 0x9AC088)[v % 4]
    s.line(12, 11, 7 + v % 3, 9, sh(cloth, .6), 4).line(13, 21, 18 - v % 3, 23, sh(cloth, .6), 4)     # jambes
    a, b = [(27, 27), (28, 23), (22, 28), (27, 25)][v % 4]
    s.line(16, 7, 20, 7 + v % 2, sh(cloth, .95), 5).line(20, 8, a, 10 + v % 3, skin, 3).line(16, 25, 20, 25, sh(cloth, .8), 5).line(20, 24, b, 21 - v % 2, sh(skin, .86), 3)
    s.rect(a, 9 + v % 3, 2, 3, sh(skin, 1.2)).rect(b, 20 - v % 2, 2, 3, sh(skin, 1.1))
    s.ell(14, 16, 5.6, 10.4, cloth).ell(12.6, 16, 3.2, 9, sh(cloth, .78))
    s.rect(15, 9, 2, 5, sh(cloth, 1.28)).rect(16, 19, 1, 4, sh(cloth, 1.18))
    if v % 3 == 0: s.rect(11, 20, 3, 3, skin)
    s.ell(16.5, 16, 4.6, 4.4, sh(skin, .92)).ell(15, 16, 3.8, 4.3, (0x24211E, 0x3A2E24, 0x2B2B2E)[v % 3])
    s.rect(18, 13, 2, 2, sh(skin, 1.2)).px(20, 14, 0xFF4A34).px(20, 18, 0xFF4A34)
    s.noise(0, 0, 36, 32, .1, (.85, 1.15), r)
    return s.outline(INK).outline(0xFF4034)


def s_player():
    s = Spr(42, 32)
    s.line(12, 11, 8, 9, 0x20262E, 4).line(13, 21, 18, 23, 0x20262E, 4)
    s.rect(5, 11, 6, 10, 0x2B3440).rect(6, 12, 4, 3, 0x3C4957)                       # sac
    s.line(15, 7, 21, 11, 0x2F4A6E, 5).line(15, 25, 22, 19, 0x27405F, 5)
    s.ell(14, 16, 5.6, 10.4, 0x2F4A6E).ell(13, 16, 3.6, 8, 0x1F2C3D).rect(16, 9, 1, 5, 0x5B82B5)
    s.rect(18, 15, 20, 2, 0x8E979E).rect(20, 14, 8, 4, 0x30363C).rect(24, 18, 3, 3, 0x30363C).rect(36, 15, 3, 2, 0xC6CED4)
    s.rect(21, 11, 3, 3, 0xD9A986).rect(26, 17, 3, 3, 0xD9A986)
    s.ell(16.5, 16, 4.8, 4.6, 0x3E5F8C).ell(15.6, 15, 3, 2.6, 0x6C97CF).rect(20, 13, 1, 6, 0xCFE6FF)
    return s.outline(INK).outline(0x3F8DFF)


# ==========================================================================
# OBJETS
# ==========================================================================
def s_car(c, v=0):
    r = random.Random(40 + v); s = Spr(100, 46)
    for x in (16, 72): s.rect(x, 1, 13, 4, 0x15171A).rect(x, 41, 13, 4, 0x15171A)
    s.rect(3, 4, 94, 38, c).rect(1, 9, 98, 28, c)
    s.rect(5, 4, 90, 1, sh(c, 1.35)).rect(3, 5, 92, 2, sh(c, 1.15)).rect(3, 39, 94, 3, sh(c, .6)).rect(1, 34, 2, 3, sh(c, .7))
    s.rect(28, 7, 46, 32, sh(c, .8)).rect(38, 8, 24, 30, sh(c, 1.12)).rect(39, 9, 22, 1, sh(c, 1.4))
    for i in range(9): s.rect(62 + i, 7 + i // 3, 1, 32 - 2 * (i // 3), 0x1A242C)     # pare-brise
    for i in range(8): s.rect(37 - i, 7 + i // 3, 1, 32 - 2 * (i // 3), 0x182028)
    s.rect(40, 6, 20, 2, 0x1A242C).rect(40, 38, 20, 2, 0x12191F)
    s.line(66, 12, 69, 20, 0x5B7380).line(67, 24, 64, 31, 0x46596A).line(32, 14, 35, 22, 0x46596A)
    s.rect(76, 9, 1, 28, sh(c, .72)).rect(78, 14, 16, 1, sh(c, .85)).rect(78, 31, 16, 1, sh(c, .85)).rect(22, 9, 1, 28, sh(c, .72))
    s.rect(96, 8, 3, 6, 0xB9B490).rect(96, 32, 3, 6, 0x57523F).rect(0, 8, 3, 6, 0x7A2A22).rect(0, 32, 3, 6, 0x7A2A22)
    for _ in range(9):
        x, y = r.randrange(6, 92), r.randrange(6, 36); w = r.randrange(3, 9)
        if s.a[y, x] not in (0x1A242C, 0x182028): s.ell(x, y, w * .6, 1.8, r.choice((0x6B3F2A, 0x4F3024)))
    s.noise(0, 0, 100, 46, .08, (.86, 1.12), r)
    return s.outline(INK)


def s_bus():
    r = random.Random(8); c = 0x8E8350; s = Spr(180, 52)
    for x in (26, 136): s.rect(x, 1, 17, 4, 0x15171A).rect(x, 47, 17, 4, 0x15171A)
    s.rect(2, 4, 176, 44, c).rect(2, 4, 176, 2, sh(c, 1.35)).rect(2, 45, 176, 3, sh(c, .55)).rect(8, 9, 158, 34, sh(c, 1.1)).rect(8, 9, 158, 1, sh(c, .7)).rect(8, 42, 158, 1, sh(c, .7))
    for x in range(30, 160, 26): s.rect(x, 9, 1, 34, sh(c, .72)).rect(x + 1, 10, 1, 32, sh(c, 1.28))
    s.rect(44, 18, 16, 16, sh(c, .7)).rect(46, 20, 12, 12, 0x171A1C).rect(110, 18, 16, 16, sh(c, .7)).rect(112, 20, 12, 12, sh(c, .9))
    s.rect(170, 7, 6, 38, 0x1A242C).line(172, 12, 174, 22, 0x5B7380)
    for _ in range(26): s.ell(r.randrange(8, 168), r.randrange(8, 44), r.uniform(2, 7), r.uniform(1, 2.6), r.choice((0x6B3F2A, 0x5A4A30)))
    s.noise(0, 0, 180, 52, .09, (.86, 1.12), r)
    return s.outline(INK)


def s_crate(mark=None, w=20):
    c = 0x9A7242; s = Spr(w, w); s.box(0, 0, w, w, c)
    for i in range(4, w - 2, 5): s.rect(2, i, w - 4, 1, sh(c, .62))
    s.rect(2, 2, 3, w - 4, sh(c, 1.12)).rect(w - 5, 2, 3, w - 4, sh(c, .9)).rect(5, 2, 1, w - 4, sh(c, .55)).rect(w - 6, 2, 1, w - 4, sh(c, .55))
    if mark: s.rect(w // 2 - 3, w // 2 - 3, 7, 7, INK).rect(w // 2 - 2, w // 2 - 2, 5, 5, mark)
    return s


def s_rack(w, hh, cols, v=0, frame=0x5E9BC4):
    """Rayonnage a cartons, montants metalliques bleus (rangement = fouillable)."""
    r = random.Random(60 + v); s = Spr(w, hh); s.rect(2, 2, w - 4, hh - 4, 0x2A2420)
    y = 3
    while y < hh - 6:
        ht = min(r.randrange(7, 11), hh - 3 - y); x = 3
        while x < w - 6:
            wd = min(r.randrange(6, 13), w - 3 - x); c = sh(r.choice(cols), r.uniform(.88, 1.1))
            if r.random() < .9 and wd > 3 and ht > 3:
                s.rect(x, y, wd, ht, sh(c, .45)).rect(x, y, wd - 1, ht - 1, c).rect(x, y, wd - 1, 1, sh(c, 1.22)).rect(x + wd // 2 - 1, y, 1, ht - 1, sh(c, .78))
            x += wd
        y += ht
    for yy in (0, hh - 2): s.rect(0, yy, w, 2, frame).rect(0, yy, w, 1, sh(frame, 1.25))
    for x in (0, w - 4):
        for yy in (0, hh - 4): s.rect(x, yy, 4, 4, INK).rect(x + 1, yy + 1, 2, 2, sh(frame, 1.35))
    return s


def s_counter(w, hh, c=0x8A5B3A):
    s = Spr(w, hh); s.box(0, 0, w, hh, c)
    n = 1 if hh < 24 else 3
    for i in range(1, n + 1): s.rect(3, i * hh // (n + 1), w - 6, 1, sh(c, .82))
    s.rect(3, 3, w - 6, 1, sh(c, 1.1)); return s.noise(1, 1, w - 2, hh - 2, .06, (.9, 1.1), random.Random(w))


def s_stool():
    s = Spr(14, 14); s.rect(2, 1, 10, 12, 0x6F7A3C).rect(1, 2, 12, 10, 0x6F7A3C).rect(3, 2, 8, 1, 0x97A356).rect(5, 5, 4, 4, 0x4A5228).px(6, 6, 0xB4BE78); return s.outline(INK)


def s_sandbags(n, rows=2):
    """Mur de sacs horizontal de n sacs."""
    r = random.Random(n); s = Spr(n * 13 + 8, rows * 8 + 3)
    for j in range(rows):
        for i in range(n):
            x, y = 1 + i * 13 + (6 if j % 2 else 0), 1 + j * 8; c = sh(0xB09A6C, r.uniform(.82, 1.08))
            s.rect(x + 1, y, 11, 8, INK).rect(x, y + 1, 13, 6, INK).rect(x + 1, y + 1, 11, 6, c).rect(x + 2, y + 1, 9, 1, sh(c, 1.25)).rect(x + 1, y + 6, 11, 1, sh(c, .68)).rect(x + 9, y + 3, 1, 2, sh(c, .6))
    return s


def s_mg():
    s = Spr(38, 22)
    s.line(12, 11, 3, 3, 0x59626A, 2).line(12, 11, 3, 19, 0x59626A, 2).line(12, 11, 22, 11, 0x59626A, 2)
    s.rect(6, 8, 15, 7, 0x3B434A).rect(7, 8, 13, 1, 0x77828B).rect(20, 10, 15, 3, 0x6D777F).rect(20, 10, 15, 1, 0xA4AEB6).rect(33, 9, 3, 5, 0x59626A).rect(10, 14, 7, 6, 0x5E6B3A).rect(10, 14, 7, 1, 0x8C9A58)
    return s.outline(INK)


def s_jersey(w=46):
    c = 0xA3A59E; s = Spr(w, 14); s.box(0, 0, w, 14, sh(c, .78)).rect(2, 4, w - 4, 5, c).rect(2, 4, w - 4, 1, sh(c, 1.2))
    for x in range(5, w - 8, 12): s.rect(x, 5, 6, 3, 0xB5452F)
    return s.noise(0, 0, w, 14, .1, (.85, 1.1), random.Random(w))


def s_barbed(n):
    s = Spr(n * 8 + 4, 11); s.rect(0, 5, n * 8 + 4, 1, 0x6E7678)
    for i in range(n):
        x = i * 8 + 4
        for a in range(0, 360, 20): s.px(x + 4.4 * math.cos(math.radians(a)), 5 + 4.4 * math.sin(math.radians(a)), 0xB4BCBE if a > 180 else 0x868E90)
        s.px(x - 4, 1, 0xDDE4E6).px(x + 3, 9, 0xDDE4E6)
    return s


def s_rubble(v, R_=22):
    r = random.Random(300 + v); s = Spr(R_ * 2 + 4, R_ * 2 + 4)
    for _ in range(30):
        a, d = r.random() * 6.28, r.random() ** .7 * R_ * .82; x, y = int(R_ + math.cos(a) * d), int(R_ + math.sin(a) * d * .85); w, hh = r.randrange(4, 12), r.randrange(3, 9)
        c = sh(r.choice((0x7B776F, 0x6A6660, 0x8A6A58, 0x5C5D5F)), r.uniform(.8, 1.15))
        s.rect(x - w // 2 - 1, y - hh // 2 - 1, w + 2, hh + 2, INK).rect(x - w // 2, y - hh // 2, w, hh, c).rect(x - w // 2, y - hh // 2, w, 1, sh(c, 1.28)).rect(x - w // 2, y + (hh - 1) // 2, w, 1, sh(c, .65))
    return s


def s_barrel(c=0xA8402F, R_=9):
    s = Spr(2 * R_ + 2, 2 * R_ + 2); k = R_ + .5
    s.ell(k, k, R_, R_, INK).ell(k, k, R_ - 1, R_ - 1, c).ell(k, k, R_ - 2.6, R_ - 2.6, sh(c, .62)).ell(k, k, R_ - 3.6, R_ - 3.6, sh(c, .95))
    s.rect(R_ - 4, R_ - 5, 5, 1, sh(c, 1.5)).rect(R_ + 2, R_ + 2, 3, 3, INK).px(R_ + 3, R_ + 3, 0xD8D8CC); return s


def s_tank(c=0x5F8FA8, R_=20):
    s = Spr(2 * R_ + 2, 2 * R_ + 2); k = R_ + .5
    s.ell(k, k, R_, R_, INK).ell(k, k, R_ - 1, R_ - 1, sh(c, .75)).ell(k, k, R_ - 3, R_ - 3, c).ell(k - 3, k - 3, R_ - 8, R_ - 8, sh(c, 1.18)).ell(k, k, R_ - 10, R_ - 10, c)
    s.ell(k, k, 5, 5, INK).ell(k, k, 4, 4, 0xB8C6CC).rect(int(k) - 3, int(k), 7, 1, 0x4A5A62)
    for a in range(0, 360, 45): s.px(k + (R_ - 3) * math.cos(math.radians(a)), k + (R_ - 3) * math.sin(math.radians(a)), sh(c, .45))
    return s


def s_generator():
    c = 0xC98A34; s = Spr(132, 76)
    s.rect(0, 0, 132, 76, 0x2A2622)
    for i in range(-80, 140, 12):
        for t in range(76):
            x = i + t
            for q in range(6):
                if 0 <= x + q < 132 and (t < 4 or t > 71 or x + q < 4 or x + q > 127): s.px(x + q, t, 0xE0B23A)
    s.box(6, 7, 120, 62, c)
    for x in range(12, 50, 4): s.rect(x, 14, 2, 48, sh(c, .42)).rect(x + 2, 14, 1, 48, sh(c, 1.2))
    s.box(54, 13, 40, 50, 0x737A7C).ell(74, 38, 17, 17, INK).ell(74, 38, 16, 16, 0x4C5355).ell(74, 38, 11, 11, 0x2A3032)
    for a in range(0, 360, 45): s.line(74, 38, 74 + 14 * math.cos(math.radians(a)), 38 + 14 * math.sin(math.radians(a)), 0x99A2A4, 2)
    s.ell(74, 38, 4, 4, 0xD0D6D8)
    s.box(98, 13, 24, 28, 0x2E363A).rect(101, 16, 18, 10, 0x0F5C62).line(102, 22, 106, 19, 0x4FF3EA).line(106, 19, 111, 24, 0x4FF3EA).line(111, 24, 117, 18, 0x4FF3EA)
    for i, q in enumerate((0x4FD267, 0x4FD267, 0xFFC62E, 0xFF4034)): s.rect(102 + i * 4, 31, 3, 3, q)
    s.box(98, 45, 24, 18, sh(c, .8)).ell(110, 54, 6, 6, INK).ell(110, 54, 5, 5, 0x565B5C).ell(110, 54, 3, 3, 0x17191A)
    return s.noise(6, 7, 120, 62, .05, (.88, 1.12), random.Random(1)).outline(INK)


def s_console(w):
    s = Spr(w, 26); s.box(0, 0, w, 26, 0x4C5A64).rect(2, 2, w - 4, 11, 0x1A2126)
    r = random.Random(w); n = max(1, (w - 4) // 24); ww = (w - 4) // n
    for i in range(n):
        x = 3 + i * ww; s.rect(x, 3, ww - 3, 9, 0x0F5C62).rect(x, 3, ww - 3, 1, 0x1D8C92); y = 8
        for k in range(ww - 6):
            y = max(5, min(10, y + r.choice((-1, 0, 0, 1)))); s.px(x + 1 + k, y, 0x5FF7EE)
        for k in range(0, ww - 6, 3): s.rect(x + 1 + k, 16, 2, 2, r.choice((0x8A979F, 0x8A979F, 0x2FE3DC, 0xFFC62E))).rect(x + 1 + k, 20, 2, 2, 0x74818A)
    return s


def s_panel(w=52):
    s = Spr(w, 16); s.box(0, 0, w, 16, 0x68767A)
    for i in range(4):
        x = 4 + i * (w - 8) // 4; s.rect(x, 3, (w - 8) // 4 - 2, 10, 0x1C2427).rect(x + 2, 5, 3, 3, (0x4FD267, 0x4FD267, 0xFFC62E, 0xFF4034)[i]).rect(x + 6, 5, 2, 6, 0x2FE3DC)
    return s


def s_bed(c=0x6C8A74):
    s = Spr(52, 28); s.box(0, 0, 52, 28, 0x4B4640).rect(3, 3, 46, 22, 0xC9C2AC).rect(4, 5, 10, 18, 0xEDE8D8).rect(4, 22, 10, 1, 0x9A9480).rect(14, 5, 1, 18, 0x9A9480)
    s.rect(18, 3, 31, 22, c).rect(18, 3, 3, 22, sh(c, 1.3)).rect(18, 24, 31, 1, sh(c, .6))
    for a, b, d in ((26, 6, 20), (34, 4, 14), (41, 9, 22), (30, 15, 24)): s.line(a, b, a - 4, d, sh(c, .78)).line(a + 1, b, a - 3, d, sh(c, 1.14))
    return s


def s_medbed():
    s = s_bed(0xB9C9CC); s.rect(30, 9, 4, 11, 0xC2453B).rect(26, 13, 12, 4, 0xC2453B); return s


def s_plants(w):
    r = random.Random(w); s = Spr(w, 28); s.box(0, 0, w, 28, 0x6B7276).rect(3, 3, w - 6, 22, 0x33281F)
    for x in range(8, w - 5, 9):
        for y in (9, 19):
            g = r.choice((0x5FA84E, 0x4E9145, 0x79BE5C)); s.ell(x, y, 4, 4, sh(g, .55)).ell(x, y - 1, 3, 3, g).px(x - 1, y - 2, sh(g, 1.4)).px(x + 1, y, sh(g, .7))
            if r.random() < .35: s.rect(x + 1, y + 1, 2, 2, 0xD8563F)
    return s


def s_weapons(w):
    s = Spr(w, 18); s.box(0, 0, w, 18, 0x39424A).rect(2, 2, w - 4, 14, 0x222A30)
    for x in range(5, w - 6, 8): s.rect(x, 3, 3, 5, 0x8A6240).rect(x, 8, 3, 7, 0x9AA5AC).rect(x, 8, 1, 7, 0xC4CED4)
    return s


def s_bench(w=64):
    c = 0x8C6A45; s = s_counter(w, 26, c); s.rect(6, 6, 12, 8, INK).rect(7, 7, 10, 6, 0x7E8A90).rect(24, 5, 14, 3, 0xB4BCC0).rect(24, 8, 3, 5, 0xB5452F).rect(42, 7, 8, 8, INK).rect(43, 8, 6, 6, 0x5E9BC4).rect(22, 17, 20, 2, 0x5A6266); return s


def s_cabinet(w=40, c=0xD5DAD6):
    s = Spr(w, 16); s.box(0, 0, w, 16, c).rect(w // 2, 2, 1, 12, sh(c, .5)).rect(w // 4 - 1, 5, 3, 7, 0xC2453B).rect(w // 4 - 3, 7, 7, 3, 0xC2453B).rect(w // 2 + 3, 7, 1, 3, 0x59626A); return s


def s_stairs(L=96, Wd=48, light_first=True):
    """Escalier : marches le long de x ; le cote sombre est le plus eloigne de l'etage courant."""
    s = Spr(L, Wd, INK); n = 12; st = L // n
    for i in range(n):
        k = 1 - i / (n - 1) if light_first else i / (n - 1)
        c = mix(0x15181A, 0xB9BDB4, .12 + .88 * k); s.rect(i * st, 3, st, Wd - 6, c).rect(i * st, 3, 1, Wd - 6, sh(c, 1.35)).rect(i * st + st - 2, 3, 2, Wd - 6, sh(c, .5))
    for y in (0, Wd - 3): s.rect(0, y, L, 3, 0x12181A).rect(0, y + 1, L, 1, 0x2FE3DC)
    return s


def s_hatch():
    s = Spr(32, 32); s.box(0, 0, 32, 32, 0x5B6A6D).rect(5, 5, 22, 22, INK).rect(6, 6, 20, 20, 0x10181A)
    for y in range(8, 26, 4): s.rect(10, y, 12, 2, 0x2FE3DC)
    s.rect(9, 6, 2, 20, 0x1FA8A3).rect(21, 6, 2, 20, 0x1FA8A3); return s


def s_door(L=48, c=0xB87A42):
    """Porte simple, fermee : barre de laiton et butees, comme dans le jeu."""
    s = Spr(L, 8); s.rect(0, 2, L, 4, INK).rect(1, 3, L - 2, 2, c).rect(2, 3, L - 4, 1, sh(c, 1.35))
    for x in (0, L - 5): s.rect(x, 0, 5, 8, INK).rect(x + 1, 1, 3, 6, sh(c, .8)).px(x + 2, 2, sh(c, 1.6))
    return s


def s_vault(L=48, w=16, c=0x6E7B7F, edge=0x2FE3DC):
    """Porte blindee verrouillee, liseree de cyan."""
    s = Spr(L, w); s.box(0, 0, L, w, c).rect(2, 2, L - 4, 1, edge).rect(2, w - 3, L - 4, 1, edge).rect(L // 2 - 1, 1, 2, w - 2, INK)
    for x in range(5, L - 6, 8): s.rect(x, w // 2 - 2, 4, 4, sh(c, .55)).px(x, w // 2 - 2, sh(c, 1.3))
    s.rect(L // 2 - 5, w // 2 - 3, 10, 6, INK).rect(L // 2 - 4, w // 2 - 2, 8, 4, edge); return s


def s_blast(L=64, w=32):
    """Porte blindee principale du bunker : jaune = objectif."""
    s = Spr(L, w); s.box(0, 0, L, w, 0x7C8480)
    for i in range(-w, L, 10):
        for t in range(6):
            for q in range(5):
                s.px(i + q + t, t + 1, 0xFFC62E); s.px(i + q + t, w - 7 + t, 0xFFC62E)
    s.rect(0, 0, L, 1, INK).rect(0, w - 1, L, 1, INK).rect(0, 7, L, 1, INK).rect(0, w - 8, L, 1, INK).rect(L // 2 - 1, 7, 2, w - 14, INK)
    s.ell(L / 2 - .5, w / 2 - .5, 7, 7, INK).ell(L / 2 - .5, w / 2 - .5, 6, 6, 0xFFC62E).ell(L / 2 - .5, w / 2 - .5, 3.4, 3.4, 0x4A4F4C).rect(L // 2 - 1, w // 2 - 6, 2, 12, 0xFFC62E); return s


def s_slit(L=32):
    """Meurtriere : ouverture de tir dans un mur."""
    s = Spr(L, 32); s.rect(0, 0, L, 32, INK).rect(3, 0, L - 6, 32, 0x4A4F4E).rect(3, 13, L - 6, 6, 0xF1EAD6).rect(3, 18, L - 6, 1, 0x9A9484); return s


def s_window(L=48):
    s = Spr(L, 16); s.rect(0, 0, L, 16, INK).rect(1, 5, L - 2, 6, 0x55686C).rect(1, 5, L - 2, 1, 0xA9C6C4).rect(1, 10, L - 2, 1, 0x7E9A98); return s


def s_lamp(c=0xFFE7B0):
    s = Spr(20, 10)
    for x, y in ((4, 6), (10, 3), (16, 6)): s.ell(x, y, 2.2, 2.2, c).px(x, y, 0xFFFFFF)
    return s


def s_tube(c=0xE6F4FF):
    s = Spr(30, 5); s.rect(0, 0, 30, 5, 0x59646C).rect(2, 1, 26, 3, c).rect(3, 2, 24, 1, 0xFFFFFF); return s


def s_tower():
    c = 0x8A6B45; s = Spr(48, 48); s.box(0, 0, 48, 48, c)
    for y in range(6, 46, 6): s.rect(2, y, 44, 1, sh(c, .6)).rect(2, y + 1, 44, 1, sh(c, 1.12))
    for x, y in ((0, 0), (40, 0), (0, 40), (40, 40)): s.rect(x, y, 8, 8, INK).rect(x + 1, y + 1, 6, 6, 0x5D656A).rect(x + 1, y + 1, 6, 1, 0x8C959A)
    s.rect(8, 1, 32, 3, 0x4F575C).rect(8, 44, 32, 3, 0x4F575C).rect(1, 8, 3, 32, 0x4F575C).rect(44, 8, 3, 32, 0x4F575C)
    s.box(17, 17, 14, 14, 0x3B434A).ell(24, 24, 4, 4, 0xFFF2C4); return s


# ==========================================================================
# PICTOGRAMMES 11 x 11, BADGES, LETTRES
# ==========================================================================
ICO = {
    "soin": "...#####...|...#####...|...#####...|###########|###########|###########|###########|###########|...#####...|...#####...|...#####...",
    "munitions": ".#...#...#.|###.###.###|###.###.###|###.###.###|###.###.###|###.###.###|###.###.###|...........|###.###.###|###.###.###|...........",
    "eau": ".....#.....|.....#.....|....###....|...#####...|...#####...|..#######..|.#########.|.#########.|.#########.|..#######..|...#####...",
    "vivres": "..#######..|.#.......#.|.#########.|.#########.|.#.......#.|.#.......#.|.#.......#.|.#########.|.#########.|.#########.|..#######..",
    "carburant": ".####...#..|........##.|.########..|.#########.|.##.###.##.|.###.#.###.|.####.####.|.###.#.###.|.##.###.##.|.#########.|.#########.",
    "cadenas": "...#####...|..##...##..|..#.....#..|..#.....#..|.#########.|.#########.|.####.####.|.###...###.|.####.####.|.####.####.|.#########.",
    "escalier": "####.......|####.......|...#.......|...####....|...####....|......#....|......####.|......####.|.........#.|.........##|.........##",
    "eclair": "......###..|.....###...|....###....|...###.....|..#######..|.#######...|....###....|...###.....|..###......|.###.......|.#.........",
    "sortie": "......##...|......##...|..#####....|.#..###.#..|.#..#####..|....###....|...####....|...#..##...|.###...#...|.......#...|.......##..",
    "echelle": "..#.....#..|..#######..|..#.....#..|..#.....#..|..#######..|..#.....#..|..#.....#..|..#######..|..#.....#..|..#.....#..|..#######..",
    "terminal": "###########|#.........#|#.#.......#|#..#......#|#.#..###..#|#.........#|###########|....###....|..#######..|...........|...........",
    "crane": "..#######..|.#########.|###########|##...#...##|##...#...##|##..###..##|.####.####.|..#######..|..#.#.#.#..|..#.#.#.#..|...........",
    "bouclier": "#####.#####|###########|###########|###########|###########|###########|.#########.|.#########.|..#######..|...#####...|.....#.....",
    "viseur": ".....#.....|...#####...|..#..#..#..|.#.......#.|.#...#...#.|###.###.###|.#...#...#.|.#.......#.|..#..#..#..|...#####...|.....#.....",
    "goulot": "##.......##|.##.....##.|..##...##..|...##.##...|...#...#...|...#...#...|...#...#...|...##.##...|..##...##..|.##.....##.|##.......##",
    "oeil": "...........|...#####...|.##.....##.|#...###...#|#..##.##..#|#..#...#..#|#..##.##..#|#...###...#|.##.....##.|...#####...|...........",
    "engrenage": "....###....|.#..###..#.|..#######..|..##...##..|####...####|###.....###|####...####|..##...##..|..#######..|.#..###..#.|....###....",
    "maison": ".....#.....|....###....|...#####...|..#######..|.#########.|###########|.#########.|.###...###.|.###...###.|.###...###.|.###...###.",
    "drapeau": ".##........|.####..###.|.#########.|.#########.|.#########.|.#########.|.###..###..|.##........|.##........|.##........|.##........",
    "ville": "....####...|....#.##...|....####...|###.#.##...|#.#.####.##|###.#.##.#.|#.#.####.##|###.#.##.#.|#.#.####.##|###.#.##.##|###########",
    "outil": ".##...##...|.###.###...|..#####....|...###.....|...####....|....####...|.....####..|......####.|.......####|........###|.........#.",
    "lit": "...........|#..........|#..........|#.##.......|#.#########|###########|###########|#.........#|#.........#|...........|...........",
}
LET = {
    "I": "###|.#.|.#.|.#.|.#.|.#.|###", "N": "#...#|##..#|##..#|#.#.#|#..##|#..##|#...#", "T": "#####|..#..|..#..|..#..|..#..|..#..|..#..", "R": "####.|#...#|#...#|####.|#.#..|#..#.|#...#",
    "A": ".###.|#...#|#...#|#####|#...#|#...#|#...#", "V": "#...#|#...#|#...#|#...#|#...#|.#.#.|..#..", "E": "#####|#....|#....|####.|#....|#....|#####", "O": ".###.|#...#|#...#|#...#|#...#|#...#|.###.",
    "U": "#...#|#...#|#...#|#...#|#...#|#...#|.###.", "S": ".####|#....|#....|.###.|....#|....#|####.",
    "0": ".###.|#...#|#..##|#.#.#|##..#|#...#|.###.", "1": "..#..|.##..|..#..|..#..|..#..|..#..|.###.", "2": ".###.|#...#|....#|..##.|.#...|#....|#####", "3": "####.|....#|....#|.###.|....#|....#|####.",
}
BLUE, YEL, RED, GRN, CYA, BONE, DK = 0x3F8DFF, 0xFFC62E, 0xFF4034, 0x4FD267, 0x2FE3DC, 0xF1EAD6, 0x10151A


def ico(s, n, x, y, c, k=1):
    return s.ascii(ICO[n].split("|"), x, y, {"#": c}, k)


def word(s, t, x, y, c, k=1):
    for ch in t:
        g = LET[ch].split("|"); s.ascii(g, x, y, {"#": c}, k); x += (len(g[0]) + 1) * k
    return x


def b_round(n, c):
    s = Spr(21, 21); s.rect(4, 0, 13, 21, INK).rect(0, 4, 21, 13, INK).rect(2, 2, 17, 17, INK).rect(4, 1, 13, 19, c).rect(1, 4, 19, 13, c).rect(2, 3, 17, 15, c).rect(3, 2, 15, 17, c)
    s.rect(4, 1, 13, 1, sh(c, 1.5)).rect(4, 19, 13, 1, sh(c, .7)); return ico(s, n, 5, 5, DK)


def b_square(n, c):
    s = Spr(21, 21); s.box(0, 0, 21, 21, c, 1.5, .7); return ico(s, n, 5, 5, DK)


def b_bone(n):
    s = Spr(21, 21)
    for j in range(21):
        q = max(0, 5 - min(j, 20 - j)); s.rect(q, j, 21 - 2 * q, 1, INK)
        if 1 <= j <= 19: s.rect(max(1, q + 1), j, 21 - 2 * max(1, q + 1), 1, BONE)
        if 2 <= j <= 18: s.rect(max(2, q + 2), j, 21 - 2 * max(2, q + 2), 1, DK)
    return ico(s, n, 5, 5, BONE)


def b_danger():
    s = Spr(43, 38)
    for j in range(38): w = int(3 + j * 40 / 37) | 1; s.rect(21 - w // 2, j, w, 1, INK)
    for j in range(3, 36): w = int(1 + (j - 2) * 34 / 33) | 1; s.rect(21 - w // 2, j, w, 1, RED)
    s.rect(5, 34, 33, 2, sh(RED, .7)); return ico(s, "crane", 16, 21, DK)


def b_diamond(n, R_, k):
    s = Spr(2 * R_ + 1, 2 * R_ + 1)
    for rr, c in ((R_, INK), (R_ - 2, 0xFFF0B8), (R_ - 3, YEL)):
        for j in range(-rr, rr + 1): w = rr - abs(j); s.rect(R_ - w, R_ + j, 2 * w + 1, 1, c)
    return ico(s, n, R_ - (11 * k) // 2, R_ - (11 * k) // 2, DK, k)


def b_pin():
    s = Spr(31, 42); s.ell(15, 15, 15, 15, INK)
    for j in range(14): w = 11 - j * 11 // 13; s.rect(15 - w - 1, 27 + j, 2 * w + 3, 1, INK)
    s.ell(15, 15, 13.3, 13.3, BLUE)
    for j in range(12): w = 9 - j * 9 // 11; s.rect(15 - w, 27 + j, 2 * w + 1, 1, BLUE)
    s.ell(15, 10.5, 3.6, 3.6, 0xFFFFFF).ell(15, 21.5, 7, 5, 0xFFFFFF).rect(6, 22, 19, 5, BLUE); return s


def s_chev(c, k=1):
    s = Spr(9 * k + 2, 11 * k + 2)
    for i in range(5): s.rect(1 + i * k, 1 + i * k, 3 * k, k, c).rect(1 + i * k, 1 + (10 - i) * k, 3 * k, k, c)
    s.rect(1 + 5 * k, 1 + 5 * k, 3 * k, k, c); return s.outline(INK)
