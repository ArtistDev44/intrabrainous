#!/usr/bin/env python3
"""Maquette de l'écran de pilotage du drone (proposition, rien n'est livré dans le mod).

Écrit _reference/drone_maquette.png : l'écran A en état normal (haut) et en alerte (bas).
Seul ce que l'image du jeu ne montre pas est affiché. Rendu en 960x540, agrandi x2.
"""
import math
import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
FONT = ROOT / "_reference/game_extracted/fonts/Pixellari.ttf"
W, H = 960, 540

TEXT = (216, 212, 201)
DIM = (154, 150, 140)
DANGER = (196, 100, 84)
ACCENT = (128, 214, 140)
OUTLINE = (8, 8, 10)


def font(size):
    return ImageFont.truetype(str(FONT), size)


def text(d, x, y, s, color=TEXT, size=16, anchor="la"):
    f = font(size)
    w = d.textlength(s, font=f)
    if anchor == "ra":
        x -= w
    elif anchor == "ma":
        x -= w / 2
    x, y = int(x), int(y)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            if dx or dy:
                d.text((x + dx, y + dy), s, font=f, fill=OUTLINE)
    d.text((x, y), s, font=f, fill=color)
    return w


# --- décor : une cour et un bâtiment, vus du ciel --------------------------

DRONE = (520, 262)
# murs pleins (arrêtent la vue et le drone), vitres, porte fermée
WALLS = [
    (330, 110, 560, 118), (640, 110, 780, 118),  # nord
    (330, 110, 338, 190), (330, 250, 338, 400),  # ouest, avec une vitre
    (772, 110, 780, 400),                        # est
    (330, 392, 520, 400), (600, 392, 780, 400),  # sud
    (560, 110, 640, 118),                        # porte fermée
    (610, 118, 618, 240), (610, 300, 618, 392),  # cloison
]
BROKEN = (331, 190, 337, 250)
GLASS = (520, 394, 600, 398)


def scene():
    rnd = random.Random(7)
    img = Image.new("RGB", (W, H), (44, 42, 46))
    d = ImageDraw.Draw(img)
    for _ in range(9000):
        x, y = rnd.randrange(W), rnd.randrange(H)
        c = rnd.choice([(52, 50, 54), (36, 35, 40), (58, 52, 48)])
        d.rectangle((x, y, x + 1, y + 1), fill=c)
    for x in range(30, W, 90):
        d.rectangle((x, 466, x + 44, 471), fill=(122, 112, 74))
    # sols intérieurs : parquet et carrelage
    d.rectangle((338, 118, 610, 392), fill=(92, 68, 52))
    for y in range(126, 392, 12):
        d.line((338, y, 610, y), fill=(76, 55, 44))
    d.rectangle((618, 118, 772, 392), fill=(88, 92, 96))
    for x in range(618, 772, 16):
        d.line((x, 118, x, 392), fill=(70, 74, 80))
    for y in range(118, 392, 16):
        d.line((618, y, 772, y), fill=(70, 74, 80))
    # meubles
    for box, c in [((360, 130, 430, 160), (122, 84, 56)), ((452, 330, 520, 372), (64, 82, 96)),
                   ((700, 130, 758, 176), (60, 64, 70)), ((640, 340, 700, 374), (132, 100, 62)),
                   ((200, 340, 262, 372), (70, 92, 74)), ((150, 160, 186, 232), (112, 62, 58))]:
        d.rectangle(box, fill=c, outline=(20, 18, 22), width=2)
        d.line((box[0] + 3, box[1] + 3, box[2] - 3, box[1] + 3), fill=tuple(min(255, v + 30) for v in c))
    for wall in WALLS:
        d.rectangle(wall, fill=(168, 160, 146), outline=(28, 26, 30))
    d.rectangle((560, 110, 640, 118), fill=(120, 76, 44), outline=(28, 26, 30))  # porte
    d.rectangle(GLASS, fill=(150, 196, 214))
    d.line((526, 395, 552, 395), fill=(230, 244, 250))
    # vitre brisée et éclats
    for _ in range(46):
        x = rnd.randint(318, 358)
        y = rnd.randint(188, 254)
        d.rectangle((x, y, x + rnd.randint(0, 2), y + rnd.randint(0, 1)), fill=(186, 222, 236))
    return img


