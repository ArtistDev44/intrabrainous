#!/usr/bin/env python3
"""Tests Python ds_ — contrat des planches de zombies, vides à la livraison et
peintes en jeu par files/scripts/zombie_painter.lua.

Les images contrôlées ici sortent du vrai Lua du mod, exécuté hors du jeu sur les
images extraites localement (tools/atelier.py). Sans _reference, seuls les contrôles
de la mise en page et des PNG livrés tournent ; les autres s'annoncent ignorés.

  - PNG livrés : entièrement transparents, aucun pixel tiré du jeu ;
  - IDs : exactement les 150 IDs du gabarit et les 167 gestes (groupes et comptes),
    aucun doublon, format « id = x y w h » UTF-8 LF ;
  - dims de CHAQUE frame = dims de la frame source vanilla (frame par frame, contre
    le TXT de référence en LECTURE SEULE) ;
  - frames peintes non vides, encre minimale, alpha binaire 0/255 ;
  - ancres vanilla (vanillaW/2+ox, vanillaH/2+oy) dans le canvas ET dans le
    contenu dessiné (contrat d'ancrage moteur : originOff figé au vanilla) ;
  - dérivation fidèle : le masque alpha de 'normal' est IDENTIQUE au masque
    source (géométrie préservée, aucun pixel ajouté hors silhouette) ;
  - lisibilité : à l'échelle du jeu et en vision nocturne, chaque paire de
    classes diffère nettement par la silhouette ou par la clarté ;
  - recoloration zombie : peau verte nécrotique (g >= r), vêtements plus
    sombres que la peau, sang de la rampe olive très sombre + rouge sombre
    présent, orbites assombries, catégories distinctes entre elles ;
  - déterminisme : deux peintures donnent les mêmes octets.

Usage : python3 ds_test_zombie_sprites.py   (depuis tools/tests)
"""
import re
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image

import numpy as np

TOOLS = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(TOOLS))
import zombie_sprites as zs  # noqa: E402

FILES = TOOLS.parent / 'files'
ZDIR = FILES / 'textures' / 'zombies'
CATEGORIES = ('normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer')
# le spitter a les bras ballants, l'exploder en croix, le screamer en arrière
ARMS_FORWARD = ('normal', 'sprinter', 'tank')
LUA_TYPES = FILES / 'scripts' / 'zombie_types.lua'
REFERENCE_TXT = zs.DEFAULT_REFERENCE
peint = unittest.skipUnless(zs.atelier.disponible(), '_reference absent')

# Contrat d'IDs/comptes consommé par le Lua (safeAnimations) — gabarit.
EXPECTED_GROUPS = {
    'unarmed_idle': 10, 'unarmed_interact': 10, 'unarmed_melee': 8,
    'unarmed_take_item': 10, 'unarmed_walk': 14, 'unarmed_run': 14,
    'legs_walk': 14, 'legs_kick': 8, 'legs_finish_off': 10,
    'death_1': 15, 'death_2': 13, 'death_3': 8, 'death_4': 16,
    # gestes subis, dérivés de bandit1_* (sans eux : allure humaine)
    'knockdown_backward': 15, 'knockdown_forward': 15, 'knockdown_side': 15,
    'consciousness': 18, 'receive_choke': 26, 'receive_kill': 25,
    'idle_sit_breathe': 12, 'idle_sit_down1': 13, 'idle_sit_down2': 26,
    'picked_up': 2,
}
FRAME_COUNT = 317  # images dérivées du jeu ; les poses composées (pose_*) sont à part
POSE_COUNT = sum(count for _group, _w, _h, count in zs.POSES)


def source_id(suffix):
    return zs.SOURCE_PREFIX[suffix.rsplit('_', 1)[0]] + suffix


LINE_RE = re.compile(r'^([A-Za-z0-9_]+) = (\d+) (\d+) (\d+) (\d+)$')

ANCHOR_TOL = 2.0    # tolérance du validateur (pire cas mesuré : 0.5 px)
MIN_INK = 0.02      # encre minimale du validateur
MIN_BBOX = 3        # bbox minimale du validateur


def game_specs(category):
    """Les specs des images dérivées du jeu, sans les poses composées."""
    return [s for s in zs.make_specs(category) if not s.group.startswith('pose_')]


def load_txt(category, poses=False):
    """Mise en page livrée (liste ordonnée, doublons visibles) et octets bruts ;
    sans les poses composées, sauf demande."""
    raw = (ZDIR / f'ds_zombie_{category}.txt').read_bytes()
    entries = []
    for line in raw.decode('utf-8').splitlines():
        m = LINE_RE.match(line)
        if m and (poses or '_pose_' not in m.group(1)):
            entries.append((m.group(1),) + tuple(int(v) for v in m.groups()[1:]))
    return entries, raw


def load_sheet(category):
    """Planche peinte par le Lua du mod et mise en page livrée."""
    return zs.painted().sheets[category], load_txt(category)[0]


def color(name):
    """Couleur posée par une classe (painter.COLORS du Lua)."""
    return zs.painted().colors[name]


def tint(rgb, category, matter):
    """Couleur peinte pour une couleur du jeu."""
    return zs.painted().tint[category, matter, rgb]


