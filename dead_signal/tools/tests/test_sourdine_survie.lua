-- SOURDINE : documents facultatifs et caches (scripts/sourdine_survie.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local languages = { en = {}, fr = {} }
_G.translation = { defaultTexts = { en = {}, fr = {} }, addBulk = function(l, t)
	for k, v in pairs(t) do languages[l][k] = v end
end }
_G._T = function(_, default) return default end
local told, registered = {}, {}
package.loaded['scripts/game_ui'] = { notify = function(title, body) told[#told + 1] = body or title end,
	register = function(id) registered[id] = true end }
package.loaded['scripts/log'] = { write = function() end }

local player = { ammo = 0, max = 51, health = 100, maxHealth = 100,
	giveAmmo = function(self, _, n)
		local given = math.min(n, self.max - self.ammo)
		self.ammo = self.ammo + given
		return n - given, given
	end,
	getHealth = function(self) return self.health end, getMaxHealth = function(self) return self.maxHealth end,
	setHealth = function(self, v) self.health = v end }
_G.getPlayerActor = function() return player end

local survie = require('scripts/sourdine_survie')
local data = require('scripts/sourdine_survie_data')
local zones = require('scripts/sourdine_zones_1')
local plan = require('scripts/guide').new(zones.guide)
local chapter = data.sourdine_1

local dites, said = {}, {}
local function ctx()
	return { model = { markers = {} }, keyName = 'e', dites = dites,
		say = function(k) dites[k] = true said[#said + 1] = k end }
end
local owner = { zombies = {} }
local function search(cache)
	T.assertTrue(survie.key(cache.x, cache.y, ctx()), 'la touche doit lancer la fouille')
	for _ = 1, 30 do survie.update(owner, 0.1, cache.x, cache.y, ctx()) end
end
local function reset()
	player.ammo, player.health, dites, said = 0, 100, {}, {}
	survie.start('sourdine_1')
end

local function region(p)
	for i, rects in ipairs(zones.regions) do
		for _, r in ipairs(rects) do
			if p.x > r.x0 and p.x < r.x1 and p.y > r.y0 and p.y < r.y1 then return i end
		end
	end
end

T.test('documents et caches : dans le trajet, atteignables, à l écart des objectifs', function()
	local start = zones.c1s1.route[1]
	local dist = plan:field(math.floor(start.x / 8), math.floor(start.y / 8), { camp = true })
	local all = {}
	for _, list in ipairs({ chapter.documents, chapter.caches }) do
		for _, p in ipairs(list) do all[#all + 1] = p end
	end
	for _, p in ipairs(all) do
		T.assertTrue(region(p) ~= nil, p.id .. ' hors des enceintes')
		T.assertTrue(dist[math.floor(p.y / 8) * plan.w + math.floor(p.x / 8)] ~= nil, p.id .. ' sur un obstacle')
		for name, z in pairs(zones) do
			if type(z) == 'table' then
				for _, q in ipairs(z.points or {}) do
					T.assertTrue((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2 > 60 ^ 2, p.id .. ' trop près de ' .. name)
				end
				for _, q in ipairs(z.indices or {}) do
					T.assertTrue((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2 > 80 ^ 2, p.id .. ' trop près de l indice ' .. name)
				end
			end
		end
	end
end)

T.test('chaque document a son texte en français et en anglais, sans dévoiler la fin', function()
	survie.preload()
	for id, chapterData in pairs(data) do
		for _, d in ipairs(chapterData.documents) do
			local key = 'ds_sd_indice_doc_' .. d.id
			T.assertTrue(languages.en[key] and languages.fr[key], 'texte manquant : ' .. key)
			T.assertTrue(registered[key], 'dialogue non déclaré : ' .. key)
			for _, word in ipairs({ 'antidote', 'PROPHYL', 'prophyl', 'SOURDINE', 'avant exposition' }) do
				T.assertFalse(languages.fr[key]:find(word, 1, true), id .. ' : ' .. key .. ' dit ' .. word)
			end
		end
	end
end)

T.test('un document se lit une fois', function()
	reset()
	local d = chapter.documents[1]
	T.assertTrue(survie.key(d.x, d.y, ctx()))
	T.assertEqual(said[1], 'indice_doc_' .. d.id)
	T.assertFalse(survie.key(d.x, d.y, ctx()))
end)

T.test('fouiller prend du temps, s interrompt en s éloignant, ne donne qu une fois', function()
	reset()
	local c = chapter.caches[1]
	survie.key(c.x, c.y, ctx())
	survie.update(owner, 0.5, c.x, c.y, ctx())
	survie.update(owner, 5, c.x + 200, c.y, ctx())
	T.assertEqual(player.ammo, 0)
	search(c)
	T.assertEqual(player.ammo, c.balles)
	T.assertFalse(survie.key(c.x, c.y, ctx()))
end)

T.test('ce qui ne rentre pas reste dans la cache ; les bandages attendent une blessure', function()
	reset()
	local c = chapter.caches[2]
	player.ammo = player.max - 2
	search(c)
	T.assertEqual(player.ammo, player.max)
	T.assertEqual(survie.capture().caches[c.id].balles, c.balles - 2)
	T.assertEqual(survie.capture().caches[c.id].soin, c.soin)
	player.ammo, player.health = 0, 50
	search(c)
	T.assertEqual(player.ammo, c.balles - 2)
	T.assertEqual(player.health, 50 + c.soin)
	T.assertEqual(survie.capture().caches[c.id], true)
end)

T.test('après une mort, les caches suivent la sauvegarde rechargée', function()
	reset()
	local c = chapter.caches[1]
	local before = survie.capture()
	search(c)
	local after = survie.capture()
	survie.start('sourdine_1', before)
	T.assertTrue(survie.key(c.x, c.y, ctx()), 'prise après la sauvegarde : elle revient')
	survie.start('sourdine_1', after)
	T.assertFalse(survie.key(c.x, c.y, ctx()))
end)

T.test('le matériel reste rare : les caches ne rendent pas tout ce que la carte a perdu', function()
	local balles = 0
	for _, c in ipairs(chapter.caches) do balles = balles + (c.balles or 0) end
	T.assertTrue(balles <= 40, 'trop de balles en cache : ' .. balles)
end)

T.run()
if T.failCount > 0 then os.exit(1) end