def zombie(d, x, y, angle):
    d.ellipse((x - 11, y - 8, x + 11, y + 14), fill=(24, 20, 24))
    for side in (-1, 1):
        ax = x + math.cos(angle + side * 0.7) * 16
        ay = y + math.sin(angle + side * 0.7) * 16
        d.line((x, y, ax, ay), fill=(150, 162, 128), width=4)
    d.ellipse((x - 10, y - 10, x + 10, y + 10), fill=(90, 62, 66), outline=(20, 16, 20), width=2)
    hx, hy = x + math.cos(angle) * 4, y + math.sin(angle) * 4
    d.ellipse((hx - 5, hy - 5, hx + 5, hy + 5), fill=(160, 172, 138), outline=(20, 16, 20))


def drone(d, x, y):
    d.ellipse((x - 12, y + 14, x + 12, y + 24), fill=(20, 18, 22))  # ombre : il vole
    for sx in (-1, 1):
        for sy in (-1, 1):
            rx, ry = x + sx * 13, y + sy * 13
            d.line((x, y, rx, ry), fill=(30, 30, 34), width=4)
            d.ellipse((rx - 9, ry - 9, rx + 9, ry + 9), outline=(150, 160, 164))
            d.line((rx - 8, ry + sx * sy * 3, rx + 8, ry - sx * sy * 3), fill=(200, 208, 210))
    d.rectangle((x - 7, y - 7, x + 7, y + 7), fill=(70, 74, 80), outline=(14, 14, 16), width=2)
    d.rectangle((x + 4, y - 2, x + 9, y + 2), fill=(30, 40, 60))
    d.rectangle((x - 3, y - 2, x + 1, y + 2), fill=ACCENT)


def blocked(x, y):
    return any(a <= x <= c and b <= y <= e for a, b, c, e in WALLS)


def video():
    """Flux du drone : décor, puis noir au-delà de sa portée de vue et derrière les murs."""
    img = scene()
    d = ImageDraw.Draw(img)
    zombie(d, 420, 190, 0.4)
    zombie(d, 690, 265, math.pi * 0.95)
    zombie(d, 724, 300, math.pi * 1.2)
    zombie(d, 236, 250, -0.2)
    drone(d, *DRONE)

    seen = Image.new("L", (W, H), 0)
    points = []
    for i in range(720):
        a = i / 720 * math.tau
        r = 0
        while r < 330:
            r += 2
            x, y = DRONE[0] + math.cos(a) * r, DRONE[1] + math.sin(a) * r
            if blocked(x, y):
                r += 9
                break
        points.append((DRONE[0] + math.cos(a) * r, DRONE[1] + math.sin(a) * r))
    ImageDraw.Draw(seen).polygon(points, fill=255)
    dark = Image.blend(img, Image.new("RGB", (W, H), (0, 0, 0)), 0.82)
    out = Image.composite(img, dark, seen)
    # teinte légèrement verte, lignes de balayage, vignettage
    out = Image.blend(out, Image.new("RGB", (W, H), (40, 90, 60)), 0.13)
    d = ImageDraw.Draw(out, "RGBA")
    for y in range(0, H, 3):
        d.line((0, y, W, y), fill=(0, 0, 0, 34))
    for i in range(30):
        d.rectangle((i, i, W - 1 - i, H - 1 - i), outline=(0, 0, 0, max(0, 110 - i * 4)))
    return out


def pips(d, x, y, count, filled, color, w, h, gap=2):
    for i in range(count):
        px = x + i * (w + gap)
        d.rectangle((px - 1, y - 1, px + w, y + h), fill=OUTLINE)
        d.rectangle((px, y, px + w - 1, y + h - 1), fill=color if i < filled else (62, 62, 60))


def signal(d, x, y, filled, color):
    for i in range(4):
        h = 4 + i * 3
        px = x + i * 6
        d.rectangle((px - 1, y - h - 1, px + 4, y), fill=OUTLINE)
        d.rectangle((px, y - h, px + 3, y - 1), fill=color if i < filled else (62, 62, 60))


def camera_frame(d, color=TEXT):
    """Cadre de caméra discret : quatre coins fins, rien au milieu des bords."""
    for x, sx in ((16, 1), (W - 17, -1)):
        for y, sy in ((16, 1), (H - 17, -1)):
            for ax, ay in ((30, 0), (0, 30)):
                d.line((x, y + sy, x + sx * ax, y + sy + sy * ay) if ax else
                       (x + sx, y, x + sx, y + sy * ay), fill=OUTLINE)
                d.line((x, y, x + sx * ax, y + sy * ay), fill=color)