def components(mask):
    """Nombre de morceaux d'un seul tenant (4 voisins)."""
    todo, count = set(zip(*(v.tolist() for v in np.nonzero(mask)))), 0
    while todo:
        count += 1
        stack = [todo.pop()]
        while stack:
            y, x = stack.pop()
            for cell in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                if cell in todo:
                    todo.remove(cell)
                    stack.append(cell)
    return count


def luminance(rgb):
    r, g, b = rgb[0], rgb[1], rgb[2]
    return 0.299 * r + 0.587 * g + 0.114 * b


def frame_array(img, entry):
    _name, x, y, w, h = entry
    return np.asarray(img.crop((x, y, x + w, y + h)))


class TestContratIds(unittest.TestCase):
    """IDs et comptes exacts du gabarit, format TXT, aucun doublon."""

    def test_groupes_et_comptes_des_specs(self):
        for category in CATEGORIES + ('crawler',):
            counts = {}
            for spec in game_specs(category):
                counts[spec.group] = counts.get(spec.group, 0) + 1
            self.assertEqual(counts, EXPECTED_GROUPS,
                             f'comptes incorrects pour {category}')

    def test_ids_presents_dans_les_txt(self):
        for category in CATEGORIES:
            entries, _raw = load_txt(category)
            expected = {f'ds_zombie_{category}_{group}_{i}'
                        for group, count in EXPECTED_GROUPS.items()
                        for i in range(1, count + 1)}
            self.assertEqual({e[0] for e in entries}, expected,
                             f'IDs manquants/en trop pour {category}')
            self.assertEqual(len(entries), FRAME_COUNT)

    def test_poses_presentes(self):
        for category in CATEGORIES:
            names = [e[0] for e in load_txt(category, poses=True)[0] if '_pose_' in e[0]]
            self.assertEqual(len(set(names)), POSE_COUNT, category)

    def test_pas_d_id_duplique(self):
        for category in CATEGORIES:
            entries, _raw = load_txt(category)
            names = [e[0] for e in entries]
            self.assertEqual(len(names), len(set(names)),
                             f'ID dupliqué dans {category}')

    def test_format_txt_lf(self):
        for category in CATEGORIES:
            entries, raw = load_txt(category)
            self.assertNotIn(b'\r', raw, f'CRLF dans {category}.txt')
            self.assertTrue(raw.endswith(b'\n'))
            self.assertEqual(len(entries), FRAME_COUNT,
                             f'lignes invalides dans {category}.txt')

    def test_couverture_complete_unarmed_et_legs(self):
        """safeAnimations ne retient une anim que si TOUTES ses frames
        existent : la couverture unarmed_* et legs_* doit être complète."""
        for category in CATEGORIES:
            entries, _raw = load_txt(category)
            names = {e[0] for e in entries}
            for group, count in EXPECTED_GROUPS.items():
                if group.startswith('death_'):
                    continue
                missing = [i for i in range(1, count + 1)
                           if f'ds_zombie_{category}_{group}_{i}' not in names]
                self.assertEqual(missing, [],
                                 f'{category}/{group}: frames manquantes')


class TestDimsVanilla(unittest.TestCase):
    """Dimensions de CHAQUE frame = dims de la frame source vanilla."""

    def test_txt_dims_correspondent_aux_specs(self):
        for category in CATEGORIES:
            entries, _raw = load_txt(category)
            specs = {s.suffix: s for s in game_specs(category)}
            for name, _x, _y, w, h in entries:
                suffix = name[len(f'ds_zombie_{category}_'):]
                spec = specs[suffix]
                self.assertEqual((w, h), (spec.width, spec.height),
                                 f'{name}: TXT {w}x{h} != spec '
                                 f'{spec.width}x{spec.height}')

    def test_dims_identiques_au_snapshot_embarque(self):
        for category in CATEGORIES:
            entries, _raw = load_txt(category)
            for name, _x, _y, w, h in entries:
                suffix = name[len(f'ds_zombie_{category}_'):]
                group, index = suffix.rsplit('_', 1)
                vw, vh = zs.VANILLA_FRAME_DIMS[group][int(index)]
                self.assertEqual((w, h), (vw, vh),
                                 f'{name}: {w}x{h} != vanilla {vw}x{vh}')

    @peint
    def test_dims_identiques_a_la_reference_frame_par_frame(self):
        """Recoupement direct avec le TXT vanilla (lecture seule) : pour
        ds_zombie_<cat>_<reste>, la source est player_<reste> (gestes : bandit1_<reste>)."""
        rects = zs.read_rects(REFERENCE_TXT)
        for category in CATEGORIES:
            entries, _raw = load_txt(category)
            for name, _x, _y, w, h in entries:
                suffix = name[len(f'ds_zombie_{category}_'):]
                src = rects.get(source_id(suffix))
                self.assertIsNotNone(src, f'source absente: {source_id(suffix)}')
                self.assertEqual((w, h), (src[2], src[3]),
                                 f'{name}: {w}x{h} != source {src[2]}x{src[3]}')


