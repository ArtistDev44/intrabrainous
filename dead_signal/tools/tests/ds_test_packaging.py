#!/usr/bin/env python3
"""Tests Python ds_ — droit de publier : origine de chaque ressource livrée
(tools/provenance.py), noms d'archives, exclusions de l'archive sources.

Usage : python3 ds_test_packaging.py   (depuis tools/tests)
"""
import hashlib
import sys
import tempfile
import unittest
from unittest import mock
from pathlib import Path

TOOLS = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(TOOLS))
import provenance  # noqa: E402
import verify_integration as vi  # noqa: E402

def _sha256(path):
    h = hashlib.sha256()
    h.update(Path(path).read_bytes())
    return h.hexdigest()


class TestProvenance(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.mod = Path(self.dir.name)
        (self.mod / 'files').mkdir()
        for name in ('a.png', 'b.ogg', 'code.lua'):
            (self.mod / 'files' / name).write_bytes(name.encode())
        self.manifest(('ORIGINAL', 'a.png'), ('CC0', 'b.ogg'))

    def manifest(self, *lines):
        (self.mod / 'ASSET_PROVENANCE.txt').write_text('# c\n' + ''.join(
            '%s %s files/%s | essai\n' % (status, _sha256(self.mod / 'files' / name), name)
            for status, name in lines), encoding='utf-8')

    def bad(self):
        return [name for name, _ in provenance.blockers(str(self.mod))]

    def test_tout_declare_libre(self):
        self.assertEqual(self.bad(), [])

    def test_refus_par_defaut(self):
        (self.mod / 'ASSET_PROVENANCE.txt').unlink()
        self.assertEqual(self.bad(), ['files/a.png', 'files/b.ogg'])

    def test_fichier_non_declare_modifie_ou_derive(self):
        (self.mod / 'files' / 'c.gdsmap').write_bytes(b'x')
        (self.mod / 'files' / 'b.ogg').write_bytes(b'autre')
        self.assertEqual(self.bad(), ['files/b.ogg', 'files/c.gdsmap'])
        for status in ('DERIVED_GAME', 'DERIVED_WORKSHOP', 'UNKNOWN', 'nimporte'):
            self.manifest((status, 'a.png'), ('CC0', 'b.ogg'), ('ORIGINAL', 'c.gdsmap'))
            self.assertEqual(self.bad(), ['files/a.png'], status)

    def test_exception_limitee_a_l_image_approuvee(self):
        """Une image du jeu ne passe que si elle est nommée ET si son empreinte est celle approuvée."""
        preview = self.mod / 'preview.png'
        def declare(content, name='preview.png', status='DERIVED_GAME'):
            (self.mod / name).write_bytes(content)
            self.manifest(('ORIGINAL', 'a.png'), ('CC0', 'b.ogg'))
            with open(self.mod / 'ASSET_PROVENANCE.txt', 'a', encoding='utf-8') as f:
                f.write('%s %s %s | essai\n' % (status, _sha256(self.mod / name), name))
        declare(b'approuvee')
        self.assertEqual(self.bad(), ['preview.png'])
        with mock.patch.dict(provenance.EXCEPTIONS, {'preview.png': _sha256(preview)}):
            self.assertEqual(self.bad(), [])
            declare(b'approuvee', status='UNKNOWN')
            self.assertEqual(self.bad(), ['preview.png'])
            declare(b'autre image')
            self.assertEqual(self.bad(), ['preview.png'])
            preview.unlink()
            declare(b'approuvee', 'files/a.png')
            self.assertIn('files/a.png', self.bad())

    def test_depot_a_jour(self):
        """Tout fichier livré est déclaré avec son empreinte actuelle."""
        self.assertEqual([b for b in provenance.blockers() if ' : ' not in b[1]], [])


class TestExpectedModZipName(unittest.TestCase):
    def test_original_standard_name(self):
        self.assertEqual(vi.expected_mod_zip_name('1.2.3', 'ORIGINAL'),
                         'dead_signal_mod_1.2.3.zip')

    def test_derived_local_only(self):
        self.assertEqual(vi.expected_mod_zip_name('1.2.3', 'DERIVED_WORKSHOP'),
                         'dead_signal_mod_LOCAL-ONLY_1.2.3.zip')

    def test_unknown_and_empty_local_only(self):
        for status in ('UNKNOWN', '', 'quelconque'):
            self.assertEqual(vi.expected_mod_zip_name('0.7.0', status),
                             'dead_signal_mod_LOCAL-ONLY_0.7.0.zip')


class TestForbiddenSourcesEntries(unittest.TestCase):
    def test_gdsmap_forbidden(self):
        names = ['dead_signal/files/maps/quarantine.gdsmap']
        self.assertEqual(vi.find_forbidden_sources_entries(names), names)

    def test_workshop_source_map_forbidden(self):
        names = ['_reference/base_map.gdsmap']
        self.assertEqual(vi.find_forbidden_sources_entries(names), names)

    def test_root_recon_forbidden_but_mod_recon_allowed(self):
        self.assertEqual(vi.find_forbidden_sources_entries(['RECON.md']), ['RECON.md'])
        self.assertEqual(vi.find_forbidden_sources_entries(['dead_signal/RECON.md']), [])

    def test_dev_tools_forbidden(self):
        self.assertEqual(vi.find_forbidden_sources_entries(names), names)

    def test_clean_list(self):
        names = ['dead_signal/files/main.lua',
                 'dead_signal/files/scripts/config.lua',
                 'dead_signal/ASSET_PROVENANCE.txt',
                 'dead_signal/RECON.md',
                 'dead_signal/preview.png']
        self.assertEqual(vi.find_forbidden_sources_entries(names), [])


if __name__ == '__main__':
    unittest.main(verbosity=2)
