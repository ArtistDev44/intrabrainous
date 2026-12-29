#!/usr/bin/env python3
"""Le verre du masque s'entend par-dessus le combat : la force réelle de chaque son.

test_gasmask_glass.lua joue des coups sur le chemin réel et dit quels sons partent à la même
image, et à quel volume. Ici, on décode les fichiers livrés et on mesure ce qui sort, entre 4 et
8 kHz : c'est là que vit le verre, et là qu'un autre bruit le couvre. Aucun son n'est joué.
"""
import os
import shutil
import subprocess
import unittest

import numpy as np

ICI = os.path.dirname(os.path.abspath(__file__))
MOD = os.path.normpath(os.path.join(ICI, "..", ".."))
SONS = os.path.join(MOD, "files", "sounds")
LUAJIT = os.environ.get("LJ") or os.environ.get("LUAJIT") or os.path.join(MOD, "..", "_reference", "luajit-src", "src", "luajit")
# Sons du jeu, mesurés de la même façon au volume de leur définition (game/sounds/weapons/melee.lua, p320.lua) :
CHOC = -28.2   # dB : melee_hit_elbow, le coup reçu, à chaque frappe
TIR = -19.0    # dB : p320_fire, le pistolet du joueur
SR = 44100


def db(v):
    return 20 * np.log10(max(v, 1e-9))


def puissance(*niveaux):
    return 10 * np.log10(sum(10 ** (n / 10) for n in niveaux))


class Mesures:
    def __init__(self):
        self.cache = {}

    def lire(self, nom):
        dossier = "player" if nom.startswith("ds_mask_") else "zombies"
        brut = subprocess.run(["ffmpeg", "-v", "error", "-i", os.path.join(SONS, dossier, nom + ".ogg"),
                               "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"], capture_output=True, check=True).stdout
        x = np.frombuffer(brut, np.float32).astype(float)
        return np.pad(x, (0, max(0, int(0.3 * SR) - len(x))))

    def __call__(self, nom, volume=1.0):
        """(plus fortes 50 ms entre 4 et 8 kHz, 300 premières ms toutes fréquences), en dB."""
        if nom not in self.cache:
            x = self.lire(nom)
            f = np.fft.rfftfreq(len(x), 1 / SR)
            y = np.fft.irfft(np.fft.rfft(x) * ((f >= 4000) & (f < 8000)), len(x))
            somme, w = np.concatenate([[0], np.cumsum(y * y)]), int(0.05 * SR)
            self.cache[nom] = (np.sqrt(((somme[w:] - somme[:-w]) / w).max()), np.sqrt(np.mean(x[:int(0.3 * SR)] ** 2)),
                               np.abs(x).max())
        vif, debut, _ = self.cache[nom]
        return db(vif * volume), db(debut * volume)


@unittest.skipUnless(os.path.exists(LUAJIT) and shutil.which("ffmpeg"), "luajit local ou ffmpeg absent")
class VerreAudible(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        sortie = subprocess.run([LUAJIT, "test_gasmask_glass.lua", "releve"], cwd=ICI, capture_output=True, text=True).stdout
        cls.mesure, cls.cris, cls.images = Mesures(), {}, []
        for ligne in sortie.splitlines():
            mots = ligne.split()
            if mots[:1] == ["CRI"]:
                cls.cris[mots[1]] = float(mots[2])
            elif mots[:1] == ["SON"]:
                if "crack" in mots[3] or "shatter" in mots[3]:  # le verre d'abord : une image de plus
                    cls.images.append((mots[1], {}))
                cls.images[-1][1][mots[3]] = float(mots[4])
        cls.verres = {}
        for _, sons in cls.images:
            for nom, volume in sons.items():
                if "crack" in nom or "shatter" in nom:
                    cls.verres[nom] = min(volume, cls.verres.get(nom, 9))

    def test_tous_les_bruits_de_verre_sont_passes(self):
        self.assertEqual(len(self.verres), 8, sorted(self.verres))
        self.assertGreaterEqual(len(self.cris), 3)

    def test_par_dessus_le_coup_le_cri_et_les_autres_sons_du_masque(self):
        cri = max(self.mesure(nom, volume)[0] for nom, volume in self.cris.items())
        for scene, sons in self.images:
            verre = [n for n in sons if "crack" in n or "shatter" in n]
            for nom in verre:
                reste = puissance(CHOC, cri, *(self.mesure(n, v)[0] for n, v in sons.items() if n not in verre))
                fort = self.mesure(nom, sons[nom])[0]
                self.assertGreaterEqual(fort, reste + 6, "%s : %s à %.1f dB, le reste à %.1f dB" % (scene, nom, fort, reste))

    def test_par_dessus_un_tir(self):
        for nom, volume in self.verres.items():
            self.assertGreater(self.mesure(nom, volume)[0], TIR, nom)

    def test_de_plus_en_plus_lourd(self):
        force = lambda mot: [self.mesure(n, v)[1] for n, v in self.verres.items() if mot in n]
        paliers = [force(m) for m in ("light", "heavy", "severe", "shatter")]
        for avant, apres in zip(paliers, paliers[1:]):
            self.assertGreaterEqual(min(apres), max(avant) + 0.5, paliers)

    def test_attaque_franche_et_sans_saturation(self):
        for nom in self.verres:
            x = self.mesure.lire(nom)
            self.assertLess(np.abs(x).max(), 1.0, nom)
            debut = int(np.argmax(np.abs(x) > 0.1 * np.abs(x).max()))
            self.assertLess(debut / SR, 0.012, nom)
            coup = db(np.sqrt(np.mean(x[debut:debut + 1323] ** 2)))
            if "shatter" not in nom:  # un claquement, pas un souffle
                self.assertGreater(coup - db(np.sqrt(np.mean(x[debut + 3528:debut + 6615] ** 2))), 5, nom)


if __name__ == "__main__":
    unittest.main()