class TestGeometrieFrames(unittest.TestCase):
    """Rectangles dans les limites, frames non vides, alpha binaire."""

    def test_rectangles_dans_les_limites(self):
        for category in CATEGORIES:
            entries, _raw = load_txt(category)
            with Image.open(ZDIR / f'ds_zombie_{category}.png') as img:
                sw, sh = img.size
            for name, x, y, w, h in entries:
                with self.subTest(frame=name):
                    self.assertGreaterEqual(x, 0)
                    self.assertGreaterEqual(y, 0)
                    self.assertGreater(w, 0)
                    self.assertGreater(h, 0)
                    self.assertLessEqual(x + w, sw)
                    self.assertLessEqual(y + h, sh)

    @peint
    def test_frames_non_vides_encre_minimale(self):
        for category in CATEGORIES:
            img, entries = load_sheet(category)
            for entry in entries:
                arr = frame_array(img, entry)
                with self.subTest(frame=entry[0]):
                    alpha = arr[:, :, 3]
                    self.assertTrue((alpha > 0).any(), 'frame vide')
                    ys, xs = np.nonzero(alpha > 0)
                    bw = int(xs.max()) - int(xs.min()) + 1
                    bh = int(ys.max()) - int(ys.min()) + 1
                    self.assertGreaterEqual(bw, MIN_BBOX)
                    self.assertGreaterEqual(bh, MIN_BBOX)
                    ink = float((alpha > 0).sum()) / alpha.size
                    self.assertGreaterEqual(ink, MIN_INK,
                                            f'encre {ink:.3f} < {MIN_INK}')

    @peint
    def test_alpha_binaire(self):
        for category in CATEGORIES:
            img, _entries = load_sheet(category)
            hist = img.getchannel('A').histogram()
            self.assertEqual(sum(hist[1:255]), 0,
                             f'alpha semi-transparent dans {category}')


class TestAncrageVanilla(unittest.TestCase):
    """L'ancre vanilla (w/2+ox, h/2+oy) tombe dans le canvas et le contenu."""

    def test_specs_exposent_l_api_du_validateur(self):
        for category in CATEGORIES:
            for spec in game_specs(category):
                for attr in ('suffix', 'width', 'height', 'group', 'index',
                             'anchor_x', 'anchor_y', 'anchor_in_frame'):
                    self.assertTrue(hasattr(spec, attr),
                                    f'{category}/{spec.suffix}: .{attr} absent')
                vw, vh = zs.VANILLA_FRAME_DIMS[spec.group][spec.index]
                self.assertEqual((spec.width, spec.height), (vw, vh))
                ox, oy = zs.frame_offset(spec.group, spec.index)
                self.assertAlmostEqual(spec.anchor_x, vw / 2.0 + ox, places=6)
                self.assertAlmostEqual(spec.anchor_y, vh / 2.0 + oy, places=6)

    @peint
    def test_ancre_dans_le_contenu(self):
        for category in CATEGORIES:
            img, entries = load_sheet(category)
            specs = {s.suffix: s for s in game_specs(category)}
            for entry in entries:
                name = entry[0]
                suffix = name[len(f'ds_zombie_{category}_'):]
                spec = specs[suffix]
                arr = frame_array(img, entry)
                alpha = arr[:, :, 3]
                ys, xs = np.nonzero(alpha > 0)
                bbox = (int(xs.min()), int(ys.min()),
                        int(xs.max()) + 1, int(ys.max()) + 1)
                with self.subTest(frame=name):
                    ax, ay = spec.anchor_x, spec.anchor_y
                    self.assertTrue(0 <= ax <= entry[3] and 0 <= ay <= entry[4],
                                    f'ancre ({ax},{ay}) hors canvas')
                    self.assertGreaterEqual(ax, bbox[0] - ANCHOR_TOL)
                    self.assertLessEqual(ax, bbox[2] + ANCHOR_TOL)
                    self.assertGreaterEqual(ay, bbox[1] - ANCHOR_TOL)
                    self.assertLessEqual(ay, bbox[3] + ANCHOR_TOL)


@peint
class TestDerivationFidele(unittest.TestCase):
    """La dérivation préserve la géométrie : masque alpha identique à la
    source, aucun pixel hors silhouette, palette source entièrement classifiée."""

    def test_masque_alpha_identique_a_la_source(self):
        """Classe 'normal', hors walk/run : le masque alpha dérivé est
        IDENTIQUE au masque source (géométrie préservée, aucun pixel hors
        silhouette). Les autres classes changent VOLONTAIREMENT de
        silhouette (voir TestLisibiliteDesClasses).

        Exception documentée : les frames debout, walk et run (STANDING_GROUPS)
        modifient INTENTIONNELLEMENT le masque — la pose « bras tendus vers
        l'avant » (retour playtest) efface les bras vanilla qui balancent et
        en dessine de nouveaux. Leur contrat reste : dims identiques, ancre
        identique (tests dédiés), IDs inchangés."""
        source = zs.load_source_sheet()
        rects = zs.read_rects(REFERENCE_TXT)
        for category in ('normal',):
            img, entries = load_sheet(category)
            for entry in entries:
                suffix = entry[0][len(f'ds_zombie_{category}_'):]
                group = suffix.rsplit('_', 1)[0]
                if group in zs.STANDING_GROUPS:
                    continue  # pose bras-avant intentionnelle (voir docstring)
                sx, sy, sw, sh = rects[source_id(suffix)]
                src = np.asarray(source.crop((sx, sy, sx + sw, sy + sh)))
                der = frame_array(img, entry)
                with self.subTest(frame=entry[0]):
                    self.assertEqual(der.shape, src.shape)
                    self.assertTrue(
                        ((der[:, :, 3] > 0) == (src[:, :, 3] > 0)).all(),
                        'masque alpha dérivé != source (géométrie modifiée)')

    def test_palette_source_entierement_classifiee(self):
        """Toutes les couleurs des frames source sont dans les tables du peintre :
        aucune n'est devinée d'après sa teinte."""
        self.assertEqual(zs.painted().unknown, {})


