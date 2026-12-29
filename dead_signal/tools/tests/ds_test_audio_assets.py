#!/usr/bin/env python3
"""Tests Python ds_ — assets audio zombie DEAD SIGNAL (spatialisation 3D).

Vérifications objectives sur files/sounds/zombies/*.ogg :
- mono (1 canal) : le moteur ne positionne en 3D (soundObj:setPosition,
  panning OpenAL) que les sources mono — engine/sound_container.lua:47 pose
  noPosAdjustSpatial = (canaux > 1) et :394 saute setPosition dans ce cas ;
- décodage ffmpeg complet sans erreur et peak <= 0 dBFS (pas de clipping) ;
- durée dans ]0,1 ; 8[ s (one-shots de voix, pas, cris de mort) ;
- chaque variante déclarée dans audio_director.voiceVariants possède son
  fichier (convention nom -> sounds/zombies/<nom>.ogg) ;
- chaque définition zombie de registerAll référence un fichier existant.

Usage : python3 ds_test_audio_assets.py   (depuis tools/tests)
Prérequis : ffmpeg, ffprobe.
"""
import json
import re
import subprocess
import unittest
from pathlib import Path

FILES = Path(__file__).resolve().parent.parent.parent / 'files'
ZOMBIES = FILES / 'sounds' / 'zombies'
AUDIO_DIRECTOR = FILES / 'scripts' / 'audio_director.lua'

PEAK_RE = re.compile(r"Peak level dB:\s*(-?[0-9.]+)")
VOICE_VARIANTS_RE = re.compile(r"audio_director\.voiceVariants\s*=\s*\{(.*?)\n\}", re.S)
MEMBER_RE = re.compile(r"'(ds_[a-z0-9_]+)'")
DEF_RE = re.compile(r"\{ '(ds_[a-z0-9_]+)',\s*S \.\. 'zombies/([A-Za-z0-9_.-]+\.ogg)'")


def probe(path):
    proc = subprocess.run(
        ['ffprobe', '-v', 'error', '-select_streams', 'a:0',
         '-show_entries', 'stream=channels,sample_rate:format=duration',
         '-of', 'json', str(path)],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if proc.returncode != 0:
        raise AssertionError(f'{path.name}: ffprobe — {proc.stderr.decode()[-300:]}')
    data = json.loads(proc.stdout)
    stream = data['streams'][0]
    return stream['channels'], int(stream['sample_rate']), float(data['format']['duration'])


def peak_db(path):
    proc = subprocess.run(
        ['ffmpeg', '-hide_banner', '-nostdin', '-i', str(path),
         '-af', 'astats', '-f', 'null', '-'],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if proc.returncode != 0:
        raise AssertionError(f'{path.name}: décodage — {proc.stderr.decode()[-300:]}')
    values = [float(v) for v in PEAK_RE.findall(proc.stderr.decode('utf-8', errors='replace'))]
    if not values:
        raise AssertionError(f'{path.name}: peak astats absent')
    return max(values)


class TestZombieAudioAssets(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.files = sorted(ZOMBIES.glob('*.ogg'))
        assert cls.files, 'aucun OGG zombie trouvé'

    def test_mono_pour_la_3d_moteur(self):
        for path in self.files:
            with self.subTest(fichier=path.name):
                channels, _, _ = probe(path)
                self.assertEqual(
                    channels, 1,
                    f'{path.name}: {channels} canaux — mono requis pour la 3D '
                    '(sound_container.lua:47/394, noPosAdjustSpatial)')

    def test_decodage_peak_et_duree(self):
        for path in self.files:
            with self.subTest(fichier=path.name):
                peak = peak_db(path)
                self.assertLessEqual(peak, 0.0, f'{path.name}: peak {peak:.2f} dBFS > 0')
                _, sample_rate, duration = probe(path)
                self.assertEqual(sample_rate, 44100, f'{path.name}: {sample_rate} Hz')
                self.assertGreater(duration, 0.1, f'{path.name}: durée {duration}s')
                self.assertLess(duration, 8.0, f'{path.name}: durée {duration}s')

    def test_meche_de_l_explosif_dure_toute_la_preparation(self):
        for key, name in (('fuseTime', 'ds_exploder_fuse'), ('shotFuse', 'ds_exploder_shot')):
            with self.subTest(son=name):
                self.check_fuse(key, ZOMBIES / f'{name}.ogg')

    def check_fuse(self, key, path):
        text = (FILES / 'scripts' / 'config.lua').read_text(encoding='utf-8')
        fuse = float(re.search(key + r' = ([0-9.]+)', text).group(1))
        self.assertAlmostEqual(probe(path)[2], fuse, delta=0.05)
        raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', str(path), '-f', 's16le', '-ac', '1',
                              '-ar', '8000', '-'], capture_output=True, check=True).stdout
        samples = memoryview(raw).cast('h')
        part = len(samples) // 6
        power = [sum(v * v for v in samples[i * part:(i + 1) * part]) / part for i in range(6)]
        self.assertGreater(min(power), max(power) / 100, 'ni blanc ni départ inaudible')
        self.assertEqual(max(power), power[-1], 'il finit au plus fort')

    def test_variantes_voiceVariants_ont_leur_fichier(self):
        text = AUDIO_DIRECTOR.read_text(encoding='utf-8')
        block = VOICE_VARIANTS_RE.search(text)
        self.assertIsNotNone(block, 'voiceVariants introuvable dans audio_director.lua')
        members = set(MEMBER_RE.findall(block.group(1)))
        self.assertGreaterEqual(len(members), 18,
            f'{len(members)} variantes déclarées, 18 attendues')
        defs = dict(DEF_RE.findall(text))
        for name in sorted(members):
            with self.subTest(variante=name):
                self.assertIn(name, defs, f'{name}: son jamais enregistré')
                self.assertTrue((ZOMBIES / defs[name]).is_file(),
                    f'{name}: fichier sounds/zombies/{defs[name]} absent')

    def test_chaque_def_zombie_reference_un_fichier_existant(self):
        text = AUDIO_DIRECTOR.read_text(encoding='utf-8')
        defs = DEF_RE.findall(text)
        self.assertGreaterEqual(len(defs), 30,
            f'{len(defs)} définitions zombie trouvées, 31 attendues')
        for name, filename in defs:
            with self.subTest(son=name):
                self.assertTrue((ZOMBIES / filename).is_file(),
                    f'{name}: {filename} absent de files/sounds/zombies/')
                # Le cracheur a ses propres grognements ; sa mort et son crachat
                # rejouent des sons existants à une autre hauteur.
                if 'spit' in name and 'spit' not in filename:
                    continue
                self.assertEqual(f'{name}.ogg', filename,
                    f'{name}: convention nom/fichier rompue ({filename})')


if __name__ == '__main__':
    unittest.main()
