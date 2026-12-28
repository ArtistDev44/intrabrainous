#!/usr/bin/env python3
"""Sons et icônes du drone, entièrement calculés (aucune ressource tierce).

Écrit files/sounds/*.ogg (ffmpeg requis) et files/textures/drone_icons.{png,txt}.
"""
import math
import random
import struct
import subprocess
import tempfile
import wave
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1] / "files"
RATE = 44100
rnd = random.Random(1311)


def env(t, dur, attack=0.005, release=0.05):
    return min(1.0, t / attack, max(0.0, (dur - t) / release))


def noise():
    return rnd.uniform(-1.0, 1.0)


def render(name, dur, fn, gain=0.8):
    samples = [fn(i / RATE) for i in range(int(dur * RATE))]
    peak = max(abs(s) for s in samples) or 1.0
    with tempfile.TemporaryDirectory() as tmp:
        wav = Path(tmp) / "s.wav"
        with wave.open(str(wav), "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes(b"".join(struct.pack("<h", int(s / peak * gain * 32767)) for s in samples))
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", str(wav), "-c:a", "libvorbis",
                        "-q:a", "4", "-map_metadata", "-1", "-fflags", "+bitexact",
                        str(ROOT / "sounds" / (name + ".ogg"))], check=True)


def tone(f, t):
    return math.sin(2 * math.pi * f * t)


def motor(t, f=178.0):
    """Quatre hélices légèrement désaccordées ; fréquences entières : la boucle se raccorde."""
    blades = sum(tone(f + d, t) + 0.45 * tone(2 * (f + d), t) + 0.2 * tone(5 * (f + d), t)
                 for d in (0, 3, 7, 11))
    return blades * (0.85 + 0.15 * tone(23, t)) + 0.25 * noise()


class Low:
    def __init__(self, k):
        self.k, self.v = k, 0.0

    def __call__(self, x):
        self.v += self.k * (x - self.v)
        return self.v


def main():
    (ROOT / "sounds").mkdir(parents=True, exist_ok=True)
    render("drone_motor", 1.0, motor, 0.5)
    render("drone_takeoff", 0.5, lambda t: motor(t, 60 + 118 * min(1, t / 0.45)) * env(t, 0.5, 0.05, 0.05), 0.6)
    render("drone_land", 0.55, lambda t: motor(t, 178 - 130 * t / 0.55) * env(t, 0.55, 0.01, 0.2), 0.55)
    render("drone_select", 0.07, lambda t: tone(1250, t) * env(t, 0.07), 0.35)
    render("drone_mark", 0.11, lambda t: (tone(1760, t) if t < 0.05 else tone(2350, t)) * env(t, 0.11), 0.35)
    render("drone_deny", 0.22, lambda t: (tone(196, t) + 0.3 * tone(590, t)) * env(t, 0.22) * (t % 0.11 < 0.08), 0.5)
    render("drone_arm", 0.4, lambda t: tone(500 + 2600 * t * t * 4, t) * env(t, 0.4, 0.02, 0.02), 0.35)
    render("drone_beacon", 0.3, lambda t: tone(2093, t) * env(t, 0.3, 0.002, 0.2), 0.6)
    crackle = Low(0.6)
    render("drone_zap", 0.45, lambda t: (crackle(noise()) * (1 if tone(61, t) + noise() > 0.2 else 0.1)
                                         + 0.4 * tone(120, t)) * env(t, 0.45, 0.002, 0.15), 0.8)
    rumble = Low(0.06)
    render("drone_blast", 1.3, lambda t: (4 * rumble(noise()) + 0.6 * tone(52 * math.exp(-t), t)
                                          + noise() * math.exp(-25 * t)) * math.exp(-3.2 * t), 0.95)
    render("drone_battery", 0.5, lambda t: tone(880, t) * env(t, 0.5) * (t % 0.25 < 0.12), 0.45)
    hiss = Low(0.8)
    render("drone_static", 0.9, lambda t: hiss(noise()) * env(t, 0.9, 0.01, 0.6) * (0.6 + 0.4 * (noise() > 0)), 0.5)
    icons()


# Palettes des icônes d'armes du jeu (mesurées sur ses planches) : foncé, clair. Le jeu
# affiche « idle » dans les listes, « inactive » au survol, « active » pour l'objet choisi ;
# garder ces valeurs exactes lui fait appliquer la même teinte qu'à ses propres icônes.
PALETTES = (("active", (204, 175, 85, 255), (219, 229, 148, 255)),
            ("inactive", (183, 38, 38, 255), (231, 116, 40, 255)),
            ("idle", (26, 89, 108, 255), (49, 139, 153, 255)))
ICON_W, ICON_H = 54, 29


