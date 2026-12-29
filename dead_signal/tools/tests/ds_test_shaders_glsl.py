#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Exécute le VRAI GLSL de darkness.lua, ambient_overlay.lua, ui_tint.lua et gasmask_view.lua, sans le jeu.

Le code est extrait des fichiers Lua, enveloppé comme le fait LÖVE (GLSL 1.20,
`extern`, `Image`, `effect`), compilé et rendu dans une image en mémoire par
OSMesa (rendu logiciel, aucune fenêtre). Sans OSMesa, ces tests sont ignorés.

Ceci prouve que les shaders compilent et masquent les bons pixels. Cela ne
prouve pas leur intégration dans le jeu.
"""
import colorsys
import ctypes
import math
import re
import unittest
from pathlib import Path

import numpy as np

SCRIPTS = Path(__file__).resolve().parents[2] / 'files' / 'scripts'
RAYS = 96

HEADER = '''#version 120
#define extern uniform
#define Image sampler2D
#define number float
#define Texel texture2D
#define PIXEL
varying vec2 ds_tc;
uniform sampler2D ds_tex;
'''
FOOTER = '''
void main() { gl_FragColor = effect(vec4(1.0), ds_tex, ds_tc, gl_FragCoord.xy); }
'''
VERTEX = '''#version 120
varying vec2 ds_tc;
void main() { ds_tc = gl_MultiTexCoord0.xy; gl_Position = gl_Vertex; }
'''


def lua_shader(name):
    src = (SCRIPTS / f'{name}.lua').read_text(encoding='utf-8')
    return re.search(r'SHADER_GLSL = \[\[(.*?)\]\]', src, re.S).group(1)


class Offscreen:
    """Contexte OpenGL logiciel minimal : compile, règle les uniforms, dessine."""

    def __init__(self, width, height):
        self.size = (width, height)
        lib = None
        for name in ('libOSMesa.so.8', 'libOSMesa.so.6', 'libOSMesa.so'):
            try:
                lib = ctypes.CDLL(name)
                break
            except OSError:
                continue
        if lib is None:
            raise unittest.SkipTest('OSMesa absent')
        self.lib = lib
        lib.OSMesaCreateContextExt.restype = ctypes.c_void_p
        lib.OSMesaGetProcAddress.restype = ctypes.c_void_p
        lib.OSMesaMakeCurrent.argtypes = [ctypes.c_void_p, ctypes.c_void_p,
                                          ctypes.c_uint, ctypes.c_int, ctypes.c_int]
        self.context = lib.OSMesaCreateContextExt(0x1908, 0, 0, 0, None)
        self.buffer = np.zeros((height, width, 4), dtype=np.uint8)
        if not self.context or not lib.OSMesaMakeCurrent(
                self.context, self.buffer.ctypes.data, 0x1401, width, height):
            raise unittest.SkipTest('contexte OSMesa indisponible')

    def gl(self, name, *args, restype=None):
        address = self.lib.OSMesaGetProcAddress(name.encode())
        types = [ctypes.c_float if isinstance(a, float) else
                 ctypes.c_void_p if isinstance(a, (ctypes.Array, bytes)) or a is None
                 else ctypes.c_int for a in args]
        return ctypes.CFUNCTYPE(restype, *types)(address)(
            *[ctypes.cast(a, ctypes.c_void_p) if isinstance(a, (ctypes.Array, bytes))
              else a for a in args])

    def program(self, effect):
        program = self.gl('glCreateProgram', restype=ctypes.c_int)
        for kind, code in ((0x8B31, VERTEX), (0x8B30, HEADER + effect + FOOTER)):
            shader = self.gl('glCreateShader', kind, restype=ctypes.c_int)
            text = ctypes.c_char_p(code.encode())
            array = (ctypes.c_char_p * 1)(text)
            self.gl('glShaderSource', shader, 1, array, None)
            self.gl('glCompileShader', shader)
            status = (ctypes.c_int * 1)()
            self.gl('glGetShaderiv', shader, 0x8B81, status)
            log = ctypes.create_string_buffer(4096)
            self.gl('glGetShaderInfoLog', shader, 4096, None, log)
            if not status[0]:
                raise AssertionError('GLSL refuse : ' + log.value.decode())
            self.gl('glAttachShader', program, shader)
        self.gl('glLinkProgram', program)
        status = (ctypes.c_int * 1)()
        self.gl('glGetProgramiv', program, 0x8B82, status)
        if not status[0]:
            raise AssertionError('edition de liens GLSL refusee')
        return program

    def texture(self, rgb):
        """Pose une image (h, w, 3 ; 0..1) sur l'unité 0 : ce que lit Texel()."""
        data = np.ascontiguousarray(np.round(np.clip(rgb, 0, 1) * 255), dtype=np.uint8)
        height, width = data.shape[:2]
        raw = (ctypes.c_ubyte * data.size).from_buffer_copy(data.tobytes())
        name = (ctypes.c_uint * 1)()
        self.gl('glGenTextures', 1, name)
        self.gl('glBindTexture', 0x0DE1, int(name[0]))
        self.gl('glPixelStorei', 0x0CF5, 1)
        for parameter in (0x2800, 0x2801):  # plus proche voisin : pas de mélange
            self.gl('glTexParameteri', 0x0DE1, parameter, 0x2600)
        self.gl('glTexImage2D', 0x0DE1, 0, 0x1907, width, height, 0, 0x1907, 0x1401, raw)

    def render(self, program, uniforms):
        """RGBA produit par effect() ; texture_coords (0,0) en haut à gauche."""
        self.gl('glUseProgram', program)
        for name, value in uniforms.items():
            location = self.gl('glGetUniformLocation', program,
                               ctypes.create_string_buffer(name.encode()),
                               restype=ctypes.c_int)
            # LÖVE lève une erreur sur un uniform inconnu ou éliminé.
            assert location >= 0, f'uniform inactif : {name}'
            values = [float(v) for v in (value if hasattr(value, '__len__') else [value])]
            data = (ctypes.c_float * len(values))(*values)
            if name == 'u_reach':
                self.gl('glUniform1fv', location, len(values), data)
            else:
                self.gl(f'glUniform{len(values)}fv', location, 1, data)
        self.gl('glViewport', 0, 0, *self.size)
        self.gl('glDisable', 0x0BE2)
        self.gl('glBegin', 0x0007)
        for x, y in ((0, 0), (1, 0), (1, 1), (0, 1)):
            self.gl('glTexCoord2f', float(x), float(y))
            self.gl('glVertex2f', float(2 * x - 1), float(1 - 2 * y))
        self.gl('glEnd')
        self.gl('glFinish')
        assert self.gl('glGetError', restype=ctypes.c_int) == 0
        return self.buffer[::-1].astype(np.float64) / 255.0