def hud(img, alert):
    """Batterie, signal, cartouches, action, sortie ; la détection seulement si elle change."""
    d = ImageDraw.Draw(img)
    d.fontmode = "1"
    camera_frame(d, DANGER if alert else DIM)
    pips(d, 32, 28, 10, 2 if alert else 7, DANGER if alert else ACCENT, 6, 8)
    signal(d, W - 54, 36, 1 if alert else 3, DANGER if alert else ACCENT)
    text(d, 32, H - 40, "ÉLECTROCUTION", ACCENT)
    pips(d, W - 32 - 6 * 9, H - 36, 6, 4, TEXT, 6, 11, gap=3)
    text(d, W / 2, H - 34, "N", DIM, anchor="ma")
    if alert:  # le rouge est toujours accompagné d'un mot
        text(d, 32, 42, "BATTERIE", DANGER)
        text(d, W - 32, 42, "SIGNAL", DANGER, anchor="ra")
        text(d, W / 2, 28, "REPÉRÉ", DANGER, 18, anchor="ma")
        # Sean n'est plus à l'image : où revenir pour retrouver le signal
        d.ellipse((24, 268, 36, 280), fill=ACCENT, outline=OUTLINE)
    return img


def interference(img):
    """Parasites du signal faible."""
    rnd = random.Random(11)
    out = img.copy()
    for _ in range(16):
        y, h = rnd.randrange(H - 6), rnd.randint(1, 4)
        out.paste(img.crop((0, y, W, y + h)), (rnd.randint(-14, 14), y))
    d = ImageDraw.Draw(out, "RGBA")
    for _ in range(2600):
        x, y = rnd.randrange(W), rnd.randrange(H)
        v = rnd.randint(90, 220)
        d.rectangle((x, y, x + 1, y), fill=(v, v, v, 90))
    return out


# --- choix des cibles : trois propositions en rouge ---------------------------

RED = (226, 62, 52)
ZOMBIES = [(690, 265), (724, 300), (420, 190)]  # ordre de sélection
CROP = (368, 138, 768, 398)


def cursor(d, x, y, color=TEXT):
    for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
        d.line((x + dx * 3, y + dy * 3, x + dx * 9, y + dy * 9), fill=OUTLINE, width=3)
        d.line((x + dx * 4, y + dy * 4, x + dx * 8, y + dy * 8), fill=color)


def corners(d, x, y, r, size, width, color=RED):
    for sx in (-1, 1):
        for sy in (-1, 1):
            cx, cy = x + sx * r, y + sy * r
            for end in ((cx - sx * size, cy), (cx, cy - sy * size)):
                d.line((cx, cy, *end), fill=OUTLINE, width=width + 2)
                d.line((cx, cy, *end), fill=color, width=width)


def dashed(d, a, b, color, on=6, off=5, width=1):
    length = math.dist(a, b)
    t = 0.0
    while t < length:
        u = min(t + on, length)
        d.line((a[0] + (b[0] - a[0]) * t / length, a[1] + (b[1] - a[1]) * t / length,
                a[0] + (b[0] - a[0]) * u / length, a[1] + (b[1] - a[1]) * u / length),
               fill=color, width=width)
        t = u + off


def spark(d, a, b, seed):
    rnd = random.Random(seed)
    pts = [a]
    for i in range(1, 9):
        t = i / 9
        pts.append((a[0] + (b[0] - a[0]) * t + rnd.randint(-6, 6),
                    a[1] + (b[1] - a[1]) * t + rnd.randint(-6, 6)))
    pts.append(b)
    d.line(pts, fill=RED, width=3)
    d.line(pts, fill=(255, 226, 220), width=1)


def mark_a(d, kind, i, x, y):
    """A : quatre coins autour de la cible, son rang au-dessus. Le corps reste visible."""
    if kind == "hover":
        corners(d, x, y, 17, 5, 1)
    elif kind == "chosen":
        corners(d, x, y, 14, 8, 2)
        text(d, x, y - 33, str(i + 1), RED, anchor="ma")
    else:
        corners(d, x, y, 10, 8, 2)
        d.ellipse((x - 5, y - 5, x + 5, y + 5), fill=(255, 226, 220), outline=RED)


def mark_b(d, kind, i, x, y):
    """B : la cible teintée de rouge et cerclée."""
    if kind == "hover":
        for a in range(0, 360, 45):
            d.arc((x - 17, y - 17, x + 17, y + 17), a, a + 24, fill=RED, width=2)
        return
    d.ellipse((x - 12, y - 12, x + 12, y + 12), fill=(*RED, 120))
    d.ellipse((x - 15, y - 15, x + 15, y + 15), outline=RED, width=3)
    if kind == "chosen":
        text(d, x + 14, y - 27, str(i + 1), RED)
    else:
        d.ellipse((x - 23, y - 23, x + 23, y + 23), outline=(255, 226, 220), width=2)