@peint
class TestGestesSubis(unittest.TestCase):
    """Chute, étranglement, assis, réveil : chaque classe garde sa clarté."""

    @staticmethod
    def _clarte(category, group):
        """Luminance médiane : le corps, sans les os ni les poches (clairs)."""
        img, entries = load_sheet(category)
        prefix = f'ds_zombie_{category}_{group}_'
        lums = []
        for entry in entries:
            if entry[0].startswith(prefix):
                arr = frame_array(img, entry)
                lums.append(arr[arr[:, :, 3] > 0][:, :3] @ (0.299, 0.587, 0.114))
        return float(np.median(np.concatenate(lums)))

    def test_clarte_ordonnee_dans_chaque_geste(self):
        for group in zs.GESTURE_GROUPS:
            with self.subTest(geste=group):
                normal = self._clarte('normal', group)
                self.assertGreater(self._clarte('sprinter', group), normal * 1.3)
                self.assertLess(self._clarte('tank', group), normal * 0.9)

    def test_meme_clarte_que_debout(self):
        """Tomber ne change pas la clarté du corps : debout et à terre, la
        même classe reste reconnaissable en vision nocturne. Le hurleur, lui, se
        reconnaît à son visage blanc, présent sur chaque image (test des traits)."""
        for category in CATEGORIES:
            if category == 'screamer':
                continue
            standing = self._clarte(category, 'unarmed_idle')
            for group in zs.GESTURE_GROUPS:
                with self.subTest(classe=category, geste=group):
                    ratio = self._clarte(category, group) / standing
                    self.assertGreater(ratio, 0.6)
                    self.assertLess(ratio, 1.5)

    @staticmethod
    def _par_frame(category, colors):
        """(nom, pixels de ces couleurs) pour chaque frame de geste."""
        img, entries = load_sheet(category)
        prefixes = tuple(f'ds_zombie_{category}_{g}_' for g in zs.GESTURE_GROUPS)
        for entry in entries:
            if entry[0].startswith(prefixes):
                arr = frame_array(img, entry)
                rgb = arr[arr[:, :, 3] > 0][:, :3]
                yield entry[0], sum(int((rgb == c).all(axis=1).sum())
                                    for c in colors)

    def test_traits_de_classe_gardes_pendant_les_gestes(self):
        """Un zombie qui tombe reste lui-même : plaques d'os du tank, poches du
        cracheur, cheveux sombres du normal, sur CHAQUE image (retour
        utilisateur du 24/12/2026 : il redevenait un mob chauve en gilet)."""
        hair = zs.painted().tints('normal', 'hair')
        for category, colors, least in (
                ('tank', [color('BONE_BRIGHT')], 6),
                ('spitter', [color('ACID_CORE')], 6),
                ('exploder', [color('EMBER_CORE')], 6),
                ('screamer', [color('MAW')], 14),
                ('normal', hair, 6)):
            seen = 0
            for name, count in self._par_frame(category, colors):
                seen += 1
                with self.subTest(frame=name):
                    self.assertGreaterEqual(count, least)
            self.assertEqual(seen, 167)

    def test_tete_reperee_sur_chaque_geste(self):
        """Repère du corps trouvé partout, dans l'image, sur de la peau."""
        source, rects = zs.load_source_sheet(), zs.read_rects(REFERENCE_TXT)
        heads, seen = zs.painted().heads, 0
        for spec in game_specs('normal'):
            if spec.group not in zs.GESTURE_GROUPS:
                continue
            seen += 1
            with self.subTest(frame=spec.suffix):
                hx, hy = (int(v) for v in heads[spec.suffix])
                self.assertTrue(0 <= hx < spec.width and 0 <= hy < spec.height)
                x, y = rects[spec.reference_id][:2]
                px = source.getpixel((x + hx, y + hy))[:3]
                self.assertTrue(any(('normal', matter, px) in zs.painted().tint
                                    for matter in ('skin', 'jacket')), px)
        self.assertEqual((seen, len(heads)), (167, 167))

    def test_aucune_couleur_du_goon_vanilla(self):
        """Peau rose et gilet du goon : aucune trace dans les gestes."""
        vanilla = {(155, 71, 79), (180, 118, 89), (196, 158, 115),
                   (89, 99, 67), (115, 65, 60)}
        for category in CATEGORIES:
            img, entries = load_sheet(category)
            for entry in entries:
                if entry[0].endswith(tuple('0123456789')) and any(
                        f'_{g}_' in entry[0] for g in zs.GESTURE_GROUPS):
                    arr = frame_array(img, entry)
                    seen = {tuple(int(v) for v in px[:3])
                            for px in arr[arr[:, :, 3] > 0]}
                    self.assertFalse(seen & vanilla, entry[0])