def fan(rays=RAYS):
    """Angle du 1er rayon et pas, comme castRays (cône de 46 degrés)."""
    step = 2 * math.pi / math.floor(math.pi * max(1, rays - 7) / math.radians(46))
    return (-(rays - 1) / 2 * step, step)


def darkness_uniforms(**changes):
    values = {
        'u_view': (0, 0, 960, 540), 'u_eye': (480, 270), 'u_body': (480, 270),
        'u_cone': (0.0, math.radians(46), math.radians(16)), 'u_range': (430, 280),
        'u_fan': fan(), 'u_disc': (36, 65), 'u_wallSoft': 34, 'u_opacity': 1, 'u_reach': [430] * RAYS,
        'u_dim': (0.30, 0.04, 0.7, 0.0),
    }
    values.update(changes)
    return values


class TestDarknessShader(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.screen = Offscreen(960, 540)
        cls.program = cls.screen.program(
            lua_shader('darkness').replace('DS_RAYS', str(RAYS)))

    def mask(self, **changes):
        return self.screen.render(self.program, darkness_uniforms(**changes)).copy()

    def test_noir_pur_hors_du_cone(self):
        image = self.mask()
        self.assertEqual(float(image[..., :3].max()), 0.0, 'le masque est noir, jamais teinte')
        for x, y in ((100, 270), (480, 60), (480, 480), (10, 10), (950, 530), (300, 200)):
            self.assertEqual(image[y, x, 3], 1.0, f'({x},{y}) doit etre totalement noir')

    def test_cone_ouvert_devant_et_disque_sur_le_joueur(self):
        image = self.mask()
        self.assertEqual(image[270, 480, 3], 0.0, 'corps du joueur visible')
        self.assertEqual(image[270, 446, 3], 0.0, 'disque visible derriere le joueur')
        self.assertLess(image[270, 430, 3], 0.6, 'fondu du disque')
        self.assertEqual(image[270, 700, 3], 0.0, 'devant le joueur')
        self.assertGreater(image[270, 860, 3], 0.2, 'fondu au bout du cone')
        self.assertEqual(image[270, 915, 3], 1.0, 'noir au-dela de la portee')

    def test_bords_progressifs(self):
        column = self.mask()[:, 640, 3]
        partial = (column > 0.02) & (column < 0.98)
        self.assertGreater(int(partial.sum()), 20, 'pas de bord net')

    def test_bord_d_ombre_en_penombre(self):
        """Derrière un coin, l'ombre s'étale sur plusieurs rayons, sans palier brusque."""
        reach = [430] * RAYS
        reach[RAYS // 2:] = [120] * (RAYS - RAYS // 2)
        column = self.mask(u_reach=reach)[220:320, 700, 3]
        self.assertGreater(int(((column > 0.02) & (column < 0.98)).sum()), 14)
        self.assertLess(float(np.abs(np.diff(column)).max()), 0.12)

    def test_mur_coupe_seulement_les_rayons_touches(self):
        reach = [430] * RAYS
        reach[RAYS // 2:] = [120] * (RAYS - RAYS // 2)  # moitié droite du regard (y+)
        image = self.mask(u_reach=reach)
        self.assertEqual(image[330, 680, 3], 1.0, 'noir derriere le mur')
        self.assertEqual(image[210, 680, 3], 0.0, 'l autre cote reste visible')
        self.assertEqual(image[290, 560, 3], 0.0, 'visible devant le mur')

    def test_toutes_les_directions(self):
        for degrees in (-180, -170, -90, -45, 0, 90, 135, 180, 270, 359, 725):
            angle = math.radians(degrees)
            image = self.mask(u_cone=(angle, math.radians(46), math.radians(16)))
            ahead = image[round(270 + 150 * math.sin(angle)), round(480 + 150 * math.cos(angle)), 3]
            behind = image[round(270 - 150 * math.sin(angle)), round(480 - 150 * math.cos(angle)), 3]
            self.assertEqual((ahead, behind), (0.0, 1.0), f'{degrees} degres')

    def test_ancre_au_monde(self):
        """Déplacer la caméra déplace l'image du masque, sans le déformer."""
        a = self.mask(u_view=(0, 0, 960, 540))[..., 3]
        b = self.mask(u_view=(40, 20, 960, 540))[..., 3]
        self.assertLess(float(np.abs(a[20:, 40:] - b[:-20, :-40]).max()), 0.02)

    def test_lunettes_eteintes(self):
        """13 % de la lumière en moyenne, de moins en moins avec la distance."""
        on = 1 - self.mask()[..., 3]
        off = 1 - self.mask(u_dim=(0.30, 0.04, 0.7, 1.0))[..., 3]
        y, x = np.mgrid[0:540, 0:960]
        angle = np.degrees(np.arctan2(y - 270, x - 480))
        cone = (np.abs(angle) < 46) & (np.hypot(x - 480, y - 270) > 65)
        self.assertAlmostEqual(float(off[cone].sum() / on[cone].sum()), 0.13, delta=0.01)
        line = off[270, 480:760]
        self.assertAlmostEqual(float(line[0]), 0.30, delta=0.01)
        self.assertTrue(np.all(np.diff(line) <= 0.005), 'toujours plus sombre en s eloignant')
        self.assertGreater(float(line[-1]), 0.08, 'encore visible avant le bout du cone')
        self.assertEqual(float(off[(on == 0)].max()), 0.0, 'le noir complet reste complet')

    def test_parasites_plus_sombres_jamais_plus_clairs(self):
        """Vague « lunettes brouillées » : gêne sans éblouir ni clignoter."""
        clean = 1 - self.mask()[..., 3]
        means = []
        for time in (0.0, 0.1, 0.7, 1.9, 33.3, 599.0):
            noisy = 1 - self.mask(u_static=(0.75, time))[..., 3]
            self.assertLessEqual(float((noisy - clean).max()), 0.005, 'jamais plus clair')
            self.assertEqual(float(noisy[clean == 0].max()), 0.0, 'le noir complet reste complet')
            means.append(float(noisy.sum() / clean.sum()))
        self.assertLess(max(means), 0.85, 'nettement brouille')
        self.assertGreater(min(means), 0.5, 'on y voit encore')
        self.assertLess(max(means) - min(means), 0.12, 'pas de clignotement de toute l image')
        still = self.mask(u_static=(0.0, 5.0))[..., 3]
        self.assertTrue(np.array_equal(1 - still, clean), 'dosage nul = image normale')

    def test_nombre_de_rayons_configurable(self):
        for rays in (8, 256):
            source = lua_shader('darkness').replace('DS_RAYS', str(rays))
            program = self.screen.program(source)
            image = self.screen.render(program, darkness_uniforms(u_reach=[430] * rays, u_fan=fan(rays)))
            self.assertEqual((image[270, 640, 3], image[270, 200, 3]), (0.0, 1.0))


def lua_block(name, variable):
    src = (SCRIPTS / f'{name}.lua').read_text(encoding='utf-8')
    return re.search(rf'{variable} = \[\[(.*?)\]\]', src, re.S).group(1)


class TestNightVisionGlare(unittest.TestCase):
    """Compression des fortes lumières (lighting.lua, 4c), après l'exposition du jeu.

    combined et strength reprennent la formule de performNVG ; l'image finale est
    1 - exp(-valeur / exposition), comme game/shaders/shaders.lua."""

    @classmethod
    def setUpClass(cls):
        cls.screen = Offscreen(256, 4)
        # L'éclairage croît de 0 à 6 de gauche à droite, la matière est grise.
        cls.program = cls.screen.program(
            lua_block('lighting', 'GLARE_UNIFORMS') + """
            uniform float exposure;
            vec4 performNVG(float lightLen) {
                vec4 sampled = vec4(1.0);
                vec3 nvgColorMult = vec3(0.57, 1.0, 0.77);
                float nvgColorScalar = 3.0;
                float combined = pow(lightLen * 0.33 + 0.3 * 0.67, 2.2) * 4.0;
                float strength = lightLen * 0.5 * 16.0;
            """ + lua_block('lighting', 'GLARE_CODE') + """
            }
            vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
                vec3 rgb = performNVG(uv.x * uv.x * 6.0).rgb * 0.7;
                return vec4(vec3(1.0) - exp(-rgb / exposure), 1.0);
            }""")

    def ramp(self, knee, slope=0.25, exposure=2.6, peak=0.0):
        image = self.screen.render(self.program, {
            'dsGlareKnee': knee, 'dsGlareSlope': slope, 'dsGlarePeak': peak,
            'exposure': exposure})
        return image[1, :, 1].copy()

    def test_seuil_nul_image_du_jeu(self):
        game = self.ramp(0)
        self.assertGreater(float(game[128]), 0.99, 'le jeu sature des une lumiere moyenne')

    def test_lampe_attenuee_details_gardes(self):
        for exposure in (1.4, 2.6):
            ours = self.ramp(0.8, exposure=exposure)
            self.assertLess(float(ours.max()), 0.85, 'jamais blanc')
            self.assertGreater(float(ours.max()), 0.4, 'une lampe reste vive')
            self.assertTrue((np.diff(ours) >= 0).all(), 'plus eclaire = plus clair')
            self.assertGreater(float(ours[255] - ours[128]), 0.05, 'du relief dans la lumiere')

    def test_plafond_meme_avec_le_bloom(self):
        """Plafonds de config.lua, bloom de game/shaders/bloom.lua ajouté (aplat éclairé)."""
        lua = (SCRIPTS / 'config.lua').read_text(encoding='utf-8')
        for name in ('nvgGlare', 'zombieGlare'):
            knee, slope, peak = (float(v) for v in re.search(
                rf'{name} = \{{ knee = ([0-9.]+), slope = ([0-9.]+), peak = ([0-9.]+)', lua).groups())
            shown = self.ramp(knee, slope, 1.4, peak)
            value = -1.4 * np.log(1 - np.minimum(shown, 0.999))
            bloomed = value * (1 + np.clip(value - 0.55, 0, 2.0) * 0.65)
            self.assertLess(float((1 - np.exp(-bloomed / 1.4)).max()), 0.87, f'{name} : pas de flash')
            self.assertTrue((np.diff(shown) >= 0).all(), 'transition continue')
            self.assertGreater(float(self.ramp(knee, slope, 2.6, peak).max()), 0.25, 'lampe utile')

    def test_zones_sombres_inchangees(self):
        game, ours = self.ramp(0), self.ramp(0.8, peak=1.6)
        dark = game < 0.19  # 0,8 * 0,7 / 2,6 : sous le seuil
        self.assertGreater(int(dark.sum()), 20)
        self.assertLess(float(np.abs(game - ours)[dark].max()), 0.005)


class TestCloudShader(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.screen = Offscreen(480, 270)
        cls.program = cls.screen.program(lua_shader('ambient_overlay'))

    def clouds(self, view=(0, 0, 960, 540), time=0.0):
        rect = [v / 150.0 for v in view]
        return self.screen.render(self.program, {
            'u_time': time, 'u_rect': rect, 'u_alphaMax': 0.46, 'u_alphaFloor': 0.05}).copy()

    def test_visibles_mais_transparents(self):
        alpha = self.clouds()[..., 3]
        self.assertLessEqual(float(alpha.max()), 0.47, 'jamais opaque')
        self.assertGreater(float(alpha.max()), 0.38, 'les coeurs de nuage existent')
        self.assertGreater(float(alpha.mean()), 0.12, 'nettement visible')
        self.assertLess(float(alpha.mean()), 0.35, 'on voit au travers')
        self.assertGreater(float(alpha.std()), 0.07, 'des formes, pas un voile uni')

    def test_brouillard_epais(self):
        """Vague « brouillard » : la vue baisse loin du joueur, sans éblouir."""
        lua = (SCRIPTS / 'config.lua').read_text(encoding='utf-8')
        fog = {key: float(re.search(rf'{key} = ([0-9.]+)', lua.split('fog = { near')[1]
                                    if key != 'near' else 'near' + lua.split('fog = { near')[1]).group(1))
               for key in ('near', 'far', 'alphaFloor', 'alphaMax', 'light')}
        cell = 150.0
        image = self.screen.render(self.program, {
            'u_time': 0.0, 'u_rect': [v / cell for v in (0, 0, 960, 540)],
            'u_alphaMax': fog['alphaMax'], 'u_alphaFloor': fog['alphaFloor'],
            'u_fog': (480 / cell, 270 / cell, fog['near'] / cell, fog['far'] / cell)}).copy()
        neutral = self.screen.render(self.program, {'u_fog': (0, 0, 0, 0),
            'u_alphaMax': 0.46, 'u_alphaFloor': 0.05}).copy()
        self.assertTrue(np.array_equal(neutral, self.clouds()), 'neutre = nuages ordinaires')
        y, x = np.mgrid[0:270, 0:480]
        dist = np.hypot(x * 2 - 480, y * 2 - 270)
        alpha = image[..., 3]
        self.assertLess(float(alpha[dist < fog['near']].max()), 0.25, 'on voit a ses pieds')
        self.assertGreater(float(alpha[dist > fog['far']].min()), 0.65, 'epais plus loin')
        self.assertLess(float(alpha.max()), 0.95, 'jamais un mur opaque')

        def glow(rgba, light):
            return float((rgba[..., :3].max(axis=2) * rgba[..., 3] * light).max())
        self.assertLessEqual(glow(image, fog['light']), glow(neutral, 1.0),
                             'moins lumineux que les nuages')

    def test_animes(self):
        delta = np.abs(self.clouds(time=3.0)[..., 3] - self.clouds()[..., 3])
        self.assertGreater(float(delta.mean()), 0.01)

    def test_ancres_au_monde(self):
        a = self.clouds(view=(0, 0, 960, 540))[..., 3]
        b = self.clouds(view=(80, 40, 960, 540))[..., 3]   # 40 et 20 pixels ici
        self.assertLess(float(np.abs(a[20:, 40:] - b[:-20, :-40]).mean()), 0.01)
        self.assertGreater(float(np.abs(a - b).mean()), 0.02, 'l image, elle, a bouge')

    def test_miroir_numpy_representatif(self):
        import importlib.util
        path = SCRIPTS.parents[1] / 'tools' / 'generate_ambient_clouds.py'
        spec = importlib.util.spec_from_file_location('generate_ambient_clouds', path)
        gen = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(gen)
        # sin() en 64 bits donne un autre tirage que le GPU : seule la statistique
        # sur une grande zone est comparable, pas la forme des nuages.
        view = (0, 0, 9600, 5400)
        _rgb, alpha = gen.simulate_shader_frame(0.0, 480, 270, view=view)
        real = self.clouds(view=view)[..., 3]
        self.assertAlmostEqual(float(alpha.mean()), float(real.mean()), delta=0.03)
        self.assertAlmostEqual(float(alpha.std()), float(real.std()), delta=0.03)


class TestNvgColours(unittest.TestCase):
    """Lunettes (gasmask_view.lua) : vert pleine, ambre franc faible, jamais marron, pas de cercle."""

    W, H = 64, 36
    NVG = np.array([0.57, 1.0, 0.77])  # nvgColorMult du jeu

    @classmethod
    def setUpClass(cls):
        cls.screen = Offscreen(cls.W, cls.H)
        cls.composite = cls.screen.program(lua_block('gasmask_view', r'view\.SHADER_GLSL'))
        cls.teinte = cls.screen.program(lua_block('gasmask_view', r'view\.TINT_GLSL'))
        cls.tube = cls.screen.program(
            'uniform vec4 love_ScreenSize;\n' + lua_block('gasmask_view', r'view\.TUBE_GLSL'))

    def pixel(self, program, rgb, uniforms):
        self.screen.texture(np.full((self.H, self.W, 3), rgb, dtype=np.float64))
        return self.screen.render(program, uniforms)[self.H // 2, self.W // 2, :3].copy()

    def seen(self, rgb, virage):
        return self.pixel(self.composite, rgb, {
            'u_tube': (1.0, virage, 0, 0), 'u_blur': (1e-6, 1e-6),
            'u_press': (0.5, 0.5, 0, self.W / self.H)})

    def glass(self, rgb, virage):
        light = (0.62 + 0.38 * virage, 1 - 0.16 * virage, 0.68 - 0.24 * virage)  # goggleLight()
        return self.pixel(self.teinte, rgb, {'u_light': light})

    @staticmethod
    def brown(rgb):
        """Orange ou jaune sombre et saturé."""
        hue, sat, value = colorsys.rgb_to_hsv(*rgb)
        return 10 <= hue * 360 <= 65 and sat > 0.35 and 0.12 < value < 0.55

    def test_vert_batterie_pleine(self):
        for level in (0.15, 0.4, 0.8):
            for virage in (0.0, 0.14, 0.34):
                hue = colorsys.rgb_to_hsv(*self.seen(self.NVG * level, virage))[0] * 360
                self.assertAlmostEqual(hue, 147, delta=8, msg=f'{level} virage {virage}')

    def test_ambre_franc_batterie_faible(self):
        for virage in (0.58, 0.82, 1.0):
            for level in (0.25, 0.4, 0.8):
                hue, sat, value = colorsys.rgb_to_hsv(*self.seen(self.NVG * level, virage))
                self.assertTrue(40 <= hue * 360 <= 50 and sat > 0.9 and value > 0.6,
                                f'{level} virage {virage} : {hue * 360:.0f} {sat:.2f} {value:.2f}')

    def test_jamais_marron(self):
        """Noir et plage visible. Entre 0,1 et 0,18 de vert, le fondu du noir à l'ambre reste
        une ombre sombre : non compté, aucune rampe continue ne l'évite."""
        for virage in (0.0, 0.14, 0.34, 0.58, 0.82, 1.0):
            out = self.seen((0, 0, 0), virage)
            self.assertEqual(float(out.max()), 0.0, 'le noir reste noir')
            self.assertEqual(float(self.glass((0, 0, 0), virage).max()), 0.0)
            for level in (0.02, 0.05, 0.08, 0.2, 0.25, 0.3, 0.4, 0.55, 0.7, 0.85, 1.0):
                out = self.seen(self.NVG * level, virage)
                self.assertFalse(self.brown(out), f'vert {level} virage {virage} : {out}')
                out = self.glass((level,) * 3, virage)
                self.assertFalse(self.brown(out), f'verre gris {level} virage {virage} : {out}')

    def test_le_sang_reste_rouge(self):
        for virage in (0.0, 0.34, 0.58, 1.0):
            for see in (self.seen, self.glass):
                r, g, b = see((0.45, 0.03, 0.03), virage)
                self.assertTrue(r > 3 * g and r > 3 * b, f'virage {virage} : {(r, g, b)}')

    def grain(self, field, virage, amount):
        return self.screen.render(self.tube, {
            'u_tube': (field, virage, amount, 1.0),
            'love_ScreenSize': (self.W, self.H, 1, 1)}).copy()

    def test_ni_cercle_ni_lisere(self):
        for field in (0.3, 0.75, 1.4):  # iris qui s'ouvre, tube à bout, tube neuf
            image = self.grain(field, 1.0, 0.46)
            self.assertLess(float(image[..., 3].max()), 0.2, 'du grain, aucun bord opaque')
            self.assertTrue(np.array_equal(image, self.grain(1.4, 1.0, 0.46)),
                            'le champ ne se dessine plus')

    def test_grain_sur_le_noir_jamais_marron(self):
        for virage in (0.0, 0.34, 0.58, 1.0):
            image = self.grain(0.75, virage, 0.46)
            shown = (image[..., :3] * image[..., 3:4]).reshape(-1, 3)
            self.assertGreater(float(shown.max()), 0.05, 'le grain reste')
            self.assertFalse(any(self.brown(p) for p in np.unique(shown, axis=0)))


class TestUiTintShader(unittest.TestCase):
    """Interface verte : bleus et rouges du jeu (game.UI_COLORS) deviennent verts."""

    @classmethod
    def setUpClass(cls):
        cls.screen = Offscreen(4, 4)
        code = lua_shader('ui_tint').replace('Texel(tex, uv)', 'u_pixel')
        cls.program = cls.screen.program('uniform vec4 u_pixel;\n' + code)

    def colour(self, *rgb, alpha=255):
        image = self.screen.render(self.program,
                                   {'u_pixel': [v / 255 for v in (*rgb, alpha)]})
        return [round(v * 255) for v in image[1, 1]]

    def test_la_fleche_du_jeu_garde_son_rouge(self):
        def seen(rect, rgb):
            image = self.screen.render(self.program,
                                       {'u_pixel': [v / 255 for v in (*rgb, 255)], 'dsKeep': rect})
            return [round(v * 255) for v in image[1, 1]][:3]
        whole, away = [-1.0, -1.0, 2.0, 2.0], [0.0, 0.0, 0.0, 0.0]
        for red in ((221, 34, 60), (170, 7, 49)):
            self.assertEqual(seen(whole, red), list(red))
            self.assertNotEqual(seen(away, red), list(red))

    @staticmethod
    def luma(rgb):
        return 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]

    def test_bleus_et_rouges_deviennent_verts(self):
        for source in ((204, 230, 255), (64, 95, 135), (5, 26, 31), (83, 152, 209),
                       (255, 76, 73), (119, 34, 34), (183, 38, 38), (204, 32, 32),
                       (255, 138, 127), (193, 141, 150)):
            r, g, b = self.colour(*source)[:3]
            self.assertTrue(g >= r and g > b, f'{source} -> {(r, g, b)}')

    def test_danger_distinct_et_contraste_garde(self):
        red, blue = self.colour(183, 38, 38), self.colour(64, 95, 135)
        def hue(rgb):
            return colorsys.rgb_to_hsv(*[v / 255 for v in rgb[:3]])[0] * 360
        self.assertGreater(hue(blue) - hue(red), 45, 'citron contre emeraude')
        self.assertGreater(self.luma(red), 1.4 * self.luma((183, 38, 38)), 'le danger eclaircit')
        for source in ((204, 230, 255), (64, 95, 135), (22, 27, 51)):
            self.assertLessEqual(self.luma(self.colour(*source)), self.luma(source) + 3)

    def test_curseur_accent_rouge_devient_vert(self):
        # textures/cursor.png et cursor_click.png du jeu : accent rouge, gris.
        for source in ((221, 34, 60), (116, 12, 12), (203, 23, 49), (170, 7, 49)):
            r, g, b = self.colour(*source)[:3]
            self.assertTrue(g > r and g > b, f'{source} -> {(r, g, b)}')
        for source in ((218, 220, 214), (142, 145, 141)):
            self.assertLessEqual(max(abs(a - b) for a, b in
                                     zip(self.colour(*source)[:3], source)), 3, source)

    def test_autres_couleurs_inchangees(self):
        for source in ((255, 255, 255), (0, 0, 0), (215, 219, 206), (238, 125, 50),
                       (216, 212, 201), (60, 200, 90)):
            self.assertLessEqual(max(abs(a - b) for a, b in
                                     zip(self.colour(*source)[:3], source)), 3, source)
        self.assertEqual(self.colour(183, 38, 38, alpha=100)[3], 100)


if __name__ == '__main__':
    unittest.main(verbosity=2)
