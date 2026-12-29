#!/usr/bin/env python3
"""Le verre du masque s'entend par-dessus le combat : la force réelle de chaque coup.

test_gasmask_glass.lua joue des coups sur le chemin réel et dit quels sons partent à la même
image, à quel volume et à quelle hauteur. Ici, on mélange les vrais fichiers (ceux du mod et, lus sur
place, ceux du jeu) et on compare deux forces telles que l'oreille les reçoit (pondération K,
400 ms les plus fortes) : le verre d'un côté, tout le reste de l'autre. Une bande étroite ne suffit
pas : le verre y dominait alors qu'un cri le couvrait. Aucun son n'est joué.
"""
import os
import shutil
import subprocess
import unittest

import numpy as np

ICI = os.path.dirname(os.path.abspath(__file__))
MOD = os.path.normpath(os.path.join(ICI, "..", ".."))
JEU = os.path.join(MOD, "..", "_reference", "game_extracted")
LUAJIT = os.environ.get("LJ") or os.environ.get("LUAJIT") or os.path.join(MOD, "..", "_reference", "luajit-src", "src", "luajit")
VITRE = os.path.join(JEU, "sounds", "impact", "window1.ogg")
# Sons du jeu, au volume de leur définition (game/sounds/weapons/melee.lua, p320.lua)
CHOC = ("sounds/weapons/melee/melee_hit_punch1.ogg", 0.3)  # le coup reçu
TIR = ("sounds/weapons/p320/fire.ogg", 0.6)                # le pistolet du joueur
SR = 48000


def decoder(chemin):
    brut = subprocess.run(["ffmpeg", "-v", "error", "-i", chemin, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"],
                          capture_output=True, check=True).stdout
    return np.frombuffer(brut, np.float32).astype(float)


def force(x, ms=400):
    """dB : les `ms` les plus fortes, pondérées comme l'oreille (UIT-R BS.1770)."""
    n, w = len(x), int(SR * ms / 1000)
    z = np.exp(-2j * np.pi * np.fft.rfftfreq(2 * n, 1 / SR) / SR)
    haut = (1.53512485958697 - 2.69169618940638 * z + 1.19839281085285 * z * z) / (1 - 1.69065929318241 * z + 0.73248077421585 * z * z)
    bas = (1 - 2 * z + z * z) / (1 - 1.99004745483398 * z + 0.99007225036621 * z * z)
    y = np.pad(np.fft.irfft(np.fft.rfft(x, 2 * n) * haut * bas, 2 * n)[:n], (0, w))
    somme = np.concatenate([[0], np.cumsum(y * y)])
    return -0.691 + 10 * np.log10(max(((somme[w:] - somme[:-w]) / w).max(), 1e-12))


def palier(verre):
    return next(volume for chemin, volume, _ in verre if "glass_break" in chemin)


@unittest.skipUnless(os.path.exists(LUAJIT) and shutil.which("ffmpeg") and os.path.exists(VITRE),
                     "luajit local, ffmpeg ou sons du jeu absents")
class VerreAudible(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sons, cls.cris, cls.images = {}, [], []
        sortie = subprocess.run([LUAJIT, "test_gasmask_glass.lua", "releve"], cwd=ICI, capture_output=True, text=True).stdout
        for ligne in sortie.splitlines():
            mots = ligne.split()
            if mots[:1] == ["CRI"]:
                cls.cris.append((mots[3], float(mots[2]), 1.0))
            elif mots[:1] == ["SON"]:
                cle = (mots[1], mots[2])
                if "vitre" in mots[3]:  # la vitre ouvre une image de plus
                    cls.images.append((cle, [], []))
                verre = "vitre" in mots[3] or "bris" in mots[3]
                cls.images[-1][1 if verre else 2].append((mots[6], float(mots[4]), float(mots[5])))
        # le palier d'un coup : le volume de son grand bris
        cls.paliers = sorted({palier(verre) for _, verre, _ in cls.images})

    def signal(self, chemin):
        if chemin not in self.sons:
            du_mod = chemin.startswith("mod/")  # setModDirectory('mod')
            self.sons[chemin] = decoder(os.path.join(MOD, "files", chemin[4:]) if du_mod else os.path.join(JEU, chemin))
        return self.sons[chemin]

    def melange(self, *sons):
        pistes = []
        for chemin, volume, hauteur in sons:
            x = self.signal(chemin)
            pistes.append(np.interp(np.arange(int(len(x) / hauteur)) * hauteur, np.arange(len(x)), x) * volume)
        return sum(np.pad(p, (0, max(map(len, pistes)) - len(p))) for p in pistes)

    def test_les_quatre_paliers_sont_passes(self):
        self.assertEqual(len(self.paliers), 4, self.paliers)
        self.assertGreaterEqual(len(self.cris), 3)

    def test_par_dessus_le_cri_le_choc_et_les_sons_du_masque(self):
        cri = max(self.cris, key=lambda c: force(self.melange(c)))
        for scene, verre, reste in self.images:
            fort = force(self.melange(*verre))
            calme = force(self.melange(cri, CHOC + (1.0,), *reste))
            self.assertGreaterEqual(fort, calme + 5, "%s : verre %.1f dB, le reste %.1f dB" % (scene, fort, calme))

    def test_meme_en_tirant(self):
        cri = max(self.cris, key=lambda c: force(self.melange(c)))
        for scene, verre, _ in self.images:
            fort = force(self.melange(*verre))
            combat = force(self.melange(cri, CHOC + (1.0,), TIR + (1.0,)))
            self.assertGreater(fort, combat, "%s : verre %.1f dB, combat %.1f dB" % (scene, fort, combat))

    def test_de_plus_en_plus_lourd(self):
        rangs = [[force(self.melange(*verre)) for _, verre, _ in self.images if palier(verre) == p]
                 for p in self.paliers]
        for avant, apres in zip(rangs, rangs[1:]):
            self.assertGreaterEqual(min(apres), max(avant) + 0.5, rangs)

    def test_le_timbre_d_une_vitre(self):
        """Des éclats qui durent et un corps dans les médiums, pas un simple claquement."""
        for scene, verre, _ in self.images:
            x = self.melange(*verre)
            f, p = np.fft.rfftfreq(len(x), 1 / SR), np.abs(np.fft.rfft(x)) ** 2
            self.assertGreater(p[(f >= 500) & (f < 2000)].sum() / p.sum(), 0.08, scene)
            aigu = np.fft.irfft(np.fft.rfft(x) * (f >= 2000), len(x)) ** 2
            self.assertGreater(np.searchsorted(np.cumsum(aigu) / aigu.sum(), 0.9) / SR, 0.25, scene)

    def test_la_synthese_de_secours_reste_franche(self):
        dossier = os.path.join(MOD, "files", "sounds", "player")
        noms = [n for n in sorted(os.listdir(dossier)) if "crack" in n or "shatter" in n]
        self.assertEqual(len(noms), 8)
        for nom in noms:
            x = decoder(os.path.join(dossier, nom))
            debut = int(np.argmax(np.abs(x) > 0.1 * np.abs(x).max()))
            self.assertLess(debut / SR, 0.012, nom)


if __name__ == "__main__":
    unittest.main()