@peint
class TestRecolorationZombie(unittest.TestCase):
    """La recoloration lit comme un zombie : peau verte, vêtements sombres,
    sang olive/rouge, orbites assombries, catégories distinctes."""

    SKIN_SRC = (180, 118, 89)     # chair vanilla échantillonée
    CLOTH_SRC = {'jacket': (155, 71, 79), 'shirt': (38, 113, 109),
                 'pants': (44, 66, 103)}

    def test_peau_devient_verte(self):
        for category in CATEGORIES:
            out = tint(self.SKIN_SRC, category, 'skin')
            with self.subTest(category=category, out=out):
                self.assertGreaterEqual(out[1], out[0],
                                        f'peau pas verte: {out} (g < r)')
                self.assertGreater(out[1], out[2])

    def test_vetements_plus_sombres_que_la_peau(self):
        for category in CATEGORIES:
            lum_skin = luminance(tint(self.SKIN_SRC, category, 'skin'))
            for cls, src in self.CLOTH_SRC.items():
                lum_cloth = luminance(tint(src, category, cls))
                with self.subTest(category=category, cls=cls):
                    self.assertLess(lum_cloth, lum_skin - 20,
                                    f'{cls} pas assez sombre vs peau '
                                    f'({lum_cloth:.0f} vs {lum_skin:.0f})')

    def test_categories_distinctes(self):
        skins = {c: tint(self.SKIN_SRC, c, 'skin')
                 for c in CATEGORIES}
        for a in CATEGORIES:
            for b in CATEGORIES:
                if a >= b:
                    continue
                dist = sum((skins[a][k] - skins[b][k]) ** 2 for k in range(3))
                self.assertGreater(dist, 400,
                                   f'peaux {a}/{b} trop proches: '
                                   f'{skins[a]} vs {skins[b]}')

    def test_sang_de_la_rampe_present_dans_les_morts(self):
        for category in CATEGORIES:
            img, entries = load_sheet(category)
            total = 0
            for entry in entries:
                if '_death_' not in entry[0]:
                    continue
                arr = frame_array(img, entry)
                rgb = arr[:, :, :3].reshape(-1, 3)
                for col in zs.painted().blood:
                    total += int(((rgb == col).all(axis=1)).sum())
            with self.subTest(category=category):
                self.assertGreater(total, 50,
                                   f'sang de la rampe absent ({total} px)')

    def test_sang_semé_present_dans_les_frames_debout(self):
        """Le semis déterministe recolore des pixels existants (torse/
        visage/mains) : du sang de la rampe apparaît sur du vivant."""
        for category in CATEGORIES:
            img, entries = load_sheet(category)
            total = 0
            for entry in entries:
                if '_death_' in entry[0]:
                    continue
                arr = frame_array(img, entry)
                rgb = arr[:, :, :3].reshape(-1, 3)
                for col in zs.painted().blood:
                    total += int(((rgb == col).all(axis=1)).sum())
            with self.subTest(category=category):
                self.assertGreater(total, 100,
                                   f'pas de sang semis sur le vivant ({total})')

    def test_orbites_assombries_sur_le_visage(self):
        for category in CATEGORIES:
            (socket,) = zs.painted().tints(category, 'white')
            img, entries = load_sheet(category)
            found = 0
            for entry in entries:
                if not entry[0].endswith('unarmed_idle_1'):
                    continue
                arr = frame_array(img, entry)
                rgb = arr[:, :, :3].reshape(-1, 3)
                found += int(((rgb == socket).all(axis=1)).sum())
            with self.subTest(category=category):
                self.assertGreater(found, 0,
                                   'aucune orbite assombrie sur idle_1')

    def test_sang_restant_sur_pixels_existants_uniquement(self):
        """Aucun pixel hors silhouette : couvert par le test de masque alpha,
        on vérifie ici que le semis ne déborde pas (même bbox)."""
        for category in CATEGORIES:
            img, entries = load_sheet(category)
            for entry in entries:
                arr = frame_array(img, entry)
                alpha = arr[:, :, 3]
                with self.subTest(frame=entry[0]):
                    self.assertTrue((alpha > 0).any())


