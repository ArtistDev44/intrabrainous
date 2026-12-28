-- DEAD SIGNAL — tests du chemin VISUEL de conversion globale (mode zombie hors
-- QUARANTAINE) et du contrat de teinte. Reproduit la chaîne réelle prouvée par
-- désassemblage (_reference/api_dump) au lieu de tester applyVisual isolé :
--   - goon.registerSkinColor(nom,h,s,v) : appel DOT, insère {nom,{h/360,s/100,v/100}}
--     dans goon.skinColors (goon.lua child548) ; vanilla en pose 5 (IDs 1-5,
--     main chunk pc 654-703 : Default(0,0,0), Black(32,90,25), Dark(32,38,50),
--     Yellow(45,100,100), Pale(66,30,100)) → nos IDs sont 6/7/8/9 ;
--   - npc:setSkinColor(id) : pose skinColorID PUIS skinColor=goon.skinColors[id][2]
--     (goon.lua child540) — lève sur ID invalide APRÈS avoir posé skinColorID,
--     puis avatar:onSkinColorChanged(skinColor) si l'avatar existe ;
--   - player_avatar:onSkinColorChanged → setSkinColor sur curActiveAnims
--     (player_avatar.lua child31) ;
--   - shader actorHueShift (game/shaders/actor_hueshift.lua.txt, GLSL dumpé) :
--     ne recolore QUE les pixels « carnation » (tan rgb(196,158,115) hue ±0.3 et
--     sat 0.45±0.1, ou ton sombre rgb(97,44,68) ±0.1) ; hue remplacé, s/v multipliés.
-- Couvre : convertNPC/convertExistingEnemies (chemin global) avec relecture
-- verifyVisual, compteur stats.visualUnconfirmed, repli paresseux de
-- registerSkins, échec franc sur classe non-goon, et le contrat SKIN_COLORS.
package.path = package.path .. ';../../files/?.lua;./?.lua'

_G.print = function() end -- log.write appelle print ; sortie gardée pour T.run

local T = require('test_harness')
local zt = require('scripts/zombie_types')
local gm = require('scripts/global_mode')
local config = require('scripts/config')
local log = require('scripts/log')

local PLAYER_BIT = 1
local ENEMY_BIT = 2

-- ---------------------------------------------------------------------------
-- Mocks fidèles au bytecode
-- ---------------------------------------------------------------------------

