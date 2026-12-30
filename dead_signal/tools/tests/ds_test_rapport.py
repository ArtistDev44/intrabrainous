#!/usr/bin/env python3
"""Tests Python ds_ — tools/rapport.py : lecture des parties et des plantages.

Usage : python3 ds_test_rapport.py   (depuis tools/tests)
"""
import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import rapport  # noqa: E402

SETTINGS = """// texte du jeu
// dead_signal.r1_info<undefined>

autre.volume=0.35
dead_signal.dernier=12
dead_signal.r2_info=partie:12; version:0.7.1; carte:iv2_map6; mutators:zombie+waves; duree:312; vague:4; fin:mort; cause:sprinter; tues:37; ecriture:0.4
dead_signal.r2_fps=0-9:59.8/22/200; 30+:41.2/80/12
dead_signal.r2_mod=0-9:0.4; 30+:7.9
dead_signal.r2_perf1=maj jeu 1.0 ; mod 2.0
dead_signal.r2_mem=type:images; debut:120; fin:130; max:150
dead_signal.r2_e01=2x ERREUR update: x.lua:12: nil
dead_signal.r2_sauts=total:2
dead_signal.r2_s01=saut 36 px en 3 images; normal; etat:alert; action:sonne>contact; a:41 s; image:9 ms
dead_signal.r2_s02=apparu 0 px en 1 images; sprinter; etat:alert; action:naissance; a:60 s; image:9 ms
dead_signal.r2_b01=probleme | Tank seul | vague 4, 12 zombies
dead_signal.r1_info=partie:11; carte:quarantine; duree:59; fin:en cours
dead_signal.r3_info=n'importe quoi
dead_signal.r4_info=partie:abc
dead_signal.r5_fps=0-9:50/20/3
"""


class TestRapport(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.prefix = Path(temporary.name)
        self.folder = self.prefix / 'drive_c/users/steamuser/AppData/Roaming/intravenous2'
        (self.folder / 'crashlogs').mkdir(parents=True)

    def run_tool(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = rapport.main(['--dossier', str(self.prefix), *args])
        return code, out.getvalue(), err.getvalue()

    def test_parties_en_clair(self):
        settings = self.folder / 'mod_settings.cfg'
        settings.write_text(SETTINGS, encoding='utf-8')
        code, out, _ = self.run_tool()
        self.assertEqual(code, 0)
        for text in ('Partie 12 — carte iv2_map6, mod 0.7.1', 'modificateurs : zombie, waves',
                     'durée : 5 min 12 s ; vague : 4 ; zombies tués : 37', 'fin : mort (coureur)',
                     '30+ zombies : 41 images/s en moyenne, pire image 80 ms (12 s mesurées)',
                     'dont 7.9 ms par image dans le mod', 'sonde : maj jeu 1.0 ; mod 2.0',
                     'mémoire des images : 120 Mo au début, 130 à la fin, 150 au plus',
                     '2x ERREUR update: x.lua:12: nil', 'PROBLÈME  Tank seul (vague 4, 12 zombies)',
                     'Partie 11 — carte quarantine', 'le jeu s\'est arrêté net', 'fautes du mod : aucune',
                     'infectés déplacés d\'un coup à l\'écran : 2\n    saut 36 px en 3 images; normal'):
            self.assertIn(text, out)
        self.assertLess(out.index('Partie 11'), out.index('Partie 12'))
        self.assertEqual(out.count('infectés déplacés'), 1, 'ancienne version : rien n\'est dit')
        self.assertEqual(out.count('Partie '), 2, 'les parties abîmées sont ignorées')
        self.assertEqual(settings.read_text(encoding='utf-8'), SETTINGS, 'lecture seule')
        self.assertNotIn('Partie 11', self.run_tool('-n', '1')[1])

    def test_plantages_et_fichier_abime(self):
        (self.folder / 'mod_settings.cfg').write_bytes(b'\xff\xfe\x00dead_signal.r1_info=\xff\n=\n')
        for day in range(1, 6):
            (self.folder / 'crashlogs' / ('2026-12-0%d 10-00-00.txt' % day)).write_text(
                'Error\n\nGAME VERSION: 1\nmap: iv2_map%d\n\nTraceback\n\nx.lua:1: in function' % day)
        code, out, _ = self.run_tool('-p', '2')
        self.assertEqual(code, 0)
        self.assertIn('Aucune partie enregistrée', out)
        self.assertIn('5 rapport(s) de plantage', out)
        self.assertIn('map: iv2_map5', out)
        self.assertNotIn('map: iv2_map3', out)

    def test_dossier_absent(self):
        code, _, err = self.run_tool('--dossier', str(self.prefix / 'nulle_part'))
        self.assertEqual(code, 1)
        self.assertIn('ERREUR', err)


if __name__ == '__main__':
    unittest.main()