def drone_icon(D, L):
    """Quadricoptère au trait d'un pixel, deux tons, fond transparent."""
    im = Image.new("RGBA", (ICON_W, ICON_H))
    d = ImageDraw.Draw(im)

    def line(*p, c=D): d.line(p, fill=c)
    def poly(p, fill=(0,0,0,0), c=D): d.polygon(p, fill=fill, outline=c)
    def motor(cx, top):
        # pale à deux lames effilées, moyeu et moteur cylindrique
        poly([(cx-8,top),(cx-6,top-1),(cx-2,top),(cx-2,top+1),(cx-6,top+1)], c=L, fill=L)
        poly([(cx+2,top),(cx+6,top-1),(cx+8,top),(cx+6,top+1),(cx+2,top+1)], c=D)
        line((cx-1,top),(cx+1,top),c=L)
        line((cx,top+1),(cx,top+2),c=D)
        d.rectangle((cx-2,top+3,cx+2,top+6), outline=D, fill=(0,0,0,0))
        line((cx-2,top+3),(cx+1,top+3),c=L); line((cx-1,top+4),(cx-1,top+5),c=L)
    # bras arrière puis avant (double trait)
    def arm(a, b):
        line(a, b, c=D); line((a[0],a[1]+2), (b[0],b[1]+2), c=D); line((a[0],a[1]), (b[0],b[1]), c=L)
    arm((16,6),(23,11)); arm((37,6),(30,11))
    motor(14,2); motor(39,2)
    arm((11,14),(20,14)); arm((42,14),(33,14))
    # coque
    poly([(21,11),(24,9),(30,9),(33,11),(35,14),(32,18),(22,18),(19,14)], fill=(0,0,0,0))
    d.polygon([(21,11),(24,9),(30,9),(33,11),(31,12),(23,12)], fill=L)
    line((21,11),(24,9),(30,9),(33,11),c=L)
    line((19,14),(23,12),(31,12),(35,14),c=D)
    d.polygon([(20,15),(23,13),(26,13),(24,17),(22,17)], fill=L)
    line((28,16),(31,16),c=D); line((28,14),(31,14),c=D)
    line((24,10),(29,10),c=D)
    d.rectangle((21,15,22,16), fill=L); d.rectangle((32,15,33,16), fill=D)
    motor(8,10); motor(45,10)
    # nacelle et objectif
    line((25,19),(25,19)); line((29,19),(29,19))
    d.ellipse((23,18,31,26), outline=D, fill=(0,0,0,0))
    d.ellipse((25,20,29,24), outline=L, fill=D)
    d.point((26,21), fill=(0,0,0,0))
    line((23,21),(23,22),c=L); line((24,19),(24,19),c=L)
    # patins
    line((21,19),(17,26),c=D); line((33,19),(37,26),c=D)
    line((22,19),(19,24),c=L)
    line((13,27),(20,27),c=D); line((34,27),(41,27),c=D)
    line((13,26),(16,26),c=L); line((34,26),(36,26),c=L)
    # antenne
    line((28,8),(29,5),c=D); d.point((29,4), fill=L)
    return im


def icons():
    """Trois icônes d'inventaire et l'objet au sol, au format des planches du jeu."""
    step = ICON_W + 2
    sheet = Image.new("RGBA", (3 * step + 24, ICON_H + 2), (0, 0, 0, 0))
    lines = []
    for i, (name, dark, light) in enumerate(PALETTES):
        x = 1 + i * step
        sheet.paste(drone_icon(dark, light), (x, 1))
        lines.append("hud_wep_mod_drone_%s = %d 1 %d %d" % (name, x, ICON_W, ICON_H))
    d = ImageDraw.Draw(sheet)
    x = 3 * step + 1
    world_drone(d, x + 11, 12)
    lines.append("world_mod_drone = %d 1 22 22" % x)
    (ROOT / "textures").mkdir(parents=True, exist_ok=True)
    sheet.save(ROOT / "textures/drone_icons.png")
    (ROOT / "textures/drone_icons.txt").write_text("\n".join(lines) + "\n")


def world_drone(d, cx, cy, arm=8, rotor=4, color=(60, 64, 70, 255)):
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = cx + sx * arm, cy + sy * arm * 0.6
            d.line((cx, cy, x, y), fill=color, width=2)
            d.ellipse((x - rotor, y - rotor * 0.55, x + rotor, y + rotor * 0.55), outline=color)
    d.rectangle((cx - arm * 0.45, cy - arm * 0.3, cx + arm * 0.45, cy + arm * 0.3), fill=color)
    d.point((cx, cy), fill=(128, 214, 140, 255))


if __name__ == "__main__":
    main()