--- Classe goon mockée telle que child548 + main chunk (5 teintes vanilla).
local function newGoonClass()
	local goonClass = { skinColors = {} }
	local vanilla = {
		{ 'Default', 0, 0, 0 }, { 'Black', 32, 90, 25 }, { 'Dark', 32, 38, 50 },
		{ 'Yellow', 45, 100, 100 }, { 'Pale', 66, 30, 100 },
	}
	for _, v in ipairs(vanilla) do
		goonClass.skinColors[#goonClass.skinColors + 1] =
			{ v[1], { v[2] / 360, v[3] / 100, v[4] / 100 } }
	end
	-- child548 : params=4, appel DOT (pas de self).
	function goonClass.registerSkinColor(name, h, s, v)
		table.insert(goonClass.skinColors, { name, { h / 360, s / 100, v / 100 } })
	end
	return goonClass
end

--- NPC mock avec setSkinColor fidèle à child540 : skinColorID posé AVANT la
-- résolution de la couleur (qui lève sur ID invalide), puis notification avatar.
local function newSkinNPC(goonClass, overrides)
	local npc = {
		FIGHTER = true,
		relationshipBitmask = ENEMY_BIT,
		weapon = {},
		avatar = { colors = {} },
	}
	function npc:removeWeapon() self.weapon = nil end
	function npc:setSkinColor(id)
		self.skinColorID = id -- pc 0 : posé AVANT tout, même si ça lève ensuite
		local entry = goonClass.skinColors[id]
		if not entry then
			error('attempt to index a nil value (goon.skinColors[' .. tostring(id) .. '])')
		end
		self.skinColor = entry[2] -- pc 4-5
		if self.avatar and self.avatar.onSkinColorChanged then
			self.avatar:onSkinColorChanged(self.skinColor) -- pc 6-13
		end
	end
	function npc.avatar:onSkinColorChanged(color)
		self.colors[#self.colors + 1] = color
	end
	if overrides then
		for k, v in pairs(overrides) do npc[k] = v end
	end
	return npc
end

--- Contrôleur mock minimal pour convertNPC/convertExistingEnemies.
local function newMockController(overrides)
	local c = { zombies = {}, rng = T.makeRng(4242) }
	function c:applyZombieStats() end
	function c:applyZombieVoice() end
	function c:wrapZombieBlood() return true end
	function c:activateZombieHunt() return true end
	function c:dbg() end
	if overrides then
		for k, v in pairs(overrides) do c[k] = v end
	end
	return c
end

local function saveGlobals(names)
	local saved = {}
	for _, name in ipairs(names) do saved[name] = _G[name] end
	return saved
end

local function restoreGlobals(saved)
	for name, value in pairs(saved) do _G[name] = value end
end

--- Installe l'environnement « jeu » mocké : classe goon + actor + joueur.
-- Retourne { goonClass, restore }.
local function withGameEnv(fn)
	local saved = saveGlobals({ 'actor', 'getPlayerActor', 'game' })
	local goonClass = newGoonClass()
	_G.actor = {
		registeredByID = { goon = goonClass },
		RELATIONSHIP_BITVALUES = { PLAYER = PLAYER_BIT, NPC_ENEMY = ENEMY_BIT },
	}
	_G.getPlayerActor = function() return { id = 'player' } end
	local oldSkinID = zt.skinID
	zt.skinID = { normal = nil, sprinter = nil, tank = nil }
	local ok, err = pcall(fn, goonClass)
	zt.skinID = oldSkinID
	restoreGlobals(saved)
	if not ok then error(err) end
end

-- ---------------------------------------------------------------------------
-- Enregistrement des teintes (chaîne goon réelle mockée)
-- ---------------------------------------------------------------------------

T.test('registerSkins : IDs 6 à 11 après les 5 teintes vanilla, HSV normalisé stocké', function()
	withGameEnv(function(goonClass)
		T.assertTrue(zt.registerSkins(), 'registerSkins doit réussir')
		T.assertEqual(zt.skinID.normal, 6, 'normal = 1re teinte custom après les 5 vanilla')
		T.assertEqual(zt.skinID.sprinter, 7)
		T.assertEqual(zt.skinID.tank, 8)
		T.assertEqual(zt.skinID.spitter, 9)
		T.assertEqual(zt.skinID.exploder, 10)
		T.assertEqual(zt.skinID.screamer, 11)
		local def = zt.SKIN_COLORS.normal
		local stored = goonClass.skinColors[6]
		T.assertEqual(stored[1], def[1], 'nom stocké')
		T.assertNear(stored[2][1], def[2] / 360, 1e-9, 'h/360')
		T.assertNear(stored[2][2], def[3] / 100, 1e-9, 's/100')
		T.assertNear(stored[2][3], def[4] / 100, 1e-9, 'v/100')
		-- idempotent : pas de doublon si rappelé
		zt.registerSkins()
		T.assertEqual(#goonClass.skinColors, 11, 'pas de double enregistrement')
	end)
end)

-- ---------------------------------------------------------------------------
-- Chemin global : convertNPC avec relecture visuelle
-- ---------------------------------------------------------------------------

T.test('convertNPC (chemin global) : teinte appliquée PUIS confirmée par relecture', function()
	withGameEnv(function(goonClass)
		zt.registerSkins()
		local npc = newSkinNPC(goonClass)
		local controller = newMockController()
		log.clear()
		local converted, visualOk = gm.convertNPC(controller, npc, 'normal')
		T.assertTrue(converted, 'la conversion comportementale doit réussir')
		T.assertTrue(visualOk, 'le visuel doit être confirmé par relecture')
		T.assertEqual(npc.skinColorID, zt.skinID.normal, 'skinColorID posé par setSkinColor')
		T.assertEqual(npc.skinColor, goonClass.skinColors[zt.skinID.normal][2],
			'skinColor = goon.skinColors[id][2] (child540)')
		T.assertEqual(#npc.avatar.colors, 1, 'avatar:onSkinColorChanged notifié une fois')
		T.assertEqual(npc.avatar.colors[1], npc.skinColor)
		T.assertTrue(zt.verifyVisual(npc, 'normal'))
		T.assertFalse(string.find(log.getBuffer(), 'NON confirmée', 1, true) ~= nil,
			'aucun log d échec visuel quand tout est confirmé')
	end)
end)

T.test('convertExistingEnemies (chemin global) : tous confirmés, visualUnconfirmed=0', function()
	withGameEnv(function(goonClass)
		zt.registerSkins()
		local npcs = { newSkinNPC(goonClass), newSkinNPC(goonClass), newSkinNPC(goonClass) }
		local controller = newMockController()
		local stats = gm.convertExistingEnemies(controller, {
			npcs = npcs, player = { id = 'player' },
		})
		T.assertEqual(stats.converted, 3)
		T.assertEqual(stats.visualUnconfirmed, 0, 'aucun échec visuel sur mocks fidèles')
		T.assertEqual(stats.failed, 0)
		-- chaque entrée trackée porte une catégorie dont le visuel est confirmé
		T.assertEqual(#controller.zombies, 3)
		for i, entry in ipairs(controller.zombies) do
			T.assertTrue(zt.verifyVisual(entry.actor, entry.category),
				'visuel confirmé pour l entrée ' .. i .. ' (' .. tostring(entry.category) .. ')')
			T.assertEqual(entry.actor.skinColorID, zt.skinID[entry.category])
		end
	end)
end)

T.test('ID invalide : setSkinColor avorté DÉTECTÉ et journalisé (fin du silence)', function()
	withGameEnv(function(goonClass)
		zt.registerSkins()
		-- Corrompt l'ID : 99 n'existe pas dans skinColors (9 entrées).
		zt.skinID.normal = 99
		local npc = newSkinNPC(goonClass)
		local controller = newMockController()
		log.clear()
		local converted, visualOk = gm.convertNPC(controller, npc, 'normal')
		T.assertTrue(converted, 'la conversion comportementale survit à l échec visuel')
		T.assertFalse(visualOk, 'le visuel avorté doit être détecté')
		-- état à moitié appliqué, désormais VISIBLE : ID posé, couleur intacte
		T.assertEqual(npc.skinColorID, 99, 'child540 pose skinColorID avant de lever')
		T.assertEqual(npc.skinColor, nil, 'la couleur n a pas été appliquée')
		T.assertFalse(zt.verifyVisual(npc, 'normal'))
		T.assertTrue(string.find(log.getBuffer(), 'conversion visuelle NON confirmée', 1, true) ~= nil,
			'échec visuel journalisé fort : ' .. log.getBuffer())
		-- et le compteur de convertExistingEnemies le remonte
		local npc2 = newSkinNPC(goonClass, { __dsConvertedCategory = 'normal' }) -- classe imposée
		local stats = gm.convertExistingEnemies(newMockController(), {
			npcs = { npc2 }, player = { id = 'player' },
		})
		T.assertEqual(stats.converted, 1)
		T.assertEqual(stats.visualUnconfirmed, 1, 'échec visuel compté dans les stats')
	end)
end)

T.test('repli paresseux : applySkin ré-enregistre si le boot a échoué', function()
	withGameEnv(function(goonClass)
		-- skinID tous nil (boot manqué) mais API goon présente :
		local npc = newSkinNPC(goonClass)
		T.assertTrue(zt.applySkin(npc, 'normal'), 'applySkin doit rétablir l enregistrement')
		T.assertTrue(zt.skinID.normal ~= nil, 'ID ré-enregistré paresseusement')
		T.assertEqual(npc.skinColorID, zt.skinID.normal)
		T.assertTrue(zt.verifyVisual(npc, 'normal'))
	end)
end)

T.test('repli paresseux sans API goon : échec franc, pas de plantage', function()
	local saved = saveGlobals({ 'actor' })
	_G.actor = nil -- API absente
	local oldSkinID = zt.skinID
	zt.skinID = { normal = nil, sprinter = nil, tank = nil }
	local ok, err = pcall(function()
		local npc = { setSkinColor = function() end }
		T.assertFalse(zt.applySkin(npc, 'normal'), 'sans API goon, pas de teinte possible')
		T.assertFalse(zt.verifyVisual(npc, 'normal'))
	end)
	zt.skinID = oldSkinID
	restoreGlobals(saved)
	if not ok then error(err) end
end)

T.test('classe non-goon : setSkinColor absent → échec franc journalisé', function()
	withGameEnv(function(goonClass)
		zt.registerSkins()
		local npc = { FIGHTER = true } -- pas de setSkinColor
		log.clear()
		T.assertFalse(zt.applySkin(npc, 'tank'))
		T.assertTrue(string.find(log.getBuffer(), 'setSkinColor absent', 1, true) ~= nil,
			'absence d API journalisée : ' .. log.getBuffer())
		T.assertFalse(zt.verifyVisual(npc, 'tank'))
	end)
end)

T.test('verifyVisual : détecte l état à moitié appliqué et exige les deux champs', function()
	withGameEnv(function(goonClass)
		zt.registerSkins()
		local id = zt.skinID.normal
		T.assertFalse(zt.verifyVisual(nil, 'normal'))
		T.assertFalse(zt.verifyVisual({}, 'normal'), 'aucun champ posé')
		T.assertFalse(zt.verifyVisual({ skinColorID = id }, 'normal'),
			'ID posé mais couleur absente = setSkinColor avorté')
		T.assertFalse(zt.verifyVisual({ skinColorID = id + 100, skinColor = { 0, 0, 0 } }, 'normal'),
			'mauvais ID')
		T.assertTrue(zt.verifyVisual({ skinColorID = id, skinColor = { 0.29, 0.75, 0.55 } }, 'normal'))
		-- skinID absent : rien à vérifier, retour false (signal pour l appelant)
		local oldSkinID = zt.skinID
		zt.skinID = { normal = nil, sprinter = nil, tank = nil }
		T.assertFalse(zt.verifyVisual({ skinColorID = 6, skinColor = { 0, 0, 0 } }, 'normal'))
		zt.skinID = oldSkinID
	end)
end)

-- ---------------------------------------------------------------------------
-- Contrat SKIN_COLORS vis-à-vis du shader dumpé
-- ---------------------------------------------------------------------------

T.test('SKIN_COLORS : plages HSV valides, skip shader non nul, hues distincts', function()
	local seen = {}
	for _, cat in ipairs({ 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer' }) do
		local def = zt.SKIN_COLORS[cat]
		T.assertTrue(type(def) == 'table' and #def == 4, cat .. ' : format {nom,h,s,v}')
		local h, s, v = def[2], def[3], def[4]
		T.assertTrue(h >= 0 and h <= 360, cat .. ' : h dans [0,360]')
		T.assertTrue(s >= 0 and s <= 100, cat .. ' : s dans [0,100]')
		T.assertTrue(v >= 0 and v <= 100, cat .. ' : v dans [0,100]')
		-- skip = r+g+b du vertex attribute ; 0 désactive le shader (défaut vanilla)
		T.assertTrue(h / 360 + s / 100 + v / 100 > 0,
			cat .. ' : somme non nulle, le shader ne doit pas skipper')
		for other, oh in pairs(seen) do
			local d = math.abs(h - oh)
			d = math.min(d, 360 - d)
			T.assertTrue(d >= 20, cat .. ' et ' .. other .. ' : hues trop proches (' .. d .. '°)')
		end
		seen[cat] = h
	end
	-- sprinter ne doit pas retomber sur la teinte vanilla « Pale » (66,30,100),
	-- qui rendait l'ancien réglage quasi invisible.
	local sp = zt.SKIN_COLORS.sprinter
	T.assertFalse(sp[2] == 66 and sp[3] == 30 and sp[4] == 100,
		'sprinter ne doit pas copier la teinte vanilla Pale')
	T.assertTrue(sp[3] > 30, 'sprinter plus saturé que Pale vanilla (multiplicateur s)')
end)

-- ---------------------------------------------------------------------------
-- Sémantique du shader émulée depuis le GLSL dumpé (documentation par test)
-- ---------------------------------------------------------------------------

local function rgb2hsv(r, g, b)
	local maxc, minc = math.max(r, g, b), math.min(r, g, b)
	local d = maxc - minc
	local h = 0
	if d > 0 then
		if maxc == r then h = ((g - b) / d) % 6
		elseif maxc == g then h = (b - r) / d + 2
		else h = (r - g) / d + 4 end
		h = h / 6
	end
	local s = maxc > 0 and d / maxc or 0
	return h, s, maxc
end

--- Émule le pixel shader actorHueShift (GLSL dumpé) pour UN pixel.
-- Retourne h,s,v finaux et un booléen « recoloré ».
local function shaderPixel(r, g, b, colorH, colorS, colorV)
	local h, s, v = rgb2hsv(r, g, b)
	-- références du GLSL : tan rgb(196,158,115), sombre rgb(97,44,68)
	local skinH, skinS = rgb2hsv(196 / 255, 158 / 255, 115 / 255)
	local darkH, darkS = rgb2hsv(97 / 255, 44 / 255, 68 / 255)
	local hDelta = math.abs(0.5 - math.abs(h - skinH))
	local sDelta = math.abs(0.45 - s)
	local matched = (hDelta > 0.2 and sDelta < 0.1)
		or (math.abs(h - darkH) <= 0.1 and math.abs(s - darkS) <= 0.1)
	if not matched then return h, s, v, false end
	local gray = 0.21 * r + 0.71 * g + 0.08 * b
	local boost = math.max(1.0, 1.0 + gray)
	-- hsv.yz *= boost puis hsv2rgb(vec3(colorH, hsv.yz * colorSV))
	return colorH, s * boost * colorS, v * boost * colorV, true
end

T.test('shader émulé : visage tan recolore (hue remplacé), drap bleu INCHANGÉ (limite)', function()
	local def = zt.SKIN_COLORS.normal
	local cH, cS, cV = def[2] / 360, def[3] / 100, def[4] / 100
	-- pixel « peau » tan (196,158,115) : doit être recolore
	local h, s, v, matched = shaderPixel(196 / 255, 158 / 255, 115 / 255, cH, cS, cV)
	T.assertTrue(matched, 'le pixel carnation doit matcher la condition du shader')
	T.assertNear(h, cH, 1e-9, 'le hue du pixel est REMPLACÉ par celui de la teinte')
	local _, s0, v0 = rgb2hsv(196 / 255, 158 / 255, 115 / 255)
	T.assertTrue(v < v0, 'la valeur est multipliée par v/100 (visage assombri) : '
		.. tostring(v) .. ' vs ' .. tostring(v0))
	-- pixel « drap bleu » (60,80,160) : hue ~0.63, sat ~0.63 → hors conditions
	local bh, bs, bv, bmatched = shaderPixel(60 / 255, 80 / 255, 160 / 255, cH, cS, cV)
	T.assertFalse(bmatched, 'un vêtement bleu ne matche PAS : limite structurelle documentée')
	local bh0, bs0, bv0 = rgb2hsv(60 / 255, 80 / 255, 160 / 255)
	T.assertNear(bh, bh0, 1e-9, 'pixel non matché inchangé (hue)')
	T.assertNear(bs, bs0, 1e-9, 'pixel non matché inchangé (sat)')
	T.assertNear(bv, bv0, 1e-9, 'pixel non matché inchangé (valeur)')
end)

-- ---------------------------------------------------------------------------
-- Échelle de rendu par classe (setRenderScale)
-- ---------------------------------------------------------------------------

--- Avatar mock fidèle au bytecode : une table par acteur dont les méthodes
-- viennent de la métatable partagée (player_avatar.lua child44) ; setRenderScale
-- pose rScaleX/rScaleY (avatar.lua child48) et rééchelonne les anims courantes
-- (player_avatar.lua child42) ; une nouvelle anim relit rScaleX/rScaleY (child21).
local avatarClass = {}
avatarClass.__index = avatarClass
function avatarClass:setRenderScale(x, y)
	self.rScaleX, self.rScaleY = x, y
	for _, anim in ipairs(self.curActiveAnims) do anim.sx, anim.sy = x, y end
end
function avatarClass:setAnimation()
	self.curActiveAnims = { { sx = self.rScaleX, sy = self.rScaleY } }
end
local function newAvatar()
	return setmetatable({ rScaleX = 1, rScaleY = 1, curActiveAnims = { {}, {} } },
		avatarClass)
end

local function newScaledNPC()
	return {
		avatar = newAvatar(),
		setAnimVariant = function(self, name) self.animVar = name end,
	}
end

local function withSheets(fn)
	local oldStatus = zt.spriteStatus
	zt.spriteStatus = { normal = true, sprinter = true, tank = true, spitter = true,
		exploder = true, screamer = true, crawler = false }
	local ok, err = pcall(fn)
	zt.spriteStatus = oldStatus
	if not ok then error(err) end
end

T.test('échelle : applyVisual donne à chaque classe sa taille, relue par verifyVisual', function()
	withSheets(function()
		for cat, scale in pairs({ normal = 1, sprinter = 0.92, tank = 1.35, spitter = 1.08,
			exploder = 1.18, screamer = 1 }) do
			local npc = newScaledNPC()
			T.assertTrue(zt.applyVisual(npc, cat))
			T.assertEqual(npc.animVar, 'ds_zombie_' .. cat)
			T.assertNear(npc.avatar.rScaleX, scale, 1e-9, cat)
			T.assertNear(npc.avatar.rScaleY, scale, 1e-9, cat)
			T.assertTrue(zt.verifyVisual(npc, cat), cat .. ' confirmé')
		end
	end)
end)

T.test('échelle : conservée par une nouvelle anim, la mort (miroir) et la remise à 1', function()
	withSheets(function()
		local npc = newScaledNPC()
		zt.applyVisual(npc, 'tank')
		local avatar = npc.avatar
		avatar:setAnimation()
		T.assertNear(avatar.curActiveAnims[1].sx, 1.35, 1e-9, 'nouvelle animation')
		avatar:setRenderScale(-1, 1) -- mort : goon.lua, math.randsign()
		T.assertNear(avatar.rScaleX, -1.35, 1e-9, 'miroir de mort conservé')
		T.assertNear(avatar.curActiveAnims[1].sy, 1.35, 1e-9, 'cadavre à la taille du tank')
		T.assertTrue(zt.verifyVisual(npc, 'tank'), 'le miroir n est pas une erreur')
		zt.applyVisual(npc, 'tank') -- réapplication : ni cumul ni miroir perdu
		T.assertNear(avatar.rScaleX, -1.35, 1e-9)
		T.assertNear(avatar.rScaleY, 1.35, 1e-9)
		avatar:setRenderScale(1, 1) -- fin de geste, sortie de l'état mort
		T.assertNear(avatar.rScaleX, 1.35, 1e-9)
	end)
end)

T.test('échelle : ni la classe avatar ni les autres acteurs ne sont touchés', function()
	withSheets(function()
		local shared = avatarClass.setRenderScale
		zt.applyVisual(newScaledNPC(), 'tank')
		T.assertEqual(avatarClass.setRenderScale, shared, 'méthode partagée intacte')
		local vanilla = newAvatar()
		vanilla:setRenderScale(1, 1)
		T.assertEqual(vanilla.rScaleX, 1)
		local normal = newScaledNPC()
		zt.applyVisual(normal, 'normal')
		T.assertEqual(rawget(normal.avatar, 'setRenderScale'), nil,
			'un normal garde la méthode vanilla')
	end)
end)

T.test('échelle : un refus du moteur garde l habillage mais est signalé', function()
	withSheets(function()
		local npc = newScaledNPC()
		npc.avatar.setRenderScale = function() error('refus moteur') end
		log.clear()
		T.assertTrue(zt.applyVisual(npc, 'tank'), 'la sheet est posée malgré tout')
		T.assertEqual(npc.animVar, 'ds_zombie_tank')
		T.assertFalse(zt.verifyVisual(npc, 'tank'), 'échelle absente = non confirmé')
		T.assertTrue(string.find(log.getBuffer(), 'échelle de rendu refusée', 1, true) ~= nil,
			'refus journalisé : ' .. log.getBuffer())
		-- avatar absent ou illisible : pas de plantage, rien à vérifier
		local bare = { setAnimVariant = function(self, name) self.animVar = name end }
		T.assertTrue(zt.applyVisual(bare, 'tank'))
		T.assertTrue(zt.verifyVisual(bare, 'tank'))
	end)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
