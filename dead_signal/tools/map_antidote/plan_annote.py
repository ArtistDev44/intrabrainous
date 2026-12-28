"""Plan annote de la carte ANTIDOTE : trajet calcule sur la grille, cartes d'acces, ennemis.
usage : python3 plan_annote.py <dossier de sortie>   (demande _reference/ et les images du jeu)
points rouges : infectes ; carres verts : corps avec du materiel ; pointilles : le chemin suivi par la fleche"""
import os, sys
sys.dont_write_bytecode = True
from PIL import Image, ImageDraw, ImageFont
import render_map as R, carte_antidote as K, audit as A

S, DEP = 8, (16.2, 157.2)
CLES = ("acces", "technique", "labo", "evacuation")
POINTS = [(16.2, 157.2, "1", "Cabane en forêt : Steve est mordu", "g"), (113, 158, "2", "Barrage : on traverse le supermarché", "o"), (200, 101, "3", "Pont : dernier poste de l'armée", "o"), (106, 53.4, "4", "Baraquement : carte du bunker", "j"), (71, 40.4, "5", "Contrôle : carte technique", "j"),
          (82.8, 95.2, "6", "Atelier : carte du labo", "j"), (8.3, 9.2, "7", "Laboratoire : l'antidote", "j"), (10.5, 112, "8", "Tunnel de retour vers Steve", "g")]
COUL = {"g": (90, 170, 255), "j": (255, 205, 70), "o": (255, 150, 60), "m": (120, 220, 120)}


def main(sortie):
    m = R.load_gdsmap(os.path.join(K.RACINE, "dead_signal", "files", "maps", "antidote.gdsmap")); jour = R.render(m, R.registre(), None, False).convert("RGB"); nuit = R.eclairer(jour.convert("RGBA"), m).convert("RGB")
    petit = lambda im: im.resize((im.width // 2, im.height // 2), Image.BOX)
    petit(jour).save(os.path.join(sortie, "carte_jour.png")); petit(nuit).save(os.path.join(sortie, "carte_eclairage_du_jeu.png"))
    im = Image.blend(petit(jour), Image.new("RGB", (jour.width // 2, jour.height // 2)), .35); d = ImageDraw.Draw(im); police = lambda t: ImageFont.truetype("DejaVuSans-Bold.ttf", t)
    for g in m["npcs"]:
        if g["class"] != "goon": continue
        for e in g["data"]:
            x, y = e["x"] / 2, e["y"] / 2; r = 7 if K.C.categories[e["id"]] == "tank" else 4; d.ellipse((x - r, y - r, x + r, y + r), fill=(235, 60, 50), outline=(40, 0, 0))
    for x, y, _ in K.C.morts: d.rectangle((x * S - 5, y * S - 5, x * S + 5, y * S + 5), fill=COUL["m"], outline=(0, 40, 0))       # un corps et son materiel
    for nom, p in A.trajet(A.Terrain(K.C), K.C):
        c = "g" if nom.startswith("retour") else "o"; pts = [(x * S, y * S) for x, y in p[::2]]
        for k in range(0, len(pts) - 4, 7): d.line(pts[k:k + 5], fill=COUL[c], width=4, joint="curve")
    for x, y, n, t, c in POINTS:
        x, y = x * S, y * S; d.ellipse((x - 17, y - 17, x + 17, y + 17), fill=COUL[c], outline=(0, 0, 0), width=3); d.text((x, y), n, fill=(0, 0, 0), font=police(22), anchor="mm")
        l = d.textlength(t, font=police(19)); tx = x + 26 if x + 42 + l < im.width else x - 26 - l; d.rectangle((tx - 6, y - 15, tx + l + 6, y + 15), fill=(12, 14, 18)); d.text((tx, y), t, fill=COUL[c], font=police(19), anchor="lm")
    im.save(os.path.join(sortie, "carte_annotee.png")); print("ecrit dans", sortie)


if __name__ == "__main__": main(sys.argv[1])