def mark_c(d, kind, i, x, y):
    """C : un trait du drone à chaque cible, losange rouge au-dessus d'elle."""
    top = (x, y - 22)
    if kind == "hover":
        dashed(d, DRONE, (x, y), (*RED, 150))
        d.polygon([(x, y - 29), (x + 6, y - 22), (x, y - 15), (x - 6, y - 22)], outline=RED)
        return
    if kind == "chosen":
        dashed(d, DRONE, (x, y), RED, on=10, off=3, width=2)
        d.polygon([(x, y - 31), (x + 8, y - 22), (x, y - 13), (x - 8, y - 22)],
                  fill=RED, outline=OUTLINE)
        text(d, top[0], top[1] - 8, str(i + 1), (255, 240, 236), 16, anchor="ma")
    else:
        spark(d, DRONE, (x, y), 20 + i)
        d.ellipse((x - 9, y - 9, x + 9, y + 9), outline=(255, 226, 220), width=2)


def target_panel(mark, moment):
    img = video()
    d = ImageDraw.Draw(img, "RGBA")
    d.fontmode = "1"
    count = {"hover": 0, "one": 1, "many": 3, "strike": 3}[moment]
    for i, (x, y) in enumerate(ZOMBIES[:count]):
        mark(d, "strike" if moment == "strike" else "chosen", i, x, y)
    if moment == "hover":
        mark(d, "hover", 0, *ZOMBIES[0])
    cur = {"hover": 0, "one": 0, "many": 2, "strike": None}[moment]
    if cur is not None:
        x, y = ZOMBIES[cur]
        cursor(d, x + 6, y + 7)
    out = img.crop(CROP)
    d = ImageDraw.Draw(out)
    d.fontmode = "1"
    w, h = out.size
    # Six cartouches, 4 en stock : celles que l'attaque prendra passent au rouge.
    for i in range(6):
        px = w - 62 + i * 9
        d.rectangle((px - 1, h - 24, px + 6, h - 12), fill=OUTLINE)
        color = (62, 62, 60)
        if i < 4:
            color = RED if i >= 4 - count and moment != "strike" else TEXT
        if moment == "strike" and i >= 1:
            color = (62, 62, 60)
        d.rectangle((px, h - 23, px + 5, h - 13), fill=color)
    text(d, 10, h - 24, "ÉLECTROCUTION", ACCENT)
    return out


def targets_sheet():
    pw, ph = CROP[2] - CROP[0], CROP[3] - CROP[1]
    gap, head, title = 8, 24, 26
    moments = [("hover", "1. survol au curseur"), ("one", "2. une cible (coût 1)"),
               ("many", "3. trois cibles (coût 3)"), ("strike", "4. attaque synchronisée")]
    rows = [(mark_a, "A. COINS NUMÉROTÉS (recommandée)"), (mark_b, "B. CIBLE TEINTÉE ET CERCLÉE"),
            (mark_c, "C. LIENS DEPUIS LE DRONE")]
    sheet = Image.new("RGB", (pw * 4 + gap * 5, head + len(rows) * (title + ph + gap)), (0, 0, 0))
    d = ImageDraw.Draw(sheet)
    d.fontmode = "1"
    for col, (_, label) in enumerate(moments):
        text(d, gap + col * (pw + gap), 5, label, DIM)
    for row, (mark, name) in enumerate(rows):
        y = head + row * (title + ph + gap)
        text(d, gap, y + 5, name, TEXT)
        for col, (moment, _) in enumerate(moments):
            sheet.paste(target_panel(mark, moment), (gap + col * (pw + gap), y + title))
    path = ROOT / "_reference/drone_cibles.png"
    sheet.resize((sheet.width * 2, sheet.height * 2), Image.NEAREST).save(path)
    print(path)


def main():
    targets_sheet()
    normal = hud(video(), False)
    alert = hud(interference(video()), True)
    sheet = Image.new("RGB", (W, H * 2 + 56), (0, 0, 0))
    d = ImageDraw.Draw(sheet)
    d.fontmode = "1"
    text(d, 8, 6, "ÉTAT NORMAL", DIM)
    sheet.paste(normal, (0, 28))
    text(d, 8, H + 34, "ALERTE : batterie faible, signal faible, repéré", DIM)
    sheet.paste(alert, (0, H + 56))
    path = ROOT / "_reference/drone_maquette.png"
    sheet.resize((sheet.width * 2, sheet.height * 2), Image.NEAREST).save(path)
    print(path)


if __name__ == "__main__":
    main()