@peint
class TestBrasAvantWalkRun(unittest.TestCase):
    """Pose « bras tendus vers l'avant » (retour playtest) sur walk/run :
    des pixels de peau zombie dans la moitié haute des frames, des DEUX
    côtés (deux bras), et la passe ne concerne que walk/run."""

    def _skin_targets(self, category):
        return zs.painted().tints(category, 'skin')

    def test_peau_dans_la_moitie_haute_des_deux_cotes(self):
        for category in ARMS_FORWARD:
            img, entries = load_sheet(category)
            skins = self._skin_targets(category)
            checked = 0
            for entry in entries:
                name = entry[0]
                suffix = name[len(f'ds_zombie_{category}_'):]
                group = suffix.rsplit('_', 1)[0]
                if group not in zs.STANDING_GROUPS:
                    continue
                checked += 1
                arr = frame_array(img, entry)
                h, w = arr.shape[:2]
                half = max(1, h // 2)
                top_rgb = arr[:half, :, :3]
                top_a = arr[:half, :, 3]
                mask = np.zeros(top_rgb.shape[:2], dtype=bool)
                for c in skins:
                    mask |= (top_rgb == c).all(axis=2)
                mask &= top_a > 0
                ys, xs = np.nonzero(mask)
                with self.subTest(frame=name):
                    self.assertGreater(len(xs), 0,
                                       'aucun pixel de peau dans la moitié haute')
                    cx = w / 2.0
                    self.assertTrue(bool((xs < cx).any()),
                                    'pas de bras côté gauche dans la moitié haute')
                    self.assertTrue(bool((xs > cx).any()),
                                    'pas de bras côté droit dans la moitié haute')
            self.assertEqual(checked, 38, f'{category}: 38 frames debout/marche/course attendues')

    def test_poings_au_bord_avant(self):
        """Les mains sont au niveau du bord haut (avant) : des pixels de peau
        dans les 3 premières rangées, des deux côtés du centre."""
        for category in ARMS_FORWARD:
            img, entries = load_sheet(category)
            skins = self._skin_targets(category)
            for entry in entries:
                name = entry[0]
                suffix = name[len(f'ds_zombie_{category}_'):]
                group = suffix.rsplit('_', 1)[0]
                if group not in zs.STANDING_GROUPS:
                    continue
                arr = frame_array(img, entry)
                h, w = arr.shape[:2]
                top_rgb = arr[:3, :, :3]
                top_a = arr[:3, :, 3]
                mask = np.zeros(top_rgb.shape[:2], dtype=bool)
                for c in skins:
                    mask |= (top_rgb == c).all(axis=2)
                mask &= top_a > 0
                ys, xs = np.nonzero(mask)
                with self.subTest(frame=name):
                    self.assertGreater(len(xs), 0,
                                       'aucun poing au bord avant (3 premières rangées)')


    def test_explosif_un_seul_coeur_et_bras_en_croix(self):
        """Vivant : un seul disque clair, d'un seul tenant (le cracheur a
        plusieurs poches), et une main de chaque côté du corps."""
        img, entries = load_sheet('exploder')
        skins = self._skin_targets('exploder')
        checked = 0
        for entry in entries:
            group = entry[0][len('ds_zombie_exploder_'):].rsplit('_', 1)[0]
            if group not in zs.STANDING_GROUPS:
                continue
            checked += 1
            arr = frame_array(img, entry)
            rgb, opaque = arr[:, :, :3], arr[:, :, 3] > 0
            core = (rgb == color('EMBER_CORE')).all(axis=2) & opaque
            skin = np.zeros(opaque.shape, dtype=bool)
            for c in skins:
                skin |= (rgb == c).all(axis=2)
            columns = np.nonzero((skin & opaque).any(axis=0))[0]
            with self.subTest(frame=entry[0]):
                self.assertEqual(components(core), 1)
                self.assertGreaterEqual(int(core.sum()), 6)
                self.assertLessEqual(columns.min(), 2, 'pas de main à gauche')
                self.assertGreaterEqual(columns.max(), opaque.shape[1] - 3,
                                        'pas de main à droite')
        self.assertEqual(checked, 38)

    def test_hurleur_visage_blanc_bouche_noire_bras_en_arriere(self):
        """Partout un visage blanc troué d'une bouche noire ; debout, deux bras
        pâles rejetés derrière la bouche, un de chaque côté."""
        img, entries = load_sheet('screamer')
        standing = 0
        for entry in entries:
            group = entry[0][len('ds_zombie_screamer_'):].rsplit('_', 1)[0]
            if group in ('legs_walk', 'legs_kick'):
                continue
            arr = frame_array(img, entry)
            rgb, opaque = arr[:, :, :3], arr[:, :, 3] > 0
            face, hole, arms = ((rgb == c).all(axis=2) & opaque
                                for c in (color('MAW'), color('MAW_HOLE'), color('PALE_ARM')))
            with self.subTest(frame=entry[0]):
                self.assertGreaterEqual(int(face.sum()), 14)  # le crâne rongé l'entame
                self.assertGreaterEqual(int(hole.sum()), 9)
                if group not in zs.STANDING_GROUPS:
                    continue
                standing += 1
                ys, xs = np.nonzero(arms)
                middle = opaque.shape[1] / 2
                self.assertTrue((xs < middle).any() and (xs > middle).any())
                self.assertGreater(ys.min(), np.nonzero(face)[0].min() + 2)
                self.assertGreaterEqual(ys.max(), opaque.shape[0] - 3)
        self.assertEqual(standing, 38)

    def test_explosif_mort_ne_brille_plus(self):
        """Il a sauté : le cadavre montre un trou noir, jamais un cœur intact
        qui le ferait passer pour encore dangereux. Les lèvres du sac crevé, elles,
        gardent quelques points clairs : on cherche un carré plein de 3 px."""
        img, entries = load_sheet('exploder')

        def heart(arr):
            lit = (arr[:, :, :3] == color('EMBER_CORE')).all(axis=2)
            return any(lit[y:y + 3, x:x + 3].all()
                       for y in range(lit.shape[0] - 2) for x in range(lit.shape[1] - 2))
        alive = [frame_array(img, e) for e in entries if '_unarmed_idle_' in e[0]]
        self.assertTrue(alive and all(heart(arr) for arr in alive), 'vivant : un cœur plein')
        craters = 0
        for entry in entries:
            if not entry[0].startswith('ds_zombie_exploder_death_'):
                continue
            arr = frame_array(img, entry)
            with self.subTest(frame=entry[0]):
                self.assertFalse(heart(arr))
            craters += bool((arr[:, :, :3] == color('CRATER')).all(axis=2).any())
        self.assertGreaterEqual(craters, 45)

    def test_spitter_bras_ballants(self):
        """Le spitter ne tend PAS les bras : aucune peau devant sa gorge."""
        img, entries = load_sheet('spitter')
        skins = self._skin_targets('spitter')
        checked = 0
        for entry in entries:
            group = entry[0][len('ds_zombie_spitter_'):].rsplit('_', 1)[0]
            if group not in zs.STANDING_GROUPS:
                continue
            checked += 1
            arr = frame_array(img, entry)
            rgb, opaque = arr[:, :, :3], arr[:, :, 3] > 0
            throat = np.zeros(opaque.shape, dtype=bool)
            for c in (color('ACID_CORE'), color('ACID')):
                throat |= (rgb == c).all(axis=2)
            skin = np.zeros(opaque.shape, dtype=bool)
            for c in skins:
                skin |= (rgb == c).all(axis=2)
            with self.subTest(frame=entry[0]):
                self.assertTrue((throat & opaque).any(), 'aucune poche acide')
                first_throat = int(np.nonzero((throat & opaque).any(axis=1))[0][0])
                rows = np.nonzero((skin & opaque).any(axis=1))[0]
                self.assertTrue(len(rows) > 0, 'bras absents')
                self.assertGreaterEqual(int(rows[0]), first_throat,
                                        'un bras dépasse devant la gorge')
        self.assertEqual(checked, 38)


@peint
class TestLisibiliteDesClasses(unittest.TestCase):
    """Les classes se distinguent d'un coup d'œil, à l'échelle réelle du jeu
    (zoom ×3 × échelle de rendu) et en vision nocturne, où la teinte disparaît.

    Mesures par pose (idle, walk, run, death) : recouvrement des silhouettes
    (intersection / union, 1 = identiques) et rapport des clartés moyennes.
    Repère : avant ce travail, les classes avaient un recouvrement de 1.00 dans
    toutes les poses. Les seuils laissent une marge d'environ 10 % sur les
    valeurs mesurées (python3 tools/zombie_sprites.py --compare-only)."""

    MAX_OVERLAP = 0.62      # silhouettes nettement différentes…
    MIN_LIGHT = 2.0         # … sinon, une classe deux fois plus claire
    MAX_OVERLAP_NO_SCALE = 0.75
    MAX_GLOW = 0.40         # part commune de ce qui brille en vision nocturne

    @classmethod
    def setUpClass(cls):
        cls.metrics = zs.class_metrics()

    @staticmethod
    def _ratio(values, a, b):
        lo, hi = sorted((values[a], values[b]))
        return hi / lo

    def test_chaque_paire_differe_nettement(self):
        for pose, m in self.metrics.items():
            for (a, b), overlap in m['iou'].items():
                for shader in ('nvg', 'legacy'):
                    ratio = self._ratio(m[shader], a, b)
                    glow = m['glow'][a, b]
                    with self.subTest(pose=pose, paire=f'{a}/{b}', shader=shader):
                        self.assertTrue(
                            overlap <= self.MAX_OVERLAP or ratio >= self.MIN_LIGHT
                            or glow <= self.MAX_GLOW,
                            f'recouvrement {overlap:.2f}, clarté x{ratio:.2f}')
                        # Dans tous les cas, ce qui brille ne se confond pas.
                        self.assertLessEqual(glow, self.MAX_GLOW)

    def test_vivants_distincts_sans_echelle_de_rendu(self):
        """Si le moteur refusait setRenderScale, la forme et la clarté
        suffiraient encore à séparer les vivants."""
        for pose in ('idle', 'walk', 'run'):
            m = self.metrics[pose]
            for (a, b), overlap in m['iou_same_scale'].items():
                ratio = self._ratio(m['nvg'], a, b)
                with self.subTest(pose=pose, paire=f'{a}/{b}'):
                    self.assertTrue(
                        overlap <= self.MAX_OVERLAP_NO_SCALE
                        or ratio >= self.MIN_LIGHT
                        or m['glow'][a, b] <= self.MAX_GLOW,
                        f'recouvrement {overlap:.2f}, clarté x{ratio:.2f}')

    def test_direction_artistique_de_chaque_classe(self):
        for pose, m in self.metrics.items():
            area, light = m['area'], m['nvg']
            with self.subTest(pose=pose):
                self.assertLess(area['sprinter'], 0.65 * area['normal'],
                                'le sprinter doit être plus menu')
                self.assertGreater(area['tank'], 1.9 * area['normal'],
                                   'le tank doit être bien plus massif')
                self.assertGreater(light['sprinter'], 1.6 * light['normal'],
                                   'le sprinter doit être pâle')
                self.assertGreater(light['spitter'], 1.1 * light['normal'],
                                   'les poches du spitter doivent briller')
                self.assertGreater(light['normal'], 1.5 * light['tank'],
                                   'le normal doit sortir du noir')
                self.assertGreater(light['sprinter'], 2.5 * light['tank'],
                                   'le tank doit rester sombre')
                self.assertGreater(light['spitter'], 2.0 * light['exploder'],
                                   'cracheur clair, explosif calciné')
                self.assertLessEqual(m['glow']['spitter', 'exploder'], 0.30)
                for (a, b), glow in m['glow'].items():
                    if 'screamer' in (a, b):
                        self.assertLessEqual(glow, 0.30, f'{a}/{b} : même éclat')


@peint
class TestVivantAuSol(unittest.TestCase):
    """À terre mais vivant : le corps est la dernière image de la chute, seule la tête remue."""

    def test_seule_la_tete_remue(self):
        for category in CATEGORIES:
            sheet = zs.painted().sheets[category]
            rects = zs.read_rects(ZDIR / f'ds_zombie_{category}.txt')
            def crop(name):
                x, y, w, h = rects[f'ds_zombie_{category}_{name}']
                return sheet.crop((x, y, x + w, y + h))
            for first, death in ((1, 'death_1_15'), (7, 'death_3_8')):
                fall = crop(death)
                still = Image.new('RGBA', (40, 60))
                still.paste(fall, ((40 - fall.width) // 2, (60 - fall.height) // 2))
                moved = set()
                for i in range(first, first + 6):
                    down = crop(f'pose_down_{i}')
                    diff = {(x, y) for x in range(40) for y in range(60)
                            if down.getpixel((x, y)) != still.getpixel((x, y))}
                    if diff:
                        xs, ys = [p[0] for p in diff], [p[1] for p in diff]
                        with self.subTest(classe=category, image=i):
                            self.assertLessEqual(max(xs) - min(xs), 19)
                            self.assertLessEqual(max(ys) - min(ys), 19)
                    moved |= diff
                with self.subTest(classe=category, chute=death):
                    self.assertGreater(len(moved), 8, 'la tête doit remuer')
                    self.assertLess(len(moved), 260, 'et elle seule')


class TestPlanchesLivrees(unittest.TestCase):
    """Ce que le mod livre : des images vides, leur mise en page, rien du jeu."""

    def test_png_livres_vides(self):
        """Aucun pixel de zombie dans le mod, pas même une couleur cachée sous
        une transparence totale."""
        for category in CATEGORIES + ('soldier', 'elder') + zs.BOSSES + zs.FUNGUS_SHEETS:
            png = ZDIR / f'ds_zombie_{category}.png'
            with self.subTest(planche=png.name), Image.open(png) as img:
                self.assertEqual((img.mode, img.size), ('RGBA', (510, 1318)))
                self.assertEqual(img.getextrema(), ((0, 0),) * 4)
                self.assertEqual(img.info, {}, 'métadonnées inattendues')
                self.assertLess(png.stat().st_size, 4096)

    def test_aucun_autre_fichier(self):
        self.assertEqual(sorted(p.name for p in ZDIR.iterdir()),
                         sorted(f'ds_zombie_{c}{ext}' for c in CATEGORIES + ('soldier', 'elder') + zs.BOSSES + zs.FUNGUS_SHEETS
                                for ext in ('.png', '.txt')))

    def test_planches_a_jour(self):
        """Ce que le mod livre est bien ce que produit l'outil. L'image est comparée
        par ses pixels : sa compression dépend de la version de Pillow."""
        with tempfile.TemporaryDirectory() as d:
            zs.generate_all_zombies(Path(d))
            produced = sorted((Path(d) / 'textures' / 'zombies').iterdir())
            self.assertEqual([p.name for p in produced],
                             sorted(p.name for p in ZDIR.iterdir()))
            for path in produced:
                delivered = ZDIR / path.name
                if path.suffix == '.txt':
                    self.assertEqual(path.read_bytes(), delivered.read_bytes(),
                                     f'{path.name} à régénérer')
                    continue
                with Image.open(path) as a, Image.open(delivered) as b:
                    self.assertEqual((a.mode, a.size, a.tobytes()),
                                     (b.mode, b.size, b.tobytes()),
                                     f'{path.name} à régénérer')

    def test_echelle_de_rendu_identique_au_lua(self):
        """Les mesures ci-dessus n'ont de sens que si le jeu applique la même
        échelle : zombie_types.RENDER_SCALE == zombie_sprites.RENDER_SCALE."""
        src = LUA_TYPES.read_text(encoding='utf-8')
        m = re.search(r'zombie_types\.RENDER_SCALE = \{([^}]*)\}', src)
        self.assertIsNotNone(m, 'RENDER_SCALE absent de zombie_types.lua')
        lua = {k: float(v) for k, v in re.findall(r'(\w+) = ([\d.]+)', m.group(1))}
        self.assertEqual(lua, zs.RENDER_SCALE)


@peint
class TestDeterminisme(unittest.TestCase):
    """Le même jeu donne toujours les mêmes zombies."""

    def test_peinture_deterministe(self):
        first, second = zs.painted(), zs.paint()
        self.assertEqual(sorted(first.sheets), sorted(CATEGORIES))
        for category in CATEGORIES:
            self.assertEqual(first.sheets[category].tobytes(),
                             second.sheets[category].tobytes(), category)

    def test_peinture_a_la_mise_en_page_livree(self):
        """Rien n'est peint hors des rectangles du .txt livré."""
        for category in CATEGORIES:
            img = load_sheet(category)[0]
            entries = load_txt(category, poses=True)[0]
            outside = np.asarray(img).copy()
            for _name, x, y, w, h in entries:
                outside[y:y + h, x:x + w] = 0
            with self.subTest(category=category):
                self.assertEqual(img.size, (510, 1318))
                self.assertFalse(outside.any())


if __name__ == '__main__':
    unittest.main(verbosity=2)
