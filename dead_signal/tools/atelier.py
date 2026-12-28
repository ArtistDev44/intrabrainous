#!/usr/bin/env python3
"""DEAD SIGNAL : fait tourner hors du jeu les peintres Lua du mod (scripts/pixels.lua et ses clients).

Le mod ne livre aucune image tiree du jeu : zombies et tenue du joueur sont peints au
chargement par du code Lua. Cet atelier execute ce meme code avec LuaJIT sur les planches
extraites localement du jeu (_reference, jamais distribue), pour les essais et les apercus.

  from atelier import peindre
  images, texte = peindre(["bs_actor_animations"], "rendre(...)")   # voir peindre()
"""
import os, struct, subprocess, tempfile
from pathlib import Path
from PIL import Image

ICI = Path(__file__).resolve().parent
RACINE = ICI.parent.parent
LUAJIT = RACINE / '_reference' / 'luajit-src' / 'src' / 'luajit'
PLANCHES = RACINE / '_reference' / 'game_extracted' / 'textures' / 'spritesheets'

AMORCE = r'''
package.path = '%(mod)s/files/?.lua;%(mod)s/tools/tests/?.lua;' .. package.path
local DOSSIER, PLANCHES = '%(tmp)s', '%(planches)s'
local function lire(p) local f = assert(io.open(p, 'rb')) local s = f:read('*a') f:close() return s end
-- ImageData imitee : seulement ce que scripts/pixels.lua utilise.
local function donnees(w, h, s)
	local d = { w = w, h = h, s = s }
	function d.getWidth() return w end
	function d.getHeight() return h end
	function d.getString(self) return self.s end
	function d.paste(self, src, dx, dy, sx, sy, sw, sh)
		assert(dx == 0 and dy == 0 and sw == w and sh == h, 'collage partiel non imite')
		local lignes = {}
		for y = 0, sh - 1 do
			local i = ((sy + y) * src.w + sx) * 4
			lignes[y + 1] = src.s:sub(i + 1, i + sw * 4)
		end
		self.s = table.concat(lignes)
	end
	return d
end
local api = { image = { newImageData = function(a, h, format, s)
	if type(a) == 'number' then return donnees(a, h, s or ('\0'):rep(a * h * 4)) end
	local brut = lire(DOSSIER .. '/' .. a:match('([^/]+)%%.png$') .. '.brut')
	local w, hh = brut:match('^(%%d+) (%%d+)\n')
	return donnees(tonumber(w), tonumber(hh), brut:sub(#w + #hh + 3))
end } }
-- Cadres du jeu, comme quadLoader.allQuads : nom -> { x, y, w, h, sheet }.
local function cadres(planche)
	local t = {}
	for l in io.lines(PLANCHES .. '/' .. planche .. '.txt') do
		local n, x, y, w, h = l:match('^(.-) = (-?%%d+) (-?%%d+) (%%d+) (%%d+)')
		if n then t[n] = { x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h), sheet = planche } end
	end
	return t
end
-- rendre(nom, w, h, octets) : une image de sortie.
local sortie = assert(io.open(DOSSIER .. '/sortie.bin', 'wb'))
local function rendre(nom, w, h, s) assert(#s == w * h * 4, nom) sortie:write(nom, ' ', w, ' ', h, '\n', s) end
'''


def peindre(planches, code):
    """Execute `code` (Lua) avec api, cadres(planche), rendre(nom, w, h, octets) ; rend {nom: Image} et le texte imprime."""
    with tempfile.TemporaryDirectory() as tmp:
        for p in planches:
            im = Image.open(PLANCHES / (p + '.png')).convert('RGBA')
            Path(tmp, p + '.brut').write_bytes(b'%d %d\n' % im.size + im.tobytes())
        script = Path(tmp, 'atelier.lua')
        script.write_text(AMORCE % {'mod': ICI.parent, 'tmp': tmp, 'planches': PLANCHES} + code + '\nsortie:close()\n', encoding='utf-8')
        r = subprocess.run([str(LUAJIT), str(script)], capture_output=True, text=True, cwd=tmp)
        if r.returncode: raise RuntimeError(r.stderr or r.stdout)
        brut, images, i = Path(tmp, 'sortie.bin').read_bytes(), {}, 0
        while i < len(brut):
            j = brut.index(b'\n', i); nom, w, h = brut[i:j].decode().rsplit(' ', 2); w, h = int(w), int(h); j += 1
            images[nom] = Image.frombytes('RGBA', (w, h), brut[j:j + w * h * 4]); i = j + w * h * 4
        return images, r.stdout


def disponible(): return LUAJIT.exists() and (PLANCHES / 'bs_actor_animations.png').exists()


if __name__ == '__main__':
    ims, texte = peindre(['bs_actor_animations'], """
local pixels = require('scripts/pixels')
local s = pixels.gameSheet(api, 'bs_actor_animations')
local q = cadres('bs_actor_animations')['player_unarmed_idle_1']
local m, c = pixels.crop(api, s, q.x, q.y, q.w, q.h), {}
for y = 0, q.h - 1 do for x = 0, q.w - 1 do c[#c + 1] = pixels.pack(pixels.get(m, x, y)) end end
rendre('essai', q.w, q.h, pixels.join(c, #c)) print(s.data.w, m.w)""")
    im = Image.open(PLANCHES / 'bs_actor_animations.png').convert('RGBA')
    print(texte.strip(), ims['essai'].size, len(set(ims['essai'].getdata())))
